"""Prueba en local el formulario de respuesta de la Fase 2 de principio a fin, sin sesión:
encuesta de prueba publicada -> formulario por su enlace (rol anónimo) -> prueba de trabajo resuelta como en
el navegador -> envío a la Edge Function enviar-respuesta -> respuesta guardada -> el mismo reto no sirve dos
veces -> el seguimiento la cuenta -> se borra todo.

Uso (con Supabase arrancado, incluidas las Edge Functions):
    python3 supabase/scripts/probar_formulario_local.py

Trabaja en un curso de prueba (2099/00) con una copia del cuestionario de familias y lo borra al terminar.
"""

import hashlib
import json
import sys
import time
import urllib.request

from probar_mfa_local import estado_local, peticion
from probar_invitacion_local import sql

CURSO = "2099/00"


def preparar() -> str:
    sql(f"insert into public.curso (nombre) values ('{CURSO}') on conflict do nothing")
    sql(f"""select privado.duplicar((select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id
                                    where cu.nombre = '2025/26' and c.colectivo = 'familias' limit 1),
                                   (select id from public.curso where nombre = '{CURSO}'), 'FAM_PRUEBA')""")
    sql(f"""update public.cuestionario set abre_en = now() - interval '1 hour', cierra_en = now() + interval '1 day', estado = 'publicada'
            where codigo = 'FAM_PRUEBA' and curso_id = (select id from public.curso where nombre = '{CURSO}')""")
    return sql(f"""insert into public.enlace_respuesta (cuestionario_id, token)
                   select id, privado.token() from public.cuestionario where codigo = 'FAM_PRUEBA'
                     and curso_id = (select id from public.curso where nombre = '{CURSO}') returning token""").splitlines()[0]


def limpiar() -> None:
    # Al duplicar a otro curso también se copian asignaturas, departamentos y responsables: se borran con él.
    for tabla in ("cuestionario", "cargo", "asignatura", "departamento"):
        sql(f"delete from public.{tabla} where curso_id = (select id from public.curso where nombre = '{CURSO}')")
    sql(f"delete from public.curso where nombre = '{CURSO}'")


def resolver(reto: dict) -> str:
    n = 0
    while True:
        h = hashlib.sha256(f"{reto['a']}:{n}".encode()).digest()
        if 256 - int.from_bytes(h, "big").bit_length() >= reto["d"]:
            return str(n)
        n += 1


def enviar(base, anon, cuerpo):
    req = urllib.request.Request(f"{base}/functions/v1/enviar-respuesta", method="POST", data=json.dumps(cuerpo).encode(),
                                 headers={"apikey": anon, "Authorization": f"Bearer {anon}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        texto = e.read()
        try:
            return e.code, json.loads(texto or "{}")
        except json.JSONDecodeError:
            return e.code, {"error": texto.decode()[:200]}


def main() -> None:
    est = estado_local()
    base, anon = est["API_URL"], est["ANON_KEY"]
    limpiar()
    token = preparar()
    fallos = 0

    def comprobar(cond, texto):
        nonlocal fallos
        print(("ok    " if cond else "FALLO ") + texto)
        fallos += not cond

    try:
        st, f = peticion(base, "POST", "/rest/v1/rpc/formulario", {"p_token": token}, clave=anon)
        comprobar(st == 200 and f["estado"] == "abierta", "el formulario se abre sin sesión con el enlace")
        comprobar("media" not in json.dumps(f) and "correo" not in json.dumps(f), "sin resultados ni datos de contacto")
        escalas = [p for b in f["bloques"] for p in b["preguntas"] if p["tipo"] == "escala" and not p["condicion"]][:3]
        reto = dict(f["reto"])
        inicio = time.time()
        reto["n"] = resolver(reto)
        print(f"      prueba de trabajo de {reto['d']} bits resuelta en {time.time() - inicio:.2f} s")
        cuerpo = {"token": token, "idioma": "es", "reto": reto, "trampa": "",
                  "clasificacion": {"etapas": ["primaria"]},
                  "valoraciones": [{"pregunta": p["codigo"], "valor": 5} for p in escalas]}
        st, r = enviar(base, anon, cuerpo)
        comprobar(st == 429 and r.get("reintentar") is True and r.get("error") == "Espera unos segundos y vuelve a pulsar Enviar",
                  f"enviado demasiado rápido: se puede reintentar ({st} {r})")
        time.sleep(len(escalas) * 0.5 + 1)   # tiempo mínimo: medio segundo por valoración
        st, r = enviar(base, anon, cuerpo)   # exactamente el mismo envío, con el mismo reto
        comprobar(st == 200 and r.get("estado") == "recibida", f"al reintentar, la función guarda la respuesta ({st} {r})")
        st, r = enviar(base, anon, cuerpo)
        comprobar(st == 422 and r.get("error") == "Envío no válido", f"el mismo reto no sirve dos veces ({st} {r})")
        st, r = enviar(base, anon, {"token": token})
        comprobar(st == 422, f"sin reto se rechaza ({st})")
        n = sql(f"""select count(*) || ' ' || (select count(*) from privado.respuesta_item i where i.respuesta_id = max(r.id))
                    from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id where c.codigo = 'FAM_PRUEBA'""")
        comprobar(n == f"1 {len(escalas)}", f"una respuesta con {len(escalas)} valoraciones en la base de datos ({n})")
        etapa = sql("""select string_agg(e.etapa, ',') from privado.respuesta_etapa e join privado.respuesta r on r.id = e.respuesta_id
                       join public.cuestionario c on c.id = r.cuestionario_id where c.codigo = 'FAM_PRUEBA'""")
        comprobar(etapa == "primaria", "con la etapa marcada")
    finally:
        limpiar()
        print("Curso de prueba borrado.")
    sys.exit(1 if fallos else 0)


if __name__ == "__main__":
    main()
