"""Carga de cursos anteriores (Fase 3): las exportaciones de Encuesta Fácil de un curso cualquiera, casadas con el
diccionario de preguntas que ya está en la base de datos.

    .venv/bin/python etl/cargar_curso.py --curso 2024/25 --fuentes datos_locales/historico/2425 --ensayo
    .venv/bin/python etl/cargar_curso.py --curso 2024/25 --fuentes datos_locales/historico/2425
    .venv/bin/python etl/cargar_curso.py --curso 2024/25 --fuentes ... --correspondencias etl/cursos/2425.json

Mismas reglas de conversión que 2025/26 (cuestionarios_2526.py): mismos bloques, mismos descartes (sin IP, fechas,
identificadores ni sexo) y la misma exclusión de quien no indica su segmento en personal. Lo propio de un curso anterior:

- Ficheros: los mismos nombres que en 2025/26 con el curso cambiado (2425_Y2Y5.csv, Cliente_2425.xlsx,
  Empleado_2425.csv...). Los que falten se saltan y se dice.
- Casar con el diccionario: cada pregunta se busca por su código (bloque y texto). Si el texto de ese año era otro,
  el fichero de correspondencias dice a qué pregunta actual corresponde: {"preguntas": {"código del fichero":
  "código actual"}}; y si la recomendación de un cuestionario tenía otra escala que en 2025/26,
  "escalas_recomendacion": {"ALU_Y2Y5": [0, 10]}. Lo que no casa se lista y la carga se detiene (con --nuevas, entra como pregunta nueva).
- Textos: el de la pregunta actual no se toca nunca. Si el de ese curso era distinto, se guarda como una versión
  (pregunta_version, con el motivo «Texto de 2024/25») y el cuestionario de ese curso apunta a ella.
- Escala distinta (por ejemplo, recomendación de 1 a 10 en un curso y de 0 a 10 en otro): la de ese curso entra como
  otra pregunta (código actual + «_e1_10») y la actual queda enlazada con ella como cambio de escala (anterior_id),
  para que la evolución las enseñe juntas con aviso.
- Repetible: borra antes solo los cuestionarios de la ETL de ese curso (cerrados, no duplicados de otro); nunca las
  encuestas creadas en la plataforma (Fase 2).
- Sin atribución a un docente por el nombre escrito (necesita el listado de Alexia de ese curso): los informes por
  profesor de cursos anteriores quedan fuera; las vistas de alumnado, familias y personal, no.

Con --ensayo convierte, casa y resume sin tocar la base de datos (sí la lee, para casar).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import replace
from datetime import datetime
from pathlib import Path
from typing import Dict, List, Optional, Tuple

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import personal_en_2526 as personal_en  # noqa: E402
from cuestionarios_2526 import DEFINICIONES, Conversor, Cuestionario, Definicion, Diccionario  # noqa: E402
from encuesta_facil import leer, normalizar_texto  # noqa: E402
from cargar_2526 import cargar, url_bd  # noqa: E402

PATRON_CURSO = re.compile(r"^(\d{4})/(\d{2})$")


def corto(curso: str) -> str:
    """2024/25 -> 2425."""
    m = PATRON_CURSO.match(curso)
    if not m or int(m.group(2)) != (int(m.group(1)) + 1) % 100:
        raise SystemExit(f"Curso no válido: {curso} (formato 2024/25)")
    return m.group(1)[2:] + m.group(2)


def definiciones(curso: str, escalas: Dict[str, List[int]]) -> List[Definicion]:
    """Las de 2025/26 con el curso en el nombre del fichero y, si ese año era otra, la escala de la recomendación."""
    c = corto(curso)
    return [replace(d, fichero=d.fichero.replace("2526", c),
                    **({"escala_recomendacion": tuple(escalas[d.codigo])} if d.codigo in escalas else {}))
            for d in DEFINICIONES]


def convertir(carpeta: Path, curso: str, escalas: Dict[str, List[int]]) -> Tuple[Diccionario, List[Cuestionario], List[str]]:
    dic = Diccionario()
    salida, faltan = [], []
    for d in definiciones(curso, escalas):
        ruta = carpeta / d.fichero
        if not ruta.exists():
            faltan.append(d.fichero)
            continue
        t = leer(ruta)
        # En inglés, con la correspondencia de 2025/26 (etl/personal_en_2526.py): un texto que no esté detiene la carga.
        salida.append(Conversor(dic, d, personal_en.traducir(t) if d.idioma == "en" else t).convertir())
    return dic, salida, faltan


def codigo_escala(codigo: str, minimo: Optional[int], maximo: Optional[int]) -> str:
    return f"{codigo}_e{minimo}_{maximo}"


class Casado:
    """Resultado de casar las preguntas del curso con el diccionario de la base de datos."""

    def __init__(self) -> None:
        self.renombrar: Dict[str, str] = {}          # código del fichero -> código que se carga
        self.iguales: List[str] = []
        self.por_correspondencia: List[Tuple[str, str]] = []
        self.versiones: Dict[str, str] = {}          # código cargado -> texto de ese curso (distinto del actual)
        self.escalas: List[Tuple[str, str]] = []     # (código actual, código del curso con otra escala)
        self.nuevas: List[str] = []


def casar(cur, dic: Diccionario, correspondencias: Dict[str, str]) -> Casado:
    cur.execute("select codigo_diccionario, texto_es, tipo::text, escala_min, escala_max from public.pregunta")
    existentes = {c: (t, tipo, mn, mx) for c, t, tipo, mn, mx in cur.fetchall()}
    r = Casado()
    for codigo, p in dic.preguntas.items():
        destino = correspondencias.get(codigo, codigo)
        if destino not in existentes:
            if codigo in correspondencias:
                raise SystemExit(f"Correspondencia a una pregunta que no existe: {codigo} -> {destino}")
            r.nuevas.append(codigo)
            continue
        texto, tipo, mn, mx = existentes[destino]
        if tipo != p.tipo:
            raise SystemExit(f"{codigo} -> {destino}: el tipo no coincide ({p.tipo} y {tipo})")
        (r.por_correspondencia.append((codigo, destino)) if destino != codigo else r.iguales.append(codigo))
        if (mn, mx) != (p.escala_min, p.escala_max):
            variante = codigo_escala(destino, p.escala_min, p.escala_max)
            r.renombrar[codigo] = variante
            r.escalas.append((destino, variante))
            continue
        r.renombrar[codigo] = destino
        if p.tipo != "seleccion_multiple" and normalizar_texto(texto).lower() != p.texto.lower():
            r.versiones[destino] = p.texto
    return r


def aplicar(dic: Diccionario, cuestionarios: List[Cuestionario], ren: Dict[str, str]) -> Diccionario:
    """Cambia los códigos del fichero por los que se cargan, en el diccionario y en cada respuesta."""
    nuevo = Diccionario()
    for codigo, p in dic.preguntas.items():
        c = ren.get(codigo, codigo)
        nuevo.preguntas[c] = replace(p, codigo=c)
        nuevo.textos[c] = p.texto
    for pregunta, ops in dic.opciones.items():
        nuevo.opciones[ren.get(pregunta, pregunta)] = dict(ops)
    for q in cuestionarios:
        q.preguntas_cuest = {(ren.get(k[0], k[0]), k[1]): replace(v, pregunta=ren.get(v.pregunta, v.pregunta))
                             for k, v in q.preguntas_cuest.items()}
        for resp in q.respuestas:
            resp.items = [replace(i, pregunta=ren.get(i.pregunta, i.pregunta)) for i in resp.items]
            resp.opciones = [(ren.get(p, p), o) for p, o in resp.opciones]
    return nuevo


def despues(cur, curso: str, casado: Casado, codigos_cuest: List[str]) -> None:
    """Versiones de texto, enlace de los cambios de escala y versión de cada pregunta en los cuestionarios del curso."""
    cur.execute("select id from public.curso where nombre = %s", (curso,))
    curso_id = cur.fetchone()[0]
    for codigo, texto in casado.versiones.items():
        cur.execute("""select v.version from public.pregunta_version v join public.pregunta p on p.id = v.pregunta_id
                       where p.codigo_diccionario = %s and lower(v.texto_es) = lower(%s)""", (codigo, texto))
        fila = cur.fetchone()
        if fila:
            version = fila[0]
        else:
            cur.execute("""insert into public.pregunta_version (pregunta_id, version, texto_es, motivo)
                           select p.id, coalesce((select max(version) from public.pregunta_version where pregunta_id = p.id), 0) + 1,
                                  %s, %s
                           from public.pregunta p where p.codigo_diccionario = %s returning version""",
                        (texto, f"Texto de {curso} (carga histórica)", codigo))
            version = cur.fetchone()[0]
        cur.execute("""update public.pregunta_cuestionario pc set version = %s
                       from public.pregunta p, public.cuestionario c
                       where p.id = pc.pregunta_id and c.id = pc.cuestionario_id and p.codigo_diccionario = %s
                         and c.curso_id = %s and c.codigo = any(%s)""", (version, codigo, curso_id, codigos_cuest))
    for actual, variante in casado.escalas:
        cur.execute("""update public.pregunta a set anterior_id = v.id, cambio_respecto_anterior = 'escala'
                       from public.pregunta v
                       where a.codigo_diccionario = %s and v.codigo_diccionario = %s and a.anterior_id is null""",
                    (actual, variante))


def informe(curso: str, cuestionarios: List[Cuestionario], faltan: List[str], casado: Casado) -> str:
    l = [f"# Carga del curso {curso}", "", f"Generado el {datetime.now():%d/%m/%Y %H:%M}. No subir a git.", "",
         "| Cuestionario | Filas | Cargadas | Sin datos | Sin segmento |", "|---|---|---|---|---|"]
    for c in cuestionarios:
        l.append(f"| {c.codigo} | {c.filas} | {len(c.respuestas)} | {c.sin_datos} | {c.excluidas_sin_segmento} |")
    l += ["", f"Ficheros que no están (se saltan): {', '.join(faltan) or 'ninguno'}", "",
          f"## Preguntas: {len(casado.iguales)} con el mismo código, {len(casado.por_correspondencia)} por correspondencia, "
          f"{len(casado.versiones)} con otro texto (versión), {len(casado.escalas)} con otra escala, {len(casado.nuevas)} sin casar", ""]
    for a, b in casado.por_correspondencia:
        l.append(f"- Correspondencia: `{a}` → `{b}`")
    for a, b in casado.escalas:
        l.append(f"- Otra escala: `{b}` (la actual, `{a}`, queda enlazada como cambio de escala)")
    for c in casado.versiones:
        l.append(f"- Otro texto: `{c}`")
    for c in casado.nuevas:
        l.append(f"- **Sin casar:** `{c}`")
    return "\n".join(l) + "\n"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--curso", required=True, help="2024/25")
    ap.add_argument("--fuentes", type=Path, required=True, help="carpeta con las exportaciones de ese curso")
    ap.add_argument("--correspondencias", type=Path, help='JSON {"preguntas": {"código del fichero": "código actual"}, "escalas_recomendacion": {"FAM": [0, 10]}}')
    ap.add_argument("--nuevas", action="store_true", help="carga como preguntas nuevas las que no casan")
    ap.add_argument("--ensayo", action="store_true", help="convierte, casa y resume sin escribir en la base de datos")
    ap.add_argument("--remoto", action="store_true", help="permite una DATABASE_URL que no sea local")
    args = ap.parse_args()

    corto(args.curso)
    conf = json.loads(args.correspondencias.read_text()) if args.correspondencias else {}
    corr = conf.get("preguntas", {})
    dic, cuestionarios, faltan = convertir(args.fuentes, args.curso, conf.get("escalas_recomendacion", {}))
    if not cuestionarios:
        raise SystemExit(f"No hay ningún fichero del curso {args.curso} en {args.fuentes}")

    import psycopg
    with psycopg.connect(url_bd(args.remoto)) as conn:
        with conn.cursor() as cur:
            cur.execute("select count(*) from public.pregunta")
            if cur.fetchone()[0] == 0:
                raise SystemExit("La base de datos no tiene diccionario: carga antes 2025/26 (cargar_2526.py)")
            casado = casar(cur, dic, corr)
        carpeta = RAIZ / "datos_locales" / "informes"
        carpeta.mkdir(parents=True, exist_ok=True)
        nombre = f"carga_{corto(args.curso)}.md"
        (carpeta / nombre).write_text(informe(args.curso, cuestionarios, faltan, casado))
        print(f"{args.curso}: {len(cuestionarios)} cuestionarios; preguntas: {len(casado.iguales)} iguales, "
              f"{len(casado.por_correspondencia)} por correspondencia, {len(casado.versiones)} con otro texto, "
              f"{len(casado.escalas)} con otra escala, {len(casado.nuevas)} sin casar. Informe: datos_locales/informes/{nombre}")
        if casado.nuevas and not args.nuevas:
            if args.ensayo:
                return
            raise SystemExit("Hay preguntas sin casar: añádelas al fichero de correspondencias o carga con --nuevas")
        if args.ensayo:
            return
        dic = aplicar(dic, cuestionarios, casado.renombrar)
        cargar(conn, dic, cuestionarios, curso_nombre=args.curso, historico=True)
        with conn.cursor() as cur:
            despues(cur, args.curso, casado, [c.codigo for c in cuestionarios])
        conn.commit()
    print("Carga terminada.")


if __name__ == "__main__":
    main()
