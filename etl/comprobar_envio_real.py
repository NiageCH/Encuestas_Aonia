"""Comprobación antes de pasar el envío de informes al modo real (docs/ENVIO_REAL.md). Solo lee: no cambia nada.

Uso:
    .venv/bin/python etl/comprobar_envio_real.py [--remoto] [--limite-diario 300]

Por cada tipo de informe, cuántos destinatarios recibirían correo en un envío a todos y cuántos se quedan fuera (sin
destinatario, sin correo, sin resultados); correos repetidos, con formato raro o fuera de @sfpaula.com; servicios sin
responsable; enlaces que no salieron; y si el total cabe en el límite diario del servidor de correo.

En pantalla, solo cifras. Los nombres (quién no tiene correo, qué correos revisar) van a
datos_locales/envio_real/comprobacion_<local|nube>.md, que no va a git.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ / "etl"))
from cargar_2526 import CURSO, url_bd  # noqa: E402

INFORMES = {
    "profesor": "Profesorado",
    "jefatura_departamento": "Jefaturas de departamento",
    "jefatura_equipo": "Equipo de Individuación",
    "tutoria": "Tutoría",
    "servicio": "Servicios",
}
DOMINIO = "sfpaula.com"
FORMATO = re.compile(r"^[^@\s]+@[^@\s]+\.[a-z]{2,}$", re.I)
# Solo para que privado.destinatarios calcule la lista en modo de pruebas: no se crea ningún envío.
CORREO_PRUEBA = "rodrigo@niage.es"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--remoto", action="store_true")
    ap.add_argument("--limite-diario", type=int, default=300, help="correos al día del servidor de correo (Brevo gratuito: 300)")
    args = ap.parse_args()

    import psycopg
    avisos: list[str] = []
    detalle: list[str] = []
    with psycopg.connect(url_bd(args.remoto)) as conn, conn.cursor() as cur:
        cur.execute("set transaction read only")
        cur.execute("select id from public.curso where nombre = %s", (CURSO,))
        curso = cur.fetchone()[0]
        cur.execute("select modo, dias from privado.configuracion_envio")
        modo, dias = cur.fetchone()
        print(f"Modo de envío: {modo} (enlaces válidos {dias} días)")

        total = 0
        correos: Counter[str] = Counter()
        for tipo, nombre in INFORMES.items():
            cur.execute("""select aviso, correo, coalesce(apellidos || ', ' || nombre, '·'), coalesce(informe, '')
                           from privado.destinatarios(%s, %s::jsonb, %s)""",
                        (curso, json.dumps({"informe": tipo, "filtro": {"tipo": "todos"}}), CORREO_PRUEBA))
            filas = cur.fetchall()
            salen = [f for f in filas if f[0] is None]
            fuera = Counter(f[0] for f in filas if f[0] is not None)
            total += len(salen)
            correos.update(f[1].strip().lower() for f in salen)
            print(f"  {nombre}: {len(salen)} correos" + (" · fuera: " + ", ".join(f"{k} {v}" for k, v in sorted(fuera.items())) if fuera else ""))
            for aviso, _, persona, informe in filas:
                if aviso in ("sin_correo", "sin_destinatario"):
                    detalle.append(f"- {nombre} · {aviso} · {persona} · {informe}")

        print(f"Total en un envío a todos: {total} correos a {len(correos)} direcciones distintas")
        if total > args.limite_diario:
            avisos.append(f"{total} correos superan el límite diario de {args.limite_diario}: enviar por tipos en días distintos")
        raros = sorted(c for c in correos if not FORMATO.match(c))
        otros = sorted(c for c in correos if FORMATO.match(c) and not c.endswith("@" + DOMINIO))
        if raros:
            avisos.append(f"{len(raros)} correos con formato raro")
            detalle += [f"- formato raro: {c}" for c in raros]
        if otros:
            avisos.append(f"{len(otros)} correos fuera de @{DOMINIO}")
            detalle += [f"- fuera de @{DOMINIO}: {c}" for c in otros]
        varios = sorted(c for c, n in correos.items() if n > 1)
        if varios:
            # No es un error: quien es tutor/a y docente recibe dos correos, uno por informe.
            print(f"Direcciones con más de un informe: {len(varios)} (normal: tutor/a y docente, jefatura y docente…)")

        cur.execute("""select count(*) filter (where r.servicio_id is null), count(*)
                       from public.servicio s left join public.responsable_servicio r on r.servicio_id = s.id
                       where s.curso_id = %s""", (curso,))
        sin, n = cur.fetchone()
        print(f"Servicios con responsable: {n - sin} de {n}")
        if sin:
            avisos.append(f"{sin} servicios sin responsable (se quedan fuera del envío de servicios)")

        cur.execute("""select count(*) filter (where enviado is null and error is null and anulado is null and token is not null),
                              count(*) filter (where error is not null and not prueba)
                       from privado.enlace_informe where curso_id = %s""", (curso,))
        pendientes, con_error = cur.fetchone()
        print(f"Enlaces pendientes de salir: {pendientes} · enlaces reales con error: {con_error}")
        if pendientes:
            avisos.append(f"{pendientes} enlaces pendientes de un envío anterior")
        conn.rollback()

    destino = RAIZ / "datos_locales" / "envio_real" / f"comprobacion_{'nube' if args.remoto else 'local'}.md"
    destino.parent.mkdir(parents=True, exist_ok=True)
    destino.write_text(f"# Comprobación antes del envío real ({'nube' if args.remoto else 'local'})\n\n"
                       + ("## Avisos\n\n" + "\n".join(f"- {a}" for a in avisos) + "\n\n" if avisos else "Sin avisos.\n\n")
                       + ("## Para revisar con el Colegio\n\n" + "\n".join(detalle) + "\n" if detalle else ""), encoding="utf-8")
    print("Avisos:" if avisos else "Sin avisos.")
    for a in avisos:
        print(f"  - {a}")
    print(f"Detalle (con nombres, no va a git): {destino.relative_to(RAIZ)}")


if __name__ == "__main__":
    main()
