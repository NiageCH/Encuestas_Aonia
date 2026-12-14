-- Fase 2: tipo de encuesta y resultados de «Otras encuestas» (docs/FASE2_ESPECIFICACION.md §12, visto bueno del 26/10/2026).
--
-- * cuestionario.tipo: «satisfaccion» (las de las vistas de la Fase 1: las 8 de 2025/26 y sus copias) u «otra».
-- * Las vistas de la Fase 1, los informes por profesor y por responsable y el recuento por idioma solo usan las de
--   satisfacción. Una encuesta «otra» no cambia ningún resultado de la Fase 1.
-- * Filtro por cuestionario en los tres colectivos, para consultar una encuesta «otra» sola, con el mismo motor
--   (mínimo de 5, supresión complementaria y permisos).
-- * En una encuesta «otra», las preguntas por asignatura solo se ven agregadas: nunca por asignatura ni por docente.
-- * Una sola encuesta de satisfacción publicada por colectivo y curso; en alumnos, sin solapar niveles.
-- * Etiquetas de escala en la pregunta (obligatorias en escalas que no son de 1 a 6).

alter table public.cuestionario add column tipo text not null default 'satisfaccion' check (tipo in ('satisfaccion', 'otra'));
alter table public.pregunta add column etiquetas jsonb check (etiquetas is null or jsonb_typeof(etiquetas) = 'object');

/** Si publicar este cuestionario como de satisfacción chocaría con otro ya publicado o cerrado del mismo colectivo y
 *  curso (en alumnos, de la misma etapa con algún nivel en común), el motivo; si no, null. */
create function privado.conflicto_satisfaccion(p_id integer) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; o public.cuestionario;
begin
  select * into v from public.cuestionario where id = p_id;
  if v.tipo <> 'satisfaccion' then return null; end if;
  select * into o from public.cuestionario c
  where c.id <> v.id and c.curso_id = v.curso_id and c.colectivo = v.colectivo and c.tipo = 'satisfaccion'
    and c.estado in ('publicada', 'cerrada')
    and (v.colectivo <> 'alumnos' or (c.etapa = v.etapa and (v.niveles is null or c.niveles is null or v.niveles && c.niveles)))
  order by c.id limit 1;
  if not found then return null; end if;
  return case when v.colectivo = 'alumnos'
    then format('Ya hay una encuesta de satisfacción publicada para estos niveles (%s, %s): solo puede haber una por conjunto de niveles, para que los resultados no se mezclen. Cambia los niveles o márcala como «otra»', o.codigo, coalesce(array_to_string(o.niveles, ', '), 'toda la etapa'))
    else format('Ya hay una encuesta de satisfacción de %s publicada en este curso (%s): solo puede haber una por colectivo y curso, para que los resultados no se mezclen. Márcala como «otra»', v.colectivo, o.codigo) end;
end $$;

-- Funciones existentes, con el tipo de encuesta -------------------------------------------------------------------
-- resolver: filtro por cuestionario en los tres colectivos; sin él, solo satisfacción; «otra» sin asignatura ni docente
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

-- clases del profesor: solo encuestas de satisfacción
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
    where c.curso_id = p_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos' and (p_etapa is null or c.etapa = p_etapa)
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

-- listado de profesores: solo encuestas de satisfacción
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
        join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
        join public.curso cu on cu.id = c.curso_id
        where rd.docente_id = pr.id and cu.nombre = p_curso
          and (v_perfil.rol <> 'coordinacion' or c.etapa = v_perfil.etapa))
  ), '[]');
end $function$;

