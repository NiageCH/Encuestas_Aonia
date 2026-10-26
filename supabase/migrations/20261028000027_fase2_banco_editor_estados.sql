-- Fase 2, pasos 1 a 3 (docs/FASE2_ESPECIFICACION.md): ciclo de vida del cuestionario, banco de preguntas con
-- versiones, textos en inglés, duplicado de cursos y funciones del editor (solo administradores con doble
-- factor). La publicación con enlaces y el formulario de respuesta llegan en pasos posteriores.
--
-- Los cuestionarios que ya existen (2025/26) y los que carga la ETL quedan como «cerrada» (valor por defecto
-- de la columna); el editor crea siempre en «borrador». Las funciones de resultados solo calculan sobre
-- cuestionarios cerrados.

-- Modelo --------------------------------------------------------------------------------------------------

create type public.estado_cuestionario as enum ('borrador', 'publicada', 'cerrada');

alter table public.cuestionario
  add column estado public.estado_cuestionario not null default 'cerrada',
  add column abre_en timestamptz,
  add column cierra_en timestamptz,
  add column origen_id integer references public.cuestionario (id) on delete set null,
  add column dispositivo_compartido boolean,
  add column titulo_en text,
  add column asignaturas_matriz text[],
  add constraint cuestionario_periodo check (abre_en is null or cierra_en is null or cierra_en > abre_en);

-- Aparato compartido (§6.5): por defecto, sí en alumnos y no en familias y personal.
update public.cuestionario set dispositivo_compartido = (colectivo = 'alumnos');
create function privado.cuestionario_por_defecto() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.dispositivo_compartido := coalesce(new.dispositivo_compartido, new.colectivo = 'alumnos');
  return new;
end $$;
create trigger cuestionario_por_defecto before insert on public.cuestionario
  for each row execute function privado.cuestionario_por_defecto();
alter table public.cuestionario alter column dispositivo_compartido set not null;

alter table public.bloque add column nombre_en text;

alter table public.pregunta
  add column version_actual smallint not null default 1,
  add column anterior_id integer references public.pregunta (id),
  add column cambio_respecto_anterior text check (cambio_respecto_anterior in ('escala', 'sentido', 'fusion')),
  add constraint pregunta_anterior check ((anterior_id is null) = (cambio_respecto_anterior is null) and anterior_id is distinct from id);

-- La opción única no tiene escala, como la selección múltiple.
alter table public.pregunta drop constraint pregunta_check;
alter table public.pregunta add constraint pregunta_check check (
  (tipo in ('seleccion_multiple', 'opcion_unica') and escala_min is null and escala_max is null)
  or (tipo not in ('seleccion_multiple', 'opcion_unica') and escala_min is not null and escala_max > escala_min));

create table public.pregunta_version (
  pregunta_id integer not null references public.pregunta (id) on delete cascade,
  version     smallint not null,
  texto_es    text not null,
  texto_en    text,
  motivo      text,
  creada_en   timestamptz not null default now(),
  creada_por  uuid references auth.users on delete set null,
  primary key (pregunta_id, version)
);
insert into public.pregunta_version (pregunta_id, version, texto_es, texto_en, motivo)
  select id, 1, texto_es, texto_en, 'Texto de 2025/26' from public.pregunta;
-- Toda pregunta nueva (del editor o de la ETL) nace con su versión 1.
create function privado.pregunta_version_inicial() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.pregunta_version (pregunta_id, version, texto_es, texto_en, motivo, creada_por)
    values (new.id, 1, new.texto_es, new.texto_en, 'Texto inicial', auth.uid())
  on conflict do nothing;
  return new;
end $$;
create trigger pregunta_version_inicial after insert on public.pregunta
  for each row execute function privado.pregunta_version_inicial();

alter table public.pregunta_version enable row level security;
revoke all on public.pregunta_version from anon;
revoke insert, update, delete, truncate on public.pregunta_version from authenticated;
create policy lectura_admin on public.pregunta_version for select to authenticated using (permisos.es_admin());

alter table public.pregunta_cuestionario
  add column version smallint not null default 1,
  add column condicion jsonb;

create unique index if not exists curso_nombre_key on public.curso (nombre);

