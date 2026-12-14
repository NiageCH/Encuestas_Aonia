-- Registro de descargas en la Fase 2 (migración 20261027000029): la vista «Otras encuestas» también se exporta en CSV y
-- PDF, así que registrar_descarga la admite como vista. Lo demás no cambia.

create or replace function public.registrar_descarga(p_tipo text, p_datos jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_datos jsonb := coalesce(p_datos, '{}');
  v_codigo text;
  v_usados text[] := '{}';
  v_informes jsonb := '[]';
  v_fecha timestamptz := now();
  x jsonb;
begin
  if p_tipo is null or p_tipo not in ('informe_profesor', 'informe_jefatura', 'informe_equipo', 'informe_direccion', 'vista_pdf', 'csv', 'zip') then
    raise exception 'Tipo de descarga no válido' using errcode = '22023';
  end if;
  if jsonb_typeof(v_datos) <> 'object' or length(v_datos::text) > 60000
     or (v_datos ? 'filtros' and jsonb_typeof(v_datos -> 'filtros') <> 'object')
     or coalesce(btrim(v_datos ->> 'objeto'), '') = '' or length(v_datos ->> 'objeto') > 300 then
    raise exception 'Datos de la descarga no válidos' using errcode = '22023';
  end if;
  -- Lo que cada rol puede descargar (los datos ya los ha filtrado la RPC de cada informe o vista).
  if v_perfil.rol = 'coordinacion' and p_tipo in ('informe_jefatura', 'informe_equipo', 'informe_direccion') then
    raise exception 'Sin acceso a los informes de responsables' using errcode = '42501';
  end if;
  if p_tipo in ('vista_pdf', 'csv') then
    if coalesce(v_datos ->> 'vista', '') not in ('inicio', 'alumnos', 'familias', 'personal', 'otras', 'descargas') then
      raise exception 'Vista de exportación no válida' using errcode = '22023';
    end if;
    if v_datos ->> 'vista' = 'personal' and v_perfil.rol = 'coordinacion' then
      raise exception 'Sin acceso a los resultados de personal' using errcode = '42501';
    end if;
    if v_datos ->> 'vista' = 'descargas' and v_perfil.rol <> 'administrador' then
      raise exception 'Solo para administración' using errcode = '42501';
    end if;
  end if;
  if p_tipo = 'zip' then
    if coalesce(jsonb_typeof(v_datos -> 'informes'), '') <> 'array' or jsonb_array_length(v_datos -> 'informes') = 0
       or jsonb_array_length(v_datos -> 'informes') > 500 then
      raise exception 'Un ZIP necesita la lista de sus informes' using errcode = '22023';
    end if;
    for x in select * from jsonb_array_elements(v_datos -> 'informes') loop
      if jsonb_typeof(x) <> 'object' or coalesce(btrim(x ->> 'objeto'), '') = '' then
        raise exception 'Datos de la descarga no válidos' using errcode = '22023';
      end if;
      v_codigo := privado.codigo_descarga_libre(v_usados);
      v_usados := v_usados || v_codigo;
      v_informes := v_informes || jsonb_build_object('objeto', x ->> 'objeto', 'docente', x -> 'docente', 'codigo', v_codigo);
    end loop;
  end if;
  v_codigo := privado.codigo_descarga_libre(v_usados);

  perform privado.registrar('descarga', jsonb_strip_nulls(jsonb_build_object(
    'codigo', v_codigo, 'tipo', p_tipo, 'curso', v_datos ->> 'curso', 'objeto', btrim(v_datos ->> 'objeto'),
    'docente', v_datos -> 'docente', 'persona', v_datos -> 'persona', 'tramos', v_datos -> 'tramos', 'vista', v_datos ->> 'vista',
    'filtros', nullif(coalesce(v_datos -> 'filtros', '{}'), '{}'), 'archivo', v_datos ->> 'archivo',
    'informes', case when p_tipo = 'zip' then v_informes end,
    'nombre', v_perfil.nombre)));
  return jsonb_build_object('codigo', v_codigo, 'nombre', v_perfil.nombre, 'fecha', v_fecha, 'informes', v_informes);
end $$;
