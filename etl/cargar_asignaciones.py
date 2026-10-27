"""Carga la asignación de profesores por grupo y asignatura (§7.2) desde el Excel del colegio
(plantilla: etl/plantillas/asignacion_docente_2526.xlsx, o la que se descarga en Encuestas > Asignación docente).

Uso:
    .venv/bin/python etl/cargar_asignaciones.py RUTA_DEL_EXCEL                 # vista previa e informe, sin cambiar nada
    .venv/bin/python etl/cargar_asignaciones.py RUTA_DEL_EXCEL --aplicar       # aplica si no hay errores
    .venv/bin/python etl/cargar_asignaciones.py RUTA_DEL_EXCEL --aplicar --motivo "…"   # con encuestas publicadas o cerradas

Usa la misma comprobación que la pantalla (privado.asignacion_previa y privado.asignacion_aplicar, por las funciones
niage_asignacion_*): grupos y asignaturas se casan con los del curso sin distinguir mayúsculas, acentos ni espacios;
cada docente se identifica por su correo; los errores bloquean; sustituye toda la asignación del curso. Los grupos que
no existen y son de un nivel con encuesta de alumnos salen como grupos nuevos y se crean al aplicar.
Con alguna encuesta del curso publicada o cerrada, solo se aplica con --motivo, que queda en el registro de actividad.
El informe va a datos_locales/informes/asignaciones_revision.md (fuera de git).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ / "etl"))
from cargar_2526 import url_bd  # noqa: E402

COLUMNAS = ["Curso", "Grupo", "Asignatura", "Apellidos", "Nombre", "Correo", "Departamento"]


def texto(v) -> str:
    return "" if v is None else str(v).strip()


def leer(ruta: Path) -> dict[str, dict]:
    """Entrada para el servidor, por curso. Misma lectura que src/asignacionExcel.ts (leerPlantilla)."""
    import openpyxl
    libro = openpyxl.load_workbook(ruta, read_only=True, data_only=True)
    if "Asignación" not in libro.sheetnames:
        raise SystemExit("El Excel no tiene la hoja «Asignación» (para el listado de Alexia, usa la pantalla o etl/convertir_alexia_2526.py)")
    filas = list(libro["Asignación"].iter_rows(values_only=True))
    cab = [texto(c) for c in filas[0]]
    if cab[:len(COLUMNAS)] != COLUMNAS:
        raise SystemExit(f"Columnas inesperadas: {cab}. Deben ser {COLUMNAS}")
    por_correo, situaciones = {}, {}
    if "Departamentos" in libro.sheetnames:
        deps = list(libro["Departamentos"].iter_rows(values_only=True))
        cd = [texto(c) for c in deps[0]]
        for f in deps[1:]:
            r = {c: texto(v) for c, v in zip(cd, f)}
            correo = r.get("Correo", "").lower()
            if correo:
                por_correo[correo] = r
                if r.get("Situación", "").lower() in ("alta", "baja"):
                    situaciones[correo] = r["Situación"].lower()
    alumnos = []
    # Hoja «Alumnado» (desde la revisión de lenguaje); las plantillas anteriores la llaman «Alumnos».
    hoja_al = next((h for h in ("Alumnado", "Alumnos") if h in libro.sheetnames), None)
    if hoja_al:
        al = list(libro[hoja_al].iter_rows(values_only=True))
        ca = [texto(c) for c in al[0]]
        col = next((c for c in ("Alumnado", "Alumnos") if c in ca), None)
        if "Grupo" in ca and col:
            ig, ia = ca.index("Grupo"), ca.index(col)
            alumnos = [{"fila": n, "grupo": texto(f[ig]), "alumnos": texto(f[ia])}
                       for n, f in enumerate(al[1:], start=2) if texto(f[ig]) and texto(f[ia])]
    por_curso: dict[str, dict] = {}
    for n, f in enumerate(filas[1:], start=2):
        d = {c: texto(v) for c, v in zip(COLUMNAS, f)}
        if not any(d.values()):
            continue
        correo = d["Correo"].lower()
        extra = por_correo.get(correo, {})
        entrada = por_curso.setdefault(d["Curso"], {"formato": "plantilla", "filas": [], "alumnos": alumnos, "situaciones": situaciones})
        entrada["filas"].append({
            "fila": n, "curso": d["Curso"], "grupo": d["Grupo"], "asignatura": d["Asignatura"],
            "apellidos": extra.get("Apellidos") or d["Apellidos"], "nombre": extra.get("Nombre") or d["Nombre"],
            "correo": correo, "departamento": extra.get("Departamento") or d["Departamento"]})
    return por_curso


def informe(nombre: str, curso: str, p: dict) -> list[str]:
    r = p["resumen"]
    lineas = [f"# Asignación docente {curso} ({nombre})", "",
              f"- Filas leídas: {r['filas']} · asignaciones: {r['asignaciones']} (ahora hay {r['antes']}) · profesores: {r['docentes']} · grupos: {r['grupos']}",
              f"- Se puede aplicar: {'sí' if p['puede_aplicar'] else 'no'}" + (f" · BLOQUEO: {p['bloqueo']}" if p.get("bloqueo") else ""), ""]
    def apartado(titulo, elementos, fmt):
        if elementos:
            lineas.extend([f"## {titulo} ({len(elementos)})", ""] + [f"- {fmt(e)}" for e in elementos] + [""])
    apartado("Errores", p["errores"], lambda e: f"Fila {e['fila']}: {e['motivo']}" if e["fila"] else e["motivo"])
    apartado("Grupos nuevos (se crean al aplicar)", p.get("grupos_nuevos", []), lambda g: f"{g['grupo']} · {g['etapa']} · "
             f"{g['alumnos'] if g['alumnos'] is not None else 'sin número de'} alumnos · {g['asignaciones']} asignaciones · "
             + (", ".join(g["encuestas"]) or "ninguna encuesta"))
    apartado("Profesores sin departamento", p["sin_departamento"], lambda d: f"{d['apellidos']}, {d['nombre']} ({d['correo']})")
    apartado("Profesores nuevos", p["docentes_nuevos"], lambda d: f"{d['apellidos']}, {d['nombre']} ({d['correo']}) · {d.get('departamento') or 'sin departamento'}")
    apartado("Profesores que cambian", p["docentes_cambian"], lambda d: f"{d['correo']}: " + ", ".join(
        f"{k} {d[k + '_antes']} -> {d.get(k, '')}" if k != "nombre" else f"antes {d['nombre_antes']}" for k in ("nombre", "departamento", "situacion") if d.get(k + "_antes")))
    apartado("Profesores que dejan de tener clases", p["docentes_sin_clases"], lambda d: f"{d['apellidos']}, {d['nombre']} ({d['correo']})")
    apartado("Grupos y asignaturas sin profesor", p["sin_docente"], lambda s: f"{s['grupo']} · {s['asignatura'] or 'ninguna asignatura'}")
    apartado("Codocencias (informativo)", p["codocencias"], lambda c: f"{c['grupo']} · {c['asignatura']} · {c['docentes']} profesores")
    apartado("Alumnos por grupo que cambian", p["alumnos"], lambda a: f"{a['grupo']}: {a['antes']} -> {a['despues']} (tope {a['tope']})")
    return lineas


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("excel", type=Path)
    ap.add_argument("--aplicar", action="store_true", help="aplica si no hay errores (sin esto, solo la vista previa)")
    ap.add_argument("--motivo", default="", help="obligatorio con encuestas del curso publicadas o cerradas; queda en el registro")
    ap.add_argument("--ensayo", action="store_true", help="(como antes) solo la vista previa")
    ap.add_argument("--remoto", action="store_true")
    args = ap.parse_args()

    import psycopg
    por_curso = leer(args.excel)
    destino = RAIZ / "datos_locales" / "informes" / "asignaciones_revision.md"
    destino.parent.mkdir(parents=True, exist_ok=True)
    texto_informe: list[str] = []
    with psycopg.connect(url_bd(args.remoto)) as conn, conn.cursor() as cur:
        for curso, entrada in por_curso.items():
            cur.execute("select public.niage_asignacion_previa(%s, %s::jsonb)", (curso, json.dumps(entrada)))
            previa = cur.fetchone()[0]
            texto_informe += informe(args.excel.name, curso, previa)
            print(f"{curso}: {previa['resumen']['asignaciones']} asignaciones, {len(previa['errores'])} errores, "
                  f"{len(previa['docentes_nuevos'])} nuevos, {len(previa['docentes_sin_clases'])} dejan de tener clases, "
                  f"{len(previa['docentes_cambian'])} cambian, {len(previa.get('grupos_nuevos', []))} grupos nuevos" + (" · bloqueado (hace falta --motivo)" if previa.get("bloqueo") else ""))
            if args.aplicar and not args.ensayo:
                if not previa["puede_aplicar"]:
                    destino.write_text("\n".join(texto_informe))
                    raise SystemExit(f"No se aplica: revisa {destino.relative_to(RAIZ)}")
                if previa.get("bloqueo") and not args.motivo.strip():
                    raise SystemExit(f"{previa['bloqueo']}. Para corregirlo, indica --motivo.")
                cur.execute("select public.niage_asignacion_aplicar(%s, %s::jsonb, %s)", (curso, json.dumps(entrada), args.motivo))
                print(f"{curso}: aplicada ({previa['resumen']['asignaciones']} asignaciones).")
        conn.commit()
    destino.write_text("\n".join(texto_informe))
    print(f"Informe: {destino.relative_to(RAIZ)}")


if __name__ == "__main__":
    main()
