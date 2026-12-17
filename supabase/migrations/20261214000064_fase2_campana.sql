-- Página «Campaña» de un curso (Fase 2): participación de toda la campaña, preparación y acciones en bloque.
--
-- 1. campana_participacion: recuentos de las encuestas publicadas y cerradas del curso (por grupo, por encuesta y por
--    día), como el «Seguimiento» de cada encuesta. La ven administración y dirección; la coordinación, solo las encuestas
--    del alumnado de su etapa. Solo recuentos, nunca resultados.
-- 2. admin_campana: preparación del curso (lo copiado, asignación, responsables, grupos, una fila por encuesta con lo que
--    le falta para publicarse y avisos). Solo administración.
-- 3. Acciones en bloque, solo administración: mismo periodo (solo borradores, todas o ninguna), generar enlaces y publicar
--    las que estén listas (informando de las demás con su motivo). Repiten las comprobaciones de cada encuesta, porque
--    llaman a las mismas funciones, y dejan una entrada del registro por encuesta, como hasta ahora. Cerrar no se hace en
--    bloque.

-- 1. Participación -----------------------------------------------------------------------------------------------------
create function public.campana_participacion(p_curso text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir(); v_curso smallint;
begin
  perform privado.cerrar_vencidos();
  v_curso := privado.curso_por_nombre(p_curso);
  drop table if exists pg_temp.vis_campana;
  create temp table vis_campana on commit drop as
    select c.* from public.cuestionario c
    where c.curso_id = v_curso and c.estado in ('publicada', 'cerrada')
      and (v_perfil.rol <> 'coordinacion' or (c.colectivo = 'alumnos' and c.etapa = v_perfil.etapa));
  return jsonb_build_object(
    'curso', p_curso,
    'encuestas', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'codigo', c.codigo, 'titulo', c.titulo, 'colectivo', c.colectivo,
        'etapa', c.etapa, 'tipo', c.tipo, 'estado', c.estado, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en,
        'total', (select coalesce(sum(e.recibidas), 0) from public.enlace_respuesta e where e.cuestionario_id = c.id))
        order by c.colectivo, (select orden from public.etapa x where x.codigo = c.etapa), c.codigo) from vis_campana c), '[]'),
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('encuesta', c.codigo, 'grupo', g.nombre, 'etapa', g.etapa, 'nivel', g.nivel,
        'alumnos', g.alumnos, 'recibidas', e.recibidas, 'activo', e.activo)
        order by (select orden from public.etapa x where x.codigo = g.etapa), length(g.nivel), g.nivel, g.nombre, c.codigo)
      from vis_campana c join public.enlace_respuesta e on e.cuestionario_id = c.id join public.grupo g on g.id = e.grupo_id), '[]'),
    -- Por día, solo de la campaña entera (nunca por grupo), como en el seguimiento de cada encuesta.
    'por_dia', coalesce((select jsonb_agg(jsonb_build_object('dia', to_char(d.dia, 'YYYY-MM-DD'), 'n', d.n) order by d.dia)
      from (select d.dia, sum(d.n)::int as n from privado.envio_dia d join vis_campana c on c.id = d.cuestionario_id group by d.dia) d), '[]'));
end $$;

