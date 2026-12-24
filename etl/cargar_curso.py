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

Fichero del curso (etl/cursos/AAAA.json, --correspondencias): solo textos de preguntas y nombres de ficheros, nunca datos.
Además de «preguntas» y «escalas_recomendacion»:
- «ficheros»: qué fichero es qué cuestionario cuando no se llaman como en 2025/26 (cursos con un fichero por nivel):
  [{"fichero": "ruta dentro de --fuentes", "codigo": "ALU_Y2Y5", "nivel_grupo": "Y2", "idioma": "en"}]. Varios ficheros
  con el mismo código entran en el mismo cuestionario.
- «reglas»: reglas propias de ese curso, por colectivo, antes que las de 2025/26: {"alumnos": [{"patron": "...",
  "accion": "descartar", "motivo": "..."}, {"patron": "...", "accion": "bloque", "codigo": "...", "nombre": "...",
  "escala": [1, 6], "entra": true}]}.
- «textos»: por colectivo ("alumnos", "familias", "personal"), el texto de ese año (ítem o cabecera de bloque) -> el de
  2025/26, cuando es la misma pregunta con una errata o un cambio menor; se cambia antes de convertir, así que la
  pregunta casa por su código.
- «ingles»: textos en inglés de ese año que no están en 2025/26 (etl/personal_en_2526.traducir).
- «textos_por_posicion»: {"nombre del fichero": {"comienzo de la cabecera": [textos]}}, para bloques exportados sin
  textos (completar_sin_texto).
Lo que se repite en varios cursos va en etl/cursos/comun.json (mismas claves «reglas», «textos» e «ingles»), que se
aplica siempre, detrás de lo propio del curso.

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
from cuestionarios_2526 import DEFINICIONES, Conversor, Cuestionario, Definicion, Diccionario, Regla  # noqa: E402
from encuesta_facil import leer, normalizar_texto  # noqa: E402
from cargar_2526 import cargar, url_bd  # noqa: E402

PATRON_CURSO = re.compile(r"^(\d{4})/(\d{2})$")


def corto(curso: str) -> str:
    """2024/25 -> 2425."""
    m = PATRON_CURSO.match(curso)
    if not m or int(m.group(2)) != (int(m.group(1)) + 1) % 100:
        raise SystemExit(f"Curso no válido: {curso} (formato 2024/25)")
    return m.group(1)[2:] + m.group(2)


COMUN = Path(__file__).resolve().parent / "cursos" / "comun.json"


def con_comun(conf: dict) -> dict:
    """El fichero del curso con lo común a todos los cursos anteriores detrás (lo del curso manda)."""
    if not COMUN.exists():
        return conf
    comun = json.loads(COMUN.read_text())
    salida = dict(conf)
    for colectivo, reglas in comun.get("reglas", {}).items():
        salida.setdefault("reglas", {})
        salida["reglas"] = {**salida["reglas"], colectivo: conf.get("reglas", {}).get(colectivo, []) + reglas}
    salida["textos"] = {col: {**comun.get("textos", {}).get(col, {}), **conf.get("textos", {}).get(col, {})}
                        for col in set(comun.get("textos", {})) | set(conf.get("textos", {}))}
    ingles = {k: dict(v) if isinstance(v, dict) else list(v) for k, v in comun.get("ingles", {}).items()}
    for k, v in conf.get("ingles", {}).items():
        ingles[k] = {**ingles.get(k, {}), **v} if isinstance(v, dict) else list(ingles.get(k, [])) + list(v)
    salida["ingles"] = ingles
    salida["preguntas"] = {**comun.get("preguntas", {}), **conf.get("preguntas", {})}
    return salida


def reglas_del_curso(conf: dict) -> Dict[str, Tuple[Regla, ...]]:
    salida = {}
    for colectivo, reglas in conf.get("reglas", {}).items():
        lista = []
        for r in reglas:
            params = {k: (tuple(v) if k == "escala" else v) for k, v in r.items() if k not in ("patron", "accion")}
            if r["accion"] == "bloque":
                params.setdefault("escala", (1, 6))
                params.setdefault("entra", True)
            lista.append(Regla(r["patron"], r["accion"], params))
        salida[colectivo] = tuple(lista)
    return salida


