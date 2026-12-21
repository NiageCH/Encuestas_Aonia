-- Fase 2: pantalla «Profesorado del curso» (plan de autonomía del 04/11/2026). Solo administración.
--
-- Hasta ahora el profesorado entraba solo con la asignación (plantilla o listado de Alexia). Aquí se da de alta, se corrige
-- y se da de baja a una persona sin subir ningún fichero:
-- - Alta: nombre, apellidos, correo del Colegio (@sfpaula.com; se puede dejar vacío, y entonces el envío la deja fuera y
--   lo avisa), departamento del curso y situación. Si el correo ya es de alguien de otro curso, es esa misma persona.
-- - Edición: el nombre y el correo son de la persona (valen para todos sus cursos) y se pueden corregir siempre, también con
--   encuestas publicadas (por ejemplo, un correo mal escrito antes del envío). El departamento es del curso y, como cambia
--   los informes de jefatura, no se toca con encuestas del curso publicadas o cerradas (igual que la asignación).
-- - Baja: la situación en el curso («alta» o «baja»), como en la columna «Situación» de la asignación. Siempre.
-- - Quitar del curso: solo si no tiene valoraciones ni informes enviados en ese curso, y sin encuestas publicadas o cerradas.
--   Quita sus clases, tutorías y cargos del curso. Si ya no queda nada suyo en ningún curso, se borra la persona.
-- Todo queda en el registro.

create function privado.dominio_profesorado() returns text
language sql immutable set search_path = '' as $$ select 'sfpaula.com' $$;

-- Correo normalizado (minúsculas, sin espacios) o null; error si no es del Colegio.
create function privado.correo_profesorado(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := nullif(lower(btrim(coalesce(p, ''))), '');
begin
  if v is not null and v !~ ('^[^@\s]+@' || replace(privado.dominio_profesorado(), '.', '\.') || '$') then
    raise exception 'El correo tiene que ser del Colegio (@%): %', privado.dominio_profesorado(), v using errcode = '22023';
  end if;
  return v;
end $$;

-- Qué impide quitar a un docente de un curso (null si nada).
create function privado.profesorado_no_quitable(p_curso smallint, p_docente integer) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when exists (select 1 from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id
                 join public.cuestionario c on c.id = r.cuestionario_id
                 where rd.docente_id = p_docente and c.curso_id = p_curso) then 'valoraciones'
    when exists (select 1 from privado.enlace_informe e where e.persona_id = p_docente and e.curso_id = p_curso) then 'informes'
  end
$$;

create function public.admin_profesorado(p_curso text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_curso smallint;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  return jsonb_build_object(
    'bloqueo', privado.asignacion_bloqueo(v_curso),
    'dominio', privado.dominio_profesorado(),
    'departamentos', coalesce((select jsonb_agg(d.nombre order by d.nombre) from public.departamento d where d.curso_id = v_curso), '[]'),
    'docentes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'nombre', p.nombre, 'apellidos', p.apellidos, 'correo', p.correo,
               'departamento', d.nombre, 'situacion', dc.situacion,
               'clases', (select count(*) from public.asignacion_docente a where a.docente_id = p.id and a.curso_id = v_curso),
               'otros_cursos', (select count(*) from public.docente_curso o where o.docente_id = p.id and o.curso_id <> v_curso),
               'no_quitable', privado.profesorado_no_quitable(v_curso, p.id))
             order by p.apellidos, p.nombre)
      from public.docente_curso dc
      join public.persona_responsable p on p.id = dc.docente_id
      left join public.departamento d on d.id = dc.departamento_id
      where dc.curso_id = v_curso), '[]'));
end $$;