-- 2. Preparación -------------------------------------------------------------------------------------------------------
create function public.admin_campana(p_curso text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_curso smallint; v_cobertura jsonb;
begin
  perform privado.exigir_admin();
  perform privado.cerrar_vencidos();
  v_curso := privado.curso_por_nombre(p_curso);
  v_cobertura := privado.cobertura_grupos(v_curso);
  return jsonb_build_object(
    'curso', p_curso,
    -- Lo copiado al duplicar el curso anterior (si se preparó así) y lo que hay ahora en el curso.
    'duplicado', (select jsonb_build_object('origen', r.detalle ->> 'origen', 'fecha', r.fecha) from public.registro_actividad r
                  where r.accion = 'curso_duplicado' and r.detalle ->> 'destino' = p_curso order by r.fecha desc limit 1),
    'copiado', jsonb_build_object(
      'encuestas', (select count(*) from public.cuestionario where curso_id = v_curso),
      'asignaturas', (select count(*) from public.asignatura where curso_id = v_curso),
      'departamentos', (select count(*) from public.departamento where curso_id = v_curso),
      'responsables', (select count(*) from public.cargo where curso_id = v_curso)),
    'asignacion', jsonb_build_object(
      'asignaciones', (select count(*) from public.asignacion_docente where curso_id = v_curso),
      'docentes', (select count(distinct docente_id) from public.asignacion_docente where curso_id = v_curso),
      'grupos', (select count(*) from public.grupo where curso_id = v_curso),
      'grupos_sin_alumnado', coalesce((select jsonb_agg(g.nombre order by (select orden from public.etapa x where x.codigo = g.etapa), length(g.nivel), g.nivel, g.nombre)
                                       from public.grupo g where g.curso_id = v_curso and g.alumnos is null), '[]'),
      'fecha', (select max(r.fecha) from public.registro_actividad r where r.accion = 'asignacion_docente' and r.detalle ->> 'curso' = p_curso)),
    'responsables', jsonb_build_object(
      'departamentos', (select count(*) from public.departamento where curso_id = v_curso and oficial),
      'departamentos_sin', coalesce((select jsonb_agg(d.nombre order by d.nombre) from public.departamento d
                                     where d.curso_id = v_curso and d.oficial
                                       and not exists (select 1 from public.cargo ca where ca.curso_id = v_curso and ca.tipo = 'jefe_departamento' and ca.ambito = d.nombre)), '[]'),
      'tramos', 4,
      'tramos_sin', coalesce((select jsonb_agg(t.a order by t.o) from unnest(array['infantil', 'y1_y5', 'y6_y9', 'y10_y12']) with ordinality t(a, o)
                              where not exists (select 1 from public.cargo ca where ca.curso_id = v_curso and ca.tipo = 'jefe_equipo' and ca.ambito = t.a)), '[]')),
    'encuestas', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'codigo', c.codigo, 'titulo', c.titulo, 'colectivo', c.colectivo,
        'etapa', c.etapa, 'tipo', c.tipo, 'estado', c.estado, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en,
        'grupos_confirmados', c.grupos_confirmados,
        'enlaces', (select count(*) from public.enlace_respuesta e where e.cuestionario_id = c.id and e.activo),
        'problemas', case when c.estado = 'borrador' then to_jsonb(privado.problemas_publicar(c.id)) else '[]' end,
        'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id))
        order by c.colectivo, (select orden from public.etapa x where x.codigo = c.etapa), c.codigo)
      from public.cuestionario c where c.curso_id = v_curso), '[]'),
    'cobertura', v_cobertura,
    -- Grupos de las encuestas de satisfacción con 0 alumnos/as o menos de 5: su enlace admitiría muy pocas respuestas
    -- y sus resultados saldrían ocultos.
    'grupos_pocos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'alumnos', g.alumnos)
                                order by (select orden from public.etapa x where x.codigo = g.etapa), length(g.nivel), g.nivel, g.nombre)
                              from public.grupo g join jsonb_array_elements(v_cobertura) cb on cb ->> 'grupo' = g.nombre
                              where g.curso_id = v_curso and g.alumnos < 5 and jsonb_array_length(cb -> 'encuestas') > 0), '[]'),
    -- Grupos de una encuesta que ya tiene enlaces, pero no el suyo (por ejemplo, creados después de generarlos).
    'sin_enlace', coalesce((select jsonb_agg(jsonb_build_object('encuesta', c.codigo, 'id', c.id, 'grupo', g.nombre) order by c.codigo, g.nombre)
                            from public.cuestionario c join public.grupo g on g.curso_id = c.curso_id and privado.en_cuestionario(c, g.etapa, g.nivel, g.nombre)
                            where c.curso_id = v_curso and c.colectivo = 'alumnos' and c.estado <> 'cerrada'
                              and exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = c.id)
                              and not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = c.id and e.grupo_id = g.id)), '[]'));
end $$;

-- 3. Acciones en bloque ------------------------------------------------------------------------------------------------
/** Encuestas del curso pedidas, en orden; error si alguna no es del curso. */
create function privado.campana_ids(p_curso text, p_ids integer[]) returns setof public.cuestionario
language plpgsql stable security definer set search_path = '' as $$
declare v_curso smallint := privado.curso_por_nombre(p_curso);
begin
  if coalesce(cardinality(p_ids), 0) = 0 then raise exception 'Marca al menos una encuesta' using errcode = '22023'; end if;
  if exists (select 1 from unnest(p_ids) i where not exists (select 1 from public.cuestionario c where c.id = i and c.curso_id = v_curso)) then
    raise exception 'Hay encuestas que no son del curso %', p_curso using errcode = '22023';
  end if;
  return query select c.* from public.cuestionario c where c.id = any(p_ids) order by c.colectivo, c.codigo;
