"""Tests de la conexión vigilada (etl/conexion_vigilada.py) y del cierre de usos sin baja de la cuenta técnica.

Necesitan la base de datos local (npm run db:start). Reproducen el atasco del pooler con un proxy TCP que, a una orden,
deja de pasar datos sin cerrar nada: la conexión sigue «establecida» y nadie avisa, como el 17/12/2026.

    .venv/bin/python -m unittest discover -s etl/tests -v
"""
from __future__ import annotations

import io
import json
import socket
import sys
import threading
import time
import unittest
import uuid
from contextlib import redirect_stderr
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import psycopg  # noqa: E402

import conexion_vigilada as cv  # noqa: E402
import cuenta_tecnica  # noqa: E402

LOCAL = "postgresql://postgres:postgres@127.0.0.1:55422/postgres"


class ProxyQueSeAtasca:
    """Reenvía 127.0.0.1:<puerto> a la base local. Con atascar(), deja de reenviar en los dos sentidos."""

    def __init__(self) -> None:
        self.atascado = threading.Event()
        self.srv = socket.socket()
        self.srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen()
        self.puerto = self.srv.getsockname()[1]
        self.abiertos: list[socket.socket] = []
        threading.Thread(target=self._aceptar, daemon=True).start()

    def url(self) -> str:
        return f"postgresql://postgres:postgres@127.0.0.1:{self.puerto}/postgres?sslmode=disable"

    def atascar(self) -> None:
        self.atascado.set()

    def _aceptar(self) -> None:
        while True:
            try:
                cli, _ = self.srv.accept()
            except OSError:
                return
            bd = socket.create_connection(("127.0.0.1", 55422))
            self.abiertos += [cli, bd]
            for a, b in ((cli, bd), (bd, cli)):
                threading.Thread(target=self._pasar, args=(a, b), daemon=True).start()

    def _pasar(self, a: socket.socket, b: socket.socket) -> None:
        try:
            while True:
                datos = a.recv(65536)
                if not datos:
                    return
                while self.atascado.is_set():   # atascado: se retiene todo, sin cerrar
                    time.sleep(0.05)
                b.sendall(datos)
        except OSError:
            return

    def cerrar(self) -> None:
        self.srv.close()
        for s in self.abiertos:
            try:
                s.close()
            except OSError:
                pass


def hay_base_local() -> bool:
    try:
        psycopg.connect(LOCAL, connect_timeout=3).close()
        return True
    except psycopg.OperationalError:
        return False


