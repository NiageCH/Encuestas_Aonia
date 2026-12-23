"""Copia completa de la base de la nube y prueba de restauración en una base local aparte.

Uso (desde la raíz del proyecto, con Docker arrancado y DATABASE_URL de la nube en .env):
    .venv/bin/python supabase/scripts/copia_nube.py
    .venv/bin/python supabase/scripts/copia_nube.py --comprobar datos_locales/copias/nube_<fecha_hora>   # solo el paso 2 y 3
    .venv/bin/python supabase/scripts/copia_nube.py [--comprobar ...] --ensayo   # y deja la base restaurada encendida
    .venv/bin/python supabase/scripts/copia_nube.py --parar                      # apaga y borra la base restaurada

1. Copia en datos_locales/copias/nube_<fecha_hora>/ (fuera de git): roles.sql, esquema.sql y datos.sql (formato de
   Supabase para restaurar) y completa.dump (pg_dump 17 de toda la base), con sus huellas SHA-256.
2. Levanta una segunda Supabase local, con otro nombre y los puertos 564xx (no toca la de desarrollo), restaura la
   copia en una sola transacción y la apaga y borra al terminar.
3. Compara la base restaurada con la nube: recuento del curso, validación completa contra los valores de control, y
   usuarios, perfiles, factores de doble factor y registro de actividad. Si algo no coincide, termina con error.

Con --ensayo (DESPLIEGUE §17.2), si la comprobación sale bien, la base restaurada no se apaga: se deja encendida, con la
tabla de migraciones de la nube, para ensayar sobre ella las migraciones nuevas, los tests, la verificación y la validación
(los comandos salen al final). Se apaga con --parar. Si la comprobación falla, se apaga igual que sin --ensayo.

Solo lee de la nube: el recuento usa borrar_2526.py sin --confirmar y la validación deshace lo que hace.
"""

from __future__ import annotations

import hashlib
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / "etl"))
from cargar_2526 import url_bd  # noqa: E402

PY = str(RAIZ / ".venv/bin/python")
RESTAURADA = "postgresql://postgres:postgres@127.0.0.1:56422/postgres"
CONTENEDOR = "supabase_db_restauracion-encuestas"
CONTEO_AUTH = ("select 'usuarios ' || (select count(*) from auth.users) || ', perfiles ' || (select count(*) from public.usuario_perfil)"
               " || ', factores ' || (select count(*) from auth.mfa_factors) || ', registro ' || (select count(*) from public.registro_actividad)")


def ejecutar(*args: str, cwd: Path = RAIZ, env: dict | None = None, entrada: str | None = None) -> str:
    r = subprocess.run(list(args), cwd=cwd, env=env, input=entrada, capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"Falló: {' '.join(args[:4])}…\n{r.stderr[-1500:]}")
    return r.stdout


