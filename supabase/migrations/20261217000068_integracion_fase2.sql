-- Integración de la rama fase2 sobre main (fase1-v1.0), 17/12/2026.
--
-- Las migraciones 52 a 67 (fase2) vuelven a crear funciones que main cambió después de que fase2 saliera (28/10/2026).
-- Aquí se crean otra vez partiendo de la versión final de main y añadiendo solo lo que cambió fase2, para que no se
-- pierda nada de ninguna de las dos. Cada bloque dice de dónde sale.

-- Paso 1 -------------------------------------------------------------------------------------------------------------
-- resolver: versión de main (migración 47: enlace sin sesión, recomendación solo para Dirección y administración) más
-- lo de fase2 (migración 56): solo cuestionarios cerrados, filtro por cuestionario en los tres colectivos, sin él solo
-- encuestas de satisfacción, y en las que no lo son nada por asignatura ni por docente.
CREATE OR REPLACE FUNCTION privado.resolver(p_filtro jsonb, p_dims text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil     public.usuario_perfil := privado.exigir_o_enlace();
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
    if k not in ('curso', 'colectivo', 'referencia', 'cuestionario') and not k = any(v_particion)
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
      raise exception 'La referencia del Colegio es solo el total de familias, sin filtros ni repartos';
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
    -- Sin cuestionario concreto, solo las encuestas de satisfacción (las de las vistas de la Fase 1).
    and (not v_filtro ? 'cuestionario' or c.codigo = v_filtro ->> 'cuestionario')
    and (v_filtro ? 'cuestionario' or c.tipo = 'satisfaccion')
    and (v_col <> 'alumnos' or not v_filtro ? 'etapas'
         or c.etapa = any(array(select jsonb_array_elements_text(v_filtro -> 'etapas'))));
  if cardinality(v_cuest) = 0 then
    raise exception 'No hay datos para este filtro' using errcode = 'P0002';
  end if;
  -- Encuestas que no son de satisfacción: las preguntas por asignatura solo se ven agregadas, nunca por asignatura
  -- ni por docente (los informes con nombre salen solo de las de satisfacción).
  if exists (select 1 from public.cuestionario c where c.id = any(v_cuest) and c.tipo <> 'satisfaccion')
     and (v_filtro ? 'asignatura' or 'asignatura' = any(coalesce(p_dims, '{}')) or 'docente_atribuido' = any(coalesce(p_dims, '{}'))) then
    raise exception 'En las encuestas que no son de satisfacción, las preguntas por asignatura solo se ven agregadas' using errcode = '42501';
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
  -- 4. La comparación por recomendación es solo de Dirección y administración (§7).
  if ('recomienda' = any(v_dims) or v_fijos ? 'recomienda') and coalesce(v_perfil.rol::text, '') not in ('direccion', 'administrador') then
    raise exception 'La comparación por recomendación es solo de Dirección y administración' using errcode = '42501';
  end if;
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

-- celdas: versión de main (migración 46: supresión conjunta, «familia» interna) más lo de fase2 (migraciones 53 y 56):
-- solo cuestionarios cerrados y opción única como la selección.
create or replace function privado.celdas(p_cuest integer[], p_dims text[], p_metrica jsonb)
returns table (k1 text, k2 text, agg1 boolean, agg2 boolean, n integer, datos jsonb)
language plpgsql stable security definer set search_path = '' as $$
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
  v_fam       boolean := v_tipo = 'familia';
  v_pz        text;
  v_pre       text := '';
begin
  -- Familia (uso interno de privado.celdas_suprimidas, nunca desde fuera): las preguntas de escala, o los bloques,
  -- como una dimensión más («pieza»), con los mismos filtros que la métrica que se pide.
  if v_fam then
    v_pz := case p_metrica ->> 'nivel' when 'bloque' then 'b.codigo' else 'p.codigo_diccionario' end;
    v_pre := v_pz || ', ';
    v_dep_met := coalesce((p_metrica ->> 'departamental')::boolean, false);
    v_ei_met := coalesce((p_metrica ->> 'equipo')::boolean, false);
  else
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
    if (v_tipo = 'seleccion') <> (v_pregunta.tipo in ('seleccion_multiple', 'opcion_unica')) then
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
      when 'familia'       then ' and p.tipo = ''escala''' || case when v_ei_met then ' and b.codigo = ''equipo_individualizacion''' else '' end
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

    v_n := case when v_tipo in ('pregunta', 'recomendacion') or v_pz = 'p.codigo_diccionario' then 'count(i.valor)'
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

    if v_fam then
      v_datos := format('jsonb_build_object(''pieza'', %s)', v_pz);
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
        when 0 then coalesce('group by ' || v_pz, '')
        when 1 then format('group by grouping sets ((%2$s%1$s), (%3$s))', e[1], v_pre, coalesce(v_pz, ''))
        else format('group by grouping sets ((%3$s%1$s, %2$s), (%3$s%1$s), (%3$s%2$s), (%4$s))', e[1], e[2], v_pre, coalesce(v_pz, ''))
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
      case when v_po is null then format('group by %s%s', v_pre, e[v_pe])
           else format('group by grouping sets ((%3$s%1$s, %2$s), (%3$s%1$s))', e[v_pe], e[v_po], v_pre) end)
    || ' union all ' ||
    format(
      'select %s, %s, %s, %s, (%s)::integer, %s from %s where %s %s',
      case when v_pe = 1 then 'null::text' else coalesce(e[1], 'null::text') end,
      case when v_pe = 2 then 'null::text' else coalesce(e[2], 'null::text') end,
      case when v_pe = 1 then 'true' when e[1] is null then 'true' else format('grouping(%s) = 1', e[1]) end,
      case when v_pe = 2 then 'true' when e[2] is null then 'true' else format('grouping(%s) = 1', e[2]) end,
      v_n, v_datos, v_from, v_where,
      case when v_po is null then coalesce('group by ' || v_pz, '')
           else format('group by grouping sets ((%2$s%1$s), (%3$s))', e[v_po], v_pre, coalesce(v_pz, '')) end);
  end if;

  return query execute format('select * from (%s) t order by 1 nulls first, 2 nulls first', v_sql)
  using p_cuest, v_cod, v_pregunta.id, v_tramos, v_deps, v_grupo, v_asig_id;
end $$;

-- Paso 2 -------------------------------------------------------------------------------------------------------------