-- Funciones de resultados: solo cuestionarios cerrados ------------------------------------------------------
-- resolver: solo cuestionarios cerrados (sobre la versión de la migración 25, con la referencia del colegio)
CREATE OR REPLACE FUNCTION privado.resolver(p_filtro jsonb, p_dims text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil     public.usuario_perfil := permisos.exigir();
  v_filtro     jsonb := coalesce(p_filtro, '{}');
  v_col        text := v_filtro ->> 'colectivo';
  v_curso      smallint;
  v_cuest      integer[];
  v_particion  text[];
  v_fijos      jsonb := '{}';
  v_dims       text[] := '{}';
  v_salida     text[] := '{}';
  v_seg        integer;
  k            text;
begin
  if v_col is null or v_col not in ('alumnos', 'familias', 'personal') then
    raise exception 'Colectivo no válido: %', coalesce(v_col, '(vacío)');
  end if;

  select id into v_curso from public.curso where nombre = v_filtro ->> 'curso';
  if v_curso is null then
    raise exception 'Curso no encontrado: %', coalesce(v_filtro ->> 'curso', '(vacío)');
  end if;

  v_particion := case v_col
    when 'alumnos'  then array['cuestionario', 'etapa', 'grupo', 'asignatura', 'recomienda']
    when 'familias' then array['etapa', 'recomienda']
    else array['docente', 'antiguedad', 'departamento_equipo', 'departamento', 'tramo', 'recomienda']
  end;

  for k in select jsonb_object_keys(v_filtro) loop
    if k not in ('curso', 'colectivo', 'referencia') and not k = any(v_particion)
       and not (v_col = 'alumnos' and k = 'etapas') then
      raise exception 'Filtro no válido para %: %', v_col, k;
    end if;
  end loop;
  foreach k in array coalesce(p_dims, '{}') loop
    if not k = any(v_particion) then
      raise exception 'Dimensión no válida para %: %', v_col, k;
    end if;
  end loop;

  -- Referencia del colegio (decisión del 26/10/2026): la coordinación puede ver el resultado de las familias de
  -- todo el colegio, sin repartir ni filtrar, junto al de su etapa. Es un agregado del colegio entero.
  if v_filtro ? 'referencia' then
    if v_col <> 'familias' or (v_filtro ->> 'referencia') <> 'true' or cardinality(coalesce(p_dims, '{}')) > 0
       or exists (select 1 from jsonb_object_keys(v_filtro) x where x not in ('curso', 'colectivo', 'referencia')) then
      raise exception 'La referencia del colegio es solo el total de familias, sin filtros ni repartos';
    end if;
    v_filtro := v_filtro - 'referencia';
  elsif v_perfil.rol = 'coordinacion' then
    if v_col = 'personal' then
      raise exception 'Sin acceso a los resultados de personal' using errcode = '42501';
    end if;
    if v_filtro ? 'etapa' and v_filtro ->> 'etapa' <> v_perfil.etapa then
      raise exception 'Sin acceso a la etapa %', v_filtro ->> 'etapa' using errcode = '42501';
    end if;
    v_filtro := v_filtro || jsonb_build_object('etapa', v_perfil.etapa);
  end if;

  select coalesce(array_agg(c.id order by c.id), '{}') into v_cuest
  from public.cuestionario c
  where c.curso_id = v_curso and c.estado = 'cerrada'
    and c.colectivo = v_col
    and (v_col <> 'alumnos' or not v_filtro ? 'etapa' or c.etapa = v_filtro ->> 'etapa')
    and (v_col <> 'alumnos' or not v_filtro ? 'cuestionario' or c.codigo = v_filtro ->> 'cuestionario')
    and (v_col <> 'alumnos' or not v_filtro ? 'etapas'
         or c.etapa = any(array(select jsonb_array_elements_text(v_filtro -> 'etapas'))));
  if cardinality(v_cuest) = 0 then
    raise exception 'No hay datos para este filtro' using errcode = 'P0002';
  end if;

  foreach k in array v_particion loop
    continue when not v_filtro ? k;
    continue when v_col = 'alumnos' and k in ('cuestionario', 'etapa');
    v_fijos := v_fijos || jsonb_build_object(k, case
      when k = 'docente' and jsonb_typeof(v_filtro -> k) = 'boolean'
        then case when (v_filtro ->> k)::boolean then 'docente' else 'no_docente' end
      else v_filtro ->> k
    end);
  end loop;

  foreach k in array v_particion loop
    if v_fijos ? k or k = any(coalesce(p_dims, '{}')) then
      v_dims := v_dims || k;
      if not v_fijos ? k then
        v_salida := v_salida || k;
      end if;
    end if;
  end loop;

  -- La comparación por recomendación va sola: sin grupo, etapa, segmento ni ningún otro filtro.
  if 'recomienda' = any(v_dims) and cardinality(v_dims) > 1 then
    raise exception 'La comparación por recomendación no se combina con otros filtros';
  end if;

  if cardinality(v_dims) > 2 then
    raise exception 'Como máximo dos dimensiones a la vez';
  end if;

  if v_col = 'personal' then
    select count(*) into v_seg from unnest(v_dims) d
    where d in ('docente', 'antiguedad', 'departamento_equipo', 'tramo');
    if v_seg > 1 then
      raise exception 'Los filtros de personal no se combinan: usa uno a la vez';
    end if;
  end if;

  return jsonb_build_object(
    'curso_id', v_curso,
    'colectivo', v_col,
    'cuestionarios', to_jsonb(v_cuest),
    'dims', to_jsonb(v_dims),
    'fijos', v_fijos,
    'salida', to_jsonb(v_salida)
  );
end $function$;

-- celdas: solo cuestionarios cerrados
CREATE OR REPLACE FUNCTION privado.celdas(p_cuest integer[], p_dims text[], p_metrica jsonb)
 RETURNS TABLE(k1 text, k2 text, agg1 boolean, agg2 boolean, n integer, datos jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tipo      text := p_metrica ->> 'tipo';
  v_cod       text := p_metrica ->> 'codigo';
  v_pregunta  public.pregunta;
  v_dims      text[] := coalesce(p_dims, '{}');
  v_ndims     integer := coalesce(cardinality(p_dims), 0);
  v_asig      boolean := 'asignatura' = any(coalesce(p_dims, '{}'));
  v_dep       boolean := 'departamento' = any(coalesce(p_dims, '{}'));
  v_tramo     boolean := 'tramo' = any(coalesce(p_dims, '{}'));
  v_atrib     boolean := 'docente_atribuido' = any(coalesce(p_dims, '{}'));
  v_recom     boolean := 'recomienda' = any(coalesce(p_dims, '{}'));
  v_tramos    text[] := case when p_metrica ? 'tramos' then array(select jsonb_array_elements_text(p_metrica -> 'tramos')) end;
  v_deps      text[] := case when p_metrica ? 'departamentos' then array(select jsonb_array_elements_text(p_metrica -> 'departamentos')) end;
  v_grupo     integer := (p_metrica ->> 'grupo_id')::integer;
  v_asig_id   integer := (p_metrica ->> 'asignatura_id')::integer;
  v_dep_met   boolean := false;
  v_ei_met    boolean := false;
  v_porasig   boolean := false;
  v_from      text;
  v_where     text;
  v_n         text;
  v_datos     text;
  v_rec       boolean := false;
  v_dist_min  integer;
  v_dist_max  integer;
  v_pe        integer;
  v_po        integer;
  v_sql       text;
  e           text[];
begin
  if v_tipo is null or v_tipo not in ('personas', 'satisfaccion', 'bloque', 'pregunta', 'recomendacion', 'seleccion') then
    raise exception 'Métrica no válida: %', coalesce(v_tipo, '(vacía)');
  end if;
  if v_tipo in ('bloque', 'pregunta', 'seleccion') and v_cod is null then
    raise exception 'La métrica % necesita código', v_tipo;
  end if;
  if v_tipo in ('pregunta', 'seleccion') then
    select * into v_pregunta from public.pregunta where codigo_diccionario = v_cod;
    if not found then
      raise exception 'Pregunta no encontrada: %', v_cod;
    end if;
    if (v_tipo = 'seleccion') <> (v_pregunta.tipo = 'seleccion_multiple') then
      raise exception 'La pregunta % no es compatible con la métrica %', v_cod, v_tipo;
    end if;
  end if;
  if v_tipo = 'seleccion' and (v_asig or v_dep or v_tramo or v_atrib or v_recom) then
    raise exception 'La selección múltiple no se reparte por asignatura ni por departamento';
  end if;

  -- Qué es la métrica: reuniones de departamento, Equipo de Individuación o por asignatura.
  if v_tipo = 'bloque' then
    select coalesce(bool_or(pc.por_departamento), false), coalesce(bool_or(pc.por_asignatura), false)
      into v_dep_met, v_porasig
    from public.pregunta_cuestionario pc join public.bloque b on b.id = pc.bloque_id
    where pc.cuestionario_id = any(p_cuest) and b.codigo = v_cod;
    v_ei_met := v_cod = 'equipo_individualizacion';
  elsif v_tipo = 'pregunta' then
    select coalesce(bool_or(pc.por_departamento), false), coalesce(bool_or(pc.por_asignatura), false),
           coalesce(bool_or(b.codigo = 'equipo_individualizacion'), false)
      into v_dep_met, v_porasig, v_ei_met
    from public.pregunta_cuestionario pc join public.bloque b on b.id = pc.bloque_id
    where pc.cuestionario_id = any(p_cuest) and pc.pregunta_id = v_pregunta.id;
  end if;

  -- Una pregunta que no está en estos cuestionarios no tiene celdas (antes daba error en las
  -- comprobaciones de abajo cuando se pedía la atribución por docente).
  if v_tipo = 'pregunta' and not exists (
    select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = any(p_cuest) and pc.pregunta_id = v_pregunta.id
  ) then
    return;
  end if;

  -- Reuniones de departamento: aisladas del resto de respuestas de la persona.
  if v_dep_met and v_deps is null and (not v_dep or v_ndims > 1) then
    raise exception 'Las reuniones de departamento solo se consultan repartidas por departamento, sin otros filtros';
  end if;
  if v_dep_met and v_deps is not null and v_ndims > 0 then
    raise exception 'Un conjunto de departamentos no se reparte';
  end if;
  if (v_dep or v_deps is not null) and not v_dep_met then
    raise exception 'La dimensión departamento solo vale para las reuniones de departamento';
  end if;

  -- Tramo de tutoría: solo en el bloque del Equipo de Individuación y sin otras dimensiones.
  if (v_tramo or v_tramos is not null) and not v_ei_met then
    raise exception 'El tramo de tutoría solo vale para el bloque del Equipo de Individuación';
  end if;
  if (v_tramo and v_ndims > 1) or (v_tramos is not null and v_ndims > 0) then
    raise exception 'El tramo de tutoría no se combina con otros filtros';
  end if;

  -- Comparación por recomendación: solo bloques (media del bloque), sin otras dimensiones. Cada
  -- persona va al grupo de su recomendación: no la recomendaría (0 a 6), sí (9 y 10) o «resto»
  -- (7 y 8, o sin respuesta a la recomendación). Así no queda un grupo pequeño de quienes no la
  -- contestaron, que obligaría a ocultar otro por complementaria.
  if v_recom and (v_tipo <> 'bloque' or v_ndims > 1 or v_dep_met) then
    raise exception 'La comparación por recomendación solo vale para la media de un bloque, sin otros filtros';
  end if;

  -- Atribución a un docente: dentro de una asignatura, en preguntas por asignatura.
  if (v_atrib or v_grupo is not null or v_asig_id is not null)
     and (not v_porasig or v_tipo not in ('bloque', 'pregunta')) then
    raise exception 'La atribución a un docente solo vale para las preguntas por asignatura';
  end if;
  if v_atrib and (v_ndims > 1 or v_asig_id is null) then
    raise exception 'La atribución a un docente se consulta dentro de una asignatura, sin otras dimensiones';
  end if;

  if v_tipo = 'seleccion' then
    v_from := 'privado.respuesta_opcion o
      join privado.respuesta r on r.id = o.respuesta_id
      join public.cuestionario c on c.id = r.cuestionario_id and c.estado = ''cerrada''
      left join public.grupo g on g.id = r.grupo_id
      left join public.asignatura a on false
      left join public.departamento d on false';
    v_where := 'r.cuestionario_id = any($1) and o.pregunta_id = $3';
    v_n := 'count(distinct r.id)';
    select format('jsonb_build_object(%L, jsonb_build_array(%s))', 'opciones',
             string_agg(format(
               'jsonb_build_object(%L, %L, %L, count(distinct r.id) filter (where o.opcion_id = %s), %L, 100.0 * count(distinct r.id) filter (where o.opcion_id = %s) / nullif(count(distinct r.id), 0))',
               'codigo', op.codigo, 'n', op.id, 'pct', op.id), ', ' order by op.id))
      into v_datos
    from public.opcion op where op.pregunta_id = v_pregunta.id;
    v_datos := coalesce(v_datos, '''{}''::jsonb');

  elsif v_tipo = 'personas' and not v_asig then
    v_from := 'privado.respuesta r
      join public.cuestionario c on c.id = r.cuestionario_id and c.estado = ''cerrada''
      left join public.grupo g on g.id = r.grupo_id
      left join public.asignatura a on false
      left join public.departamento d on false';
    v_where := 'r.cuestionario_id = any($1) and (
        exists (select 1 from privado.respuesta_item vi where vi.respuesta_id = r.id and vi.valor is not null)
        or exists (select 1 from privado.respuesta_opcion vo where vo.respuesta_id = r.id))';
    v_n := 'count(distinct r.id)';
    v_datos := '''{}''::jsonb';

  else
    v_from := 'privado.respuesta_item i
      join privado.respuesta r on r.id = i.respuesta_id
      join public.cuestionario c on c.id = r.cuestionario_id and c.estado = ''cerrada''
      left join public.grupo g on g.id = r.grupo_id
      left join public.asignatura a on a.id = i.asignatura_id
      left join public.departamento d on d.id = i.departamento_id
      join public.pregunta p on p.id = i.pregunta_id
      join public.pregunta_cuestionario pc on pc.cuestionario_id = r.cuestionario_id and pc.pregunta_id = i.pregunta_id
      join public.bloque b on b.id = pc.bloque_id'
      || case when v_tramo or v_tramos is not null
              then ' left join privado.respuesta_tramo rt on rt.respuesta_id = r.id' else '' end
      || case when v_atrib
              then ' left join privado.respuesta_docente rd on rd.respuesta_id = r.id and rd.asignatura_id = i.asignatura_id' else '' end
      || case when v_recom
              then ' left join lateral (select case when ri.valor <= 6 then ''no_recomienda'' when ri.valor >= 9 then ''recomienda'' else ''resto'' end as grupo
                      from privado.respuesta_item ri join public.pregunta rp on rp.id = ri.pregunta_id
                      where ri.respuesta_id = r.id and rp.tipo = ''recomendacion'' and ri.valor is not null limit 1) rr on true' else '' end;
    v_where := 'r.cuestionario_id = any($1)' || case v_tipo
      when 'personas'      then ' and i.valor is not null'
      when 'satisfaccion'  then ' and p.tipo = ''escala'' and p.escala_min = 1 and p.escala_max = 6 and b.entra_en_media'
      when 'bloque'        then ' and p.tipo = ''escala'' and b.codigo = $2'
      when 'pregunta'      then ' and i.pregunta_id = $3'
      when 'recomendacion' then ' and p.tipo = ''recomendacion'''
    end;
    v_where := v_where || case when v_dep_met then ' and pc.por_departamento' else ' and not pc.por_departamento' end;
    if v_asig then
      v_where := v_where || ' and i.asignatura_id is not null';
    end if;
    if v_tramos is not null then
      v_where := v_where || ' and rt.tramo = any($4)';
    end if;
    if v_deps is not null then
      v_where := v_where || ' and d.nombre = any($5)';
    end if;
    if v_grupo is not null then
      v_where := v_where || ' and r.grupo_id = $6';
    end if;
    if v_asig_id is not null then
      v_where := v_where || ' and i.asignatura_id = $7';
    end if;

    v_n := case when v_tipo in ('pregunta', 'recomendacion') then 'count(i.valor)'
                else 'count(distinct r.id) filter (where i.valor is not null)' end;

    if v_tipo = 'personas' then
      v_datos := '''{}''::jsonb';
    else
      v_datos := 'jsonb_build_object(
        ''n_personas'', count(distinct r.id) filter (where i.valor is not null),
        ''n_valoraciones'', count(i.valor),
        ''media'', avg(i.valor),
        ''ns_nc'', count(*) filter (where i.ns_nc))';
    end if;

    v_rec := v_tipo = 'recomendacion' or (v_tipo = 'pregunta' and v_pregunta.tipo = 'recomendacion');
    if v_tipo = 'recomendacion' then
      v_dist_min := 0; v_dist_max := 10;
    elsif v_tipo = 'pregunta' then
      v_dist_min := v_pregunta.escala_min; v_dist_max := v_pregunta.escala_max;
    end if;

    if v_dist_min is not null then
      select v_datos || format(' || jsonb_build_object(%L, jsonb_build_object(%s))', 'distribucion',
               string_agg(format('%L, count(*) filter (where i.valor = %s)', v::text, v), ', ' order by v))
        into v_datos
      from generate_series(v_dist_min, v_dist_max) v;
    end if;

    if v_rec then
      v_datos := v_datos || ' || jsonb_build_object(
        ''promotores_pct'', 100.0 * count(*) filter (where i.valor >= 9) / nullif(count(i.valor), 0),
        ''neutros_pct'', 100.0 * count(*) filter (where i.valor in (7, 8)) / nullif(count(i.valor), 0),
        ''detractores_pct'', 100.0 * count(*) filter (where i.valor <= 6) / nullif(count(i.valor), 0),
        ''nps'', 100.0 * (count(*) filter (where i.valor >= 9) - count(*) filter (where i.valor <= 6)) / nullif(count(i.valor), 0))';
    end if;
  end if;

  e := array[privado.expr_dim(v_dims[1]), privado.expr_dim(v_dims[2])];
  v_pe := array_position(v_dims, 'etapa');

  if v_pe is null then
    v_sql := format(
      'select %s, %s, %s, %s, (%s)::integer, %s from %s where %s %s',
      coalesce(e[1], 'null::text'),
      coalesce(e[2], 'null::text'),
      case when e[1] is null then 'true' else format('grouping(%s) = 1', e[1]) end,
      case when e[2] is null then 'true' else format('grouping(%s) = 1', e[2]) end,
      v_n, v_datos, v_from, v_where,
      case v_ndims
        when 0 then ''
        when 1 then format('group by grouping sets ((%s), ())', e[1])
        else format('group by grouping sets ((%1$s, %2$s), (%1$s), (%2$s), ())', e[1], e[2])
      end);
  else
    v_po := case when v_ndims = 2 then 3 - v_pe end;
    v_sql := format(
      'select %s, %s, %s, %s, (%s)::integer, %s from %s left join privado.respuesta_etapa re on re.respuesta_id = r.id where %s %s',
      case when v_pe = 1 then e[1] else coalesce(e[1], 'null::text') end,
      case when v_pe = 2 then e[2] else coalesce(e[2], 'null::text') end,
      case when v_pe = 1 then 'false' when e[1] is null then 'true' else format('grouping(%s) = 1', e[1]) end,
      case when v_pe = 2 then 'false' when e[2] is null then 'true' else format('grouping(%s) = 1', e[2]) end,
      v_n, v_datos, v_from, v_where,
      case when v_po is null then format('group by %s', e[v_pe])
           else format('group by grouping sets ((%1$s, %2$s), (%1$s))', e[v_pe], e[v_po]) end)
    || ' union all ' ||
    format(
      'select %s, %s, %s, %s, (%s)::integer, %s from %s where %s %s',
      case when v_pe = 1 then 'null::text' else coalesce(e[1], 'null::text') end,
      case when v_pe = 2 then 'null::text' else coalesce(e[2], 'null::text') end,
      case when v_pe = 1 then 'true' when e[1] is null then 'true' else format('grouping(%s) = 1', e[1]) end,
      case when v_pe = 2 then 'true' when e[2] is null then 'true' else format('grouping(%s) = 1', e[2]) end,
      v_n, v_datos, v_from, v_where,
      case when v_po is null then '' else format('group by grouping sets ((%s), ())', e[v_po]) end);
  end if;

  return query execute format('select * from (%s) t order by 1 nulls first, 2 nulls first', v_sql)
  using p_cuest, v_cod, v_pregunta.id, v_tramos, v_deps, v_grupo, v_asig_id;
end $function$;

-- clases: solo cuestionarios cerrados
CREATE OR REPLACE FUNCTION privado.clases(p_curso smallint, p_docentes integer[], p_metrica jsonb, p_etapa text DEFAULT NULL::text)
 RETURNS TABLE(docente_id integer, cuestionario text, etapa text, grupo text, asignatura text, tipo text, docentes_clase integer, motivo text, n integer, datos jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_c        record;
  v_a        record;
  a_k1 text[]; a_k2 text[]; a_g1 boolean[]; a_g2 boolean[]; a_n integer[]; a_d jsonb[];
  v_mot      text[];
  b_k1 text[]; b_g1 boolean[]; b_n integer[]; b_d jsonb[];
  b_mot      text[];
  v_gid      integer;
  v_aid      integer;
  v_doc      integer[];
  v_atr      integer[];
  v_todos    integer[];
  v_mot_t    text;
  v_d        integer;
  i integer; j integer;
begin
  for v_c in
    select c.id, c.codigo, c.etapa from public.cuestionario c
    where c.curso_id = p_curso and c.estado = 'cerrada' and c.colectivo = 'alumnos' and (p_etapa is null or c.etapa = p_etapa)
      and (exists (select 1 from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
                   where ad.curso_id = p_curso and ad.docente_id = any(p_docentes) and g.etapa = c.etapa
                     and exists (select 1 from privado.respuesta r where r.cuestionario_id = c.id and r.grupo_id = g.id))
           or exists (select 1 from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
                      where r.cuestionario_id = c.id and rd.docente_id = any(p_docentes)))
    order by c.id
  loop
    select array_agg(x.k1), array_agg(x.k2), array_agg(x.agg1), array_agg(x.agg2), array_agg(x.n), array_agg(x.datos)
      into a_k1, a_k2, a_g1, a_g2, a_n, a_d
    from privado.celdas(array[v_c.id], array['grupo', 'asignatura'], p_metrica) x;
    v_mot := privado.suprimir(a_k1, a_k2, a_g1, a_g2, a_n);

    for i in 1 .. coalesce(cardinality(a_n), 0) loop
      continue when a_g1[i] or a_g2[i];
      select g.id into v_gid from public.grupo g where g.curso_id = p_curso and g.nombre = a_k1[i];
      select a.id into v_aid from public.asignatura a where a.curso_id = p_curso and a.nombre = a_k2[i];
      select array_agg(ad.docente_id order by ad.docente_id) into v_doc
      from public.asignacion_docente ad
      where ad.curso_id = p_curso and ad.grupo_id = v_gid and ad.asignatura_id = v_aid;
      -- Docentes atribuidos por nombre en esta clase (pueden no ser los titulares de Alexia).
      select array_agg(distinct rd.docente_id) into v_atr
      from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
      where r.cuestionario_id = v_c.id and r.grupo_id = v_gid and rd.asignatura_id = v_aid;
      -- Sin titular en Alexia para esta clase (las optativas): va por cuestionario, más abajo.
      continue when v_doc is null;
      v_todos := array(select distinct x from unnest(coalesce(v_doc, '{}') || coalesce(v_atr, '{}')) x order by x);
      continue when cardinality(v_todos) = 0 or not (v_todos && p_docentes);

      if v_atr is null and cardinality(v_doc) = 1 then
        return query select v_doc[1], v_c.codigo, v_c.etapa, a_k1[i], a_k2[i], 'propia'::text, 1, v_mot[i], a_n[i], a_d[i];
        continue;
      end if;

      if v_atr is null then
        return query select x, v_c.codigo, v_c.etapa, a_k1[i], a_k2[i], 'compartida'::text, cardinality(v_doc), v_mot[i], a_n[i], a_d[i]
                     from unnest(v_doc) x where x = any(p_docentes);
        continue;
      end if;

      select array_agg(y.k1), array_agg(y.agg1), array_agg(y.n), array_agg(y.datos)
        into b_k1, b_g1, b_n, b_d
      from privado.celdas(array[v_c.id], array['docente_atribuido'],
             p_metrica || jsonb_build_object('grupo_id', v_gid, 'asignatura_id', v_aid)) y;
      continue when b_n is null;
      b_mot := privado.suprimir(b_k1, array_fill(null::text, array[cardinality(b_n)]), b_g1,
                                array_fill(true, array[cardinality(b_n)]), b_n);
      -- Cada docente nombrado recibe su subconjunto. Un titular al que no nombró nadie (por
      -- ejemplo, de baja) no recibe nada de esta clase.
      foreach v_d in array v_todos loop
        continue when not v_d = any(p_docentes);
        j := null;
        for k in 1 .. cardinality(b_n) loop
          if not b_g1[k] and b_k1[k] = v_d::text then j := k; end if;
        end loop;
        continue when j is null;
        return query select v_d, v_c.codigo, v_c.etapa, a_k1[i], a_k2[i], 'atribuida'::text, cardinality(v_todos),
                            case when v_mot[i] is not null then coalesce(b_mot[j], 'complementaria') else b_mot[j] end, b_n[j], b_d[j];
      end loop;
    end loop;

    -- Asignaturas atribuidas sin asignación por grupo (optativas): por cuestionario.
    for v_a in
      select distinct rd.asignatura_id, a.nombre
      from privado.respuesta_docente rd
      join privado.respuesta r on r.id = rd.respuesta_id
      join public.asignatura a on a.id = rd.asignatura_id
      where r.cuestionario_id = v_c.id and rd.docente_id = any(p_docentes)
        and not exists (select 1 from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
                        where ad.curso_id = p_curso and ad.asignatura_id = rd.asignatura_id and g.etapa = v_c.etapa)
    loop
      -- Estado de la asignatura entera en la tabla del cuestionario (margen de la columna).
      v_mot_t := null;
      for i in 1 .. coalesce(cardinality(a_n), 0) loop
        if a_g1[i] and not a_g2[i] and a_k2[i] = v_a.nombre then v_mot_t := v_mot[i]; end if;
      end loop;
      select array_agg(y.k1), array_agg(y.agg1), array_agg(y.n), array_agg(y.datos)
        into b_k1, b_g1, b_n, b_d
      from privado.celdas(array[v_c.id], array['docente_atribuido'],
             p_metrica || jsonb_build_object('asignatura_id', v_a.asignatura_id)) y;
      continue when b_n is null;
      b_mot := privado.suprimir(b_k1, array_fill(null::text, array[cardinality(b_n)]), b_g1,
                                array_fill(true, array[cardinality(b_n)]), b_n);
      for j in 1 .. cardinality(b_n) loop
        continue when b_g1[j];
        continue when b_k1[j] = '(sin dato)';
        continue when not b_k1[j]::integer = any(p_docentes);
        return query select b_k1[j]::integer, v_c.codigo, v_c.etapa, null::text, v_a.nombre, 'atribuida'::text,
                            (select count(distinct rd2.docente_id)::integer from privado.respuesta_docente rd2
                               join privado.respuesta r2 on r2.id = rd2.respuesta_id
                              where r2.cuestionario_id = v_c.id and rd2.asignatura_id = v_a.asignatura_id),
                            case when v_mot_t is not null then coalesce(b_mot[j], 'complementaria') else b_mot[j] end,
                            b_n[j], b_d[j];
      end loop;
    end loop;
  end loop;
end $function$;

-- listar_profesores: solo cuestionarios cerrados
CREATE OR REPLACE FUNCTION public.listar_profesores(p_curso text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', pr.id, 'nombre', pr.nombre, 'apellidos', pr.apellidos,
             'departamento', dep.nombre, 'situacion', pr.situacion)
           order by pr.apellidos, pr.nombre)
    from public.persona_responsable pr
    left join public.departamento dep on dep.id = pr.departamento_id
    where exists (
        select 1 from public.asignacion_docente ad
        join public.curso cu on cu.id = ad.curso_id
        join public.grupo g on g.id = ad.grupo_id
        where ad.docente_id = pr.id and cu.nombre = p_curso
          and (v_perfil.rol <> 'coordinacion' or g.etapa = v_perfil.etapa))
      or exists (
        select 1 from privado.respuesta_docente rd
        join privado.respuesta r on r.id = rd.respuesta_id
        join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada'
        join public.curso cu on cu.id = c.curso_id
        where rd.docente_id = pr.id and cu.nombre = p_curso
          and (v_perfil.rol <> 'coordinacion' or c.etapa = v_perfil.etapa))
  ), '[]');
end $function$;

-- recuento_idiomas: solo cuestionarios cerrados
CREATE OR REPLACE FUNCTION public.recuento_idiomas(p_curso text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
begin
  if v_perfil.rol = 'coordinacion' then
    raise exception 'Sin acceso a los resultados de personal' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_object_agg(idioma, n)
    from (
      select r.idioma_origen as idioma, count(*) as n
      from privado.respuesta r
      join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada'
      join public.curso cu on cu.id = c.curso_id
      where cu.nombre = p_curso and c.colectivo = 'personal'
        and (exists (select 1 from privado.respuesta_item i where i.respuesta_id = r.id and i.valor is not null)
             or exists (select 1 from privado.respuesta_opcion o where o.respuesta_id = r.id))
      group by r.idioma_origen
    ) x
  ), '{}');
end $function$;

-- Ayudas del editor -------------------------------------------------------------------------------------------

/** El cuestionario existe y está en borrador (lo único que se edita). */
create function privado.exigir_borrador(p_cuestionario integer) returns public.cuestionario
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  select * into v from public.cuestionario where id = p_cuestionario;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v.estado <> 'borrador' then
    raise exception 'Una encuesta publicada o cerrada no se edita: duplícala' using errcode = 'P0001';
  end if;
  return v;
end $$;

/** ¿La pregunta está en algún cuestionario que ya no es borrador? Entonces su texto se versiona. */
create function privado.pregunta_publicada(p_pregunta integer) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.pregunta_cuestionario pc join public.cuestionario c on c.id = pc.cuestionario_id
                 where pc.pregunta_id = p_pregunta and c.estado <> 'borrador');
$$;

create function privado.vacio(p text) returns boolean language sql immutable as $$ select coalesce(btrim(p), '') = '' $$;

/** Textos en inglés que faltan en un cuestionario (título, bloques, preguntas y opciones). */
create function privado.paridad(p_cuestionario integer) returns jsonb
language sql stable security definer set search_path = '' as $$
  with textos as (
    select c.titulo_en as en from public.cuestionario c where c.id = p_cuestionario
    union all select b.nombre_en from public.bloque b where b.cuestionario_id = p_cuestionario
    union all select p.texto_en from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
              where pc.cuestionario_id = p_cuestionario
    union all select o.texto_en from public.pregunta_cuestionario pc join public.opcion o on o.pregunta_id = pc.pregunta_id
              where pc.cuestionario_id = p_cuestionario
  )
  select jsonb_build_object('total', count(*), 'en', count(*) filter (where not privado.vacio(en))) from textos;
$$;

/** Duplica un cuestionario (bloques, preguntas, orden y condiciones) como borrador en otro curso o con otro código. */
create function privado.duplicar(p_origen integer, p_curso smallint, p_codigo text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_nuevo integer;
begin
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, estado, origen_id,
                                   dispositivo_compartido, asignaturas_matriz)
    select p_curso, colectivo, etapa, p_codigo, titulo, titulo_en, idiomas_cargados, 'borrador', id, dispositivo_compartido, asignaturas_matriz
    from public.cuestionario where id = p_origen
    returning id into v_nuevo;
  insert into public.bloque (cuestionario_id, codigo, nombre, nombre_en, orden, entra_en_media)
    select v_nuevo, codigo, nombre, nombre_en, orden, entra_en_media from public.bloque where cuestionario_id = p_origen;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden, por_asignatura, por_departamento, version, condicion)
    select v_nuevo, pc.pregunta_id, nb.id, pc.orden, pc.por_asignatura, pc.por_departamento, p.version_actual, pc.condicion
    from public.pregunta_cuestionario pc
    join public.bloque ob on ob.id = pc.bloque_id
    join public.bloque nb on nb.cuestionario_id = v_nuevo and nb.codigo = ob.codigo
    join public.pregunta p on p.id = pc.pregunta_id
    where pc.cuestionario_id = p_origen;
  return v_nuevo;
end $$;

/** Una condición solo puede apoyarse en un dato de clasificación (etapa, docente, antigüedad) o en una
 *  pregunta de uso que no se guarda (§3.6). Formato: {"tipo":"etapa","valores":["bachillerato"]},
 *  {"tipo":"docente","valor":true}, {"tipo":"antiguedad","valor":"primer_ano"} o {"tipo":"uso","texto_es":"..."}. */
create function privado.validar_condicion(p_cuestionario integer, p_condicion jsonb) returns void
language plpgsql stable security definer set search_path = '' as $$
declare v_col text := (select colectivo from public.cuestionario where id = p_cuestionario);
begin
  if p_condicion is null then return; end if;
  if jsonb_typeof(p_condicion) <> 'object' then raise exception 'Condición no válida' using errcode = '22023'; end if;
  case p_condicion ->> 'tipo'
    when 'uso' then
      if privado.vacio(p_condicion ->> 'texto_es') then raise exception 'La pregunta de uso necesita su texto' using errcode = '22023'; end if;
    when 'etapa' then
      if v_col <> 'familias' or jsonb_typeof(p_condicion -> 'valores') <> 'array' or jsonb_array_length(p_condicion -> 'valores') = 0
         or exists (select 1 from jsonb_array_elements_text(p_condicion -> 'valores') e where e not in (select codigo from public.etapa)) then
        raise exception 'La condición por etapa solo vale en familias, con etapas existentes' using errcode = '22023';
      end if;
    when 'docente' then
      if v_col <> 'personal' or jsonb_typeof(p_condicion -> 'valor') <> 'boolean' then
        raise exception 'La condición de docente solo vale en personal' using errcode = '22023';
      end if;
    when 'antiguedad' then
      if v_col <> 'personal' or p_condicion ->> 'valor' not in ('primer_ano', 'mas_de_un_ano') then
        raise exception 'La condición de antigüedad solo vale en personal' using errcode = '22023';
      end if;
    else
      raise exception 'Una condición solo puede depender de un dato de clasificación o de una pregunta de uso' using errcode = '22023';
  end case;
end $$;

-- Listados ------------------------------------------------------------------------------------------------------

create function public.admin_encuestas(p_curso text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return jsonb_build_object(
    'cursos', coalesce((select jsonb_agg(nombre order by nombre) from public.curso), '[]'),
    'cuestionarios', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo, 'titulo', c.titulo,
        'estado', c.estado, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en, 'origen', o.codigo,
        'preguntas', (select count(*) from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id),
        'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
        'paridad', privado.paridad(c.id)) order by cu.nombre desc, c.colectivo, c.id)
      from public.cuestionario c join public.curso cu on cu.id = c.curso_id
      left join public.cuestionario o on o.id = c.origen_id
      where p_curso is null or cu.nombre = p_curso), '[]'));
end $$;

create function public.admin_cuestionario(p_id integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform privado.exigir_admin();
  select jsonb_build_object(
    'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo,
    'titulo', c.titulo, 'titulo_en', c.titulo_en, 'estado', c.estado, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en,
    'dispositivo_compartido', c.dispositivo_compartido, 'asignaturas_matriz', c.asignaturas_matriz,
    'idiomas', c.idiomas_cargados, 'origen', o.codigo, 'paridad', privado.paridad(c.id),
    'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
    'bloques', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', b.id, 'codigo', b.codigo, 'nombre', b.nombre, 'nombre_en', b.nombre_en, 'orden', b.orden, 'entra_en_media', b.entra_en_media,
        'preguntas', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', p.id, 'codigo', p.codigo_diccionario, 'texto_es', p.texto_es, 'texto_en', p.texto_en, 'tipo', p.tipo,
            'escala_min', p.escala_min, 'escala_max', p.escala_max, 'orden', pc.orden, 'por_asignatura', pc.por_asignatura,
            'por_departamento', pc.por_departamento, 'condicion', pc.condicion, 'version', pc.version,
            'version_actual', p.version_actual, 'publicada', privado.pregunta_publicada(p.id),
            'anterior', (select a.codigo_diccionario from public.pregunta a where a.id = p.anterior_id),
            'cambio', p.cambio_respecto_anterior,
            'opciones', coalesce((select jsonb_agg(jsonb_build_object('id', op.id, 'codigo', op.codigo, 'texto_es', op.texto_es, 'texto_en', op.texto_en) order by op.id)
                                  from public.opcion op where op.pregunta_id = p.id), '[]')) order by pc.orden, p.id)
          from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
          where pc.bloque_id = b.id), '[]')) order by b.orden, b.id)
      from public.bloque b where b.cuestionario_id = c.id), '[]'))
  into v
  from public.cuestionario c join public.curso cu on cu.id = c.curso_id left join public.cuestionario o on o.id = c.origen_id
  where c.id = p_id;
  if v is null then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  return v;
end $$;

create function public.admin_banco(p_busqueda text default null, p_limite integer default 50) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return coalesce((
    select jsonb_agg(x) from (
      select jsonb_build_object('id', p.id, 'codigo', p.codigo_diccionario, 'texto_es', p.texto_es, 'texto_en', p.texto_en,
                                'tipo', p.tipo, 'escala_min', p.escala_min, 'escala_max', p.escala_max,
                                'version_actual', p.version_actual, 'publicada', privado.pregunta_publicada(p.id),
                                'cuestionarios', (select count(*) from public.pregunta_cuestionario pc where pc.pregunta_id = p.id)) as x
      from public.pregunta p
      where privado.vacio(p_busqueda)
         or p.codigo_diccionario ilike '%' || p_busqueda || '%' or p.texto_es ilike '%' || p_busqueda || '%'
         or coalesce(p.texto_en, '') ilike '%' || p_busqueda || '%'
      order by p.codigo_diccionario
      limit least(greatest(coalesce(p_limite, 50), 1), 200)) t), '[]');
end $$;

create function public.admin_pregunta_versiones(p_id integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return coalesce((select jsonb_agg(jsonb_build_object('version', v.version, 'texto_es', v.texto_es, 'texto_en', v.texto_en,
                                                         'motivo', v.motivo, 'creada_en', v.creada_en) order by v.version)
                   from public.pregunta_version v where v.pregunta_id = p_id), '[]');
end $$;

-- Cursos y cuestionarios --------------------------------------------------------------------------------------

/** Duplica todos los cuestionarios de un curso en otro (que se crea si no existe), como borradores con el
 *  mismo código. Las preguntas se reutilizan: conservan su identificador. */
create function public.admin_duplicar_curso(p_origen text, p_destino text) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_origen smallint := (select id from public.curso where nombre = p_origen);
  v_destino smallint;
  v_n integer := 0;
  c record;
begin
  perform privado.exigir_admin();
  if v_origen is null then raise exception 'El curso % no existe', p_origen using errcode = 'P0002'; end if;
  if p_destino !~ '^\d{4}/\d{2}$' then raise exception 'Curso no válido (formato 2026/27)' using errcode = '22023'; end if;
  select id into v_destino from public.curso where nombre = p_destino;
  if v_destino is null then insert into public.curso (nombre) values (p_destino) returning id into v_destino; end if;
  if v_destino = v_origen then raise exception 'El curso de destino debe ser distinto' using errcode = '22023'; end if;
  for c in select id, codigo from public.cuestionario where curso_id = v_origen order by id loop
    if exists (select 1 from public.cuestionario where curso_id = v_destino and codigo = c.codigo) then
      raise exception 'El curso % ya tiene el cuestionario %', p_destino, c.codigo using errcode = 'P0001';
    end if;
    perform privado.duplicar(c.id, v_destino, c.codigo);
    v_n := v_n + 1;
  end loop;
  perform privado.registrar('curso_duplicado', jsonb_build_object('origen', p_origen, 'destino', p_destino, 'cuestionarios', v_n));
  return v_n;
end $$;

create function public.admin_cuestionario_duplicar(p_id integer, p_curso text, p_codigo text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_curso smallint := (select id from public.curso where nombre = p_curso); v_nuevo integer;
begin
  perform privado.exigir_admin();
  if v_curso is null then raise exception 'El curso % no existe', p_curso using errcode = 'P0002'; end if;
  if not exists (select 1 from public.cuestionario where id = p_id) then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if privado.vacio(p_codigo) then raise exception 'Falta el código' using errcode = '22023'; end if;
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = p_codigo) then
    raise exception 'Ya hay un cuestionario % en ese curso', p_codigo using errcode = 'P0001';
  end if;
  v_nuevo := privado.duplicar(p_id, v_curso, p_codigo);
  perform privado.registrar('cuestionario_duplicado', jsonb_build_object('origen', p_id, 'nuevo', v_nuevo, 'curso', p_curso, 'codigo', p_codigo));
  return v_nuevo;
end $$;

create function public.admin_cuestionario_crear(p_curso text, p_colectivo text, p_etapa text, p_codigo text, p_titulo text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_curso smallint := (select id from public.curso where nombre = p_curso); v_id integer;
begin
  perform privado.exigir_admin();
  if v_curso is null then raise exception 'El curso % no existe', p_curso using errcode = 'P0002'; end if;
  if privado.vacio(p_codigo) or privado.vacio(p_titulo) then raise exception 'Faltan el código o el título' using errcode = '22023'; end if;
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = p_codigo) then
    raise exception 'Ya hay un cuestionario % en ese curso', p_codigo using errcode = 'P0001';
  end if;
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, estado)
    values (v_curso, p_colectivo, case when p_colectivo = 'alumnos' then p_etapa end, p_codigo, p_titulo, 'borrador')
    returning id into v_id;
  perform privado.registrar('cuestionario_creado', jsonb_build_object('id', v_id, 'curso', p_curso, 'codigo', p_codigo));
  return v_id;
end $$;

/** Datos generales de un borrador: títulos, periodo, aparato compartido y asignaturas de la matriz. */
create function public.admin_cuestionario_guardar(p_id integer, p_datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  if p_datos ? 'titulo' and privado.vacio(p_datos ->> 'titulo') then raise exception 'El título no puede quedar vacío' using errcode = '22023'; end if;
  update public.cuestionario set
    titulo = coalesce(p_datos ->> 'titulo', titulo),
    titulo_en = case when p_datos ? 'titulo_en' then nullif(btrim(p_datos ->> 'titulo_en'), '') else titulo_en end,
    abre_en = case when p_datos ? 'abre_en' then (p_datos ->> 'abre_en')::timestamptz else abre_en end,
    cierra_en = case when p_datos ? 'cierra_en' then (p_datos ->> 'cierra_en')::timestamptz else cierra_en end,
    dispositivo_compartido = coalesce((p_datos ->> 'dispositivo_compartido')::boolean, dispositivo_compartido),
    asignaturas_matriz = case when p_datos ? 'asignaturas_matriz'
                              then (select array_agg(x) from jsonb_array_elements_text(nullif(p_datos -> 'asignaturas_matriz', 'null')) x)
                              else asignaturas_matriz end
  where id = p_id;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'cambio', 'datos'));
end $$;

create function public.admin_cuestionario_borrar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  if exists (select 1 from privado.respuesta where cuestionario_id = p_id) then
    raise exception 'Un cuestionario con respuestas no se borra' using errcode = 'P0001';
  end if;
  delete from public.cuestionario where id = p_id;
  perform privado.registrar('cuestionario_borrado', jsonb_build_object('id', p_id, 'codigo', v.codigo));
end $$;

-- Bloques -------------------------------------------------------------------------------------------------------

create function public.admin_bloque_guardar(p_cuestionario integer, p_bloque jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; v_id integer := (p_bloque ->> 'id')::integer;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_cuestionario);
  if privado.vacio(p_bloque ->> 'nombre') then raise exception 'El bloque necesita un nombre' using errcode = '22023'; end if;
  if v_id is null then
    if privado.vacio(p_bloque ->> 'codigo') or (p_bloque ->> 'codigo') !~ '^[a-z0-9_]+$' then
      raise exception 'Código de bloque no válido (minúsculas, números y guion bajo)' using errcode = '22023';
    end if;
    insert into public.bloque (cuestionario_id, codigo, nombre, nombre_en, orden, entra_en_media)
      values (p_cuestionario, p_bloque ->> 'codigo', p_bloque ->> 'nombre', nullif(btrim(p_bloque ->> 'nombre_en'), ''),
              coalesce((select max(orden) + 1 from public.bloque where cuestionario_id = p_cuestionario), 1),
              coalesce((p_bloque ->> 'entra_en_media')::boolean, true))
      returning id into v_id;
  else
    update public.bloque set nombre = p_bloque ->> 'nombre',
                             nombre_en = case when p_bloque ? 'nombre_en' then nullif(btrim(p_bloque ->> 'nombre_en'), '') else nombre_en end,
                             entra_en_media = coalesce((p_bloque ->> 'entra_en_media')::boolean, entra_en_media)
    where id = v_id and cuestionario_id = p_cuestionario;
    if not found then raise exception 'El bloque no es de este cuestionario' using errcode = 'P0002'; end if;
  end if;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_cuestionario, 'codigo', v.codigo, 'cambio', 'bloque'));
  return v_id;
end $$;

create function public.admin_bloque_borrar(p_cuestionario integer, p_bloque integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_cuestionario);
  delete from public.pregunta_cuestionario where cuestionario_id = p_cuestionario and bloque_id = p_bloque;
  delete from public.bloque where id = p_bloque and cuestionario_id = p_cuestionario;
  if not found then raise exception 'El bloque no es de este cuestionario' using errcode = 'P0002'; end if;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_cuestionario, 'codigo', v.codigo, 'cambio', 'bloque_borrado'));
end $$;

create function public.admin_bloques_ordenar(p_cuestionario integer, p_bloques integer[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  perform privado.exigir_borrador(p_cuestionario);
  if (select count(*) from public.bloque where cuestionario_id = p_cuestionario) <> cardinality(p_bloques)
     or exists (select 1 from unnest(p_bloques) b where b not in (select id from public.bloque where cuestionario_id = p_cuestionario)) then
    raise exception 'La lista de bloques no coincide con el cuestionario' using errcode = '22023';
  end if;
  update public.bloque b set orden = x.n from unnest(p_bloques) with ordinality as x(id, n) where b.id = x.id;
end $$;

-- Preguntas del cuestionario ------------------------------------------------------------------------------------

/** Pone una pregunta del banco en un bloque del borrador (o la mueve de bloque), al final del bloque. */
create function public.admin_pregunta_poner(p_cuestionario integer, p_bloque integer, p_pregunta integer, p_por_asignatura boolean default false)
returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; v_orden smallint;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_cuestionario);
  if not exists (select 1 from public.bloque where id = p_bloque and cuestionario_id = p_cuestionario) then
    raise exception 'El bloque no es de este cuestionario' using errcode = 'P0002';
  end if;
  if p_por_asignatura and v.colectivo <> 'alumnos' then
    raise exception 'Las preguntas por asignatura solo existen en alumnos' using errcode = '22023';
  end if;
  v_orden := coalesce((select max(orden) + 1 from public.pregunta_cuestionario where cuestionario_id = p_cuestionario and bloque_id = p_bloque), 1);
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden, por_asignatura, version)
    values (p_cuestionario, p_pregunta, p_bloque, v_orden, coalesce(p_por_asignatura, false),
            (select version_actual from public.pregunta where id = p_pregunta))
  on conflict (cuestionario_id, pregunta_id) do update
    set bloque_id = excluded.bloque_id, orden = excluded.orden, por_asignatura = excluded.por_asignatura;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_cuestionario, 'codigo', v.codigo, 'cambio', 'pregunta', 'pregunta', p_pregunta));
end $$;

create function public.admin_pregunta_quitar(p_cuestionario integer, p_pregunta integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_cuestionario);
  delete from public.pregunta_cuestionario where cuestionario_id = p_cuestionario and pregunta_id = p_pregunta;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_cuestionario, 'codigo', v.codigo, 'cambio', 'pregunta_quitada', 'pregunta', p_pregunta));
end $$;

create function public.admin_preguntas_ordenar(p_cuestionario integer, p_bloque integer, p_preguntas integer[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  perform privado.exigir_borrador(p_cuestionario);
  if (select count(*) from public.pregunta_cuestionario where cuestionario_id = p_cuestionario and bloque_id = p_bloque) <> cardinality(p_preguntas)
     or exists (select 1 from unnest(p_preguntas) q where q not in
                (select pregunta_id from public.pregunta_cuestionario where cuestionario_id = p_cuestionario and bloque_id = p_bloque)) then
    raise exception 'La lista de preguntas no coincide con el bloque' using errcode = '22023';
  end if;
  update public.pregunta_cuestionario pc set orden = x.n
  from unnest(p_preguntas) with ordinality as x(id, n)
  where pc.cuestionario_id = p_cuestionario and pc.pregunta_id = x.id;
end $$;

create function public.admin_pregunta_condicion(p_cuestionario integer, p_pregunta integer, p_condicion jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_cuestionario);
  perform privado.validar_condicion(p_cuestionario, nullif(p_condicion, 'null'::jsonb));
  update public.pregunta_cuestionario set condicion = nullif(p_condicion, 'null'::jsonb)
  where cuestionario_id = p_cuestionario and pregunta_id = p_pregunta;
  if not found then raise exception 'La pregunta no está en este cuestionario' using errcode = 'P0002'; end if;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_cuestionario, 'codigo', v.codigo, 'cambio', 'condicion', 'pregunta', p_pregunta));
end $$;

-- Banco de preguntas --------------------------------------------------------------------------------------------

/** Crea una pregunta en el banco. Si sustituye a otra (cambio de escala, de sentido o fusión), queda enlazada
 *  para que la Fase 3 compare con nota. Opciones: [{"codigo","texto_es","texto_en"}] para los tipos de selección. */
create function public.admin_pregunta_crear(p_datos jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_id integer;
  v_tipo public.tipo_pregunta := (p_datos ->> 'tipo')::public.tipo_pregunta;
  v_codigo text := p_datos ->> 'codigo';
  o jsonb;
begin
  perform privado.exigir_admin();
  if privado.vacio(v_codigo) or v_codigo !~ '^[a-z0-9_.]+$' then
    raise exception 'Código no válido (minúsculas, números, punto y guion bajo)' using errcode = '22023';
  end if;
  if exists (select 1 from public.pregunta where codigo_diccionario = v_codigo) then
    raise exception 'Ya existe una pregunta con el código %', v_codigo using errcode = 'P0001';
  end if;
  if privado.vacio(p_datos ->> 'texto_es') then raise exception 'La pregunta necesita su texto en español' using errcode = '22023'; end if;
  if v_tipo = 'escala' and ((p_datos ->> 'escala_min')::int, (p_datos ->> 'escala_max')::int) is distinct from (1, 6) then
    raise exception 'Las escalas nuevas van de 1 a 6 con NS/NC' using errcode = '22023';
  end if;
  if v_tipo = 'recomendacion' and ((p_datos ->> 'escala_min')::int, (p_datos ->> 'escala_max')::int) is distinct from (0, 10) then
    raise exception 'La recomendación va de 0 a 10' using errcode = '22023';
  end if;
  if (p_datos ? 'anterior') <> (p_datos ? 'cambio') then
    raise exception 'Una pregunta que sustituye a otra necesita la anterior y el tipo de cambio' using errcode = '22023';
  end if;
  insert into public.pregunta (codigo_diccionario, texto_es, texto_en, tipo, escala_min, escala_max, anterior_id, cambio_respecto_anterior)
    values (v_codigo, btrim(p_datos ->> 'texto_es'), nullif(btrim(p_datos ->> 'texto_en'), ''), v_tipo,
            case when v_tipo in ('escala', 'recomendacion') then (p_datos ->> 'escala_min')::smallint end,
            case when v_tipo in ('escala', 'recomendacion') then (p_datos ->> 'escala_max')::smallint end,
            (select id from public.pregunta where codigo_diccionario = p_datos ->> 'anterior'), p_datos ->> 'cambio')
    returning id into v_id;
  if p_datos ? 'anterior' and (select anterior_id from public.pregunta where id = v_id) is null then
    raise exception 'La pregunta anterior % no existe', p_datos ->> 'anterior' using errcode = 'P0002';
  end if;
  if v_tipo in ('seleccion_multiple', 'opcion_unica') then
    if jsonb_typeof(p_datos -> 'opciones') <> 'array' or jsonb_array_length(p_datos -> 'opciones') < 2 then
      raise exception 'Una pregunta de selección necesita al menos dos opciones' using errcode = '22023';
    end if;
    for o in select * from jsonb_array_elements(p_datos -> 'opciones') loop
      insert into public.opcion (pregunta_id, codigo, texto_es, texto_en)
        values (v_id, o ->> 'codigo', o ->> 'texto_es', nullif(btrim(o ->> 'texto_en'), ''));
    end loop;
  end if;
  update public.pregunta_version set motivo = 'Pregunta nueva' where pregunta_id = v_id and version = 1;
  perform privado.registrar('pregunta_creada', jsonb_build_object('codigo', v_codigo, 'version', 1,
                                                                    'anterior', p_datos ->> 'anterior', 'cambio', p_datos ->> 'cambio'));
  return v_id;
end $$;

/** Cambia los textos de una pregunta. Si ya se publicó alguna vez, crea una versión nueva (los cuestionarios
 *  publicados conservan la suya); si solo está en borradores, corrige la versión actual. */
create function public.admin_pregunta_textos(p_id integer, p_texto_es text, p_texto_en text, p_motivo text default null) returns integer
language plpgsql security definer set search_path = '' as $$
declare v public.pregunta; v_version smallint;
begin
  perform privado.exigir_admin();
  select * into v from public.pregunta where id = p_id;
  if not found then raise exception 'La pregunta no existe' using errcode = 'P0002'; end if;
  if privado.vacio(p_texto_es) then raise exception 'La pregunta necesita su texto en español' using errcode = '22023'; end if;
  if (btrim(p_texto_es), nullif(btrim(p_texto_en), '')) is not distinct from (v.texto_es, v.texto_en) then return v.version_actual; end if;
  if privado.pregunta_publicada(p_id) then
    if privado.vacio(p_motivo) then raise exception 'Indica por qué cambia el texto de una pregunta ya publicada' using errcode = '22023'; end if;
    v_version := v.version_actual + 1;
    insert into public.pregunta_version (pregunta_id, version, texto_es, texto_en, motivo, creada_por)
      values (p_id, v_version, btrim(p_texto_es), nullif(btrim(p_texto_en), ''), p_motivo, auth.uid());
    update public.pregunta set texto_es = btrim(p_texto_es), texto_en = nullif(btrim(p_texto_en), ''), version_actual = v_version where id = p_id;
    -- Los borradores que la usan pasan a la versión nueva; los publicados y cerrados conservan la suya.
    update public.pregunta_cuestionario pc set version = v_version
    from public.cuestionario c where c.id = pc.cuestionario_id and c.estado = 'borrador' and pc.pregunta_id = p_id;
    perform privado.registrar('pregunta_versionada', jsonb_build_object('codigo', v.codigo_diccionario, 'version', v_version, 'motivo', p_motivo));
  else
    v_version := v.version_actual;
    update public.pregunta set texto_es = btrim(p_texto_es), texto_en = nullif(btrim(p_texto_en), '') where id = p_id;
    update public.pregunta_version set texto_es = btrim(p_texto_es), texto_en = nullif(btrim(p_texto_en), '')
    where pregunta_id = p_id and version = v_version;
    perform privado.registrar('pregunta_editada', jsonb_build_object('codigo', v.codigo_diccionario, 'version', v_version));
  end if;
  return v_version;
end $$;

/** Texto en inglés de una opción (el español identifica la opción y no se cambia una vez publicada). */
create function public.admin_opcion_texto_en(p_opcion integer, p_texto_en text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  update public.opcion set texto_en = nullif(btrim(p_texto_en), '') where id = p_opcion;
  if not found then raise exception 'La opción no existe' using errcode = 'P0002'; end if;
end $$;

-- Estados ---------------------------------------------------------------------------------------------------------

/** Lo que impide publicar un borrador (lista vacía si se puede). Los enlaces se comprueban en el paso de publicación. */
create function privado.problemas_publicar(p_id integer) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; v_p jsonb; r text[] := '{}';
begin
  select * into v from public.cuestionario where id = p_id;
  if v.estado <> 'borrador' then r := array_append(r, 'Solo se publica un borrador'); end if;
  if v.abre_en is null or v.cierra_en is null then r := array_append(r, 'Falta el periodo de apertura y cierre');
  elsif v.cierra_en <= now() then r := array_append(r, 'La fecha de cierre ya ha pasado'); end if;
  if not exists (select 1 from public.pregunta_cuestionario where cuestionario_id = p_id) then r := array_append(r, 'No tiene preguntas'); end if;
  if exists (select 1 from public.bloque b where b.cuestionario_id = p_id
             and not exists (select 1 from public.pregunta_cuestionario pc where pc.bloque_id = b.id)) then
    r := array_append(r, 'Hay bloques sin preguntas');
  end if;
  v_p := privado.paridad(p_id);
  if 'en' = any(v.idiomas_cargados) and (v_p ->> 'en')::int < (v_p ->> 'total')::int then
    r := array_append(r, format('Faltan textos en inglés (%s de %s)', v_p ->> 'en', v_p ->> 'total'));
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
             where pc.cuestionario_id = p_id and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6)
               and v.colectivo <> 'alumnos') then
    r := array_append(r, 'Hay escalas distintas de 1 a 6');
  end if;
  return r;
end $$;

create function public.admin_cuestionario_publicar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; v_problemas text[];
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_id for update;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  v_problemas := privado.problemas_publicar(p_id);
  if cardinality(v_problemas) > 0 then
    raise exception 'No se puede publicar: %', array_to_string(v_problemas, '; ') using errcode = 'P0001';
  end if;
  -- Se fija la versión de texto de cada pregunta tal como se publica.
  update public.pregunta_cuestionario pc set version = p.version_actual
  from public.pregunta p where p.id = pc.pregunta_id and pc.cuestionario_id = p_id;
  update public.cuestionario set estado = 'publicada' where id = p_id;
  perform privado.registrar('cuestionario_publicado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'abre_en', v.abre_en, 'cierra_en', v.cierra_en));
end $$;

create function public.admin_cuestionario_cerrar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_id for update;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v.estado <> 'publicada' then raise exception 'Solo se cierra una encuesta publicada' using errcode = 'P0001'; end if;
  update public.cuestionario set estado = 'cerrada' where id = p_id;
  perform privado.registrar('cuestionario_cerrado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'modo', 'manual',
                                                                       'respuestas', (select count(*) from privado.respuesta where cuestionario_id = p_id)));
end $$;

create function public.admin_problemas_publicar(p_id integer) returns text[]
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.problemas_publicar(p_id);
end $$;

-- Permisos ------------------------------------------------------------------------------------------------------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'admin\_%' escape '\' and p.proname in (
             'admin_encuestas', 'admin_cuestionario', 'admin_banco', 'admin_pregunta_versiones', 'admin_duplicar_curso',
             'admin_cuestionario_duplicar', 'admin_cuestionario_crear', 'admin_cuestionario_guardar', 'admin_cuestionario_borrar',
             'admin_bloque_guardar', 'admin_bloque_borrar', 'admin_bloques_ordenar', 'admin_pregunta_poner', 'admin_pregunta_quitar',
             'admin_preguntas_ordenar', 'admin_pregunta_condicion', 'admin_pregunta_crear', 'admin_pregunta_textos',
             'admin_opcion_texto_en', 'admin_cuestionario_publicar', 'admin_cuestionario_cerrar', 'admin_problemas_publicar') loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