-- resultados del profesor y su comparación: solo encuestas de satisfacción
CREATE OR REPLACE FUNCTION public.resultados_profesor(p_curso text, p_docente integer, p_metrica jsonb DEFAULT '{"tipo": "bloque", "codigo": "profesorado"}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil     public.usuario_perfil := permisos.exigir();
  v_curso      smallint;
  v_docente    public.persona_responsable;
  v_f          record;
  v_celdas     jsonb := '[]';
  v_suma       numeric := 0;
  v_nval       integer := 0;
  v_nper       integer := 0;
  v_visibles   integer := 0;
  v_excluidas  integer := 0;
  v_compartidas integer := 0;
  v_etapas     text[] := '{}';
  v_comp       jsonb := '{}';
  v_e          text;
  v_cmp        jsonb;
  v_etapa      text;
begin
  perform privado.exigir_metrica_publica(p_metrica);
  select id into v_curso from public.curso where nombre = p_curso;
  select * into v_docente from public.persona_responsable where id = p_docente;
  if v_curso is null or v_docente.id is null then
    raise exception 'Profesor o curso no encontrado' using errcode = 'P0002';
  end if;

  if v_perfil.rol = 'coordinacion' then
    v_etapa := v_perfil.etapa;
    if not exists (
      select 1 from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
      where ad.docente_id = p_docente and ad.curso_id = v_curso and g.etapa = v_etapa
    ) and not exists (
      select 1 from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
      join public.cuestionario c on c.id = r.cuestionario_id and c.tipo = 'satisfaccion'
      where rd.docente_id = p_docente and c.curso_id = v_curso and c.etapa = v_etapa
    ) then
      raise exception 'Sin acceso a este profesor' using errcode = '42501';
    end if;
  end if;

  for v_f in select * from privado.clases(v_curso, array[p_docente], p_metrica, v_etapa) loop
    v_celdas := v_celdas || (privado.fila(
      jsonb_build_object('cuestionario', v_f.cuestionario, 'grupo', v_f.grupo, 'asignatura', v_f.asignatura),
      v_f.motivo, v_f.n, v_f.datos)
      || jsonb_build_object('etapa', v_f.etapa, 'tipo', v_f.tipo, 'docentes_clase', v_f.docentes_clase));

    if v_f.tipo = 'compartida' then
      v_compartidas := v_compartidas + 1;
    elsif v_f.motivo is null then
      v_visibles := v_visibles + 1;
      v_nper := v_nper + coalesce((v_f.datos ->> 'n_personas')::integer, v_f.n);
      v_nval := v_nval + coalesce((v_f.datos ->> 'n_valoraciones')::integer, 0);
      v_suma := v_suma + coalesce((v_f.datos ->> 'media')::numeric * (v_f.datos ->> 'n_valoraciones')::integer, 0);
    else
      v_excluidas := v_excluidas + 1;
    end if;
    if v_f.motivo is null and not v_f.etapa = any(v_etapas) then
      v_etapas := v_etapas || v_f.etapa;
    end if;
  end loop;

  foreach v_e in array v_etapas loop
    select privado.fila(jsonb_build_object('etapa', v_e), case when x.n < 5 then 'menos_de_5' end, x.n, x.datos)
      into v_cmp
    from privado.celdas(
      array(select c.id from public.cuestionario c where c.curso_id = v_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos' and c.etapa = v_e),
      '{}', p_metrica) x;
    v_comp := v_comp || jsonb_build_object(v_e, v_cmp);
  end loop;
  select privado.fila('{}', case when x.n < 5 then 'menos_de_5' end, x.n, x.datos)
    into v_cmp
  from privado.celdas(
    array(select c.id from public.cuestionario c where c.curso_id = v_curso and c.estado = 'cerrada' and c.tipo = 'satisfaccion' and c.colectivo = 'alumnos'),
    '{}', p_metrica) x;
  v_comp := v_comp || jsonb_build_object('colegio', v_cmp);

  return jsonb_build_object(
    'docente', jsonb_build_object('id', v_docente.id, 'nombre', v_docente.nombre, 'apellidos', v_docente.apellidos,
                                  'situacion', v_docente.situacion),
    'metrica', p_metrica,
    'celdas', v_celdas,
    'global', case when v_visibles = 0
      then jsonb_build_object('suprimido', true, 'motivo', 'sin_combinaciones_visibles')
      else jsonb_build_object('suprimido', false,
             'combinaciones', v_visibles,
             'n_personas_por_asignatura', v_nper,
             'n_valoraciones', v_nval,
             'media', case when v_nval > 0 then v_suma / v_nval end)
    end,
    'combinaciones_excluidas', v_excluidas,
    'compartidas', v_compartidas,
    'comparacion', v_comp
  );
end $function$;

-- informe del profesor: solo encuestas de satisfacción
CREATE OR REPLACE FUNCTION public.informe_profesor(p_curso text, p_docente integer, p_lote boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_bloque     jsonb := public.resultados_profesor(p_curso, p_docente);
  v_cuest      text[] := array(select distinct c ->> 'cuestionario' from jsonb_array_elements(v_bloque -> 'celdas') x, lateral (select x -> 'clave' as c) y);
  v_preguntas  jsonb := '[]';
  v_p          record;
begin
  for v_p in
    select p.codigo_diccionario, p.texto_es, min(pc.orden) as orden
    from public.pregunta_cuestionario pc
    join public.bloque b on b.id = pc.bloque_id
    join public.pregunta p on p.id = pc.pregunta_id
    join public.cuestionario c on c.id = pc.cuestionario_id and c.tipo = 'satisfaccion'
    join public.curso cu on cu.id = c.curso_id
    where cu.nombre = p_curso and b.codigo = 'profesorado' and c.codigo = any(v_cuest)
    group by p.codigo_diccionario, p.texto_es
    order by min(pc.orden), p.codigo_diccionario
  loop
    v_preguntas := v_preguntas || jsonb_build_object(
      'codigo', v_p.codigo_diccionario,
      'texto', v_p.texto_es,
      'resultado', public.resultados_profesor(p_curso, p_docente,
                     jsonb_build_object('tipo', 'pregunta', 'codigo', v_p.codigo_diccionario)));
  end loop;

  perform privado.registrar('informe_profesor', jsonb_build_object('curso', p_curso, 'docente', p_docente, 'lote', p_lote));
  return v_bloque || jsonb_build_object('preguntas', v_preguntas);
end $function$;

-- recuento por idioma de personal: solo la encuesta de satisfacción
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
      join public.cuestionario c on c.id = r.cuestionario_id and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
      join public.curso cu on cu.id = c.curso_id
      where cu.nombre = p_curso and c.colectivo = 'personal'
        and (exists (select 1 from privado.respuesta_item i where i.respuesta_id = r.id and i.valor is not null)
             or exists (select 1 from privado.respuesta_opcion o where o.respuesta_id = r.id))
      group by r.idioma_origen
    ) x
  ), '{}');
