"""Exportaciones guardadas como tabla de análisis (personal de 2021/22: Empleados_2022.xlsx y Employees_2022.xlsx;
familias de 2018/19: Familias_18_19.xlsx, primera hoja) → el formato de exportación sin metadatos que lee
encuesta_facil.leer.

    .venv/bin/python etl/tabla_personal.py ENTRADA.xlsx SALIDA.csv

Esas tablas no traen la fila de preguntas de Encuesta Fácil: en una fila van las cabeceras de bloque y debajo los
subtítulos («Respuesta», «Valor» o el texto de la opción), sin el texto de cada ítem ni la etiqueta de la valoración, y
detrás de los bloques de valoración, columnas de cálculo y filas de totales y fórmulas. Aquí se toman las columnas hasta
el último bloque con «Valor» (sus columnas «Valor» seguidas) y, detrás, solo los bloques con cabecera, se quitan las filas que no son respuestas (vacías, con
fórmulas o con decimales) y se añade un identificador correlativo (no es el de Encuesta Fácil) y la columna «Curso».
Los textos de los ítems los pone la carga por posición (etl/cursos/AAAA.json «textos_por_posicion»). La salida va a
datos_locales: contiene respuestas.
"""
from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from encuesta_facil import METADATOS_VARIANTE  # noqa: E402


def convertir(entrada: Path, salida: Path) -> dict:
    import openpyxl
    hoja = openpyxl.load_workbook(entrada, read_only=True, data_only=False).worksheets[0]
    filas = [["" if x is None else (str(int(x)) if isinstance(x, float) and x.is_integer() else str(x)).strip()
              for x in r] for r in hoja.iter_rows(values_only=True)]
    # La fila de cabeceras de bloque: la primera con algo en la primera columna que no sea «ColumnaN»; debajo, los
    # subtítulos (fila 4 y 5 en el personal de 2021/22, 3 y 4 en las familias de 2018/19).
    i = next(k for k, r in enumerate(filas) if r and r[0] and not re.fullmatch(r"Columna\d+", r[0]))
    cab, sub = filas[i], filas[i + 1]
    # Hasta la última columna «Valor» del último bloque que las tiene seguidas desde su inicio.
    fin, j = 0, 0
    while j < len(cab):
        if cab[j] and sub[j] == "Valor":
            k = j
            while k < len(sub) and sub[k] == "Valor" and (k == j or not cab[k]):
                k += 1
            fin = k
            j = k
        else:
            j += 1
    # Detrás, solo los bloques con cabecera (recomendación, abiertas): las columnas de cálculo no la tienen.
    cols = list(range(fin))
    for j in range(fin, len(cab)):
        if cab[j]:
            cols.append(j)
            k = j + 1
            while k < len(cab) and not cab[k] and k < len(sub) and sub[k]:
                cols.append(k)
                k += 1
    ancho = max(len(r) for r in filas)
    cab, sub = [(cab + [""] * ancho)[j] for j in cols], [(sub + [""] * ancho)[j] for j in cols]
    datos, quitadas = [], {"vacía": 0, "fórmulas": 0, "decimales": 0}
    for r in filas[i + 2:]:
        r = [(r + [""] * ancho)[j] for j in cols]
        if not any(r):
            quitadas["vacía"] += 1
        elif any(c.startswith("=") for c in r):
            quitadas["fórmulas"] += 1
        elif any(re.fullmatch(r"\d+[.,]\d+", c) for c in r):
            quitadas["decimales"] += 1
        else:
            datos.append(r)
    salida.parent.mkdir(parents=True, exist_ok=True)
    with salida.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(METADATOS_VARIANTE + cab + ["Curso"])
        w.writerow([""] * len(METADATOS_VARIANTE) + sub + [""])
        for n, r in enumerate(datos, 1):
            w.writerow([str(n)] + [""] * (len(METADATOS_VARIANTE) - 1) + r + [""])
    return {"columnas": len(cols), "respuestas": len(datos), **quitadas}


if __name__ == "__main__":
    print(convertir(Path(sys.argv[1]), Path(sys.argv[2])))
