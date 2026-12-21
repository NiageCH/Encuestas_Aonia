-- Fase 2: borrado automático por plazos (decisión del inventario: configurable; por defecto, respuestas 5 cursos y registro
-- de descargas 2 años).
--
-- - Respuestas: un curso se conserva los N cursos escolares desde el suyo (con 5, 2025/26 hasta 2029/30). Al pasar el plazo,
--   administración recibe un aviso y, 30 días después, se borran sus respuestas (también las abiertas) y los enlaces y
--   envíos de informes (llevan correos). Queda la estructura del curso (encuestas, preguntas, grupos, profesorado) y lo que
--   se ha descargado. Si en esos 30 días se amplía el plazo, no se borra nada.
-- - Registro de descargas: se borran las entradas de más de N años (la única vía por la que el disparador lo permite).
-- - Lo ejecuta pg_cron cada día a las 05:30 UTC, antes del correo de avisos (privado.programar_avisos, que ejecuta Niage al
--   desplegar). La migración no programa nada.

insert into privado.ajuste (clave, valor) values ('plazo_respuestas_cursos', '5'), ('plazo_descargas_anos', '2')
  on conflict (clave) do nothing;

alter table privado.aviso_admin drop constraint aviso_admin_tipo_check;
alter table privado.aviso_admin add constraint aviso_admin_tipo_check
  check (tipo in ('sin_uso_90', 'fallo_envio', 'limite_intentos', 'clave_caduca', 'borrado_proximo', 'borrado_hecho'));

create function privado.plazo(p_clave text) returns integer language sql stable security definer set search_path = '' as $$
  select valor::int from privado.ajuste where clave = p_clave
$$;

-- Curso escolar en curso: empieza el 1 de septiembre (hora de Madrid).
create function privado.inicio_curso_actual() returns integer language sql stable set search_path = '' as $$
  select extract(year from now() at time zone 'Europe/Madrid')::int
         - case when extract(month from now() at time zone 'Europe/Madrid') < 9 then 1 else 0 end
$$;

-- Cursos con respuestas guardadas: cuántas y desde cuándo se pueden borrar.
create function privado.cursos_con_respuestas() returns table (curso_id smallint, curso text, respuestas bigint, abiertas bigint, se_borra date, vencido boolean)
language sql stable security definer set search_path = '' as $$
  select cu.id, cu.nombre,
         (select count(*) from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id where c.curso_id = cu.id),
         (select count(*) from privado.respuesta_abierta ra join public.pregunta_abierta pa on pa.id = ra.pregunta_id
            join public.cuestionario c on c.id = pa.cuestionario_id where c.curso_id = cu.id),
         make_date(left(cu.nombre, 4)::int + privado.plazo('plazo_respuestas_cursos'), 9, 1),
         privado.inicio_curso_actual() - left(cu.nombre, 4)::int >= privado.plazo('plazo_respuestas_cursos')
  from public.curso cu
  where cu.nombre ~ '^\d{4}/\d{2}$'
    and (exists (select 1 from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id where c.curso_id = cu.id)
         or exists (select 1 from privado.respuesta_abierta ra join public.pregunta_abierta pa on pa.id = ra.pregunta_id
                      join public.cuestionario c on c.id = pa.cuestionario_id where c.curso_id = cu.id))
$$;

-- El registro de descargas solo se borra por plazo (marca de la transacción que pone privado.borrar_por_plazo).
create or replace function privado.descarga_inalterable() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if old.accion = 'descarga' and not (current_setting('privado.borrado_plazo', true) = 'si'
        and old.fecha < now() - make_interval(years => privado.plazo('plazo_descargas_anos'))) then
      raise exception 'El registro de descargas no se puede borrar' using errcode = '42501';
    end if;
    return old;
  end if;
  if (old.accion = 'descarga' or new.accion = 'descarga')
     and (new.accion, new.detalle, new.fecha) is distinct from (old.accion, old.detalle, old.fecha) then
    raise exception 'El registro de descargas no se puede cambiar' using errcode = '42501';
  end if;
  return new;
end $$;

create function privado.borrar_por_plazo() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_descargas integer;
  v_aviso privado.aviso_admin;
  k record;
  v_resp integer;
  v_abiertas integer;
  v_enlaces integer;
  v_hechos jsonb := '[]';
  v_avisados jsonb := '[]';