end $$;

/** Mismo periodo para varias encuestas: solo borradores, y todas o ninguna. */
create function public.admin_campana_periodo(p_curso text, p_ids integer[], p_abre_en timestamptz, p_cierra_en timestamptz) returns integer
language plpgsql security definer set search_path = '' as $$
declare c public.cuestionario; v_no text; v_n integer := 0;
begin
  perform privado.exigir_admin();
  if p_abre_en is null or p_cierra_en is null then raise exception 'Falta el periodo de apertura y cierre' using errcode = '22023'; end if;
  if p_cierra_en <= p_abre_en then raise exception 'El cierre debe ser posterior a la apertura' using errcode = '22023'; end if;
  if p_cierra_en <= now() then raise exception 'La fecha de cierre ya ha pasado' using errcode = '22023'; end if;
  select string_agg(x.codigo, ', ') into v_no from privado.campana_ids(p_curso, p_ids) x where x.estado <> 'borrador';
  if v_no is not null then
    raise exception 'El periodo solo se cambia en borradores, y no lo son: %. No se ha cambiado ninguna', v_no using errcode = 'P0001';
  end if;
  for c in select * from privado.campana_ids(p_curso, p_ids) loop
    update public.cuestionario set abre_en = p_abre_en, cierra_en = p_cierra_en where id = c.id;
    perform privado.registrar('cuestionario_editado', jsonb_build_object('id', c.id, 'codigo', c.codigo, 'cambio', 'periodo', 'en_bloque', true,
                                                                         'abre_en', p_abre_en, 'cierra_en', p_cierra_en));
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;

/** Enlaces de varias encuestas: los de los borradores; de las demás, el motivo. */
create function public.admin_campana_enlaces(p_curso text, p_ids integer[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cuestionario; r jsonb := '[]';
begin
  perform privado.exigir_admin();
  for c in select * from privado.campana_ids(p_curso, p_ids) loop
    if c.estado <> 'borrador' then
      r := r || jsonb_build_object('codigo', c.codigo, 'hecho', false, 'motivo', 'Solo se generan en bloque los enlaces de los borradores');
      continue;
    end if;
    begin
      r := r || jsonb_build_object('codigo', c.codigo, 'hecho', true, 'nuevos', public.admin_enlaces_generar(c.id));
    exception when sqlstate 'P0001' then
      r := r || jsonb_build_object('codigo', c.codigo, 'hecho', false, 'motivo', sqlerrm);
    end;
  end loop;
  return r;
end $$;

/** Publica las encuestas marcadas que estén listas; de las demás, sus motivos. */
create function public.admin_campana_publicar(p_curso text, p_ids integer[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cuestionario; r jsonb := '[]'; v_problemas text[];
begin
  perform privado.exigir_admin();
  for c in select * from privado.campana_ids(p_curso, p_ids) loop
    -- Se comprueba en el momento: publicar una puede cambiar lo que le falta a otra (dos encuestas con los mismos grupos).
    v_problemas := privado.problemas_publicar(c.id);
    if cardinality(v_problemas) > 0 then
      r := r || jsonb_build_object('codigo', c.codigo, 'hecho', false, 'motivos', to_jsonb(v_problemas));
    else
      perform public.admin_cuestionario_publicar(c.id);
      r := r || jsonb_build_object('codigo', c.codigo, 'hecho', true);
    end if;
  end loop;
  return r;
end $$;

revoke execute on function privado.campana_ids(text, integer[]) from public, anon, authenticated;
revoke execute on function public.campana_participacion(text), public.admin_campana(text),
  public.admin_campana_periodo(text, integer[], timestamptz, timestamptz), public.admin_campana_enlaces(text, integer[]),
  public.admin_campana_publicar(text, integer[]) from public, anon;
grant execute on function public.campana_participacion(text), public.admin_campana(text),
  public.admin_campana_periodo(text, integer[], timestamptz, timestamptz), public.admin_campana_enlaces(text, integer[]),
  public.admin_campana_publicar(text, integer[]) to authenticated;
