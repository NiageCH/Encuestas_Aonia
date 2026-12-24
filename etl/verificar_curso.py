"""Verificación de un curso anterior cargado con cargar_curso.py: recuento independiente desde los ficheros originales.

    .venv/bin/python etl/verificar_curso.py --curso 2023/24 --fuentes datos_locales/fuentes/historico \
        --correspondencias etl/cursos/2324.json

Lee cada fichero con un recorrido de columnas propio (no usa el conversor del ETL): toma las valoraciones con pareja
«Valor» y etiqueta y las preguntas de recomendación, y suma por cuestionario y texto del ítem el número de valoraciones,
la suma de los valores y los NS/NC. Lo compara con lo que hay en la base para ese curso (respuesta_item, con el texto de
la pregunta tal como quedó para ese curso: su versión si la tiene).

Del fichero del curso solo usa lo declarado (qué fichero es qué cuestionario, los textos de ese año que se cambian por
los de 2025/26 y la traducción del inglés), y aplica las mismas exclusiones acordadas: en personal, quien no indica si es
docente o su antigüedad; los valores sueltos fuera de la escala de la pregunta. Lo que no se puede recontar así (zonas
mal formadas, columnas sin valor numérico) se lista aparte. En pantalla y en el informe solo hay cifras y textos de
preguntas: ningún dato de una respuesta.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import personal_en_2526 as personal_en  # noqa: E402
from cargar_2526 import url_bd  # noqa: E402
from cargar_curso import con_comun, corto, definiciones  # noqa: E402
from cuestionarios_2526 import TEXTOS_EQUIVALENTES  # noqa: E402
from encuesta_facil import _leer_filas, normalizar_texto  # noqa: E402

NS_NC = {"NS/NC", "N/A"}
DOCENTE = re.compile(r"¿Es personal docente|Are you a teacher", re.I)
ANTIGUEDAD = re.compile(r"primer año trabajando|first year at School", re.I)
RECOMENDACION = re.compile(r"recomendar|recommend", re.I)
PROFESORADO = re.compile(r"^Para (?:la|las) asignaturas?", re.I)
MATRIZ = re.compile(r"pertenencia a los diferentes Dpto|^Please fulfill the columns according to the Departments", re.I)
# Satisfacción general de alumnos: una sola columna «Respuesta» con el número; en la base, con el texto de 2025/26.
SATISFACCION = [(re.compile(r"satisfacción general con el Colegio", re.I), "Grado de satisfacción general con el Colegio"),
                (re.compile(r"cuánto te gusta el Colegio", re.I), "Cuánto te gusta el Colegio")]
DEPARTAMENTO = re.compile(r"^(?P<texto>.+?)\s+-\s+Dpto\.\s*(?P<dep>.+)$")
# Escalas de etiquetas, para los bloques que solo traen la etiqueta. Primero valen las parejas valor y etiqueta del
# propio fichero; estas, solo para las etiquetas que el fichero no empareja nunca.
FRECUENCIA = {"Nada": 1, "Muy poco": 2, "Poco": 3, "Bastante": 4, "Mucho": 5, "Total": 6}
ACUERDO = {"Completamente en desacuerdo": 1, "Muy en desacuerdo": 2, "En desacuerdo": 3, "De acuerdo": 4,
           "Muy de acuerdo": 5, "Completamente de acuerdo": 6}
FRECUENCIA_EN = {"Nothing": 1, "Very little": 2, "Little": 3, "Some": 4, "Quite": 5, "Fully": 6}
INVALIDAS = {"Opción"}   # etiqueta defectuosa de la exportación: no es una respuesta


def clave(texto: str) -> str:
    return normalizar_texto(texto).lower()


def etiquetas_del_fichero(datos, sub, preg, inicio) -> dict:
    pares = defaultdict(set)
    for j in range(inicio, len(sub) - 1):
        if sub[j] == "Valor" and sub[j + 1] and not re.fullmatch(r"Valor\d*", sub[j + 1]) and not preg[j + 1]:
            for f in datos:
                v, e = f[j].strip(), f[j + 1].strip()
                if re.fullmatch(r"\d+", v) and e and e not in NS_NC:
                    pares[e].add(int(v))
    dudosas = {e: v for e, v in pares.items() if len(v) > 1}
    if dudosas:
        raise SystemExit(f"etiquetas con varios valores en el fichero: {dudosas}")
    return {**{str(x): x for x in range(1, 7)}, **FRECUENCIA, **ACUERDO, **FRECUENCIA_EN, **{e: next(iter(v)) for e, v in pares.items()}}


def recontar(ruta: Path, colectivo: str, textos: dict, ingles: dict | None, por_posicion: dict | None = None):
    """{(«dep» o «», texto del ítem): [n, suma, ns_nc, valores]}, con su propio recorrido del fichero.

    Cuenta tres formas: la pareja «Valor» y etiqueta; los bloques de solo etiqueta (todas sus columnas traen solo
    etiquetas de una escala, nunca otro texto, así que no son de selección); la matriz de reuniones de departamento
    («texto - Dpto. X», también de solo etiqueta). Y la recomendación, con clave «recomendacion»."""
    filas = _leer_filas(ruta)
    i = next((k for k, r in enumerate(filas) if r and r[0].strip() in ("IDCuestionario", "ID")), None)
    if i is None:
        raise SystemExit(f"{ruta.name}: sin fila de preguntas")
    preg = [c.strip() for c in filas[i]]
    sub = [c.strip() for c in filas[i + 1]]
    ancho = len(preg)
    # Si hay una segunda exportación debajo (personal de 2018/19), solo cuenta la primera: hasta su primera fila con
    # algo en la primera columna que no sea un identificador numérico.
    otra = next((k for k in range(i + 2, len(filas)) if filas[k] and filas[k][0].strip() == "IDCuestionario"), len(filas))
    datos = []
    for r in filas[i + 2:otra]:
        if r and r[0].strip():
            if otra < len(filas) and not re.fullmatch(r"\d+", r[0].strip()):
                break
            datos.append(r + [""] * (ancho - len(r)))
    inicio = 13 if preg[0] == "IDCuestionario" else 5
    # Cabecera de cada columna (las vacías y «ColumnaNN» siguen en el bloque anterior).
    cab, inicio_bloque, actual, j0 = [], [], "", 0
    for j, p in enumerate(preg):
        if p and not re.fullmatch(r"Columna\d+", p):
            actual, j0 = p, j
        cab.append(actual)
        inicio_bloque.append(j0)
    trad_txt, trad_dep, solo_en = {}, {}, set()
    if ingles is not None:
        trad_txt = {personal_en._clave(k): v for k, v in {**personal_en.TEXTOS, **ingles.get("textos", {})}.items()}
        trad_dep = {personal_en._clave(k): v
                    for k, v in {**personal_en.TEXTOS_DEPARTAMENTO, **ingles.get("departamento", {})}.items()}
        solo_en = (personal_en.SOLO_EN | {personal_en._clave(k) for k in ingles.get("solo_en", [])}) - set(trad_dep)
    rees = {normalizar_texto(k): v for k, v in textos.items()}

    def texto_final(t: str) -> str:
        t = normalizar_texto(t)
        if ingles is not None:
            t = normalizar_texto(trad_txt.get(personal_en._clave(t), t))
        t = normalizar_texto(rees.get(t, t))
        return normalizar_texto(TEXTOS_EQUIVALENTES.get(t, t))

    etiquetas = etiquetas_del_fichero(datos, sub, preg, inicio)
    es_par = [False] * ancho      # columna de etiqueta de una pareja «Valor»
    for j in range(inicio, ancho - 1):
        if sub[j] == "Valor" and sub[j + 1] and not re.fullmatch(r"Valor\d*", sub[j + 1]) and not preg[j + 1]:
            es_par[j + 1] = True
    # Valoraciones sin etiqueta ni texto del ítem («Valor» seguidas): su texto, por posición dentro de su cabecera, del
    # fichero del curso («textos_por_posicion»); un null es un ítem que se deja fuera.
    # Los bloques de profesorado así (zonas mal formadas, «Valor2», «Valor3»…) toman los textos de otro bloque de
    # profesorado del mismo fichero con el mismo número de ítems: todos repiten los mismos ítems en el mismo orden.
    sueltas, por_cab = {}, defaultdict(list)
    for j in range(inicio, ancho):
        if re.fullmatch(r"Valor\d*", sub[j]) and not (j + 1 < ancho and sub[j + 1] and not re.fullmatch(r"Valor\d*", sub[j + 1])
                                                    and not preg[j + 1]):
            por_cab[cab[j]].append(j)
    profesorado = defaultdict(list)
    for j in range(inicio, ancho - 1):
        if es_par[j + 1] and PROFESORADO.search(cab[j]):
            profesorado[cab[j]].append(sub[j + 1])
    referencia = {}
    for textos_bloque in profesorado.values():
        referencia.setdefault(len(textos_bloque), textos_bloque)
    for c, cols in por_cab.items():
        lista = next((v for k, v in (por_posicion or {}).items() if normalizar_texto(c).startswith(normalizar_texto(k))), None)
        if lista is None and PROFESORADO.search(c):
            lista = referencia.get(len(cols))
        if lista is not None and len(lista) == len(cols):
            sueltas.update({j: t for j, t in zip(cols, lista)})
    # Bloques de solo etiqueta: columnas con texto (ni «Valor» ni «Respuesta») y valores que son todos etiquetas.
    candidatas = defaultdict(list)
    for j in range(inicio, ancho):
        if sub[j] and not es_par[j] and not re.fullmatch(r"(Valor|Respuesta)( abierta)?\d*", sub[j]):
            candidatas[inicio_bloque[j]].append(j)
    solo_etiqueta = set()
    for b, cols in candidatas.items():
        vals = {f[j].strip() for j in cols for f in datos if f[j].strip()}
        if vals and vals <= set(etiquetas) | NS_NC | INVALIDAS and vals - NS_NC - INVALIDAS:
            solo_etiqueta |= set(cols)

    # Columnas repetidas (misma cabecera y mismo texto) que una misma respuesta contesta a la vez: no se sabe cuál es
    # cuál y la carga las deja fuera; si nadie contesta dos, son ramas del cuestionario y cuentan.
    grupos_texto = defaultdict(list)
    for j in range(inicio, ancho):
        if j + 1 < ancho and es_par[j + 1]:
            grupos_texto[(normalizar_texto(cab[j]), normalizar_texto(sub[j + 1]))].append(j)
        elif j in solo_etiqueta:
            grupos_texto[(normalizar_texto(cab[j]), normalizar_texto(sub[j]))].append(j)
    repetidas = set()
    for cols in grupos_texto.values():
        if len(cols) > 1 and any(sum(1 for j in cols if f[j].strip()) > 1 for f in datos):
            repetidas |= set(cols)

    cols_doc = [j for j in range(ancho) if preg[j] and DOCENTE.search(preg[j])]
    cols_ant = [j for j in range(ancho) if preg[j] and ANTIGUEDAD.search(preg[j])]
    suma = defaultdict(lambda: [0, 0, 0, Counter()])
    no_recontable = defaultdict(int)
    excluidas = 0

    fila_actual = []

    def anotar(k, valor, ns):
        fila_actual.append((k, valor, ns))

    def recontar_fila(f):
        for j in range(inicio, ancho):
            v = f[j].strip()
            if es_par[j] or not v:
                continue
            if j in repetidas:
                no_recontable["ítem repetido con valores distintos, fuera"] += 1
                continue
            if j + 1 < ancho and es_par[j + 1]:
                e = f[j + 1].strip()
                if e in NS_NC:
                    anotar(("", texto_final(sub[j + 1])), 0, True)
                elif re.fullmatch(r"\d+", v):
                    anotar(("", texto_final(sub[j + 1])), int(v), False)
            elif j in solo_etiqueta:
                if v in INVALIDAS:
                    no_recontable[f"etiqueta inválida {v!r}"] += 1
                    continue
                k = ("", texto_final(sub[j]))
                if MATRIZ.search(cab[j]):
                    if ingles is None:
                        m = DEPARTAMENTO.match(normalizar_texto(sub[j]))
                        k = ("dep", texto_final(m.group("texto")) if m else sub[j])
                    else:
                        m = re.match(r"^(?P<texto>.+?)\s+-\s+(?P<dep>.+)$", normalizar_texto(sub[j]))
                        t = personal_en._clave(m.group("texto")) if m else sub[j]
                        if t in solo_en:
                            no_recontable["afirmación solo en inglés (descartada, §5.11)"] += 1
                            continue
                        k = ("dep", normalizar_texto(trad_dep.get(t, sub[j])))
                anotar(k, etiquetas.get(v, 0), v in NS_NC)
            elif j in sueltas:
                if sueltas[j] is None:
                    no_recontable["ítem de redacción desconocida, fuera (textos por posición)"] += 1
                elif v in NS_NC or v == "7":
                    anotar(("", texto_final(sueltas[j])), 0, True)
                elif re.fullmatch(r"\d+", v):
                    anotar(("", texto_final(sueltas[j])), int(v), False)
            elif re.fullmatch(r"Valor\d*", sub[j]):
                no_recontable[cab[j][:70]] += 1
        for j in range(ancho):
            if not (preg[j] and sub[j].startswith("Respuesta") and re.fullmatch(r"\d+", f[j].strip())):
                continue
            if RECOMENDACION.search(preg[j]):
                anotar("recomendacion", int(f[j].strip()), False)
            for patron, texto in SATISFACCION:
                if patron.search(preg[j]):
                    anotar(("", texto), int(f[j].strip()), False)

    sin_valoraciones = 0
    for f in datos:
        if colectivo == "personal" and not (any(f[j].strip() for j in cols_doc) and any(f[j].strip() for j in cols_ant)):
            excluidas += 1
            continue
        fila_actual.clear()
        recontar_fila(f)
        # Como en la carga: una respuesta sin ninguna valoración (solo NS/NC, abandonada al empezar) no se guarda.
        # Las que solo marcan opciones de selección tampoco aportan valoraciones aquí.
        if not any(not ns for _, _, ns in fila_actual):
            sin_valoraciones += any(fila_actual)
            continue
        for k, valor, ns in fila_actual:
            if ns:
                suma[k][2] += 1
            else:
                suma[k][0] += 1
                suma[k][1] += valor
                suma[k][3][valor] += 1
    if sin_valoraciones:
        no_recontable["respuestas con solo NS/NC (no se guardan)"] += sin_valoraciones
    return suma, no_recontable, excluidas




def _leer_base(conn, curso: str):
    """Agregados de la base por cuestionario y pregunta, y todos los textos de cada pregunta (actual y versiones)."""
    filas = conn.execute(
        """select c.codigo, p.id, pc.por_departamento, p.tipo::text, p.escala_min, p.escala_max,
                  count(*) filter (where not i.ns_nc), coalesce(sum(i.valor) filter (where not i.ns_nc), 0),
                  count(*) filter (where i.ns_nc)
           from privado.respuesta_item i
           join privado.respuesta r on r.id = i.respuesta_id
           join public.cuestionario c on c.id = r.cuestionario_id
           join public.curso cu on cu.id = c.curso_id
           join public.pregunta p on p.id = i.pregunta_id
           join public.pregunta_cuestionario pc on pc.cuestionario_id = c.id and pc.pregunta_id = p.id
           where cu.nombre = %s
           group by 1, 2, 3, 4, 5, 6""", (curso,)).fetchall()
    # Todos los textos de cada pregunta (el actual y los de sus versiones): el del fichero puede ser cualquiera.
    textos = defaultdict(set)
    for pid, t in conn.execute(
            """select p.id, p.texto_es from public.pregunta p
               union select v.pregunta_id, v.texto_es from public.pregunta_version v""").fetchall():
        textos[pid].add(clave(t))
    return filas, textos


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--curso", required=True)
    ap.add_argument("--fuentes", type=Path, required=True)
    ap.add_argument("--correspondencias", type=Path, required=True)
    ap.add_argument("--remoto", action="store_true")
    args = ap.parse_args()
    conf = con_comun(json.loads(args.correspondencias.read_text()))

    fichero = defaultdict(lambda: defaultdict(lambda: [0, 0, 0, Counter()]))
    no_recontable, excluidas = defaultdict(int), 0
    for d in definiciones(args.curso, conf):
        ruta = args.fuentes / d.fichero
        if not ruta.exists():
            continue
        s, nr, ex = recontar(ruta, d.colectivo, conf.get("textos", {}).get(d.colectivo, {}),
                             conf.get("ingles", {}) if d.idioma == "en" else None,
                             conf.get("textos_por_posicion", {}).get(Path(d.fichero).name))
        excluidas += ex
        for k, v in nr.items():
            no_recontable[f"{Path(d.fichero).name}: {k}"] += v
        for k, (n, sm, ns, vals) in s.items():
            t = fichero[d.codigo][k if k == "recomendacion" else (k[0], clave(k[1]))]
            t[0] += n
            t[1] += sm
            t[2] += ns
            t[3].update(vals)

    from conexion_vigilada import conectar, reintentar

    def leer_base(_intento):
        # Conexión vigilada (la nube puede atascarse sin dar error): si se corta, se repite la lectura entera.
        with conectar(url_bd(args.remoto), limite=300) as conn:
            return _leer_base(conn, args.curso)
    filas, textos = reintentar(leer_base, que="la lectura de la base")
    base = defaultdict(dict)          # cuestionario -> pregunta -> [n, suma, ns_nc]
    escalas, alias, tipo_de = {}, defaultdict(lambda: defaultdict(set)), {}
    for cod, pid, por_dep, tipo, mn, mx, n, sm, ns in filas:
        base[cod][pid] = [n, sm, ns]
        escalas[pid], tipo_de[pid] = (mn, mx), tipo
        if tipo == "recomendacion":
            alias[cod]["recomendacion"].add(pid)
        else:
            for t in textos[pid]:
                alias[cod][("dep" if por_dep else "", t)].add(pid)

    comprobadas, diferencias, solo_fichero, vistas = 0, [], [], defaultdict(set)
    for cod, items in fichero.items():
        # Varios textos del fichero pueden ser la misma pregunta (redacciones de un mismo año unidas por
        # correspondencia): se suman antes de comparar.
        grupos = defaultdict(lambda: [0, 0, 0, Counter(), []])
        for k, (n, sm, ns, vals) in items.items():
            pids = alias[cod].get(k)
            if not pids:
                if n or ns:
                    solo_fichero.append(f"{cod} · {(k if k == 'recomendacion' else k[1])[:90]} ({n} valoraciones)")
                continue
            g = grupos[frozenset(pids)]
            g[0] += n; g[1] += sm; g[2] += ns; g[3].update(vals)
            g[4].append(k if k == "recomendacion" else ("[matriz] " if k[0] else "") + k[1])
        for pids, (n, sm, ns, vals, nombres) in grupos.items():
            vistas[cod] |= pids
            b = [sum(base[cod][p][x] for p in pids) for x in range(3)]
            nombre = " + ".join(sorted(nombres))[:110] + (f" ({len(pids)} preguntas con ese texto)" if len(pids) > 1 else "")
            comprobadas += 1
            fuera = {x: c for x, c in vals.items() if any(escalas[p][0] is not None
                                                          and not escalas[p][0] <= x <= escalas[p][1] for p in pids)}
            if fuera:
                # Valores sueltos fuera de la escala: la carga los ignora (acordado); se comparan sin ellos.
                n -= sum(fuera.values())
                sm -= sum(x * c for x, c in fuera.items())
                no_recontable[f"{cod} · {nombre[:60]}: valores fuera de la escala, ignorados ({sorted(fuera)})"] += sum(fuera.values())
            if [n, sm, ns] != b:
                diferencias.append(f"{cod} · {nombre}: fichero (n {n}, suma {sm}, NS/NC {ns}) · base (n {b[0]}, suma {b[1]}, NS/NC {b[2]})")
    solo_base = [f"{cod} · {tipo_de[p]} · {min(textos[p])[:90]}" for cod, items in base.items() for p in items
                 if p not in vistas[cod]]

    l = [f"# Verificación del curso {args.curso}", "", f"Generado el {datetime.now():%d/%m/%Y %H:%M}. Solo cifras. No subir a git.", "",
         f"- Preguntas comprobadas (cuestionario y texto): {comprobadas}",
         f"- Respuestas de personal excluidas por no indicar su segmento: {excluidas}",
         f"- **Diferencias: {len(diferencias)}**", ""]
    l += [f"- {x}" for x in diferencias]
    l += ["", f"## En el fichero y no en la base ({len(solo_fichero)}): descartes de la carga, revisar que sean los acordados", ""]
    l += [f"- {x}" for x in sorted(solo_fichero)]
    l += ["", f"## En la base y no recontadas desde el fichero ({len(solo_base)}): columnas sin pareja «Valor» y etiqueta "
          "(selección, bloques de solo etiqueta, matriz de departamentos, zonas mal formadas)", ""]
    l += [f"- {x}" for x in sorted(solo_base)]
    l += ["", f"## Exclusiones acordadas y zonas sin pareja ({len(no_recontable)})", ""]
    l += [f"- {k}: {v} valores" for k, v in sorted(no_recontable.items())]
    carpeta = RAIZ / "datos_locales" / "informes"
    nombre = f"verificacion_{corto(args.curso)}.md"
    (carpeta / nombre).write_text("\n".join(l) + "\n")
    print(f"{args.curso}: {comprobadas} preguntas comprobadas, {len(diferencias)} diferencias, {len(solo_fichero)} solo en el "
          f"fichero, {len(solo_base)} solo en la base. Informe: datos_locales/informes/{nombre}")
    if diferencias:
        sys.exit(1)


if __name__ == "__main__":
    main()