end $function$;

-- exportación: también la vista «Otras encuestas»
CREATE OR REPLACE FUNCTION public.registrar_exportacion(p_vista text, p_formato text, p_filtros jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_filtros jsonb := coalesce(p_filtros, '{}');
begin
  if p_formato is null or p_formato not in ('csv', 'pdf') then
    raise exception 'Formato de exportación no válido' using errcode = '22023';
  end if;
  if p_vista is null or p_vista not in ('inicio', 'alumnos', 'familias', 'personal', 'otras') then
    raise exception 'Vista de exportación no válida' using errcode = '22023';
  end if;
  if jsonb_typeof(v_filtros) <> 'object' or length(v_filtros::text) > 2000 then
    raise exception 'Filtros de exportación no válidos' using errcode = '22023';
  end if;
  if p_vista = 'personal' and v_perfil.rol = 'coordinacion' then
    raise exception 'Sin acceso a los resultados de personal' using errcode = '42501';
  end if;
  perform privado.registrar('exportacion', jsonb_build_object('vista', p_vista, 'formato', p_formato, 'filtros', v_filtros));
end $function$;
-- duplicar: la copia hereda el tipo (se puede cambiar al copiar)
CREATE OR REPLACE FUNCTION privado.duplicar(p_origen integer, p_curso smallint, p_codigo text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_nuevo integer;
begin
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, estado, origen_id,
                                   dispositivo_compartido, asignaturas_matriz, niveles, tipo)
    select p_curso, c.colectivo, c.etapa, p_codigo, c.titulo, c.titulo_en, c.idiomas_cargados, 'borrador', c.id, c.dispositivo_compartido,
           c.asignaturas_matriz,
           -- Los niveles del original o, si no los tiene, los de los grupos que le respondieron.
           coalesce(c.niveles, (select array_agg(distinct g.nivel order by g.nivel) from privado.respuesta r join public.grupo g on g.id = r.grupo_id
                                where r.cuestionario_id = c.id)),
           c.tipo
    from public.cuestionario c where c.id = p_origen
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
end $function$;

-- nueva encuesta desde cero: con su tipo (por defecto «otra»)
CREATE OR REPLACE FUNCTION public.admin_cuestionario_nuevo(p_datos jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_curso smallint; v_id integer;
  v_col text := p_datos ->> 'colectivo';
  v_etapa text := nullif(p_datos ->> 'etapa', '');
  v_codigo text := upper(btrim(coalesce(p_datos ->> 'codigo', '')));
  v_idiomas text[] := coalesce((select array_agg(x order by x) from jsonb_array_elements_text(p_datos -> 'idiomas') x where x in ('es', 'en')), '{es}');
  v_niveles text[] := (select array_agg(x order by x) from jsonb_array_elements_text(nullif(p_datos -> 'niveles', 'null')) x);
begin
  perform privado.exigir_admin();
  if privado.vacio(p_datos ->> 'titulo') then raise exception 'La encuesta necesita un nombre' using errcode = '22023'; end if;
  if v_codigo !~ '^[A-Z0-9_]{2,30}$' then raise exception 'Código no válido (mayúsculas, números y guion bajo)' using errcode = '22023'; end if;
  if v_col is null or v_col not in ('alumnos', 'familias', 'personal') then raise exception 'Colectivo no válido' using errcode = '22023'; end if;
  if v_col = 'alumnos' and (v_etapa is null or v_etapa not in (select codigo from public.etapa)) then
    raise exception 'Una encuesta de alumnos necesita su etapa' using errcode = '22023';
  end if;
  v_idiomas := (select array_agg(distinct x order by x) from unnest(array_append(v_idiomas, 'es')) x);   -- el español siempre
  v_curso := privado.curso_o_crear(p_datos ->> 'curso');
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = v_codigo) then
    raise exception 'Ya hay una encuesta % en ese curso', v_codigo using errcode = 'P0001';
  end if;
  if coalesce(p_datos ->> 'tipo', 'otra') not in ('satisfaccion', 'otra') then raise exception 'Tipo de encuesta no válido' using errcode = '22023'; end if;
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, niveles, estado, tipo)
    values (v_curso, v_col, case when v_col = 'alumnos' then v_etapa end, v_codigo, btrim(p_datos ->> 'titulo'),
            nullif(btrim(p_datos ->> 'titulo_en'), ''), v_idiomas, case when v_col = 'alumnos' then v_niveles end, 'borrador',
            coalesce(p_datos ->> 'tipo', 'otra'))
    returning id into v_id;
  perform privado.registrar('cuestionario_creado', jsonb_build_object('id', v_id, 'curso', p_datos ->> 'curso', 'codigo', v_codigo, 'modo', 'desde_cero'));
  return v_id;