-- clases: main (47) + fase2 (56): solo encuestas de satisfacción cerradas.
CREATE OR REPLACE FUNCTION privado.clases(p_curso smallint, p_docentes integer[], p_metrica jsonb, p_etapa text DEFAULT NULL::text)
 RETURNS TABLE(docente_id integer, cuestionario text, etapa text, grupo text, asignatura text, tipo text, docentes_clase integer, motivo text, n integer, datos jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_c        record;
  v_minimo   integer := privado.minimo();
  v_vis      integer[];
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
    where c.curso_id = p_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos' and (p_etapa is null or c.etapa = p_etapa)
      and (exists (select 1 from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
                   where ad.curso_id = p_curso and ad.docente_id = any(p_docentes) and g.etapa = c.etapa
                     and exists (select 1 from privado.respuesta r where r.cuestionario_id = c.id and r.grupo_id = g.id))
           or exists (select 1 from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
                      where r.cuestionario_id = c.id and rd.docente_id = any(p_docentes)))
    order by c.id
  loop
    select array_agg(x.k1), array_agg(x.k2), array_agg(x.agg1), array_agg(x.agg2), array_agg(x.n), array_agg(x.datos), array_agg(x.motivo)
      into a_k1, a_k2, a_g1, a_g2, a_n, a_d, v_mot
    from privado.celdas_suprimidas(array[v_c.id], array['grupo', 'asignatura'], p_metrica) x;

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

      select array_agg(y.k1), array_agg(y.agg1), array_agg(y.n), array_agg(y.datos), array_agg(y.motivo)
        into b_k1, b_g1, b_n, b_d, b_mot
      from privado.celdas_suprimidas(array[v_c.id], array['docente_atribuido'],
             p_metrica || jsonb_build_object('grupo_id', v_gid, 'asignatura_id', v_aid)) y;
      continue when b_n is null;
      -- Cada docente nombrado recibe su subconjunto. Un titular al que no nombró nadie (por
      -- ejemplo, de baja) no recibe nada de esta clase.
      -- Docentes de la clase que se pueden nombrar: los titulares y los nombrados por al menos el mínimo de alumnos.
      v_vis := array(select x from unnest(v_todos) x
                     where x = any(v_doc) or (select count(distinct r.id) from privado.respuesta_docente rd
                                              join privado.respuesta r on r.id = rd.respuesta_id
                                              where r.cuestionario_id = v_c.id and r.grupo_id = v_gid and rd.asignatura_id = v_aid
                                                and rd.docente_id = x) >= v_minimo);
      foreach v_d in array v_vis loop
        continue when not v_d = any(p_docentes);
        j := null;
        for k in 1 .. cardinality(b_n) loop
          if not b_g1[k] and b_k1[k] = v_d::text then j := k; end if;
        end loop;
        continue when j is null;
        return query select v_d, v_c.codigo, v_c.etapa, a_k1[i], a_k2[i], 'atribuida'::text, cardinality(v_vis),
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
      select array_agg(y.k1), array_agg(y.agg1), array_agg(y.n), array_agg(y.datos), array_agg(y.motivo)
        into b_k1, b_g1, b_n, b_d, b_mot
      from privado.celdas_suprimidas(array[v_c.id], array['docente_atribuido'],
             p_metrica || jsonb_build_object('asignatura_id', v_a.asignatura_id)) y;
      continue when b_n is null;
      for j in 1 .. cardinality(b_n) loop
        continue when b_g1[j];
        continue when b_k1[j] = '(sin dato)';
        continue when not b_k1[j]::integer = any(p_docentes);
        continue when (select count(distinct rd2.respuesta_id) from privado.respuesta_docente rd2
                         join privado.respuesta r2 on r2.id = rd2.respuesta_id
                        where r2.cuestionario_id = v_c.id and rd2.asignatura_id = v_a.asignatura_id
                          and rd2.docente_id = b_k1[j]::integer) < v_minimo;
        return query select b_k1[j]::integer, v_c.codigo, v_c.etapa, null::text, v_a.nombre, 'atribuida'::text,
                            (select count(*)::integer from (
                               select rd2.docente_id from privado.respuesta_docente rd2
                               join privado.respuesta r2 on r2.id = rd2.respuesta_id
                              where r2.cuestionario_id = v_c.id and rd2.asignatura_id = v_a.asignatura_id
                              group by rd2.docente_id having count(distinct r2.id) >= v_minimo) z),
                            case when v_mot_t is not null then coalesce(b_mot[j], 'complementaria') else b_mot[j] end,
                            b_n[j], b_d[j];
      end loop;
    end loop;
  end loop;
end $function$;

-- listar_profesores: main (47) + fase2 (59): departamento y situación del curso. Las encuestas que cuentan las filtra atribucion_visible.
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
             'departamento', dep.nombre, 'situacion', privado.situacion_docente(pr.id, (select id from public.curso where nombre = p_curso)))
           order by pr.apellidos, pr.nombre)
    from public.persona_responsable pr
    left join public.departamento dep on dep.id = privado.departamento_docente(pr.id, (select id from public.curso where nombre = p_curso))
    where exists (
        select 1 from public.asignacion_docente ad
        join public.curso cu on cu.id = ad.curso_id
        join public.grupo g on g.id = ad.grupo_id
        where ad.docente_id = pr.id and cu.nombre = p_curso
          and (v_perfil.rol <> 'coordinacion' or g.etapa = v_perfil.etapa))
      or privado.atribucion_visible(pr.id, (select id from public.curso where nombre = p_curso),
                                    case when v_perfil.rol = 'coordinacion' then v_perfil.etapa end)
  ), '[]');
end $function$;

-- media_alumnos_departamentos: main (30) + fase2 (59): departamento del curso.
create or replace function privado.media_alumnos_departamentos(p_curso text, p_departamentos text[])
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_curso      smallint;
  v_docs       integer[];
  v_f          record;
  v_suma       numeric := 0;
  v_nval       integer := 0;
  v_visibles   integer := 0;
  v_excluidas  integer := 0;
  v_compartidas integer := 0;
  v_menos5     integer := 0;
begin
  select id into v_curso from public.curso where nombre = p_curso;

  select array_agg(distinct pr.id) into v_docs
  from public.persona_responsable pr
  join public.departamento d on d.id = privado.departamento_docente(pr.id, v_curso)
  where d.curso_id = v_curso and d.nombre = any(p_departamentos)
    and (exists (select 1 from public.asignacion_docente ad where ad.docente_id = pr.id and ad.curso_id = v_curso)
         or exists (select 1 from privado.respuesta_docente rd where rd.docente_id = pr.id));

  if v_docs is null then
    return jsonb_build_object('profesores', 0,
      'global', jsonb_build_object('suprimido', true, 'motivo', 'sin_asignacion'), 'combinaciones_excluidas', 0);
  end if;

  for v_f in select * from privado.clases(v_curso, v_docs, '{"tipo": "bloque", "codigo": "profesorado"}') loop
    if v_f.tipo = 'compartida' then
      v_compartidas := v_compartidas + 1;
    elsif v_f.motivo is null then
      v_visibles := v_visibles + 1;
      if v_f.n < 5 then v_menos5 := v_menos5 + 1; end if;
      v_nval := v_nval + (v_f.datos ->> 'n_valoraciones')::integer;
      v_suma := v_suma + (v_f.datos ->> 'media')::numeric * (v_f.datos ->> 'n_valoraciones')::integer;
    else
      v_excluidas := v_excluidas + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'profesores', cardinality(v_docs),
    'global', case
                   -- Ninguna clase propia: no es una supresión por anonimato, sino que todas son compartidas.
                   when v_visibles = 0 and v_excluidas = 0 and v_compartidas > 0
                     then jsonb_build_object('suprimido', true, 'motivo', 'solo_compartidas')
                   when v_visibles = 0 then jsonb_build_object('suprimido', true, 'motivo', 'sin_combinaciones_visibles')
                   else jsonb_build_object('suprimido', false, 'combinaciones', v_visibles, 'n_valoraciones', v_nval,
                                           'media', v_suma / nullif(v_nval, 0))
                        || case when v_menos5 > 0 then jsonb_build_object('menos_de_5', v_menos5) else '{}'::jsonb end end,
    'combinaciones_excluidas', v_excluidas);
