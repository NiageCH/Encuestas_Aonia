-- Fase 2: avisos por correo a administración (decisión del 21/12/2026).
--
-- Una vez al día, un resumen por correo a las cuentas de administración activas con lo que ha pasado y no se ha avisado:
-- - sin_uso_90:      accesos activos que llevan más de 90 días sin entrar (revisar si siguen en el Colegio);
-- - fallo_envio:     informes que no se han podido enviar por correo en un envío;
-- - limite_intentos: enlaces de informe con demasiados intentos fallidos en un minuto (la alerta que ya anotaba el registro);
-- - clave_caduca:    claves y certificados de la lista que caducan en 30 días, en 7 o que ya han caducado.
-- Cada aviso se anota una sola vez (clave única) y se marca al enviarse; si el correo falla, se reintenta al día siguiente.
-- La lista de claves guarda solo el nombre, para qué sirve y cuándo caduca: nunca el valor.
--
-- Lo programa pg_cron, que llama a la Edge Function avisos-administracion con la dirección y la clave guardadas en Vault
-- (privado.programar_avisos, que ejecuta Niage al desplegar: docs/DESPLIEGUE.md). Sin esas dos claves no se programa nada.

create extension if not exists pg_cron;
create extension if not exists pg_net;

create table privado.aviso_admin (
  id        bigint generated always as identity primary key,
  tipo      text not null check (tipo in ('sin_uso_90', 'fallo_envio', 'limite_intentos', 'clave_caduca')),
  clave     text not null unique,
  detalle   jsonb not null default '{}',
  creado    timestamptz not null default now(),
  enviado   timestamptz,
  intentos  smallint not null default 0,
  error     text
);

create table privado.clave_caducidad (
  nombre           text primary key check (btrim(nombre) <> ''),
  para_que         text,
  caduca           date not null,
  actualizado      timestamptz not null default now(),
  actualizado_por  uuid
);

create function privado.generar_avisos() returns integer
language plpgsql security definer set search_path = '' as $$
declare v_antes integer := (select count(*) from privado.aviso_admin);
begin
  -- Accesos activos sin entrar en 90 días (una vez por cada último acceso: si vuelve a entrar y pasan otros 90, otra).
  insert into privado.aviso_admin (tipo, clave, detalle)
  select 'sin_uso_90', format('sin_uso_90:%s:%s', p.id, u.last_sign_in_at::date),
         jsonb_build_object('nombre', p.nombre, 'correo', u.email, 'rol', p.rol, 'ultimo_acceso', u.last_sign_in_at)
  from public.usuario_perfil p join auth.users u on u.id = p.id
  where p.activo and u.last_sign_in_at < now() - interval '90 days'
  on conflict (clave) do nothing;

  -- Informes que no salieron en un envío (uno por envío, con cuántos y un ejemplo del error).
  insert into privado.aviso_admin (tipo, clave, detalle)
  select 'fallo_envio', format('fallo_envio:%s', e.envio_id),
         jsonb_build_object('envio', e.envio_id, 'curso', (select nombre from public.curso where id = min(e.curso_id)),
                            'fallos', count(*), 'prueba', bool_or(e.prueba), 'error', left(min(e.error), 200))
  from privado.enlace_informe e
  where e.error is not null and e.anulado is null and e.envio_id is not null
  group by e.envio_id
  on conflict (clave) do nothing;

  -- Límite de intentos en los enlaces de informe (privado.fallo_enlace ya lo anota en el registro).
  insert into privado.aviso_admin (tipo, clave, detalle)
  select 'limite_intentos', format('limite_intentos:%s', r.id), jsonb_build_object('fecha', r.fecha) || r.detalle
  from public.registro_actividad r
  where r.accion = 'alerta_enlaces' and r.fecha > now() - interval '30 days'
  on conflict (clave) do nothing;

  -- Claves: a 30 días, a 7 y caducada (cada tramo una vez por fecha de caducidad).
  insert into privado.aviso_admin (tipo, clave, detalle)
  select 'clave_caduca', format('clave_caduca:%s:%s:%s', k.nombre, k.caduca, x.tramo),
         jsonb_build_object('nombre', k.nombre, 'para_que', k.para_que, 'caduca', k.caduca, 'tramo', x.tramo)
  from privado.clave_caducidad k,
       lateral (select case when k.caduca < current_date then 'caducada' when k.caduca <= current_date + 7 then '7' else '30' end as tramo) x
  where k.caduca <= current_date + 30
  on conflict (clave) do nothing;

  return (select count(*) from privado.aviso_admin) - v_antes;
end $$;