@unittest.skipUnless(hay_base_local(), "sin base de datos local (npm run db:start)")
class ConexionVigilada(unittest.TestCase):
    def setUp(self) -> None:
        self.proxy = ProxyQueSeAtasca()
        self.addCleanup(self.proxy.cerrar)

    def test_consulta_normal_y_ajuste_del_servidor(self):
        with cv.conectar(self.proxy.url(), limite=2) as c:
            self.assertEqual(c.execute("select 41 + 1").fetchone()[0], 42)
            self.assertEqual(c.execute("show idle_in_transaction_session_timeout").fetchone()[0], "1min")
            time.sleep(3)   # pasado el límite sin ninguna orden en curso: no se corta
            self.assertEqual(c.execute("select 1").fetchone()[0], 1)
            self.assertEqual(c.vigilancia_cortes, 0)

    def test_atasco_en_una_consulta_se_convierte_en_error(self):
        c = cv.conectar(self.proxy.url(), limite=2)
        self.addCleanup(c.close)
        c.execute("select 1").fetchone()
        self.proxy.atascar()
        t = time.monotonic()
        with redirect_stderr(io.StringIO()) as err, self.assertRaises(psycopg.OperationalError):
            c.execute("select 1").fetchone()
        self.assertLess(time.monotonic() - t, 6, "debe cortar poco después del límite, no esperar sin fin")
        self.assertEqual(c.vigilancia_cortes, 1)
        self.assertIn("se corta la conexión", err.getvalue())

    def test_atasco_en_commit_y_en_punto_de_guardado(self):
        for que in ("commit", "punto de guardado"):
            with self.subTest(que):
                proxy = ProxyQueSeAtasca()
                self.addCleanup(proxy.cerrar)
                c = cv.conectar(proxy.url(), limite=2)
                self.addCleanup(c.close)
                c.execute("select 1")
                proxy.atascar()
                t = time.monotonic()
                with redirect_stderr(io.StringIO()), self.assertRaises(psycopg.OperationalError):
                    if que == "commit":
                        c.commit()
                    else:
                        with c.transaction():
                            pass
                self.assertLess(time.monotonic() - t, 6)

    def test_la_reconexion_termina_la_sesion_cortada_y_sus_bloqueos(self):
        # Fallo visto el 18/12/2026: tras el corte, la sesión del servidor seguía viva con su transacción a medias; la
        # reconexión, que inserta la misma fila, esperaba por su bloqueo hasta cortarse otra vez, y así cinco veces.
        tabla = f"pg_temp_prueba_{uuid.uuid4().hex[:8]}"
        with psycopg.connect(LOCAL, autocommit=True) as admin:
            admin.execute(f"create table public.{tabla} (id int primary key)")
            def borrar():
                with psycopg.connect(LOCAL, autocommit=True) as x:
                    x.execute(f"drop table if exists public.{tabla}")
            self.addCleanup(borrar)
            c = cv.conectar(self.proxy.url(), limite=2)
            self.addCleanup(c.close)
            c.execute(f"insert into public.{tabla} values (1)")   # transacción abierta, con el bloqueo de la fila
            viejo = c.info.backend_pid
            self.proxy.atascar()
            with redirect_stderr(io.StringIO()), self.assertRaises(psycopg.OperationalError):
                c.execute("select 1")
            self.proxy.atascado.clear()
            self.assertTrue(admin.execute("select exists (select 1 from pg_stat_activity where pid = %s)", (viejo,)).fetchone()[0],
                            "el servidor no se ha enterado del corte: su sesión sigue viva")
            with redirect_stderr(io.StringIO()) as err, cv.conectar(self.proxy.url(), limite=3) as d:
                d.execute(f"insert into public.{tabla} values (1)")   # sin terminar la vieja, esperaría y se cortaría
                d.rollback()
            self.assertIn("Terminada 1 sesión", err.getvalue())
            self.assertFalse(admin.execute("select exists (select 1 from pg_stat_activity where pid = %s)", (viejo,)).fetchone()[0])

    def test_una_consulta_lenta_dentro_del_limite_no_se_corta(self):
        with cv.conectar(LOCAL, limite=3) as c:
            c.execute("select pg_sleep(1)")
            self.assertEqual(c.vigilancia_cortes, 0)

    def test_muchas_consultas_seguidas_no_suman(self):
        # Fallo del primer diseño (18/12/2026): un hilo que miraba el estado cada segundo sumaba consultas seguidas como
        # si fueran una sola y cortaba la verificación local. Cada espera tiene su propio límite.
        with cv.conectar(self.proxy.url(), limite=2) as c:
            t = time.monotonic()
            while time.monotonic() - t < 5:
                c.execute("select pg_sleep(0.4)")
            self.assertEqual(c.vigilancia_cortes, 0)

    def test_conectar_tiene_tope(self):
        self.proxy.atascar()   # el saludo inicial no llega a la base
        t = time.monotonic()
        with self.assertRaises(psycopg.OperationalError):
            cv.conectar(self.proxy.url(), connect_timeout=2)
        self.assertLess(time.monotonic() - t, 8)


