"""Prueba en local, de punta a punta, restablecer el doble factor de otra persona (Fase 2).

Dos cuentas de administración de prueba, las dos con doble factor (aal2). La A restablece el de la B por la Edge Function
admin-usuarios, como lo haría la pantalla de Accesos, y se comprueba que:
- la función responde bien y dice que el aviso salió;
- la B se queda sin factores y sin sesiones (su token de renovación ya no sirve);
- a la B le llega el correo de aviso (buzón de pruebas de Supabase);
- el registro anota el restablecimiento y el aviso;
- nadie restablece el suyo propio, y la B, al volver a entrar sin doble factor (aal1), no puede administrar.

Solo para Supabase en local, con la función servida: `npx supabase functions serve` en otra terminal.
    python3 supabase/scripts/probar_restablecer_mfa_local.py
Al terminar borra las dos cuentas de prueba.
"""

import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from probar_mfa_local import CONTENEDOR_DB, codigo_totp, estado_local, peticion, sql  # noqa: E402

import subprocess  # noqa: E402

CLAVE = "Prueba-local-2026"
A = "admin.a.prueba@ejemplo.test"
B = "admin.b.prueba@ejemplo.test"


def consulta(sentencia: str) -> str:
    return subprocess.run(["docker", "exec", CONTENEDOR_DB, "psql", "-U", "postgres", "-qAt", "-c", sentencia],
                          capture_output=True, text=True, check=True).stdout.strip()


def con_doble_factor(base: str, anon: str, correo: str) -> dict:
    _, sesion = peticion(base, "POST", "/auth/v1/token?grant_type=password", {"email": correo, "password": CLAVE}, clave=anon)
    t1 = sesion["access_token"]
    _, factor = peticion(base, "POST", "/auth/v1/factors", {"factor_type": "totp", "friendly_name": "prueba"}, t1, anon)
    _, reto = peticion(base, "POST", f"/auth/v1/factors/{factor['id']}/challenge", {}, t1, anon)
    _, verif = peticion(base, "POST", f"/auth/v1/factors/{factor['id']}/verify",
                        {"challenge_id": reto["id"], "code": codigo_totp(factor["totp"]["secret"])}, t1, anon)
    return verif


def correos_a(buzon: str, correo: str) -> list:
    with urllib.request.urlopen(f"{buzon}/api/v1/search?query={urllib.request.quote('to:' + correo)}") as r:
        return json.loads(r.read()).get("messages", [])


def main() -> int:
    env = estado_local()
    base, anon, servicio = env["API_URL"], env["ANON_KEY"], env["SERVICE_ROLE_KEY"]
    buzon = env.get("MAILPIT_URL") or env.get("INBUCKET_URL")
    ids = {}
    try:
        for correo, nombre in ((A, "Admin A de prueba"), (B, "Admin B de prueba")):
            estado, u = peticion(base, "POST", "/auth/v1/admin/users",
                                 {"email": correo, "password": CLAVE, "email_confirm": True}, clave=servicio)
            if estado != 200:
                print("No se pudo crear la cuenta de prueba (¿quedó de otra vez?):", u)
                return 1
            ids[correo] = u["id"]
            sql(f"insert into public.usuario_perfil (id, nombre, rol) values ('{u['id']}', '{nombre}', 'administrador')")
        sa, sb = con_doble_factor(base, anon, A), con_doble_factor(base, anon, B)
        ok = True

        def comprobar(cond: bool, texto: str) -> None:
            nonlocal ok
            ok = ok and cond
            print(("  ok   " if cond else "  FALLO ") + texto)

        def funcion(token: str, cuerpo: dict):
            return peticion(base, "POST", "/functions/v1/admin-usuarios", cuerpo, token, anon)

        antes = len(correos_a(buzon, B)) if buzon else 0
        estado, r = funcion(sa["access_token"], {"accion": "restablecer_mfa", "id": ids[A]})
        comprobar(estado == 400 and "propio" in (r or {}).get("error", ""), f"el propio no: {estado} {r}")

        estado, r = funcion(sa["access_token"], {"accion": "restablecer_mfa", "id": ids[B]})
        comprobar(estado == 200 and r.get("aviso") is True, f"A restablece el de B y el aviso sale: {estado} {r}")
        comprobar(consulta(f"select count(*) from auth.mfa_factors where user_id = '{ids[B]}'") == "0", "B sin factores")
        comprobar(consulta(f"select count(*) from auth.sessions where user_id = '{ids[B]}'") == "0", "B sin sesiones")
        estado, _ = peticion(base, "POST", "/auth/v1/token?grant_type=refresh_token", {"refresh_token": sb["refresh_token"]}, clave=anon)
        comprobar(estado >= 400, f"el token de renovación de B ya no sirve ({estado})")
        comprobar(consulta(f"select count(*) from auth.mfa_factors where user_id = '{ids[A]}'") == "1", "A conserva el suyo")
        if buzon:
            for _ in range(20):
                if len(correos_a(buzon, B)) > antes:
                    break
                time.sleep(0.5)
            nuevos = correos_a(buzon, B)
            comprobar(len(nuevos) > antes and "doble factor" in nuevos[0].get("Subject", ""),
                      f"a B le llega el aviso: «{nuevos[0].get('Subject') if nuevos else ''}»")
        reg = consulta("select string_agg(accion || ':' || coalesce(detalle ->> 'enviado', ''), ' ') from "
                       f"public.registro_actividad where detalle ->> 'usuario' = '{ids[B]}' and accion like '%doble_factor%'")
        comprobar(reg == "restablecer_doble_factor: aviso_doble_factor:true" or
                  set(reg.split()) == {"restablecer_doble_factor:", "aviso_doble_factor:true"}, f"registro: {reg}")

        _, sb2 = peticion(base, "POST", "/auth/v1/token?grant_type=password", {"email": B, "password": CLAVE}, clave=anon)
        if consulta("select permisos.mfa_obligatorio()") == "t":
            estado, r = funcion(sb2["access_token"], {"accion": "restablecer_mfa", "id": ids[A]})
            comprobar(estado == 403, f"B, de vuelta sin doble factor, no puede administrar: {estado}")
        print("Correcto." if ok else "HAY FALLOS.")
        return 0 if ok else 1
    finally:
        for i in ids.values():
            sql(f"delete from public.registro_actividad where usuario_id = '{i}' or detalle ->> 'usuario' = '{i}';"
                f"delete from auth.users where id = '{i}'")


if __name__ == "__main__":
    sys.exit(main())