-- Para la Edge Function (clave de servicio): genera los avisos y devuelve los pendientes y a quién mandarlos.
create function public.avisos_para_enviar() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.generar_avisos();
  return jsonb_build_object(
    'avisos', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tipo', a.tipo, 'detalle', a.detalle, 'creado', a.creado) order by a.tipo, a.creado)
                        from privado.aviso_admin a where a.enviado is null and a.intentos < 5), '[]'),
    'destinatarios', coalesce((select jsonb_agg(u.email order by u.email) from public.usuario_perfil p join auth.users u on u.id = p.id
                               where p.activo and p.rol = 'administrador' and u.email is not null), '[]'));
end $$;

create function public.avisos_marcar(p_ids bigint[], p_enviado boolean, p_error text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_enviado then
    update privado.aviso_admin set enviado = now(), error = null where id = any(p_ids);
  else
    update privado.aviso_admin set intentos = intentos + 1, error = left(p_error, 300) where id = any(p_ids);
  end if;
  insert into public.registro_actividad (usuario_id, accion, detalle)
  values (null, 'avisos_administracion', jsonb_strip_nulls(jsonb_build_object('avisos', cardinality(p_ids), 'enviado', p_enviado, 'error', left(p_error, 200))));
end $$;

revoke all on function public.avisos_para_enviar(), public.avisos_marcar(bigint[], boolean, text) from public, anon, authenticated;
grant execute on function public.avisos_para_enviar(), public.avisos_marcar(bigint[], boolean, text) to service_role;

-- Pestaña «Avisos» de Accesos: los últimos avisos, la lista de claves y si el envío diario está programado.
create function public.admin_avisos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return jsonb_build_object(
    'avisos', coalesce((select jsonb_agg(x order by x.creado desc) from (
                select a.id, a.tipo, a.detalle, a.creado, a.enviado, a.intentos, a.error
                from privado.aviso_admin a order by a.creado desc limit 50) x), '[]'),
    'claves', coalesce((select jsonb_agg(jsonb_build_object('nombre', k.nombre, 'para_que', k.para_que, 'caduca', k.caduca,
                                                            'dias', k.caduca - current_date) order by k.caduca)
                        from privado.clave_caducidad k), '[]'),
    'programado', exists (select 1 from cron.job where jobname = 'avisos-administracion' and active));
end $$;

create function public.admin_clave_guardar(p_nombre text, p_para_que text, p_caduca date) returns void
language plpgsql security definer set search_path = '' as $$
declare v_nombre text := btrim(coalesce(p_nombre, ''));
begin
  perform privado.exigir_admin();
  if v_nombre = '' then raise exception 'Falta el nombre de la clave' using errcode = '22023'; end if;
  if p_caduca is null then raise exception 'Falta la fecha de caducidad' using errcode = '22023'; end if;
  insert into privado.clave_caducidad (nombre, para_que, caduca, actualizado, actualizado_por)
  values (v_nombre, nullif(btrim(coalesce(p_para_que, '')), ''), p_caduca, now(), auth.uid())
  on conflict (nombre) do update set para_que = excluded.para_que, caduca = excluded.caduca, actualizado = now(), actualizado_por = auth.uid();
  perform privado.registrar('clave_caducidad', jsonb_build_object('nombre', v_nombre, 'caduca', p_caduca));
end $$;

create function public.admin_clave_borrar(p_nombre text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  delete from privado.clave_caducidad where nombre = p_nombre;
  if not found then raise exception 'Esa clave no está en la lista' using errcode = 'P0002'; end if;
  perform privado.registrar('clave_caducidad_borrada', jsonb_build_object('nombre', p_nombre));
end $$;

revoke all on function public.admin_avisos(), public.admin_clave_guardar(text, text, date), public.admin_clave_borrar(text) from public, anon;
grant execute on function public.admin_avisos(), public.admin_clave_guardar(text, text, date), public.admin_clave_borrar(text) to authenticated;

-- Programación diaria (07:00 en Madrid en invierno: 06:00 UTC). La dirección de la función y su clave están en Vault
-- («avisos_url» y «avisos_clave»); la clave es la misma que el secreto AVISOS_CLAVE de la Edge Function.
create function privado.programar_avisos() returns text
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from vault.decrypted_secrets where name in ('avisos_url', 'avisos_clave')) < 2 then
    return 'Faltan avisos_url o avisos_clave en Vault: no se programa nada';
  end if;
  perform cron.schedule('avisos-administracion', '0 6 * * *', $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'avisos_url'),
      headers := jsonb_build_object('Content-Type', 'application/json',
                                    'x-clave-avisos', (select decrypted_secret from vault.decrypted_secrets where name = 'avisos_clave')),
      body := '{}'::jsonb)
  $job$);
  return 'Programado: todos los días a las 06:00 UTC';
end $$;
revoke all on function privado.programar_avisos() from public, anon, authenticated;