begin
  -- Registro de descargas.
  perform set_config('privado.borrado_plazo', 'si', true);
  delete from public.registro_actividad
  where accion = 'descarga' and fecha < now() - make_interval(years => privado.plazo('plazo_descargas_anos'));
  get diagnostics v_descargas = row_count;
  perform set_config('privado.borrado_plazo', '', true);
  if v_descargas > 0 then
    insert into public.registro_actividad (usuario_id, accion, detalle)
    values (null, 'borrado_plazo', jsonb_build_object('descargas', v_descargas, 'anos', privado.plazo('plazo_descargas_anos')));
  end if;

  -- Un aviso que ya no toca (se amplió el plazo) se quita, para avisar de nuevo con 30 días si vuelve a vencer.
  delete from privado.aviso_admin a
  where a.tipo = 'borrado_proximo'
    and not exists (select 1 from privado.cursos_con_respuestas() x where x.vencido and a.clave = 'borrado_proximo:' || x.curso);

  for k in select * from privado.cursos_con_respuestas() where vencido order by curso loop
    select * into v_aviso from privado.aviso_admin where clave = 'borrado_proximo:' || k.curso;
    if not found then
      insert into privado.aviso_admin (tipo, clave, detalle)
      values ('borrado_proximo', 'borrado_proximo:' || k.curso, jsonb_build_object('curso', k.curso, 'respuestas', k.respuestas,
              'abiertas', k.abiertas, 'cursos', privado.plazo('plazo_respuestas_cursos'), 'fecha_borrado', current_date + 30));
      v_avisados := v_avisados || to_jsonb(k.curso);
    elsif v_aviso.creado <= now() - interval '30 days' then
      delete from privado.respuesta_abierta ra using public.pregunta_abierta pa, public.cuestionario c
      where pa.id = ra.pregunta_id and c.id = pa.cuestionario_id and c.curso_id = k.curso_id;
      get diagnostics v_abiertas = row_count;
      delete from privado.respuesta r using public.cuestionario c where c.id = r.cuestionario_id and c.curso_id = k.curso_id;
      get diagnostics v_resp = row_count;
      delete from privado.enlace_informe where curso_id = k.curso_id;
      get diagnostics v_enlaces = row_count;
      delete from privado.envio where curso_id = k.curso_id;
      update public.cuestionario set estado = 'cerrada' where curso_id = k.curso_id and estado <> 'cerrada';
      delete from privado.aviso_admin where id = v_aviso.id;
      insert into privado.aviso_admin (tipo, clave, detalle)
      values ('borrado_hecho', 'borrado_hecho:' || k.curso, jsonb_build_object('curso', k.curso, 'respuestas', v_resp, 'abiertas', v_abiertas))
      on conflict (clave) do nothing;
      insert into public.registro_actividad (usuario_id, accion, detalle)
      values (null, 'borrado_plazo', jsonb_build_object('curso', k.curso, 'respuestas', v_resp, 'abiertas', v_abiertas,
              'enlaces_informe', v_enlaces, 'cursos', privado.plazo('plazo_respuestas_cursos')));
      v_hechos := v_hechos || to_jsonb(k.curso);
    end if;
  end loop;
  return jsonb_build_object('descargas', v_descargas, 'avisados', v_avisados, 'borrados', v_hechos);
end $$;
revoke all on function privado.borrar_por_plazo() from public, anon, authenticated;

-- Pestaña «Avisos»: los plazos, qué curso se borra y cuándo, y cuántas descargas pasan del plazo.
create function public.admin_plazos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return jsonb_build_object(
    'respuestas_cursos', privado.plazo('plazo_respuestas_cursos'),
    'descargas_anos', privado.plazo('plazo_descargas_anos'),
    'cursos', coalesce((select jsonb_agg(jsonb_build_object('curso', x.curso, 'respuestas', x.respuestas, 'abiertas', x.abiertas,
                         'se_borra', x.se_borra, 'vencido', x.vencido,
                         'aviso', (select a.detalle ->> 'fecha_borrado' from privado.aviso_admin a where a.clave = 'borrado_proximo:' || x.curso))
                         order by x.curso) from privado.cursos_con_respuestas() x), '[]'),
    'descargas', (select count(*) from public.registro_actividad where accion = 'descarga'),
    'descargas_vencidas', (select count(*) from public.registro_actividad where accion = 'descarga'
                           and fecha < now() - make_interval(years => privado.plazo('plazo_descargas_anos'))),
    'programado', exists (select 1 from cron.job where jobname = 'borrado-plazos' and active));
end $$;

create function public.admin_plazos_guardar(p_respuestas_cursos integer, p_descargas_anos integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v_antes jsonb := jsonb_build_object('respuestas_cursos', privado.plazo('plazo_respuestas_cursos'), 'descargas_anos', privado.plazo('plazo_descargas_anos'));
begin
  perform privado.exigir_admin();
  if p_respuestas_cursos is null or p_respuestas_cursos not between 1 and 10 then
    raise exception 'El plazo de las respuestas va de 1 a 10 cursos' using errcode = '22023';
  end if;
  if p_descargas_anos is null or p_descargas_anos not between 1 and 10 then
    raise exception 'El plazo del registro de descargas va de 1 a 10 años' using errcode = '22023';
  end if;
  if v_antes = jsonb_build_object('respuestas_cursos', p_respuestas_cursos, 'descargas_anos', p_descargas_anos) then return; end if;
  update privado.ajuste set valor = p_respuestas_cursos::text where clave = 'plazo_respuestas_cursos';
  update privado.ajuste set valor = p_descargas_anos::text where clave = 'plazo_descargas_anos';
  perform privado.registrar('plazos_conservacion', jsonb_build_object('antes', v_antes,
    'despues', jsonb_build_object('respuestas_cursos', p_respuestas_cursos, 'descargas_anos', p_descargas_anos)));
end $$;

revoke all on function public.admin_plazos(), public.admin_plazos_guardar(integer, integer) from public, anon;
grant execute on function public.admin_plazos(), public.admin_plazos_guardar(integer, integer) to authenticated;

-- La programación diaria incluye ahora el borrado por plazos (SQL puro, sin Vault), media hora antes del correo de avisos.
create or replace function privado.programar_avisos() returns text
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from vault.decrypted_secrets where name in ('avisos_url', 'avisos_clave')) < 2 then
    return 'Faltan avisos_url o avisos_clave en Vault: no se programa nada';
  end if;
  perform cron.schedule('borrado-plazos', '30 5 * * *', 'select privado.borrar_por_plazo()');
  perform cron.schedule('avisos-administracion', '0 6 * * *', $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'avisos_url'),
      headers := jsonb_build_object('Content-Type', 'application/json',
                                    'x-clave-avisos', (select decrypted_secret from vault.decrypted_secrets where name = 'avisos_clave')),
      body := '{}'::jsonb)
  $job$);
  return 'Programado: borrado por plazos a las 05:30 UTC y avisos a las 06:00 UTC, todos los días';
end $$;
revoke all on function privado.programar_avisos() from public, anon, authenticated;
