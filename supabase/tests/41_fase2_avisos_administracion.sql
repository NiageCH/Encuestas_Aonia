-- Fase 2: avisos por correo a administración. Qué genera cada aviso (una sola vez), qué recibe la Edge Function (solo con
-- la clave de servicio), cómo se marcan y la pestaña «Avisos» con la lista de claves (solo administración).
begin;
\ir fixtures/datos_ejemplo.psql
select plan(22);

set local role postgres;
-- Solo los avisos de esta prueba.
delete from privado.aviso_admin;
-- Solo las cuentas de la prueba: la base local puede tener otras (usuarios de prueba de preparar_local.sh).
update public.usuario_perfil set activo = false where id not in (select id from auth.users where email like '%@ejemplo.test');
update auth.users set last_sign_in_at = now() where id in (select id from public.usuario_perfil);
create function pg_temp.ids(p_tipo text) returns bigint[] language sql security definer as $$ select array_agg(id) from privado.aviso_admin where tipo = p_tipo $$;
grant execute on all functions in schema pg_temp to authenticated, service_role;

-- 90 días sin uso ------------------------------------------------------------------------------------------------------------
update auth.users set last_sign_in_at = now() - interval '120 days' where email = 'direccion@ejemplo.test';
update auth.users set last_sign_in_at = now() - interval '120 days' where email = 'inactivo@ejemplo.test';
select is(privado.generar_avisos(), 1, 'un acceso activo sin entrar en 90 días genera un aviso (el desactivado, no)');
select is((select detalle ->> 'correo' from privado.aviso_admin where tipo = 'sin_uso_90'), 'direccion@ejemplo.test', 'con su correo');
select is(privado.generar_avisos(), 0, 'y solo una vez');
update auth.users set last_sign_in_at = now() - interval '91 days' where email = 'direccion@ejemplo.test';
select is(privado.generar_avisos(), 1, 'si vuelve a entrar y pasan otros 90 días, otro');

-- Fallo de envío ---------------------------------------------------------------------------------------------------------------
insert into privado.envio (curso_id, creado_por, seleccion, prueba)
  select id, '00000000-0000-0000-0000-00000000000a', '{}', true from public.curso where nombre = '2000/01';
insert into privado.enlace_informe (envio_id, curso_id, persona_id, tipo, destinatario, prueba, token_hash, caduca, error)
  select e.id, e.curso_id, (select id from public.persona_responsable where correo = 'docente.uno@ejemplo.test'), 'profesor', 'rodrigo@niage.es', true,
         md5(random()::text), now() + interval '30 days', 'Conexión rechazada por el servidor de correo'
  from privado.envio e order by e.id desc limit 1;
select is(privado.generar_avisos(), 1, 'un informe que no salió genera un aviso por envío');
select is((select (detalle ->> 'fallos')::int from privado.aviso_admin where tipo = 'fallo_envio'), 1, 'con cuántos fallaron');

-- Límite de intentos ---------------------------------------------------------------------------------------------------------
insert into public.registro_actividad (usuario_id, accion, detalle) values (null, 'alerta_enlaces', '{"intentos": 20, "minutos": 1}');
select is(privado.generar_avisos(), 1, 'la alerta de intentos del registro genera un aviso');

-- Claves ------------------------------------------------------------------------------------------------------------------------
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$select public.admin_clave_guardar('Contraseña SMTP de Brevo', 'Correo de la plataforma', current_date + 20)$$, 'administración apunta una clave con su caducidad');
select lives_ok($$select public.admin_clave_guardar('Secreto de Microsoft', null, current_date + 200)$$, 'y otra que caduca más tarde');
select is((select jsonb_array_length(public.admin_avisos() -> 'claves')), 2, 'la pestaña las lista');
reset role; set local role postgres;
select is(privado.generar_avisos(), 1, 'a menos de 30 días, aviso (la de 200 días, no)');
update privado.clave_caducidad set caduca = current_date + 5 where nombre = 'Contraseña SMTP de Brevo';
select is(privado.generar_avisos(), 1, 'a menos de 7 días, otro');
select is(privado.generar_avisos(), 0, 'y no se repite');
select is((select count(*)::int from information_schema.columns where table_schema = 'privado' and table_name = 'clave_caducidad'
           and column_name ~ '(valor|secreto|clave$)'), 0, 'la lista nunca guarda el valor de la clave');

-- Lo que recibe la Edge Function ------------------------------------------------------------------------------------------------
set local role service_role;
select is((select jsonb_array_length(public.avisos_para_enviar() -> 'avisos')), 6, 'la función recibe los pendientes');
select is(public.avisos_para_enviar() -> 'destinatarios', '["admin@ejemplo.test"]'::jsonb, 'para las cuentas de administración activas');
select lives_ok($$select public.avisos_marcar(pg_temp.ids('sin_uso_90'), true)$$, 'marca los enviados');
select lives_ok($$select public.avisos_marcar(pg_temp.ids('clave_caduca'), false, 'SMTP caído')$$, 'y los que fallaron');
select is((select jsonb_array_length(public.avisos_para_enviar() -> 'avisos')), 4, 'los enviados ya no vuelven; los fallidos, sí');
reset role; set local role postgres;
select is((select count(*)::int from public.registro_actividad where accion = 'avisos_administracion'), 2, 'cada envío y cada fallo, en el registro');

-- Permisos ----------------------------------------------------------------------------------------------------------------------
select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok($$select public.admin_avisos()$$, '42501', null, 'Dirección no ve la pestaña de avisos');
select throws_ok($$select public.avisos_para_enviar()$$, '42501', null, 'ni nadie con sesión puede pedir los avisos de la función');

select * from finish();
rollback;