end $$;

-- informe_profesor: la de main (30, con versión). fase2 creaba otra de 3 parámetros (abajo se elimina); su filtro de satisfacción va en privado.informe_profesor.
create or replace function public.informe_profesor(p_curso text, p_docente integer, p_lote boolean default false, p_version text default 'completa')
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_perfil  public.usuario_perfil := permisos.exigir();
  v_curso   smallint;
  v_etapa   text;
  v_previo  text := current_setting('encuestas.version_docente', true);
  v_informe jsonb;
begin
  if p_version is null or p_version not in ('completa', 'docente') then
    raise exception 'Versión del informe no válida' using errcode = '22023';
  end if;
  -- Permisos y etapa de la coordinación: los mismos que la vista.
  select id into v_curso from public.curso where nombre = p_curso;
  v_etapa := privado.etapa_para_docente(v_perfil, v_curso, p_docente);

  if p_version = 'docente' then
    perform set_config('encuestas.version_docente', 'on', true);
  end if;
  v_informe := privado.informe_profesor(v_curso, p_docente, v_etapa);
  perform set_config('encuestas.version_docente', coalesce(v_previo, ''), true);

  perform privado.registrar('informe_profesor', jsonb_build_object('curso', p_curso, 'docente', p_docente, 'lote', p_lote,
    'version', v_informe ->> 'version'));
  return v_informe;
end $$;

-- resultados_profesor: la de main (47); el cálculo y los filtros de fase2 van en privado.resultados_profesor.
create or replace function public.resultados_profesor(p_curso text, p_docente integer, p_metrica jsonb default '{"tipo": "bloque", "codigo": "profesorado"}')
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_perfil  public.usuario_perfil := permisos.exigir();
  v_curso   smallint := (select id from public.curso where nombre = p_curso);
  v_etapa   text;
  v_r       jsonb;
begin
  perform privado.exigir_metrica_publica(p_metrica);
  if not (p_metrica = '{"tipo": "bloque", "codigo": "profesorado"}'::jsonb
          or (p_metrica ->> 'tipo' = 'pregunta' and exists (
                select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
                join public.bloque b on b.id = pc.bloque_id join public.cuestionario c on c.id = pc.cuestionario_id
                where c.curso_id = v_curso and b.codigo = 'profesorado' and p.codigo_diccionario = p_metrica ->> 'codigo'))) then
    raise exception 'Solo el bloque del profesorado y sus preguntas' using errcode = '22023';
  end if;
  v_etapa := privado.etapa_para_docente(v_perfil, v_curso, p_docente);
  if not privado.ve_menos_de_5() and p_metrica ->> 'tipo' = 'pregunta' then
    select x -> 'resultado' into v_r
    from jsonb_array_elements(privado.informe_profesor(v_curso, p_docente, v_etapa) -> 'preguntas') x
    where x ->> 'codigo' = p_metrica ->> 'codigo';
    if v_r is not null then return v_r; end if;
  end if;
  return privado.resultados_profesor(v_curso, p_docente, p_metrica, v_etapa);
end $$;