end $function$;

-- datos del borrador: también el tipo
CREATE OR REPLACE FUNCTION public.admin_cuestionario_guardar(p_id integer, p_datos jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  if p_datos ? 'titulo' and privado.vacio(p_datos ->> 'titulo') then raise exception 'El título no puede quedar vacío' using errcode = '22023'; end if;
  if p_datos ? 'tipo' and p_datos ->> 'tipo' not in ('satisfaccion', 'otra') then raise exception 'Tipo de encuesta no válido' using errcode = '22023'; end if;
  update public.cuestionario set
    tipo = coalesce(p_datos ->> 'tipo', tipo),
    titulo = coalesce(p_datos ->> 'titulo', titulo),
    titulo_en = case when p_datos ? 'titulo_en' then nullif(btrim(p_datos ->> 'titulo_en'), '') else titulo_en end,
    abre_en = case when p_datos ? 'abre_en' then (p_datos ->> 'abre_en')::timestamptz else abre_en end,
    cierra_en = case when p_datos ? 'cierra_en' then (p_datos ->> 'cierra_en')::timestamptz else cierra_en end,
    dispositivo_compartido = coalesce((p_datos ->> 'dispositivo_compartido')::boolean, dispositivo_compartido),
    asignaturas_matriz = case when p_datos ? 'asignaturas_matriz'
                              then (select array_agg(x) from jsonb_array_elements_text(nullif(p_datos -> 'asignaturas_matriz', 'null')) x)
                              else asignaturas_matriz end,
    niveles = case when p_datos ? 'niveles'
                   then (select array_agg(x) from jsonb_array_elements_text(nullif(p_datos -> 'niveles', 'null')) x)
                   else niveles end,
    idiomas_cargados = case when p_datos ? 'idiomas'
                            then (select array_agg(x order by x) from jsonb_array_elements_text(p_datos -> 'idiomas') x where x in ('es', 'en'))
                            else idiomas_cargados end
  where id = p_id;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'cambio', 'datos'));
end $function$;