class Reintentar(unittest.TestCase):
    def test_repite_la_pasada_entera_tras_un_corte(self):
        llamadas = []

        def pasada(i):
            llamadas.append(i)
            if i < 3:
                raise psycopg.OperationalError("corte simulado")
            return "hecho"

        with redirect_stderr(io.StringIO()) as err:
            self.assertEqual(cv.reintentar(pasada, intentos=3, espera_s=0), "hecho")
        self.assertEqual(llamadas, [1, 2, 3])
        self.assertIn("se repite", err.getvalue())

    def test_se_rinde_con_un_mensaje_claro(self):
        def pasada(_):
            raise psycopg.OperationalError("corte simulado")

        with redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as fin:
            cv.reintentar(pasada, intentos=2, espera_s=0, que="la validación")
        self.assertIn("no se ha podido terminar la validación", str(fin.exception))

    def test_otros_errores_no_se_reintentan(self):
        llamadas = []

        def pasada(i):
            llamadas.append(i)
            raise ValueError("fallo de verdad")

        with self.assertRaises(ValueError):
            cv.reintentar(pasada, intentos=3, espera_s=0)
        self.assertEqual(llamadas, [1])

    def test_la_salida_del_script_pasa_tal_cual(self):
        with self.assertRaises(SystemExit) as fin:
            cv.reintentar(lambda _: sys.exit(1), intentos=3, espera_s=0)
        self.assertEqual(fin.exception.code, 1)


@unittest.skipUnless(hay_base_local(), "sin base de datos local (npm run db:start)")
class UsosSinBaja(unittest.TestCase):
    """El uso siguiente anota la baja de los que se quedaron sin ella, solo si tienen más de SIN_BAJA_H horas."""

    def setUp(self) -> None:
        self.viejo, self.reciente, self.cerrado = (str(uuid.uuid4()) for _ in range(3))
        self.marca = f"test-{uuid.uuid4()}"
        with psycopg.connect(LOCAL, autocommit=True) as c:
            def alta(uso, horas):
                c.execute("insert into public.registro_actividad (accion, detalle, usuario_nombre, fecha) values "
                          "('verificacion_tecnica', %s, %s, now() - make_interval(hours => %s))",
                          (json.dumps({"fase": "alta", "uso": uso, "script": self.marca, "base": "local"}),
                           cuenta_tecnica.NOMBRE, horas))
            alta(self.viejo, 20)
            alta(self.reciente, 1)
            alta(self.cerrado, 20)
            c.execute("insert into public.registro_actividad (accion, detalle, usuario_nombre) values "
                      "('verificacion_tecnica', %s, %s)",
                      (json.dumps({"fase": "baja", "uso": self.cerrado, "script": self.marca, "resultado": "sin diferencias"}),
                       cuenta_tecnica.NOMBRE))
        self.addCleanup(self._limpiar)

    def _limpiar(self):
        with psycopg.connect(LOCAL, autocommit=True) as c:
            c.execute("delete from public.registro_actividad where accion = 'verificacion_tecnica' "
                      "and detalle ->> 'uso' = any(%s)", ([self.viejo, self.reciente, self.cerrado],))

    def bajas(self, uso):
        with psycopg.connect(LOCAL) as c:
            return [r[0] for r in c.execute("select detalle ->> 'resultado' from public.registro_actividad where accion = "
                                            "'verificacion_tecnica' and detalle ->> 'fase' = 'baja' and detalle ->> 'uso' = %s",
                                            (uso,))]

    def test_cierra_solo_los_viejos_sin_baja(self):
        uso = cuenta_tecnica.Uso(LOCAL, "test", "local")
        uso.cerrar_usos_sin_baja()
        self.assertEqual(self.bajas(self.viejo), [cuenta_tecnica.MOTIVO_SIN_BAJA])
        self.assertEqual(self.bajas(self.reciente), [], "uno reciente puede seguir en marcha: no se toca")
        self.assertEqual(self.bajas(self.cerrado), ["sin diferencias"], "el que ya tenía baja no recibe otra")
        uso.cerrar_usos_sin_baja()   # repetible: no duplica
        self.assertEqual(len(self.bajas(self.viejo)), 1)


if __name__ == "__main__":
    unittest.main()