def definiciones(curso: str, conf: dict) -> List[Definicion]:
    """Las de 2025/26 con el curso en el nombre del fichero (o los ficheros del curso, si los dice) y, si ese año eran
    otras, la escala de la recomendación y las reglas propias."""
    escalas = conf.get("escalas_recomendacion", {})
    reglas = reglas_del_curso(conf)
    base = {(d.codigo, d.idioma): d for d in DEFINICIONES}
    if "ficheros" in conf:
        lista = []
        for f in conf["ficheros"]:
            d = base.get((f["codigo"], f.get("idioma", "es")))
            if d is None:
                raise SystemExit(f"Cuestionario desconocido en el fichero del curso: {f['codigo']}")
            lista.append(replace(d, fichero=f["fichero"], nivel_grupo=f.get("nivel_grupo", d.nivel_grupo)))
    else:
        c = corto(curso)
        lista = [replace(d, fichero=d.fichero.replace("2526", c)) for d in DEFINICIONES]
    return [replace(d, **({"escala_recomendacion": tuple(escalas[d.codigo])} if d.codigo in escalas else {}),
                    reglas_extra=reglas.get(d.colectivo, ()), ignorar_fuera_de_escala=True)
            for d in lista]


def reescribir(t, textos: Dict[str, str]):
    """Cambia los textos de ese año por los de 2025/26 (ítems y cabeceras de bloque) antes de convertir."""
    if not textos:
        return t
    n = {normalizar_texto(k): v for k, v in textos.items()}

    def texto(x: str) -> str:
        if not x:
            return x
        x = normalizar_texto(x)
        if x in n:
            return n[x]
        m = re.match(r"^(?P<t>.+?)\s+-\s+(?P<dep>Dpto\..+)$", x)   # matriz de departamentos: «afirmación - Dpto. X»
        if m and normalizar_texto(m.group("t")) in n:
            return f"{n[normalizar_texto(m.group('t'))]} - {m.group('dep')}"
        return x
    return replace(t, columnas=[replace(c, cabecera=n.get(normalizar_texto(c.cabecera), c.cabecera), texto=texto(c.texto))
                                for c in t.columnas])


SIN_TEXTO = "Bloque sin textos en la exportación"
REPETIDA = "Ítem repetido en la exportación"


def quitar_repetidas(t):
    """Dos o más columnas con la misma cabecera y el mismo texto que una misma respuesta contesta a la vez (servicios de
    PEP en 2019/20: dos «Servicio de Orientación» con valores distintos): no se sabe cuál es cuál y salen todas (cabecera
    REPETIDA, regla común). Si nadie contesta dos de ellas son ramas del cuestionario (personal en inglés de 2019/20,
    «My Job») y siguen: van a la misma pregunta."""
    from collections import defaultdict
    grupos = defaultdict(list)
    for i, c in enumerate(t.columnas):
        if c.tipo == "valor" and c.texto:
            grupos[(normalizar_texto(c.cabecera), normalizar_texto(c.texto))].append(i)
    fuera = set()
    for idx in grupos.values():
        if len(idx) > 1 and any(sum(1 for i in idx if t.valor(f, t.columnas[i].col)) > 1 for f in t.filas):
            fuera |= set(idx)
    if not fuera:
        return t
    return replace(t, columnas=[replace(c, cabecera=REPETIDA) if i in fuera else c for i, c in enumerate(t.columnas)])