-- publicar: una sola encuesta de satisfacción por colectivo y curso (en alumnos, sin solapar niveles)
CREATE OR REPLACE FUNCTION privado.problemas_publicar(p_id integer)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v public.cuestionario; v_p jsonb; r text[] := '{}'; v_otra text;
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
               and v.colectivo <> 'alumnos' and v.tipo = 'satisfaccion') then
    r := array_append(r, 'Hay escalas distintas de 1 a 6');
  end if;
  if not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.activo) then
    r := array_append(r, 'No tiene enlaces: genéralos antes de publicar');
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = p_id and pc.por_asignatura)
     and exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.grupo_id is not null
                 and not exists (select 1 from public.asignacion_docente ad where ad.grupo_id = e.grupo_id)) then
    r := array_append(r, 'Hay grupos sin asignación docente: las preguntas por asignatura no tendrían asignaturas');
  end if;
  v_otra := privado.conflicto_satisfaccion(p_id);
  if v_otra is not null then
    r := array_append(r, v_otra);
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
             where pc.cuestionario_id = p_id and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6)
               and coalesce(jsonb_array_length(p.etiquetas -> 'es'), 0) <> p.escala_max - p.escala_min + 1) then
    r := array_append(r, 'Hay escalas distintas de 1 a 6 sin sus etiquetas');
  end if;
  return r;
end $function$;

-- editor: tipo, niveles y etiquetas
CREATE OR REPLACE FUNCTION public.admin_cuestionario(p_id integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v jsonb;
begin
  perform privado.exigir_admin();
  select jsonb_build_object(
    'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo,
    'titulo', c.titulo, 'titulo_en', c.titulo_en, 'estado', c.estado, 'tipo', c.tipo, 'niveles', c.niveles, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en,
    'dispositivo_compartido', c.dispositivo_compartido, 'asignaturas_matriz', c.asignaturas_matriz,
    'idiomas', c.idiomas_cargados, 'origen', o.codigo, 'paridad', privado.paridad(c.id),
    'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
    'bloques', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', b.id, 'codigo', b.codigo, 'nombre', b.nombre, 'nombre_en', b.nombre_en, 'orden', b.orden, 'entra_en_media', b.entra_en_media,
        'preguntas', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', p.id, 'codigo', p.codigo_diccionario, 'texto_es', p.texto_es, 'texto_en', p.texto_en, 'tipo', p.tipo,
            'escala_min', p.escala_min, 'escala_max', p.escala_max, 'etiquetas', p.etiquetas, 'orden', pc.orden, 'por_asignatura', pc.por_asignatura,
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
end $function$;

-- listado del editor: tipo
CREATE OR REPLACE FUNCTION public.admin_encuestas(p_curso text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform privado.exigir_admin();
  perform privado.cerrar_vencidos();
  return jsonb_build_object(
    'cursos', coalesce((select jsonb_agg(nombre order by nombre) from public.curso), '[]'),
    'cuestionarios', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo, 'titulo', c.titulo,
        'estado', c.estado, 'tipo', c.tipo, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en, 'origen', o.codigo,
        'preguntas', (select count(*) from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id),
        'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
        'paridad', privado.paridad(c.id)) order by cu.nombre desc, c.colectivo, c.id)
      from public.cuestionario c join public.curso cu on cu.id = c.curso_id
      left join public.cuestionario o on o.id = c.origen_id
      where p_curso is null or cu.nombre = p_curso), '[]'));
end $function$;

