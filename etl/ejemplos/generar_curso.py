"""Curso inventado a partir de los ficheros de ejemplo (etl/ejemplos/encuesta_facil/), para probar la carga de cursos
anteriores (etl/cargar_curso.py) y la evolución entre cursos sin ningún dato real.

    .venv/bin/python etl/ejemplos/generar_curso.py --curso 2024/25 --salida datos_locales/historico/2425 [--respuestas 40]
        [--cambiar-texto "texto actual=>texto de ese curso"]

Cada respuesta inventada toma, pregunta a pregunta, el valor de una de las 14 respuestas de ejemplo elegida al azar
(las escalas con su etiqueta, juntas). Mismo formato byte a byte en las cabeceras; con --cambiar-texto, una pregunta
aparece redactada de otra forma, como pasa entre cursos.
"""
from __future__ import annotations

import argparse
import csv
import io
import random
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from encuesta_facil import _leer_filas, leer  # noqa: E402

EJEMPLOS = Path(__file__).resolve().parent / "encuesta_facil"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--curso", required=True)
    ap.add_argument("--salida", type=Path, required=True)
    ap.add_argument("--respuestas", type=int, default=40)
    ap.add_argument("--cambiar-texto", action="append", default=[], help='"texto actual=>texto de ese curso"')
    ap.add_argument("--semilla", type=int, default=1)
    args = ap.parse_args()
    m = re.match(r"^(\d{4})/(\d{2})$", args.curso)
    if not m:
        raise SystemExit("Curso con formato 2024/25")
    corto = m.group(1)[2:] + m.group(2)
    cambios = [tuple(c.split("=>", 1)) for c in args.cambiar_texto]
    rnd = random.Random(args.semilla)
    args.salida.mkdir(parents=True, exist_ok=True)

    for ruta in sorted(EJEMPLOS.iterdir()):
        if ruta.suffix not in (".csv", ".xlsx"):
            continue
        filas = _leer_filas(ruta)
        i = next(k for k, f in enumerate(filas) if f and f[0].strip() == "IDCuestionario")
        t = leer(ruta)
        ancho = len(t.preguntas)
        cab = [list(f) + [""] * (ancho - len(f)) if len(f) > 1 else list(f) for f in filas[:i + 2]]
        cab[0][0] = cab[0][0].replace("2025/26", args.curso)
        for viejo, nuevo in cambios:
            for f in cab[i:i + 2]:
                for k, c in enumerate(f):
                    if c and viejo in c:
                        f[k] = c.replace(viejo, nuevo)
        # Grupos de columnas que van juntas: cada escala con su etiqueta; el resto, de una en una.
        juntas = [[c.col, c.col_etiqueta] if c.tipo == "valor" else [c.col] for c in t.columnas]
        metadatos = list(range(13))
        nuevas = []
        for n in range(args.respuestas):
            fila = [""] * ancho
            fila[0] = str(800000000 + n)
            fila[1] = f"{1 + n % 28:02d}/05/20{m.group(1)[2:]} {9 + n % 8:02d}:{(n * 7) % 60:02d}:00"
            fila[4] = f"192.0.2.{(n % 200) + 10}"
            for g in juntas:
                origen = rnd.choice(t.filas)
                for c in g:
                    if c not in metadatos:
                        fila[c] = t.valor(origen, c)
            nuevas.append(fila)
        destino = args.salida / ruta.name.replace("2526", corto)
        if ruta.suffix == ".csv":
            buf = io.StringIO()
            w = csv.writer(buf, lineterminator="\r\n")
            for f in cab + nuevas:
                w.writerow(f)
            destino.write_bytes(b"\xef\xbb\xbf" + buf.getvalue().encode("utf-8"))
        else:
            import openpyxl
            wb = openpyxl.Workbook()
            ws = wb.active
            ws.title = ruta.stem.replace("2526", corto)
            for f in cab + nuevas:
                ws.append([int(v) if re.fullmatch(r"\d{1,9}", v or "") else (v or None) for v in f])
            wb.save(destino)
        print(f"{destino.name}: {len(nuevas)} respuestas inventadas")


if __name__ == "__main__":
    main()