def copiar(destino: Path) -> None:
    destino.mkdir(parents=True)
    for nombre, extra in (("roles.sql", ["--role-only"]), ("esquema.sql", []), ("datos.sql", ["--use-copy", "--data-only"])):
        ejecutar("npx", "supabase", "db", "dump", "--linked", "-f", str(destino / nombre), *extra)
    env = dict(os.environ, URL_NUBE=url_bd(True))
    ejecutar("docker", "run", "--rm", "-e", "URL_NUBE", "-v", f"{destino}:/out", "postgres:17", "sh", "-c",
             'timeout 600 pg_dump "$URL_NUBE" --format=custom --no-owner --file=/out/completa.dump', env=env)   # sin colgarse si se corta la conexión
    with open(destino / "SHA256SUMS", "w") as f:
        for p in sorted(destino.iterdir()):
            if p.name != "SHA256SUMS":
                f.write(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n")


def levantar_aparte(trabajo: Path) -> None:
    (trabajo / "supabase").mkdir(parents=True)
    shutil.copytree(RAIZ / "supabase/templates", trabajo / "supabase/templates")
    s = (RAIZ / "supabase/config.toml").read_text()
    s = re.sub(r'^project_id = ".*"', 'project_id = "restauracion-encuestas"', s, count=1, flags=re.M)
    s = re.sub(r"\b554(\d\d)\b", r"564\1", s)
    s = s[:s.index("[remotes.")] if "[remotes." in s else s
    s = re.sub(r"\n\[functions\.[^\]]+\]\nverify_jwt = false\n", "\n", s)
    (trabajo / "supabase/config.toml").write_text(s)
    ejecutar("npx", "--prefix", str(RAIZ), "supabase", "start", "-x",
             "studio,imgproxy,storage-api,edge-runtime,logflare,vector,realtime,mailpit,postgres-meta,supavisor,gotrue,kong,postgrest", cwd=trabajo)


ESQUEMAS_APLICACION = {"public", "privado", "permisos"}   # los de las migraciones; los demás los gestiona Supabase


def columnas_locales() -> dict[str, set[str]]:
    salida = ejecutar("docker", "exec", CONTENEDOR, "psql", "-U", "supabase_admin", "-d", "postgres", "-X", "-At", "-c",
                      "select table_schema || '.' || table_name, column_name from information_schema.columns")
    columnas: dict[str, set[str]] = {}
    for linea in salida.splitlines():
        tabla, columna = linea.split("|", 1)
        columnas.setdefault(tabla, set()).add(columna)
    return columnas


def ajustar_gestionados(datos: str, locales: dict[str, set[str]]) -> str:
    """Adapta los COPY de los esquemas que gestiona Supabase (auth, storage...) a la versión de la Supabase local.

    La nube puede ir una versión por delante de la imagen local, con columnas o tablas que aquí no existen (14/12/2026:
    auth.one_time_tokens.link_token_hash, storage.bucket_lifecycle_states...). Solo para la prueba de restauración,
    esas columnas se dejan fuera y se avisa de cuántos valores no nulos tenían; la copia no se modifica. Una tabla que
    no existe aquí se salta si está vacía y detiene la prueba si tiene filas. Las tablas de la aplicación (public,
    privado, permisos) no se tocan: si no cuadran, la restauración falla, como debe."""
    patron = re.compile(r'^COPY "([^"]+)"\."([^"]+)" \(([^)]*)\) FROM stdin;\n(.*?)^\\\.\n', re.M | re.S)

    def cambiar(m: re.Match) -> str:
        if m.group(1) in ESQUEMAS_APLICACION:
            return m.group(0)
        tabla, cols, filas = f"{m.group(1)}.{m.group(2)}", [c.strip().strip('"') for c in m.group(3).split(",")], m.group(4)
        if tabla not in locales:
            if filas:
                sys.exit(f"{tabla} tiene filas en la nube y no existe en la Supabase local: actualiza la CLI. No sigas.")
            print(f"   aviso: {tabla} no existe en local (vacía en la nube), se salta")
            return ""
        quedan = [i for i, c in enumerate(cols) if c in locales[tabla]]
        if len(quedan) == len(cols):
            return m.group(0)
        fuera = [c for c in cols if c not in locales[tabla]]
        lineas = filas.splitlines()
        no_nulos = sum(1 for l in lineas for i, v in enumerate(l.split("\t")) if cols[i] in fuera and v != "\\N")
        print(f"   aviso: {tabla} ({len(lineas)} filas) sin {', '.join(fuera)} ({no_nulos} valores no nulos), solo en la prueba")
        cuerpo = "".join("\t".join(l.split("\t")[i] for i in quedan) + "\n" for l in lineas)
        return f'COPY "{m.group(1)}"."{m.group(2)}" (' + ", ".join(f'"{cols[i]}"' for i in quedan) + ") FROM stdin;\n" + cuerpo + "\\.\n"

    return patron.sub(cambiar, datos)


def restaurar(copia: Path) -> None:
    sql = (copia / "roles.sql").read_text() + (copia / "esquema.sql").read_text() + "\nSET session_replication_role = replica;\n" + ajustar_gestionados((copia / "datos.sql").read_text(), columnas_locales())
    ejecutar("docker", "exec", "-i", CONTENEDOR, "psql", "-U", "supabase_admin", "-d", "postgres", "-X", "-q",
             "--single-transaction", "-v", "ON_ERROR_STOP=1", entrada=sql)


def recuento(env_db: str | None) -> str:
    env = dict(os.environ, **({"DATABASE_URL": env_db} if env_db else {}))
    salida = ejecutar(PY, "etl/borrar_2526.py", *([] if env_db else ["--remoto"]), env=env)
    return "\n".join(salida.splitlines()[1:])


def validacion(env_db: str | None) -> str:
    env = dict(os.environ, **({"DATABASE_URL": env_db} if env_db else {}))
    ejecutar(PY, "etl/validar_2526.py", *([] if env_db else ["--remoto"]), env=env)
    texto = (RAIZ / "datos_locales/informes/validacion_2526.md").read_text()
    return "\n".join(l for l in texto.splitlines() if not l.startswith("Generado"))


TRABAJO = Path(os.environ.get("TMPDIR", "/tmp")) / "restauracion-encuestas"


def parar() -> None:
    if (TRABAJO / "supabase/config.toml").exists():
        ejecutar("npx", "--prefix", str(RAIZ), "supabase", "stop", "--no-backup", cwd=TRABAJO)
    shutil.rmtree(TRABAJO, ignore_errors=True)


def migraciones_de_la_nube(nube, rest) -> list[str]:
    """La tabla de migraciones aplicadas de la nube, en la base restaurada (supabase db dump no la incluye siempre), para
    que `db push --db-url` solo aplique las pendientes. Devuelve las del repositorio que faltan."""
    versiones = [v for (v,) in nube.execute("select version from supabase_migrations.schema_migrations order by version")]
    rest.execute("create schema if not exists supabase_migrations")
    rest.execute("""create table if not exists supabase_migrations.schema_migrations
                    (version text primary key, statements text[], name text)""")
    hay = {v for (v,) in rest.execute("select version from supabase_migrations.schema_migrations")}
    for v in versiones:
        if v not in hay:
            rest.execute("insert into supabase_migrations.schema_migrations (version) values (%s)", (v,))
    rest.commit()
    repo = sorted(p.name.split("_", 1)[0] for p in (RAIZ / "supabase/migrations").glob("*.sql"))
    return [v for v in repo if v not in set(versiones)]


def main() -> int:
    import argparse
    import psycopg
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--comprobar", metavar="COPIA", help="comprueba una copia ya hecha (pasos 2 y 3)")
    ap.add_argument("--ensayo", action="store_true", help="deja la base restaurada encendida para ensayar las migraciones")
    ap.add_argument("--parar", action="store_true", help="apaga y borra la base restaurada de un ensayo")
    args = ap.parse_args()
    if args.parar:
        parar()
        print("Base restaurada apagada y borrada.")
        return 0
    trabajo = TRABAJO
    if args.comprobar:
        copia = (RAIZ / args.comprobar).resolve()
        print(f"1. Copia ya hecha: {copia.relative_to(RAIZ)} (huellas SHA-256)")
        for linea in (copia / "SHA256SUMS").read_text().splitlines():
            huella, nombre = linea.split("  ", 1)
            if hashlib.sha256((copia / nombre).read_bytes()).hexdigest() != huella:
                sys.exit(f"La huella de {nombre} no coincide. No sigas.")
    else:
        copia = RAIZ / "datos_locales/copias" / f"nube_{datetime.now():%Y-%m-%d_%H%M}"
        print(f"1. Copia de la nube en {copia.relative_to(RAIZ)}")
        copiar(copia)
    print("   " + ", ".join(f"{p.name} ({p.stat().st_size // 1024} KB)" for p in sorted(copia.iterdir()) if p.name != "SHA256SUMS"))
    print("2. Restauración en una Supabase local aparte (puertos 564xx)")
    shutil.rmtree(trabajo, ignore_errors=True)
    levantar_aparte(trabajo)
    fallos = []
    pendientes: list[str] = []
    try:
        restaurar(copia)
        print("3. Comparación con la nube")
        if recuento(RESTAURADA) != recuento(None):
            fallos.append("recuento")
        if validacion(RESTAURADA) != validacion(None):
            fallos.append("validación")
        with psycopg.connect(url_bd(True)) as nube, psycopg.connect(RESTAURADA) as rest:
            a, b = nube.execute(CONTEO_AUTH).fetchone()[0], rest.execute(CONTEO_AUTH).fetchone()[0]
        print(f"   nube:       {a}\n   restaurada: {b}")
        if a != b:
            fallos.append("usuarios y registro")
        if args.ensayo and not fallos:
            with psycopg.connect(url_bd(True)) as nube, psycopg.connect(RESTAURADA) as rest:
                pendientes = migraciones_de_la_nube(nube, rest)
    finally:
        if fallos or not args.ensayo:
            parar()
    if fallos:
        print("LA RESTAURACIÓN NO COINCIDE CON LA NUBE: " + ", ".join(fallos) + ". No sigas.")
        return 1
    print("   Recuento, validación, usuarios y registro: idénticos. Copia comprobada.")
    if args.ensayo:
        print(f"4. Base restaurada encendida para el ensayo: {RESTAURADA}")
        print(f"   Migraciones del repositorio pendientes en la nube ({len(pendientes)}): "
              + (f"{pendientes[0]} a {pendientes[-1]}" if pendientes else "ninguna"))
        print("   Ensayo (DESPLIEGUE §17.2):")
        print(f"     npx supabase db push --db-url {RESTAURADA} --dry-run   # deben salir exactamente esas")
        print(f"     npx supabase db push --db-url {RESTAURADA}")
        print(f"     npx supabase test db --db-url {RESTAURADA}")
        print(f"     DATABASE_URL={RESTAURADA} .venv/bin/python etl/verificar_informes_2526.py")
        print(f"     DATABASE_URL={RESTAURADA} .venv/bin/python etl/validar_2526.py")
        print(f"     DATABASE_URL={RESTAURADA} .venv/bin/python etl/borrar_2526.py   # recuento, sin --confirmar")
        print("   Al terminar: .venv/bin/python supabase/scripts/copia_nube.py --parar")
    return 0


if __name__ == "__main__":
    sys.exit(main())