def completar_sin_texto(t, por_posicion: Optional[Dict[str, List[str]]] = None):
    """Zonas mal formadas de exportaciones antiguas (valoraciones sin texto del ítem, encuesta_facil._columnas): un bloque
    de profesorado («Para la asignatura de X») toma, por posición, los textos de otro bloque de profesorado del mismo
    fichero con el mismo número de ítems (todos repiten los mismos ítems en el mismo orden). Si no hay ninguno, el
    bloque se descarta (cabecera SIN_TEXTO, regla común) y el informe de carga lo cuenta.

    por_posicion (etl/cursos/AAAA.json «textos_por_posicion»): {"comienzo de la cabecera": [textos en orden]}, para
    bloques que no son de profesorado; el número de textos tiene que coincidir con el de columnas, y un null deja fuera
    esa columna."""
    from collections import OrderedDict
    from cuestionarios_2526 import PATRON_ASIGNATURA
    grupos = OrderedDict()
    for i, c in enumerate(t.columnas):
        if c.tipo == "valor":
            grupos.setdefault(c.cabecera, []).append(i)
    referencia = {}
    for cab, idx in grupos.items():
        if PATRON_ASIGNATURA.search(cab) and all(t.columnas[i].texto for i in idx):
            referencia.setdefault(len(idx), [t.columnas[i].texto for i in idx])
    columnas = list(t.columnas)
    cambiado = False
    for cab, idx in grupos.items():
        if any(columnas[i].texto for i in idx):
            continue
        textos = referencia.get(len(idx)) if PATRON_ASIGNATURA.search(cab) else None
        for comienzo, lista in (por_posicion or {}).items():
            if normalizar_texto(cab).startswith(normalizar_texto(comienzo)):
                if len(lista) != len(idx):
                    raise SystemExit(f"{t.origen}: «{comienzo[:50]}» tiene {len(idx)} columnas y {len(lista)} textos por posición")
                textos = lista
        for k, i in enumerate(idx):
            # Un texto null en la lista por posición: ítem de redacción desconocida ese año (sus vecinos difieren); fuera.
            columnas[i] = (replace(columnas[i], texto=textos[k]) if textos and textos[k] is not None
                           else replace(columnas[i], cabecera=SIN_TEXTO))
        cambiado = True
    # Las «Respuesta7» de esas zonas (nombre del profesor, sin texto) siguen con su cabecera: las reglas las descartan.
    return replace(t, columnas=columnas) if cambiado else t


def convertir(carpeta: Path, curso: str, conf: dict) -> Tuple[Diccionario, List[Cuestionario], List[str]]:
    dic = Diccionario()
    salida, faltan = [], []
    for d in definiciones(curso, conf):
        ruta = carpeta / d.fichero
        if not ruta.exists():
            faltan.append(d.fichero)
            continue
        # Primero los textos por posición (en inglés, los del propio inglés) y después la traducción.
        t = quitar_repetidas(completar_sin_texto(leer(ruta), conf.get("textos_por_posicion", {}).get(Path(d.fichero).name)))
        # En inglés, con la correspondencia de 2025/26 (etl/personal_en_2526.py) y la propia del curso: un texto que no
        # esté detiene la carga.
        if d.idioma == "en":
            t = personal_en.traducir(t, conf.get("ingles"), pasan={SIN_TEXTO, REPETIDA})
        textos = conf.get("textos", {}).get(d.colectivo, {})
        salida.append(Conversor(dic, d, reescribir(t, textos)).convertir())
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


def informe(curso: str, cuestionarios: List[Cuestionario], faltan: List[str], casado: Casado, notas: Optional[List[str]] = None) -> str:
    l = [f"# Carga del curso {curso}", "", f"Generado el {datetime.now():%d/%m/%Y %H:%M}. No subir a git.", "",
         "| Cuestionario | Fichero | Filas | Cargadas | Sin datos | Sin segmento |", "|---|---|---|---|---|---|"]
    for c in cuestionarios:
        l.append(f"| {c.codigo} ({c.idioma}) | {Path(c.fichero).name} | {c.filas} | {len(c.respuestas)} | {c.sin_datos} | {c.excluidas_sin_segmento} |")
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
    l += ["", "## Descartes y avisos por fichero (columnas o valores que no se cargan, y suposiciones)", ""]
    for c in cuestionarios:
        for motivo, n in sorted(c.descartes.items()):
            l.append(f"- {Path(c.fichero).name} · descarte · {motivo}: {n}")
        for aviso, n in sorted(c.avisos.items()):
            l.append(f"- {Path(c.fichero).name} · **aviso** · {aviso}: {n}")
    if notas:
        l += ["", "## Notas del curso (etl/cursos)", ""] + [f"- {x}" for x in notas]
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
    conf = con_comun(json.loads(args.correspondencias.read_text()) if args.correspondencias else {})
    corr = conf.get("preguntas", {})
    dic, cuestionarios, faltan = convertir(args.fuentes, args.curso, conf)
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
        crudo = json.loads(args.correspondencias.read_text()) if args.correspondencias else {}
        notas = [x for x in (crudo.get("_nota"), json.loads(COMUN.read_text()).get("_nota_textos")) if x] + list(crudo.get("_pendiente_de_decidir", []))
        (carpeta / nombre).write_text(informe(args.curso, cuestionarios, faltan, casado, notas))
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
