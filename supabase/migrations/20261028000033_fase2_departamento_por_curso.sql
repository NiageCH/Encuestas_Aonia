-- Departamento y situación de cada docente por curso (decisión del 27/10/2026), antes de que haya encuestas de 2026/27.
-- Hasta ahora los informes leían los de la ficha de la persona (persona_responsable), que solo guarda uno. Desde aquí leen
-- los del curso (docente_curso, que rellena la asignación docente) y, si no hay, los de la ficha cuando su departamento es
-- de ese mismo curso. En 2025/26 dan lo mismo que antes: docente_curso se rellenó con los valores de la ficha
-- (migración 32) y la asignación los escribe iguales. Cambian: la lista de profesores, la media de alumnos por
-- departamento (informes de jefes) y la situación en el informe de cada profesor.

create function privado.departamento_docente(p_docente integer, p_curso smallint) returns integer
language sql stable set search_path = '' as $$
  select coalesce(
    (select dc.departamento_id from public.docente_curso dc where dc.docente_id = p_docente and dc.curso_id = p_curso),
    (select p.departamento_id from public.persona_responsable p join public.departamento d on d.id = p.departamento_id
     where p.id = p_docente and d.curso_id = p_curso))
$$;

create function privado.situacion_docente(p_docente integer, p_curso smallint) returns text
language sql stable set search_path = '' as $$
  select coalesce(
    (select dc.situacion from public.docente_curso dc where dc.docente_id = p_docente and dc.curso_id = p_curso),
    (select p.situacion from public.persona_responsable p where p.id = p_docente))
$$;

CREATE OR REPLACE FUNCTION public.listar_profesores(p_curso text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_perfil public.usuario_perfil := permisos.exigir();
  v_curso  smallint := (select id from public.curso where nombre = p_curso);
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', pr.id, 'nombre', pr.nombre, 'apellidos', pr.apellidos,
             'departamento', dep.nombre, 'situacion', privado.situacion_docente(pr.id, v_curso))
           order by pr.apellidos, pr.nombre)
    from public.persona_responsable pr
    left join public.departamento dep on dep.id = privado.departamento_docente(pr.id, v_curso)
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

CREATE OR REPLACE FUNCTION privado.media_alumnos_departamentos(p_curso text, p_departamentos text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_curso      smallint;
  v_docs       integer[];
  v_f          record;
  v_suma       numeric := 0;
  v_nval       integer := 0;
  v_visibles   integer := 0;
  v_excluidas  integer := 0;
  v_compartidas integer := 0;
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
                                           'media', v_suma / nullif(v_nval, 0)) end,
    'combinaciones_excluidas', v_excluidas);
end $function$;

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
                                  'situacion', privado.situacion_docente(v_docente.id, v_curso)),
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
