"""Conexión a la base de datos que no se queda colgada.

Contra la nube, la conexión pasa por el pooler de Supabase. A veces el camino se atasca sin que nadie avise: el script
espera una respuesta que no llega (el 17/12/2026 una verificación pasó horas así). Esta conexión lo convierte en un
error de conexión normal (psycopg.OperationalError), que los scripts tratan reintentando:

- Conectar tiene un tope (CONECTAR_S).
- Cada espera de la base de datos tiene un límite (LIMITE_S por defecto). Si pasa sin respuesta, se cierra el socket y la
  llamada que espera falla con OperationalError. Se vigila en `Connection.wait`, por donde pasan en psycopg todas las
  esperas después de conectar (consultas, lecturas, commit, rollback, puntos de guardado); cada espera tiene su propio
  límite, así que muchas consultas seguidas no suman.
- El servidor cierra una transacción que lleve más de 60 s parada esperando al cliente, para que no quede abierta.
- Al cortar, la sesión del servidor puede seguir viva (el pooler no se entera) con su transacción a medias y sus
  bloqueos: la reconexión siguiente esperaría por ellos (la verificación crea siempre la misma cuenta técnica
  temporal). Por eso cada conexión nueva termina antes las sesiones del servidor que se cortaron.

`reintentar` repite una pasada entera si se corta la conexión: para scripts que trabajan en una sola transacción (la
validación), que no se pueden retomar a mitad.

No cambia lo que hace cada consulta. Una consulta que de verdad tarde más que el límite fallaría: el límite (60 s) es muy
superior a la consulta más pesada (unos 4 s en local y 8 s contra la nube).
"""
from __future__ import annotations

import os
import socket
import sys
import threading
import time
from typing import Callable, Optional, TypeVar

import psycopg

LIMITE_S = float(os.environ.get("LIMITE_CONSULTA_S", "60"))
# Diagnóstico: con ESPERAS_LARGAS_S=5, anota cada espera de más de 5 s (para ajustar el límite o ver una red lenta).
AVISO_S = float(os.environ.get("ESPERAS_LARGAS_S", "0"))
CONECTAR_S = 20
T = TypeVar("T")
_CORTADAS: set = set()   # pid de las sesiones del servidor cortadas, que termina la conexión siguiente


def _cortar(conn: "ConexionVigilada") -> None:
    """Cierra el socket de la conexión: la espera en curso recibe un error de conexión."""
    try:
        s = socket.socket(fileno=os.dup(conn.pgconn.socket))
    except (OSError, psycopg.OperationalError):
        return   # ya estaba cerrada
    try:
        s.shutdown(socket.SHUT_RDWR)
    except OSError:
        return
    finally:
        s.close()
    conn.vigilancia_cortes += 1
    _CORTADAS.add(conn.vigilancia_pid)
    print(f"Sin respuesta de la base de datos en {conn.vigilancia_limite:g} s: se corta la conexión.", file=sys.stderr, flush=True)


class ConexionVigilada(psycopg.Connection):
    vigilancia_limite: float = LIMITE_S
    vigilancia_cortes: int = 0
    vigilancia_pid: int = 0

    def wait(self, gen, interval: float = 0.1):
        t = threading.Timer(self.vigilancia_limite, _cortar, (self,))
        t.daemon = True
        t.start()
        inicio = time.monotonic()
        try:
            return super().wait(gen, interval)
        finally:
            t.cancel()
            if AVISO_S and time.monotonic() - inicio > AVISO_S:
                print(f"[espera larga] {time.monotonic() - inicio:.1f} s", file=sys.stderr, flush=True)


def conectar(url: str, limite: Optional[float] = None, **kw) -> ConexionVigilada:
    """Como psycopg.connect, con tope para conectar y límite en cada espera."""
    kw.setdefault("connect_timeout", CONECTAR_S)
    conn = ConexionVigilada.connect(url, **kw)
    conn.vigilancia_limite = LIMITE_S if limite is None else limite
    conn.vigilancia_cortes = 0
    conn.vigilancia_pid = conn.info.backend_pid
    conn.execute("set idle_in_transaction_session_timeout = '60s'")
    if _CORTADAS:
        pids = sorted(_CORTADAS)
        _CORTADAS.difference_update(pids)
        n = conn.execute("select count(*) filter (where pg_terminate_backend(pid)) from pg_stat_activity where pid = any(%s)",
                         (pids,)).fetchone()[0]
        if n:
            print(f"Terminada{'s' if n > 1 else ''} {n} sesión{'es' if n > 1 else ''} del servidor de la conexión cortada.",
                  file=sys.stderr, flush=True)
    if not conn.autocommit:
        conn.commit()
    return conn


def reintentar(pasada: Callable[[int], T], intentos: int = 3, espera_s: float = 30, que: str = "la comprobación") -> T:
    """Ejecuta `pasada(intento)` y, si se corta la conexión, la repite entera (hasta `intentos` veces en total)."""
    for intento in range(1, intentos + 1):
        try:
            return pasada(intento)
        except psycopg.OperationalError as e:
            if intento == intentos:
                raise SystemExit(f"La conexión se ha cortado {intentos} veces: no se ha podido terminar {que}. "
                                 f"Último error: {str(e).splitlines()[0][:120]}")
            print(f"Conexión cortada ({str(e).splitlines()[0][:80]}); se repite {que} entera "
                  f"({intento + 1} de {intentos}) dentro de {espera_s:g} s.", file=sys.stderr, flush=True)
            time.sleep(espera_s)
    raise AssertionError("inalcanzable")