-- banco: etiquetas
CREATE OR REPLACE FUNCTION public.admin_banco(p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform privado.exigir_admin();
  return coalesce((
    select jsonb_agg(x) from (
      select jsonb_build_object('id', p.id, 'codigo', p.codigo_diccionario, 'texto_es', p.texto_es, 'texto_en', p.texto_en,
                                'tipo', p.tipo, 'escala_min', p.escala_min, 'escala_max', p.escala_max, 'etiquetas', p.etiquetas,
                                'version_actual', p.version_actual, 'publicada', privado.pregunta_publicada(p.id),
                                'cuestionarios', (select count(*) from public.pregunta_cuestionario pc where pc.pregunta_id = p.id)) as x
      from public.pregunta p
      where privado.vacio(p_busqueda)
         or p.codigo_diccionario ilike '%' || p_busqueda || '%' or p.texto_es ilike '%' || p_busqueda || '%'
         or coalesce(p.texto_en, '') ilike '%' || p_busqueda || '%'
      order by p.codigo_diccionario
      limit least(greatest(coalesce(p_limite, 50), 1), 200)) t), '[]');
end $function$;

-- formulario: etiquetas de la escala
CREATE OR REPLACE FUNCTION public.formulario(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.enlace_respuesta; c public.cuestionario; g public.grupo;
begin
  perform privado.cerrar_vencidos();
  select * into e from public.enlace_respuesta where token = p_token;
  if not found or not e.activo then return jsonb_build_object('estado', 'no_existe'); end if;
  select * into c from public.cuestionario where id = e.cuestionario_id;
  if c.estado = 'borrador' then return jsonb_build_object('estado', 'no_existe'); end if;
  if c.estado = 'cerrada' or c.cierra_en <= now() then return jsonb_build_object('estado', 'cerrada', 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  if c.abre_en > now() then return jsonb_build_object('estado', 'no_abierta', 'abre_en', c.abre_en, 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  if e.tope is not null and e.recibidas >= e.tope then return jsonb_build_object('estado', 'completo', 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  select * into g from public.grupo where id = e.grupo_id;
  return jsonb_build_object(
    'estado', 'abierta', 'colectivo', c.colectivo, 'titulo', c.titulo, 'titulo_en', c.titulo_en, 'idiomas', c.idiomas_cargados,
    'grupo', g.nombre, 'dispositivo_compartido', c.dispositivo_compartido, 'cierra_en', c.cierra_en,
    'reto', privado.emitir_reto(),
    'bloques', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', b.codigo, 'nombre', b.nombre, 'nombre_en', b.nombre_en,
        'preguntas', (select jsonb_agg(jsonb_build_object(
            'codigo', p.codigo_diccionario, 'texto', coalesce(v.texto_es, p.texto_es), 'texto_en', coalesce(v.texto_en, p.texto_en),
            'tipo', p.tipo, 'min', p.escala_min, 'max', p.escala_max, 'etiquetas', p.etiquetas, 'por_asignatura', pc.por_asignatura,
            'por_departamento', pc.por_departamento, 'condicion', pc.condicion,
            'opciones', (select jsonb_agg(jsonb_build_object('codigo', o.codigo, 'texto', o.texto_es, 'texto_en', o.texto_en) order by o.id)
                         from public.opcion o where o.pregunta_id = p.id)) order by pc.orden, p.id)
          from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
          left join public.pregunta_version v on v.pregunta_id = p.id and v.version = pc.version
          where pc.bloque_id = b.id)) order by b.orden, b.id)
      from public.bloque b where b.cuestionario_id = c.id
        and exists (select 1 from public.pregunta_cuestionario pc where pc.bloque_id = b.id)), '[]'),
    -- Asignaturas del grupo y, solo si hay varios docentes en una, la lista para elegir (sustituye al nombre escrito).
    'asignaturas', case when g.id is null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('nombre', x.nombre, 'docentes', x.docentes) order by x.nombre) from (
        select a.nombre,
               case when count(distinct ad.docente_id) > 1 then jsonb_agg(distinct jsonb_build_object('id', d.id, 'nombre', d.nombre || ' ' || d.apellidos)) end as docentes
        from public.asignacion_docente ad join public.asignatura a on a.id = ad.asignatura_id join public.persona_responsable d on d.id = ad.docente_id
        where ad.grupo_id = g.id and (c.asignaturas_matriz is null or a.nombre = any(c.asignaturas_matriz))
        group by a.nombre) x), '[]') end,
    'departamentos', case when exists (select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id and pc.por_departamento)
                          then (select jsonb_agg(d.nombre order by d.nombre) from public.departamento d where d.curso_id = c.curso_id) else '[]'::jsonb end,
    'etapas', case when c.colectivo = 'familias' then (select jsonb_agg(codigo) from public.etapa) else '[]'::jsonb end);
end $function$;

