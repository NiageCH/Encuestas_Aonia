"""Prepara en Supabase LOCAL lo necesario para probar la Fase 2 a mano: copia en 2026/27 los grupos, asignaturas,
departamentos y la asignación docente de 2025/26 (en la nube vendrán de Alexia), y duplica los cuestionarios de
2025/26 en 2026/27 como borradores, con un periodo abierto desde ahora y durante 14 días.

Uso (después de bash supabase/scripts/preparar_local.sh):
    python3 supabase/scripts/preparar_prueba_fase2.py
    python3 supabase/scripts/preparar_prueba_fase2.py --sin-grupos   # sin grupos ni asignación docente: para probar a
                                                                     # crearlos desde Asignación docente (Alexia o plantilla)

Solo funciona contra la base de datos local. Repetible: lo que ya existe no se duplica.
"""

import subprocess
import sys

CONTENEDOR = "supabase_db_encuestas-cis-sfp"
ORIGEN, DESTINO = "2025/26", "2026/27"

SIN_GRUPOS = "--sin-grupos" in sys.argv

SQL = f"""
do $$
declare o smallint := (select id from public.curso where nombre = '{ORIGEN}'); d smallint;
begin
  insert into public.curso (nombre) values ('{DESTINO}') on conflict do nothing;
  d := (select id from public.curso where nombre = '{DESTINO}');
  insert into public.grupo (curso_id, etapa, nivel, nombre)
    select d, etapa, nivel, nombre from public.grupo g where curso_id = o and not {str(SIN_GRUPOS).lower()}
      and not exists (select 1 from public.grupo x where x.curso_id = d and x.nombre = g.nombre);
  insert into public.asignatura (curso_id, nombre)
    select d, nombre from public.asignatura a where curso_id = o
      and not exists (select 1 from public.asignatura x where x.curso_id = d and x.nombre = a.nombre);
  insert into public.departamento (curso_id, nombre, oficial)
    select d, nombre, oficial from public.departamento p where curso_id = o
      and not exists (select 1 from public.departamento x where x.curso_id = d and x.nombre = p.nombre);
  insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
    select distinct d, gn.id, an.id, ad.docente_id
    from public.asignacion_docente ad
    join public.grupo g on g.id = ad.grupo_id join public.grupo gn on gn.curso_id = d and gn.nombre = g.nombre
    join public.asignatura a on a.id = ad.asignatura_id join public.asignatura an on an.curso_id = d and an.nombre = a.nombre
    where ad.curso_id = o
      and not exists (select 1 from public.asignacion_docente x where x.grupo_id = gn.id and x.asignatura_id = an.id and x.docente_id = ad.docente_id);
  if not exists (select 1 from public.cuestionario where curso_id = d) then
    perform privado.duplicar(c.id, d, c.codigo) from public.cuestionario c where c.curso_id = o order by c.id;
  end if;
  update public.cuestionario set abre_en = now() - interval '5 minutes', cierra_en = now() + interval '14 days'
    where curso_id = d and estado = 'borrador';
end $$;
select c.codigo || ' · ' || c.titulo || ' · ' || coalesce(array_to_string(c.niveles, ','), '-')
       || coalesce(' · grupos propuestos: ' || array_to_string(c.grupos, ', '), '') from public.cuestionario c
  join public.curso cu on cu.id = c.curso_id where cu.nombre = '{DESTINO}' order by c.id;
"""


def main() -> int:
    # docker exec al contenedor local: no hay forma de que esto llegue a la nube.
    r = subprocess.run(["docker", "exec", "-i", CONTENEDOR, "psql", "-U", "postgres", "-qAt", "-v", "ON_ERROR_STOP=1"],
                       input=SQL, capture_output=True, text=True)
    if r.returncode:
        print(r.stderr)
        return 1
    print(f"Borradores de {DESTINO} (código · título · niveles), abiertos desde ahora durante 14 días"
          + (" (sin grupos ni asignación docente)" if SIN_GRUPOS else "") + ":")
    print("\n".join("  " + x for x in r.stdout.splitlines() if x.strip()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
