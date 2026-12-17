"""Respuestas inventadas para probar o enseñar una campaña en Supabase LOCAL: alumnado, familias y personal responden por
los enlaces de las encuestas publicadas, por el mismo camino que el navegador (formulario sin sesión, prueba de trabajo y
función enviar-respuesta). Las valoraciones son aleatorias (con algunas personas más críticas): no son datos de nadie.

Uso (con Supabase local arrancado, incluidas las Edge Functions, y las encuestas del curso publicadas):
    python3 supabase/scripts/simular_respuestas_local.py            # curso 2026/27, unas 65 respuestas
    python3 supabase/scripts/simular_respuestas_local.py 2027/28
    python3 supabase/scripts/simular_respuestas_local.py --rapido   # en unos segundos (para una demostración)

Sin --rapido tarda unos minutos: el servidor exige un tiempo mínimo por pregunta contestada y limita los envíos por minuto
de cada enlace (las protecciones contra envíos automáticos). Con --rapido, mientras dura, rebaja esos dos ajustes en la
base LOCAL y al terminar deja los que había.

Algunos grupos se quedan a propósito por debajo de 5 respuestas (Y9 C, Y10 D), para ver cómo salen ocultos.
Solo funciona contra la base de datos local: se niega si la API no es 127.0.0.1.
"""
import os, random, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from probar_mfa_local import estado_local, peticion
from probar_formulario_local import resolver, enviar

RAPIDO = "--rapido" in sys.argv
ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
CURSO = ARGS[0] if ARGS else "2026/27"
est = estado_local(); BASE, ANON = est["API_URL"], est["ANON_KEY"]
if not BASE.startswith("http://127.0.0.1"):
    sys.exit("Solo para Supabase local")


def sql(q):
    return subprocess.run(["docker", "exec", "-i", "supabase_db_encuestas-cis-sfp", "psql", "-U", "postgres", "-qAt", "-c", q],
                          capture_output=True, text=True, check=True).stdout.strip()


def token(codigo, grupo=None):
    cond = f"g.nombre = '{grupo}'" if grupo else "e.grupo_id is null"
    return sql(f"""select e.token from enlace_respuesta e left join grupo g on g.id = e.grupo_id join cuestionario q on q.id = e.cuestionario_id
                   join curso c on c.id = q.curso_id where c.nombre = '{CURSO}' and q.codigo = '{codigo}' and {cond} and e.activo""")


# (encuesta, grupo, respuestas): grupos con 5 o más y dos por debajo, familias y personal.
PLAN = [("ALU_Y6Y10", "Y6 B", 6), ("ALU_Y6Y10", "Y7 C", 6), ("ALU_Y6Y10", "Y8 B", 6), ("ALU_Y6Y10", "Y9 C", 3),
        ("ALU_Y6Y9", "Y7 A", 6), ("ALU_Y6Y9", "Y8 A", 6), ("ALU_Y2Y5", "Y3 A", 6), ("ALU_Y11", "Y11 A", 5),
        ("ALU_Y10", "Y10 D", 2), ("ALU_Y12", "Y12 A", 5), ("FAM", None, 8), ("PER", None, 7)]


def una(codigo, grupo, i):
    rnd = random.Random(f"{codigo}{grupo}{i}")
    tk = token(codigo, grupo)
    st, f = peticion(BASE, "POST", "/rest/v1/rpc/formulario", {"p_token": tk}, clave=ANON)
    assert st == 200 and f["estado"] == "abierta", (st, f)
    clas = {}
    if f["colectivo"] == "familias": clas = {"etapas": [rnd.choice(["primaria", "pai", "bachillerato"])]}
    if f["colectivo"] == "personal": clas = {"docente": rnd.random() < .7, "antiguedad": rnd.choice(["primer_ano", "mas_de_un_ano"]), "tramo": "ninguno"}
    def visible(p):
        c = p.get("condicion")
        if not c: return True
        if c["tipo"] == "etapa": return any(v in clas.get("etapas", []) for v in c["valores"])
        if c["tipo"] == "docente": return clas.get("docente") == c["valor"]
        if c["tipo"] == "antiguedad": return clas.get("antiguedad") == c["valor"]
        return False   # «uso»: no usa el servicio
    sesgo = rnd.choice([0, 0, 1])   # algunos más críticos
    val, ops, docentes = [], [], []
    def valor(p):
        if p["tipo"] == "recomendacion": return {"valor": max(0, min(10, rnd.randint(5, 10) - 2 * sesgo))}
        if rnd.random() < .05: return {"nsnc": True}
        return {"valor": max(p["min"], min(p["max"], rnd.randint(p["min"] + (p["max"] - p["min"]) // 2, p["max"]) - sesgo))}
    for b in f["bloques"]:
        for p in b["preguntas"]:
            if not visible(p): continue
            if p["tipo"] in ("seleccion_multiple", "opcion_unica"):
                o = [x["codigo"] for x in (p["opciones"] or [])]
                if o: ops.append({"pregunta": p["codigo"], "opciones": rnd.sample(o, 1 if p["tipo"] == "opcion_unica" else min(2, len(o)))})
                continue
            if p.get("por_asignatura"):
                for a in f["asignaturas"] or []:
                    val.append({"pregunta": p["codigo"], "asignatura": a["nombre"], **valor(p)})
                continue
            if p.get("por_departamento"):
                for d in (f["departamentos"] or [])[:1]:
                    val.append({"pregunta": p["codigo"], "departamento": d if isinstance(d, str) else d.get("nombre"), **valor(p)})
                continue
            val.append({"pregunta": p["codigo"], **valor(p)})
    for a in f["asignaturas"] or []:
        if a.get("docentes"): docentes.append({"asignatura": a["nombre"], "docente": rnd.choice(a["docentes"])["id"]})
    reto = dict(f["reto"]); reto["n"] = resolver(reto)
    time.sleep(0.2 if RAPIDO else len(val) * 0.5 + 1.5)
    cuerpo = {"token": tk, "idioma": "es", "reto": reto, "trampa": "", "clasificacion": clas, "valoraciones": val, "opciones": ops, "docentes": docentes}
    for _ in range(5):
        st, r = enviar(BASE, ANON, cuerpo)
        if st == 429: time.sleep(15); continue
        break
    return codigo, grupo, st, r, len(val)

trabajos = [(c, g, i) for c, g, n in PLAN for i in range(n) if token(c, g)]
AJUSTES = ("segundos_por_respuesta", "envios_por_minuto")
antes = dict(l.split("|") for l in sql(f"select clave, valor from privado.ajuste where clave in {AJUSTES}").splitlines())
try:
    if RAPIDO:
        sql("update privado.ajuste set valor = case clave when 'segundos_por_respuesta' then '0' else '10000' end "
            f"where clave in {AJUSTES}")
    with ThreadPoolExecutor(max_workers=16) as ex:
        res = list(ex.map(lambda x: una(*x), trabajos))
finally:
    for clave, valor in antes.items():
        sql(f"update privado.ajuste set valor = '{valor}' where clave = '{clave}'")
bien = sum(1 for r in res if r[2] == 200)
print(f"{bien} de {len(res)} respuestas recibidas")
for r in res:
    if r[2] != 200: print("  FALLO", r)