-- banco: escalas distintas de 1 a 6 con sus etiquetas
CREATE OR REPLACE FUNCTION public.admin_pregunta_crear(p_datos jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- Escalas de 1 a 6 con NS/NC por defecto; otras (de 1 a 3, de 1 a 4...) solo con sus etiquetas en español.
  if v_tipo = 'escala' and ((p_datos ->> 'escala_min')::int <> 1 or (p_datos ->> 'escala_max')::int not between 2 and 10) then
    raise exception 'Las escalas van de 1 a un máximo entre 2 y 10' using errcode = '22023';
  end if;
  if v_tipo = 'escala' and (p_datos ->> 'escala_max')::int <> 6
     and coalesce(jsonb_array_length(p_datos -> 'etiquetas' -> 'es'), 0) <> (p_datos ->> 'escala_max')::int then
    raise exception 'Una escala que no es de 1 a 6 necesita una etiqueta por valor' using errcode = '22023';
  end if;
  if v_tipo = 'recomendacion' and ((p_datos ->> 'escala_min')::int, (p_datos ->> 'escala_max')::int) is distinct from (0, 10) then
    raise exception 'La recomendación va de 0 a 10' using errcode = '22023';
  end if;
  if (p_datos ? 'anterior') <> (p_datos ? 'cambio') then
    raise exception 'Una pregunta que sustituye a otra necesita la anterior y el tipo de cambio' using errcode = '22023';
  end if;
  insert into public.pregunta (codigo_diccionario, texto_es, texto_en, tipo, escala_min, escala_max, anterior_id, cambio_respecto_anterior, etiquetas)
    values (v_codigo, btrim(p_datos ->> 'texto_es'), nullif(btrim(p_datos ->> 'texto_en'), ''), v_tipo,
            case when v_tipo in ('escala', 'recomendacion') then (p_datos ->> 'escala_min')::smallint end,
            case when v_tipo in ('escala', 'recomendacion') then (p_datos ->> 'escala_max')::smallint end,
            (select id from public.pregunta where codigo_diccionario = p_datos ->> 'anterior'), p_datos ->> 'cambio',
            case when v_tipo = 'escala' and jsonb_typeof(p_datos -> 'etiquetas') = 'object' then p_datos -> 'etiquetas' end)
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
end $function$;

-- Opción única: se calcula como la selección (porcentaje por opción) y no entra en el detalle de escalas -------------
CREATE OR REPLACE FUNCTION public.detalle_preguntas(p_filtro jsonb, p_bloque text, p_dimensiones text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_res    jsonb := privado.resolver(p_filtro, p_dimensiones);
  v_cuest  integer[] := array(select jsonb_array_elements_text(v_res -> 'cuestionarios')::integer);
  v_salida jsonb := '[]';
  v_p      record;
begin
  for v_p in
    select p.codigo_diccionario, p.texto_es, p.tipo
    from public.pregunta_cuestionario pc
    join public.bloque b on b.id = pc.bloque_id
    join public.pregunta p on p.id = pc.pregunta_id
    where pc.cuestionario_id = any(v_cuest) and b.codigo = p_bloque and p.tipo not in ('seleccion_multiple', 'opcion_unica')
    group by p.codigo_diccionario, p.texto_es, p.tipo
    order by min(b.orden), min(pc.orden), p.codigo_diccionario
  loop
    v_salida := v_salida || jsonb_build_object(
      'codigo', v_p.codigo_diccionario,
      'texto', v_p.texto_es,
      'resultado', public.resultados(p_filtro,
        jsonb_build_object('tipo', 'pregunta', 'codigo', v_p.codigo_diccionario), p_dimensiones));
  end loop;
  return v_salida;
end $function$;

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

-- Estado vacío: cuenta solo las encuestas de satisfacción cerradas (las de las vistas de la Fase 1) ---------------------
create or replace function public.colectivos_cargados(p_curso text) returns text[]
language plpgsql stable security definer set search_path = '' as $$
begin
  perform permisos.exigir();
  return coalesce((select array_agg(distinct c.colectivo order by c.colectivo)
                   from public.cuestionario c join public.curso cu on cu.id = c.curso_id
                   where cu.nombre = p_curso and c.tipo = 'satisfaccion' and c.estado = 'cerrada'), '{}');
end $$;

-- Copiar con tipo: al duplicar una encuesta, se elige si la copia es de satisfacción u «otra» -------------------------
drop function public.admin_cuestionario_copiar(integer, text, text, text, text);
create function public.admin_cuestionario_copiar(p_id integer, p_curso text, p_codigo text, p_titulo text default null,
                                                 p_modo text default 'duplicado', p_tipo text default null)
returns integer
language plpgsql security definer set search_path = '' as $$
declare v_curso smallint; v_nuevo integer; v_codigo text := upper(btrim(coalesce(p_codigo, '')));
begin
  perform privado.exigir_admin();
  if not exists (select 1 from public.cuestionario where id = p_id) then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v_codigo !~ '^[A-Z0-9_]{2,30}$' then raise exception 'Código no válido (mayúsculas, números y guion bajo)' using errcode = '22023'; end if;
  if p_modo not in ('duplicado', 'plantilla') then raise exception 'Modo no válido' using errcode = '22023'; end if;
  if p_tipo is not null and p_tipo not in ('satisfaccion', 'otra') then raise exception 'Tipo de encuesta no válido' using errcode = '22023'; end if;
  v_curso := privado.curso_o_crear(p_curso);
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = v_codigo) then
    raise exception 'Ya hay una encuesta % en ese curso', v_codigo using errcode = 'P0001';
  end if;
  v_nuevo := privado.duplicar(p_id, v_curso, v_codigo);
  update public.cuestionario set titulo = case when privado.vacio(p_titulo) then titulo else btrim(p_titulo) end,
                                 tipo = coalesce(p_tipo, tipo)
  where id = v_nuevo;
  perform privado.registrar('cuestionario_duplicado', jsonb_build_object('origen', p_id, 'nuevo', v_nuevo, 'curso', p_curso, 'codigo', v_codigo,
                                                                         'modo', p_modo, 'tipo', (select tipo from public.cuestionario where id = v_nuevo)));
  return v_nuevo;
end $$;

/** Etiquetas de una escala: {"es": [...], "en": [...]}, una por valor. Son de presentación y se pueden corregir siempre. */
create function public.admin_pregunta_etiquetas(p_id integer, p_etiquetas jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.pregunta;
begin
  perform privado.exigir_admin();
  select * into v from public.pregunta where id = p_id;
  if not found or v.tipo <> 'escala' then raise exception 'Solo las preguntas de escala tienen etiquetas' using errcode = '22023'; end if;
  if p_etiquetas is not null and (coalesce(jsonb_array_length(p_etiquetas -> 'es'), 0) <> v.escala_max - v.escala_min + 1
     or (p_etiquetas ? 'en' and jsonb_array_length(p_etiquetas -> 'en') <> v.escala_max - v.escala_min + 1)) then
    raise exception 'Hace falta una etiqueta por cada valor de la escala (%)', v.escala_max - v.escala_min + 1 using errcode = '22023';
  end if;
  update public.pregunta set etiquetas = p_etiquetas where id = p_id;
  perform privado.registrar('pregunta_etiquetas', jsonb_build_object('codigo', v.codigo_diccionario));
end $$;

-- «Otras encuestas»: las cerradas que no son de satisfacción y que cada rol puede ver ----------------------------------

create function public.otras_encuestas() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'codigo', c.codigo, 'curso', cu.nombre, 'titulo', c.titulo, 'colectivo', c.colectivo, 'etapa', c.etapa,
      'bloques', (select jsonb_agg(jsonb_build_object('codigo', b.codigo, 'nombre', b.nombre, 'entra_en_media', b.entra_en_media,
                    'preguntas', (select jsonb_agg(jsonb_build_object('codigo', p.codigo_diccionario, 'texto', coalesce(pv.texto_es, p.texto_es),
                                    'tipo', p.tipo, 'min', p.escala_min, 'max', p.escala_max, 'etiquetas', p.etiquetas,
                                    'por_asignatura', pc.por_asignatura) order by pc.orden, p.id)
                                  from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
                                  left join public.pregunta_version pv on pv.pregunta_id = p.id and pv.version = pc.version
                                  where pc.bloque_id = b.id)) order by b.orden, b.id)
                  from public.bloque b where b.cuestionario_id = c.id
                    and exists (select 1 from public.pregunta_cuestionario pc where pc.bloque_id = b.id))
    ) order by cu.nombre desc, c.titulo)
    from public.cuestionario c join public.curso cu on cu.id = c.curso_id
    where c.estado = 'cerrada' and c.tipo = 'otra'
      and (v_perfil.rol <> 'coordinacion'
           or (c.colectivo = 'alumnos' and c.etapa = v_perfil.etapa)
           or c.colectivo = 'familias')), '[]');
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.admin_cuestionario_copiar(integer, text, text, text, text, text)', 'public.admin_pregunta_etiquetas(integer, jsonb)',
                           'public.otras_encuestas()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