/*
p_docente: {id?, nombre, apellidos, correo, departamento, situacion}. Sin id: alta en el curso (si el correo es de alguien
de otro curso, se reutiliza esa persona). Con id: edición. Devuelve {id, alta: bool}.
*/
create function public.admin_profesorado_guardar(p_curso text, p_docente jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_curso smallint;
  v_id integer := nullif(p_docente ->> 'id', '')::integer;
  v_nombre text := btrim(coalesce(p_docente ->> 'nombre', ''));
  v_apellidos text := btrim(coalesce(p_docente ->> 'apellidos', ''));
  v_correo text := privado.correo_profesorado(p_docente ->> 'correo');
  v_dep_nombre text := nullif(btrim(coalesce(p_docente ->> 'departamento', '')), '');
  v_situacion text := coalesce(nullif(p_docente ->> 'situacion', ''), 'alta');
  v_dep integer;
  v_otro integer;
  v_antes record;
  v_alta boolean := false;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  if v_nombre = '' or v_apellidos = '' then raise exception 'Faltan el nombre o los apellidos' using errcode = '22023'; end if;
  if v_situacion not in ('alta', 'baja') then raise exception 'Situación no válida: %', v_situacion using errcode = '22023'; end if;
  if v_dep_nombre is not null then
    select id into v_dep from public.departamento where curso_id = v_curso and nombre = v_dep_nombre;
    if v_dep is null then raise exception 'El departamento % no es de este curso', v_dep_nombre using errcode = '22023'; end if;
  end if;
  select id into v_otro from public.persona_responsable where correo = v_correo and v_correo is not null;

  if v_id is null then
    if v_otro is not null then
      if exists (select 1 from public.docente_curso where curso_id = v_curso and docente_id = v_otro) then
        raise exception 'Ya hay alguien con el correo % en este curso', v_correo using errcode = '23505';
      end if;
      v_id := v_otro;   -- la misma persona de otro curso: se corrige su nombre si ha cambiado
      update public.persona_responsable set nombre = v_nombre, apellidos = v_apellidos where id = v_id;
    else
      insert into public.persona_responsable (nombre, apellidos, correo, departamento_id, situacion)
      values (v_nombre, v_apellidos, v_correo, v_dep, v_situacion) returning id into v_id;
    end if;
    if v_dep is not null then perform privado.cursos_bloqueo(v_curso, 'los departamentos del profesorado'); end if;
    insert into public.docente_curso (curso_id, docente_id, departamento_id, situacion) values (v_curso, v_id, v_dep, v_situacion);
    v_alta := true;
    perform privado.registrar('profesorado_alta', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'docente', v_id,
      'nombre', v_nombre || ' ' || v_apellidos, 'correo', v_correo, 'departamento', v_dep_nombre, 'otro_curso', v_otro is not null)));
  else
    select p.nombre, p.apellidos, p.correo, dc.departamento_id, d.nombre as departamento, dc.situacion into v_antes
    from public.docente_curso dc join public.persona_responsable p on p.id = dc.docente_id
    left join public.departamento d on d.id = dc.departamento_id
    where dc.curso_id = v_curso and dc.docente_id = v_id for update of dc, p;
    if not found then raise exception 'Esa persona no está en el profesorado de %', p_curso using errcode = 'P0002'; end if;
    if v_otro is not null and v_otro <> v_id then
      raise exception 'El correo % ya es de otra persona', v_correo using errcode = '23505';
    end if;
    if v_antes.departamento_id is distinct from v_dep then
      perform privado.cursos_bloqueo(v_curso, 'los departamentos del profesorado');
    end if;
    update public.persona_responsable set nombre = v_nombre, apellidos = v_apellidos, correo = v_correo where id = v_id;
    update public.docente_curso set departamento_id = v_dep, situacion = v_situacion where curso_id = v_curso and docente_id = v_id;
    perform privado.registrar('profesorado_edicion', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'docente', v_id,
      'nombre', v_nombre || ' ' || v_apellidos,
      'cambios', (select jsonb_object_agg(k, jsonb_build_object('antes', a, 'despues', b)) from (values
          ('nombre', v_antes.nombre || ' ' || v_antes.apellidos, v_nombre || ' ' || v_apellidos),
          ('correo', v_antes.correo, v_correo),
          ('departamento', v_antes.departamento, v_dep_nombre),
          ('situacion', v_antes.situacion, v_situacion)) x(k, a, b) where a is distinct from b))));
  end if;
  return jsonb_build_object('id', v_id, 'alta', v_alta);
end $$;

create function public.admin_profesorado_quitar(p_curso text, p_id integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_curso smallint;
  v_p record;
  v_motivo text;
  v_borrada boolean := false;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  select p.nombre, p.apellidos, p.correo into v_p from public.docente_curso dc join public.persona_responsable p on p.id = dc.docente_id
  where dc.curso_id = v_curso and dc.docente_id = p_id for update of dc;
  if not found then raise exception 'Esa persona no está en el profesorado de %', p_curso using errcode = 'P0002'; end if;
  perform privado.cursos_bloqueo(v_curso, 'el profesorado');
  v_motivo := privado.profesorado_no_quitable(v_curso, p_id);
  if v_motivo = 'valoraciones' then
    raise exception 'Tiene valoraciones del alumnado en %: no se puede quitar. Dale de baja.', p_curso using errcode = 'P0001';
  elsif v_motivo = 'informes' then
    raise exception 'Se le han enviado informes de %: no se puede quitar. Dale de baja.', p_curso using errcode = 'P0001';
  end if;
  delete from public.asignacion_docente where curso_id = v_curso and docente_id = p_id;
  delete from public.tutoria where curso_id = v_curso and persona_id = p_id;
  delete from public.cargo where curso_id = v_curso and persona_id = p_id;
  delete from public.docente_curso where curso_id = v_curso and docente_id = p_id;
  if not exists (select 1 from public.docente_curso where docente_id = p_id)
     and not exists (select 1 from public.asignacion_docente where docente_id = p_id)
     and not exists (select 1 from public.tutoria where persona_id = p_id)
     and not exists (select 1 from public.cargo where persona_id = p_id)
     and not exists (select 1 from public.responsable_servicio where persona_id = p_id)
     and not exists (select 1 from privado.respuesta_docente where docente_id = p_id)
     and not exists (select 1 from privado.enlace_informe where persona_id = p_id) then
    delete from public.persona_responsable where id = p_id;
    v_borrada := true;
  end if;
  perform privado.registrar('profesorado_quitado', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'docente', p_id,
    'nombre', v_p.nombre || ' ' || v_p.apellidos, 'correo', v_p.correo, 'persona_borrada', v_borrada)));
  return jsonb_build_object('persona_borrada', v_borrada);
end $$;

revoke all on function public.admin_profesorado(text), public.admin_profesorado_guardar(text, jsonb),
  public.admin_profesorado_quitar(text, integer) from public, anon;
grant execute on function public.admin_profesorado(text), public.admin_profesorado_guardar(text, jsonb),
  public.admin_profesorado_quitar(text, integer) to authenticated;
revoke all on function privado.profesorado_no_quitable(smallint, integer) from public, anon, authenticated;