-- Funciones de main posteriores a la salida de fase2: solo encuestas cerradas (y de satisfacción en todo lo que lleva nombre de persona).
CREATE OR REPLACE FUNCTION privado.informe_profesor(p_curso smallint, p_docente integer, p_etapa text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_bloque     jsonb := privado.resultados_profesor(p_curso, p_docente, '{"tipo": "bloque", "codigo": "profesorado"}', p_etapa);
  v_cuest      text[] := array(select distinct x -> 'clave' ->> 'cuestionario' from jsonb_array_elements(v_bloque -> 'celdas') x);
  v_preguntas  jsonb := '[]';
  v_p          record;
begin
  for v_p in
    select p.codigo_diccionario, p.texto_es, min(pc.orden) as orden
    from public.pregunta_cuestionario pc
    join public.bloque b on b.id = pc.bloque_id
    join public.pregunta p on p.id = pc.pregunta_id
    join public.cuestionario c on c.id = pc.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
    where c.curso_id = p_curso and b.codigo = 'profesorado' and c.codigo = any(v_cuest)
    group by p.codigo_diccionario, p.texto_es
    order by min(pc.orden), p.codigo_diccionario
  loop
    v_preguntas := v_preguntas || jsonb_build_object(
      'codigo', v_p.codigo_diccionario,
      'texto', v_p.texto_es,
      'resultado', privado.resultados_profesor(p_curso, p_docente,
                     jsonb_build_object('tipo', 'pregunta', 'codigo', v_p.codigo_diccionario), p_etapa));
  end loop;
  if not privado.ve_menos_de_5() then
    v_preguntas := privado.complementaria_por_clase(v_bloque, v_preguntas);
  end if;
  return v_bloque || jsonb_build_object('preguntas', v_preguntas,
    'version', case when privado.ve_menos_de_5() then 'completa' else 'docente' end);
end $function$;
CREATE OR REPLACE FUNCTION privado.resultados_profesor(p_curso smallint, p_docente integer, p_metrica jsonb, p_etapa text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_docente    public.persona_responsable;
  v_f          record;
  v_celdas     jsonb := '[]';
  v_suma       numeric := 0;
  v_nval       integer := 0;
  v_nper       integer := 0;
  v_visibles   integer := 0;
  v_excluidas  integer := 0;
  v_compartidas integer := 0;
  v_menos5     integer := 0;
  v_etapas     text[] := '{}';
  v_comp       jsonb := '{}';
  v_e          text;
  v_cmp        jsonb;
  v_completa   boolean := privado.ve_menos_de_5();
  v_global_doc jsonb;
  v_previo     text;
begin
  select * into v_docente from public.persona_responsable where id = p_docente;

  for v_f in select * from privado.clases(p_curso, array[p_docente], p_metrica, p_etapa) loop
    v_celdas := v_celdas || (privado.fila(
      jsonb_build_object('cuestionario', v_f.cuestionario, 'grupo', v_f.grupo, 'asignatura', v_f.asignatura),
      v_f.motivo, v_f.n, v_f.datos)
      || jsonb_build_object('etapa', v_f.etapa, 'tipo', v_f.tipo, 'docentes_clase', v_f.docentes_clase));

    if v_f.tipo = 'compartida' then
      v_compartidas := v_compartidas + 1;
    elsif v_f.motivo is null then
      v_visibles := v_visibles + 1;
      if v_f.n < 5 then v_menos5 := v_menos5 + 1; end if;
      v_nper := v_nper + coalesce((v_f.datos ->> 'n_personas')::integer, v_f.n);
      v_nval := v_nval + coalesce((v_f.datos ->> 'n_valoraciones')::integer, 0);
      v_suma := v_suma + coalesce((v_f.datos ->> 'media')::numeric * (v_f.datos ->> 'n_valoraciones')::integer, 0);
    else
      v_excluidas := v_excluidas + 1;
    end if;
    -- Referencia de todas las etapas en que tiene clases con esta métrica, también si en una todas quedan ocultas:
    -- es la media de todo el profesorado de la etapa y no depende del docente.
    if not v_f.etapa = any(v_etapas) then
      v_etapas := v_etapas || v_f.etapa;
    end if;
  end loop;

  foreach v_e in array v_etapas loop
    select privado.fila(jsonb_build_object('etapa', v_e), privado.motivo_minimo(x.n), x.n, x.datos)
      into v_cmp
    from privado.celdas(
      array(select c.id from public.cuestionario c where c.curso_id = p_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos' and c.etapa = v_e),
      '{}', p_metrica) x;
    v_comp := v_comp || jsonb_build_object(v_e, v_cmp);
  end loop;
  select privado.fila('{}', privado.motivo_minimo(x.n), x.n, x.datos)
    into v_cmp
  from privado.celdas(
    array(select c.id from public.cuestionario c where c.curso_id = p_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos'),
    '{}', p_metrica) x;
  -- 2. Fuera de la versión completa, el Colegio no sale si la métrica está en dos etapas (Colegio menos la propia daría
  -- la otra). Con una sola, el Colegio es la propia etapa.
  if v_completa or (select count(distinct c.etapa) from public.cuestionario c
                    join public.pregunta_cuestionario pc on pc.cuestionario_id = c.id
                    join public.pregunta p on p.id = pc.pregunta_id join public.bloque b on b.id = pc.bloque_id
                    where c.curso_id = p_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos'
                      and case p_metrica ->> 'tipo' when 'pregunta' then p.codigo_diccionario = p_metrica ->> 'codigo'
                                                    when 'bloque' then b.codigo = p_metrica ->> 'codigo' else true end) <> 2 then
    v_comp := v_comp || jsonb_build_object('colegio', v_cmp);
  end if;
  -- 2. Fuera de la versión completa, de la comparación solo la media.
  if not v_completa then
    select coalesce(jsonb_object_agg(k, (select jsonb_object_agg(e.key, e.value) from jsonb_each(v) e
                                        where e.key in ('clave', 'suprimido', 'motivo', 'media'))), '{}')
      into v_comp from jsonb_each(v_comp) x(k, v);
  end if;

  if v_completa then
    v_previo := current_setting('encuestas.version_docente', true);
    perform set_config('encuestas.version_docente', 'on', true);
    v_global_doc := privado.resultados_profesor(p_curso, p_docente, p_metrica, p_etapa) -> 'global';
    perform set_config('encuestas.version_docente', coalesce(v_previo, ''), true);
  end if;

  return jsonb_build_object(
    'docente', jsonb_build_object('id', v_docente.id, 'nombre', v_docente.nombre, 'apellidos', v_docente.apellidos,
                                  'situacion', privado.situacion_docente(v_docente.id, p_curso)),
    'metrica', p_metrica,
    'celdas', v_celdas,
    'global', case when v_visibles = 0
      then jsonb_build_object('suprimido', true, 'motivo', 'sin_combinaciones_visibles')
      else jsonb_build_object('suprimido', false,
             'combinaciones', v_visibles,
             'n_personas_por_asignatura', v_nper,
             'n_valoraciones', v_nval,
             'media', case when v_nval > 0 then v_suma / v_nval end)
           || case when v_menos5 > 0 then jsonb_build_object('menos_de_5', v_menos5) else '{}'::jsonb end
    end,
    'combinaciones_excluidas', v_excluidas,
    'compartidas', v_compartidas,
    'comparacion', v_comp
  ) || case when v_completa then jsonb_build_object('global_docente', v_global_doc) else '{}'::jsonb end;
end $function$;
CREATE OR REPLACE FUNCTION privado.informe_tutoria(p_curso text, p_grupo integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_curso  smallint := (select id from public.curso where nombre = p_curso);
  v_g      public.grupo;
  v_tutor  public.persona_responsable;
  v_cuest  text;
  v_preg   jsonb := '[]';
  v_ref    jsonb := '[]';
  v_col    text;
  p        record;
begin
  select * into v_g from public.grupo where id = p_grupo and curso_id = v_curso;
  if v_g.id is null then
    raise exception 'Grupo no encontrado' using errcode = 'P0002';
  end if;
  select pr.* into v_tutor from public.tutoria t join public.persona_responsable pr on pr.id = t.persona_id
  where t.curso_id = v_curso and t.grupo_id = p_grupo;
  v_cuest := privado.cuestionario_grupo(p_grupo);

  if v_cuest is not null then
    for p in
      select q.codigo_diccionario, q.texto_es
      from public.tutoria_pregunta tp join public.pregunta q on q.id = tp.pregunta_id
      where tp.curso_id = v_curso and tp.ambito = 'grupo'
        and exists (select 1 from public.pregunta_cuestionario pc join public.cuestionario c on c.id = pc.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
                    where pc.pregunta_id = tp.pregunta_id and c.curso_id = v_curso and c.codigo = v_cuest)
      order by tp.orden, q.codigo_diccionario
    loop
      v_preg := v_preg || jsonb_build_object('codigo', p.codigo_diccionario, 'texto', p.texto_es,
        'grupo', public.resultados(jsonb_build_object('curso', p_curso, 'colectivo', 'alumnos', 'cuestionario', v_cuest, 'grupo', v_g.nombre),
                                   jsonb_build_object('tipo', 'pregunta', 'codigo', p.codigo_diccionario)) -> 'total',
        'etapa', public.resultados(jsonb_build_object('curso', p_curso, 'colectivo', 'alumnos', 'etapa', v_g.etapa),
                                   jsonb_build_object('tipo', 'pregunta', 'codigo', p.codigo_diccionario)) -> 'total');
    end loop;
  end if;

  for p in
    select q.id, q.codigo_diccionario, q.texto_es
    from public.tutoria_pregunta tp join public.pregunta q on q.id = tp.pregunta_id
    where tp.curso_id = v_curso and tp.ambito = 'colegio'
    order by tp.orden, q.codigo_diccionario
  loop
    v_col := privado.colectivo_pregunta(v_curso, p.id);
    continue when v_col is null or v_col = 'alumnos';
    v_ref := v_ref || jsonb_build_object('codigo', p.codigo_diccionario, 'texto', p.texto_es, 'colectivo', v_col,
      'total', public.resultados(jsonb_build_object('curso', p_curso, 'colectivo', v_col),
                                 jsonb_build_object('tipo', 'pregunta', 'codigo', p.codigo_diccionario)) -> 'total');
  end loop;

  return jsonb_build_object(
    'grupo', jsonb_build_object('id', v_g.id, 'nombre', v_g.nombre, 'etapa', v_g.etapa, 'cuestionario', v_cuest),
    'tutor', case when v_tutor.id is not null
                  then jsonb_build_object('id', v_tutor.id, 'nombre', v_tutor.nombre, 'apellidos', v_tutor.apellidos) end,
    'preguntas', v_preg,
    'colegio', v_ref,
    'version', case when privado.ve_menos_de_5() then 'completa' else 'tutor' end);
end $function$;
CREATE OR REPLACE FUNCTION privado.informe_servicio(p_curso text, p_servicio integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_curso  smallint := (select id from public.curso where nombre = p_curso);
  v_s      public.servicio;
  v_resp   public.persona_responsable;
  v_cols   jsonb := '[]';
  v_preg   jsonb;
  v_r      jsonb;
  v_ref    jsonb;
  v_col    text;
  p        record;
begin
  select * into v_s from public.servicio where id = p_servicio and curso_id = v_curso;
  if v_s.id is null then
    raise exception 'Servicio no encontrado' using errcode = 'P0002';
  end if;
  select pr.* into v_resp from public.responsable_servicio rs join public.persona_responsable pr on pr.id = rs.persona_id
  where rs.servicio_id = p_servicio;

  foreach v_col in array array['alumnos', 'familias', 'personal'] loop
    v_preg := '[]';
    for p in
      select q.codigo_diccionario, q.texto_es, sp.principal
      from public.servicio_pregunta sp join public.pregunta q on q.id = sp.pregunta_id
      where sp.servicio_id = p_servicio
        and exists (select 1 from public.pregunta_cuestionario pc join public.cuestionario c on c.id = pc.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
                    where pc.pregunta_id = q.id and c.curso_id = v_curso and c.colectivo = v_col)
      order by sp.principal desc, sp.orden, q.codigo_diccionario
    loop
      v_r := public.resultados(jsonb_build_object('curso', p_curso, 'colectivo', v_col),
                               jsonb_build_object('tipo', 'pregunta', 'codigo', p.codigo_diccionario),
                               case when v_col = 'personal' then '{}'::text[] else '{etapa}'::text[] end);
      v_preg := v_preg || jsonb_build_object('codigo', p.codigo_diccionario, 'texto', p.texto_es, 'principal', p.principal,
        'total', v_r -> 'total',
        -- Las respuestas sin etapa no son una parte que se enseñe (§5 punto 6): cuentan en el total y en la supresión.
        'etapas', coalesce((select jsonb_agg(x order by array_position(array['infantil', 'primaria', 'pai', 'bachillerato'], x -> 'clave' ->> 'etapa'))
                            from jsonb_array_elements(v_r -> 'partes') x where x -> 'clave' ->> 'etapa' <> '(sin dato)'), '[]'));
    end loop;
    continue when jsonb_array_length(v_preg) = 0;
    v_ref := null;
    if exists (select 1 from public.bloque b join public.cuestionario c on c.id = b.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
               where c.curso_id = v_curso and c.colectivo = v_col and b.codigo = 'servicios') then
      v_ref := public.resultados(jsonb_build_object('curso', p_curso, 'colectivo', v_col), '{"tipo": "bloque", "codigo": "servicios"}') -> 'total';
    end if;
    v_cols := v_cols || jsonb_build_object('colectivo', v_col, 'preguntas', v_preg, 'servicios', v_ref);
  end loop;

  return jsonb_build_object(
    'servicio', jsonb_build_object('id', v_s.id, 'codigo', v_s.codigo, 'nombre', v_s.nombre),
    'responsable', case when v_resp.id is not null
                        then jsonb_build_object('id', v_resp.id, 'nombre', v_resp.nombre, 'apellidos', v_resp.apellidos) end,
    'colectivos', v_cols,
    'version', case when privado.ve_menos_de_5() then 'completa' else 'responsable' end);
end $function$;
CREATE OR REPLACE FUNCTION privado.atribucion_visible(p_docente integer, p_curso smallint, p_etapa text, p_cuest text DEFAULT NULL::text, p_asig text DEFAULT NULL::text, p_grupo text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from privado.respuesta_docente rd
    join privado.respuesta r on r.id = rd.respuesta_id
    join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
    join public.asignatura a on a.id = rd.asignatura_id
    left join public.grupo g on g.id = r.grupo_id
    where rd.docente_id = p_docente and c.curso_id = p_curso
      and (p_etapa is null or c.etapa = p_etapa)
      and (p_cuest is null or c.codigo = p_cuest)
      and (p_asig is null or a.nombre = p_asig)
      and (p_grupo is null or g.nombre = p_grupo)
    group by c.id, rd.asignatura_id,
             case when exists (select 1 from public.asignacion_docente ad join public.grupo g2 on g2.id = ad.grupo_id
                               where ad.curso_id = p_curso and ad.asignatura_id = rd.asignatura_id and g2.etapa = c.etapa)
                  then r.grupo_id end
    having count(distinct r.id) >= privado.minimo());
$function$;
CREATE OR REPLACE FUNCTION privado.tiene_informe(p_curso smallint, p_docente integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.asignacion_docente ad
    join public.grupo g on g.id = ad.grupo_id
    join privado.respuesta r on r.grupo_id = g.id
    join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos' and c.etapa = g.etapa
    where ad.curso_id = p_curso and ad.docente_id = p_docente)
  or exists (
    select 1 from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
    join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
    where c.curso_id = p_curso and rd.docente_id = p_docente);
$function$;
CREATE OR REPLACE FUNCTION public.listar_servicios(p_curso text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_curso  smallint := (select id from public.curso where nombre = p_curso);
begin
  if not permisos.ve_todo() then
    raise exception 'Sin acceso a los informes de servicios' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'codigo', s.codigo, 'nombre', s.nombre,
             'colectivos', (select coalesce(jsonb_agg(distinct c.colectivo), '[]')
                            from public.servicio_pregunta sp join public.pregunta_cuestionario pc on pc.pregunta_id = sp.pregunta_id
                            join public.cuestionario c on c.id = pc.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
                            where sp.servicio_id = s.id and c.curso_id = v_curso),
             'responsable', case when pr.id is not null then jsonb_strip_nulls(jsonb_build_object('id', pr.id, 'nombre', pr.nombre,
               'apellidos', pr.apellidos, 'correo', case when v_perfil.rol = 'administrador' then pr.correo end)) end)
           order by s.orden, s.nombre)
    from public.servicio s
    left join public.responsable_servicio rs on rs.servicio_id = s.id
    left join public.persona_responsable pr on pr.id = rs.persona_id
    where s.curso_id = v_curso
  ), '[]');
end $function$;
CREATE OR REPLACE FUNCTION public.profesores_de_clase(p_curso text, p_filtro jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_cuest  text := p_filtro ->> 'cuestionario';
  v_asig   text := p_filtro ->> 'asignatura';
  v_grupo  text := p_filtro ->> 'grupo';
begin
  if v_cuest is null or v_asig is null then
    raise exception 'Faltan el cuestionario y la asignatura' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(distinct pr.id order by pr.id)
    from public.persona_responsable pr
    where exists (
        -- Asignación: da la asignatura en un grupo con respuestas de ese cuestionario.
        select 1 from public.asignacion_docente ad
        join public.curso cu on cu.id = ad.curso_id
        join public.grupo g on g.id = ad.grupo_id
        join public.asignatura a on a.id = ad.asignatura_id
        where ad.docente_id = pr.id and cu.nombre = p_curso and a.nombre = v_asig
          and (v_grupo is null or g.nombre = v_grupo)
          and (v_perfil.rol <> 'coordinacion' or g.etapa = v_perfil.etapa)
          and exists (select 1 from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
                      where r.grupo_id = g.id and c.codigo = v_cuest and c.curso_id = cu.id))
      -- Atribución: el alumnado de ese cuestionario escribió su nombre para esa asignatura (al menos el mínimo).
      or privado.atribucion_visible(pr.id, (select id from public.curso where nombre = p_curso),
                                    case when v_perfil.rol = 'coordinacion' then v_perfil.etapa end, v_cuest, v_asig, v_grupo)
  ), '[]');
end $function$;
CREATE OR REPLACE FUNCTION privado.destinatarios(p_curso smallint, p_seleccion jsonb, p_correo_prueba text)
 RETURNS TABLE(clave text, persona_id integer, tipo text, tramo text, grupo_id integer, servicio_id integer, informe text, nombre text, apellidos text, departamento text, correo text, destinatario text, aviso text, ya_enviado timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_modo     text := (select modo from privado.configuracion_envio);
  v_prueba   text := nullif(lower(btrim(coalesce(p_correo_prueba, ''))), '');
  v_sel      jsonb := coalesce(p_seleccion, '{}');
  v_informes text[];
  v_filtro   jsonb;
  v_ftipo    text;
  v_valores  text[];
  v_validos  text[];
  v_docentes integer[] := '{}';
begin
  if v_prueba is not null and not privado.correo_niage(v_prueba) then
    raise exception 'El correo de prueba tiene que ser de Niage (@niage.es o @niage.eu)' using errcode = '22023';
  end if;
  if v_modo = 'pruebas' and v_prueba is null then
    raise exception 'Envío en modo de pruebas: indica un correo de Niage. No se envía nada al profesorado.' using errcode = '22023';
  end if;

  if v_sel ? 'informe' then
    v_informes := array[v_sel ->> 'informe'];
    v_filtro := coalesce(v_sel -> 'filtro', '{"tipo": "todos"}');
  elsif v_sel ->> 'tipo' = 'jefaturas' then
    v_informes := array['jefatura_departamento', 'jefatura_equipo'];
    v_filtro := case when jsonb_array_length(coalesce(v_sel -> 'valores', '[]')) > 0
                     then jsonb_build_object('tipo', 'persona', 'valores', v_sel -> 'valores') else '{"tipo": "todos"}' end;
  else
    v_informes := array['profesor'];
    v_filtro := v_sel;
  end if;
  v_ftipo := coalesce(v_filtro ->> 'tipo', 'todos');
  v_valores := array(select jsonb_array_elements_text(coalesce(v_filtro -> 'valores', '[]')));

  if cardinality(v_informes) = 1 then
    v_validos := case v_informes[1]
      when 'profesor' then array['todos', 'docente', 'departamento', 'etapa', 'tramo']
      when 'jefatura_departamento' then array['todos', 'persona']
      when 'jefatura_equipo' then array['todos', 'persona', 'tramo']
      when 'tutoria' then array['todos', 'etapa', 'grupo', 'persona']
      when 'servicio' then array['todos', 'servicio'] end;
    if v_validos is null then
      raise exception 'Tipo de informe no válido' using errcode = '22023';
    end if;
    if not v_ftipo = any(v_validos) then
      raise exception 'Selección no válida' using errcode = '22023';
    end if;
  end if;
  if v_ftipo <> 'todos' and cardinality(v_valores) = 0 then
    raise exception 'Elige al menos un valor' using errcode = '22023';
  end if;
  if 'profesor' = any(v_informes) then
    v_docentes := array(select s.docente_id from privado.docentes_seleccion(p_curso, v_filtro) s);
  end if;

  return query
  with filas as (
    select s.docente_id as pid, 'profesor'::text as tipo, null::text as tramo, null::integer as gid, null::integer as sid,
           null::text as informe, not privado.tiene_informe(p_curso, s.docente_id) as sin_informe, 0 as ord
    from unnest(v_docentes) s(docente_id)
    union all
    select ca.persona_id, 'jefatura_departamento', null, null, null, string_agg(ca.ambito, ', ' order by ca.ambito), false, 0
    from public.cargo ca
    where 'jefatura_departamento' = any(v_informes) and ca.curso_id = p_curso and ca.tipo = 'jefe_departamento'
      and (v_ftipo = 'todos' or ca.persona_id::text = any(v_valores))
    group by ca.persona_id
    union all
    select ca.persona_id, 'jefatura_equipo', ca.ambito, null, null, ca.ambito, false,
           array_position(array['infantil', 'y1_y5', 'y6_y9', 'y10_y12'], ca.ambito)
    from public.cargo ca
    where 'jefatura_equipo' = any(v_informes) and ca.curso_id = p_curso and ca.tipo = 'jefe_equipo'
      and (v_ftipo = 'todos' or (v_ftipo = 'persona' and ca.persona_id::text = any(v_valores))
           or (v_ftipo = 'tramo' and ca.ambito = any(v_valores)))
    union all
    select t.persona_id, 'tutoria', null, g.id, null, g.nombre,
           not exists (select 1 from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
                       where r.grupo_id = g.id and c.colectivo = 'alumnos'),
           array_position(array['infantil', 'primaria', 'pai', 'bachillerato'], g.etapa) * 100
             + coalesce(nullif(regexp_replace(g.nivel, '\D', '', 'g'), '')::integer, 0)
    from public.grupo g
    left join public.tutoria t on t.grupo_id = g.id and t.curso_id = p_curso
    where 'tutoria' = any(v_informes) and g.curso_id = p_curso
      and (t.persona_id is not null or exists (select 1 from privado.respuesta r where r.grupo_id = g.id))
      and (v_ftipo = 'todos' or (v_ftipo = 'etapa' and g.etapa = any(v_valores)) or (v_ftipo = 'grupo' and g.id::text = any(v_valores))
           or (v_ftipo = 'persona' and t.persona_id::text = any(v_valores)))
    union all
    select rs.persona_id, 'servicio', null, null, s.id, s.nombre, false, s.orden::integer
    from public.servicio s
    left join public.responsable_servicio rs on rs.servicio_id = s.id
    where 'servicio' = any(v_informes) and s.curso_id = p_curso
      and (v_ftipo = 'todos' or s.id::text = any(v_valores))
  )
  select concat_ws(':', f.tipo, coalesce(f.pid::text, '-'), coalesce(f.tramo, ''), coalesce(f.gid::text, ''), coalesce(f.sid::text, '')),
         f.pid, f.tipo, f.tramo, f.gid, f.sid, f.informe, pr.nombre, pr.apellidos, dep.nombre, pr.correo,
         case when f.pid is null then null when v_prueba is not null then v_prueba else lower(btrim(pr.correo)) end,
         case when f.pid is null then 'sin_destinatario'
              when f.sin_informe then 'sin_resultados'
              when v_prueba is null and coalesce(btrim(pr.correo), '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then 'sin_correo' end,
         (select max(e.enviado) from privado.enlace_informe e
          where e.curso_id = p_curso and e.tipo = f.tipo and e.persona_id = f.pid and e.tramo is not distinct from f.tramo
            and e.grupo_id is not distinct from f.gid and e.servicio_id is not distinct from f.sid
            and e.anulado is null and e.enviado is not null and e.prueba = (v_prueba is not null))
  from filas f
  left join public.persona_responsable pr on pr.id = f.pid
  left join public.departamento dep on dep.id = privado.departamento_docente(pr.id, p_curso)
  order by array_position(array['profesor', 'jefatura_departamento', 'jefatura_equipo', 'tutoria', 'servicio'], f.tipo),
           case when f.tipo in ('tutoria', 'servicio') then null else pr.apellidos end,
           case when f.tipo in ('tutoria', 'servicio') then null else pr.nombre end,
           f.ord, f.informe;
end $function$;
CREATE OR REPLACE FUNCTION privado.docentes_seleccion(p_curso smallint, p_sel jsonb)
 RETURNS TABLE(docente_id integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tipo    text := p_sel ->> 'tipo';
  v_valores text[] := array(select jsonb_array_elements_text(coalesce(p_sel -> 'valores', '[]')));
begin
  if v_tipo = 'jefaturas' then
    return;
  end if;
  if v_tipo is null or v_tipo not in ('docente', 'departamento', 'etapa', 'tramo', 'todos') then
    raise exception 'Selección no válida' using errcode = '22023';
  end if;
  if v_tipo <> 'todos' and cardinality(v_valores) = 0 then
    raise exception 'Elige al menos un valor' using errcode = '22023';
  end if;
  return query
  with docentes as (
    select distinct ad.docente_id, g.etapa, g.nivel
    from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
    where ad.curso_id = p_curso
    union
    select distinct rd.docente_id, c.etapa, g.nivel
    from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
    join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion' left join public.grupo g on g.id = r.grupo_id
    where c.curso_id = p_curso
  )
  select distinct d.docente_id
  from docentes d
  join public.persona_responsable pr on pr.id = d.docente_id
  left join public.departamento dep on dep.id = privado.departamento_docente(pr.id, p_curso)
  where case v_tipo
    when 'todos' then true
    when 'docente' then d.docente_id::text = any(v_valores)
    when 'departamento' then dep.nombre = any(v_valores)
    when 'etapa' then d.etapa = any(v_valores)
    else (case when d.nivel ~ '^Y([1-5])$' then 'y1_y5' when d.nivel ~ '^Y([6-9])$' then 'y6_y9'
               when d.nivel ~ '^Y1[0-2]$' then 'y10_y12' end) = any(v_valores)
  end;
end $function$;

-- informe_enlace: la versión de acceso-microsoft (migración 51: sesión de Microsoft, tutoría y servicios) con el
-- departamento del curso en el encabezado del informe (fase2).
create or replace function public.informe_enlace(p_token text)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_e       privado.enlace_informe;
  v_pr      public.persona_responsable;
  v_dep     text;
  v_curso   text;
  v_informe jsonb;
  v_ms      jsonb;
begin
  if privado.enlace_limitado() then
    return jsonb_build_object('estado', 'limitado');
  end if;
  v_e := privado.enlace_valido(p_token);
  if v_e.id is null then
    perform privado.fallo_enlace('no_valido');
    return jsonb_build_object('estado', 'no_valido');
  end if;
  if v_e.caduca < now() then
    return jsonb_build_object('estado', 'caducado', 'caduca', v_e.caduca);
  end if;
  -- Con el acceso con Microsoft, solo con la sesión de Microsoft de la cuenta a la que llegó el correo.
  v_ms := privado.enlace_sin_microsoft(v_e);
  if v_ms is not null then return v_ms; end if;
  select * into v_pr from public.persona_responsable where id = v_e.persona_id;
  select d.nombre into v_dep from public.departamento d where d.id = privado.departamento_docente(v_pr.id, v_e.curso_id);
  select nombre into v_curso from public.curso where id = v_e.curso_id;
  insert into privado.apertura_enlace (enlace_id, tipo) values (v_e.id, 'apertura');
  insert into public.registro_actividad (usuario_id, accion, detalle)
    values (null, 'apertura_enlace', jsonb_build_object('enlace', v_e.id::text, 'persona', v_pr.id, 'informe', v_e.tipo,
            'nombre', v_pr.nombre || ' ' || v_pr.apellidos, 'prueba', v_e.prueba));
  -- Siempre con el mínimo de 5: sin sesión no hay criterio de Dirección, y además se fuerza.
  perform set_config('encuestas.version_docente', 'on', true);
  perform set_config('encuestas.enlace', 'on', true);
  v_informe := case v_e.tipo
    when 'profesor' then privado.informe_profesor(v_e.curso_id, v_e.persona_id, null)
    when 'jefatura_departamento' then privado.informe_jefatura_departamento(v_curso, v_e.persona_id) || '{"version": "jefatura"}'
    when 'jefatura_equipo' then privado.informe_jefatura_equipo(v_curso, array[v_e.tramo], true) || '{"version": "jefatura"}'
    when 'tutoria' then privado.informe_tutoria(v_curso, v_e.grupo_id)
    else privado.informe_servicio(v_curso, v_e.servicio_id) end;
  perform set_config('encuestas.enlace', '', true);
  return jsonb_build_object('estado', 'ok', 'caduca', v_e.caduca, 'curso', v_curso, 'tipo', v_e.tipo,
    'profesor', jsonb_build_object('nombre', v_pr.nombre, 'apellidos', v_pr.apellidos, 'departamento', v_dep),
    'informe', v_informe);
end $$;

-- Respuestas abiertas: solo de encuestas cerradas (de cualquier tipo: también las preguntas de texto libre de la Fase 2).
CREATE OR REPLACE FUNCTION public.abiertas(p_filtro jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil  public.usuario_perfil := privado.exigir_abiertas();
  v_f       jsonb := coalesce(p_filtro, '{}');
  v_col     text := v_f ->> 'colectivo';
  v_curso   smallint := (select id from public.curso where nombre = v_f ->> 'curso');
  v_validos text[];
  v_resp    jsonb;
  v_preg    jsonb;
  v_n       integer;
  k         text;
begin
  if v_curso is null then
    raise exception 'Curso no encontrado' using errcode = 'P0002';
  end if;
  if v_col is null or v_col not in ('alumnos', 'familias', 'personal') then
    raise exception 'Colectivo no válido' using errcode = '22023';
  end if;
  if coalesce(v_f ->> 'pregunta', '') !~ '^[a-z_]+$' then
    raise exception 'Pregunta no válida' using errcode = '22023';
  end if;
  v_validos := case v_col
    when 'alumnos' then array['curso', 'colectivo', 'pregunta', 'etapa', 'cuestionario', 'grupo']
    when 'familias' then array['curso', 'colectivo', 'pregunta', 'etapa']
    else array['curso', 'colectivo', 'pregunta', 'docente', 'antiguedad'] end;
  for k in select jsonb_object_keys(v_f) loop
    if not k = any(v_validos) then
      raise exception 'Filtro no válido para %: %', v_col, k using errcode = '22023';
    end if;
  end loop;
  if v_f ? 'docente' and v_f ? 'antiguedad' then
    raise exception 'Los filtros de personal no se combinan: usa uno a la vez' using errcode = '22023';
  end if;
  if v_f ? 'docente' and jsonb_typeof(v_f -> 'docente') <> 'boolean' then
    raise exception 'Filtro docente no válido' using errcode = '22023';
  end if;

  select jsonb_agg(jsonb_build_object('cuestionario', c.codigo, 'cuestionario_titulo', c.titulo, 'texto', pa.texto, 'nota', pa.nota)
                   order by c.id)
    into v_preg
  from public.pregunta_abierta pa
  join public.cuestionario c on c.id = pa.cuestionario_id and c.estado = 'cerrada'
  where c.curso_id = v_curso and c.colectivo = v_col and pa.codigo = v_f ->> 'pregunta'
    and (not v_f ? 'etapa' or v_col <> 'alumnos' or c.etapa = v_f ->> 'etapa')
    and (not v_f ? 'cuestionario' or c.codigo = v_f ->> 'cuestionario');
  if v_preg is null then
    raise exception 'No hay respuestas abiertas para este filtro' using errcode = 'P0002';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('texto', ra.texto, 'cuestionario', c.codigo) order by ra.id), '[]'), count(*)
    into v_resp, v_n
  from privado.respuesta_abierta ra
  join public.pregunta_abierta pa on pa.id = ra.pregunta_id
  join public.cuestionario c on c.id = pa.cuestionario_id and c.estado = 'cerrada'
  left join public.grupo g on g.id = ra.grupo_id
  where c.curso_id = v_curso and c.colectivo = v_col and pa.codigo = v_f ->> 'pregunta'
    and (not v_f ? 'cuestionario' or c.codigo = v_f ->> 'cuestionario')
    and (not v_f ? 'etapa' or (case when v_col = 'alumnos' then c.etapa = v_f ->> 'etapa' else v_f ->> 'etapa' = any(ra.etapas) end))
    and (not v_f ? 'grupo' or g.nombre = v_f ->> 'grupo')
    and (not v_f ? 'docente' or ra.docente = (v_f ->> 'docente')::boolean)
    and (not v_f ? 'antiguedad' or ra.antiguedad = v_f ->> 'antiguedad');

  perform privado.registrar('abiertas_consulta', jsonb_build_object('filtro', v_f - 'curso', 'curso', v_f ->> 'curso', 'n', v_n));
  return jsonb_build_object('preguntas', v_preg, 'n', v_n, 'respuestas', v_resp);
end $function$;
CREATE OR REPLACE FUNCTION public.abiertas_grupos(p_curso text, p_cuestionario text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform privado.exigir_abiertas();
  return coalesce((
    select jsonb_agg(distinct g.nombre order by g.nombre)
    from privado.respuesta_abierta ra
    join public.pregunta_abierta pa on pa.id = ra.pregunta_id
    join public.cuestionario c on c.id = pa.cuestionario_id and c.estado = 'cerrada'
    join public.curso cu on cu.id = c.curso_id
    join public.grupo g on g.id = ra.grupo_id
    where cu.nombre = p_curso and c.codigo = p_cuestionario), '[]');
end $function$;
CREATE OR REPLACE FUNCTION public.abiertas_preguntas(p_curso text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform privado.exigir_abiertas();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', pa.id, 'colectivo', c.colectivo, 'cuestionario', c.codigo, 'cuestionario_titulo', c.titulo, 'etapa', c.etapa,
             'codigo', pa.codigo, 'texto', pa.texto, 'nota', pa.nota,
             'n', (select count(*) from privado.respuesta_abierta ra where ra.pregunta_id = pa.id))
           order by c.colectivo, c.id, pa.orden)
    from public.pregunta_abierta pa
    join public.cuestionario c on c.id = pa.cuestionario_id and c.estado = 'cerrada'
    join public.curso cu on cu.id = c.curso_id
    where cu.nombre = p_curso), '[]');
end $function$;

-- La informe_profesor de 3 parámetros de fase2 hacía ambigua la llamada con la de main (4 parámetros con valores por defecto).
drop function if exists public.informe_profesor(text, integer, boolean);

-- Paso 3 -------------------------------------------------------------------------------------------------------------
-- registrar_descarga: versión de main (migración 49: informes de tutoría y servicios, respuestas abiertas) más lo de fase2
-- (migración 65): la vista «Otras encuestas» también se exporta en CSV y PDF.
create or replace function public.registrar_descarga(p_tipo text, p_datos jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_datos jsonb := coalesce(p_datos, '{}');
  v_codigo text;
  v_usados text[] := '{}';
  v_informes jsonb := '[]';
  v_fecha timestamptz := now();
  x jsonb;
begin
  if p_tipo is null or p_tipo not in ('informe_profesor', 'informe_jefatura', 'informe_equipo', 'informe_direccion',
                                      'informe_tutoria', 'informe_servicio', 'vista_pdf', 'csv', 'zip') then
    raise exception 'Tipo de descarga no válido' using errcode = '22023';
  end if;
  if jsonb_typeof(v_datos) <> 'object' or length(v_datos::text) > 60000
     or (v_datos ? 'filtros' and jsonb_typeof(v_datos -> 'filtros') <> 'object')
     or coalesce(btrim(v_datos ->> 'objeto'), '') = '' or length(v_datos ->> 'objeto') > 300 then
    raise exception 'Datos de la descarga no válidos' using errcode = '22023';
  end if;
  -- Lo que cada rol puede descargar (los datos ya los ha filtrado la RPC de cada informe o vista).
  if v_perfil.rol = 'coordinacion' and p_tipo in ('informe_jefatura', 'informe_equipo', 'informe_direccion', 'informe_tutoria', 'informe_servicio') then
    raise exception 'Sin acceso a los informes de responsables' using errcode = '42501';
  end if;
  if p_tipo in ('vista_pdf', 'csv') then
    if coalesce(v_datos ->> 'vista', '') not in ('inicio', 'alumnos', 'familias', 'personal', 'otras', 'descargas', 'abiertas') then
      raise exception 'Vista de exportación no válida' using errcode = '22023';
    end if;
    if v_datos ->> 'vista' = 'personal' and v_perfil.rol = 'coordinacion' then
      raise exception 'Sin acceso a los resultados de personal' using errcode = '42501';
    end if;
    if v_datos ->> 'vista' = 'abiertas' and v_perfil.rol not in ('direccion', 'administrador') then
      raise exception 'Las respuestas abiertas solo las ven Dirección y administración' using errcode = '42501';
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
    'grupo', left(v_datos ->> 'grupo', 50), 'servicio', left(v_datos ->> 'servicio', 100),
    'filtros', nullif(coalesce(v_datos -> 'filtros', '{}'), '{}'), 'archivo', v_datos ->> 'archivo',
    'version', case when v_datos ->> 'version' in ('completa', 'docente', 'jefatura', 'tutor', 'responsable') then v_datos ->> 'version' end,
    'informes', case when p_tipo = 'zip' then v_informes end,
    'nombre', v_perfil.nombre)));
  return jsonb_build_object('codigo', v_codigo, 'nombre', v_perfil.nombre, 'fecha', v_fecha, 'informes', v_informes);
end $$;
