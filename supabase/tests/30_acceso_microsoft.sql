-- Acceso con Microsoft (§7.11, decisión del 04/11/2026): con el interruptor apagado todo sigue como hoy; encendido, las
-- cuentas del Colegio solo entran con Microsoft, solo entra quien tiene perfil activo (o la cuenta «solo informe» de un
-- docente, y solo con Microsoft), y el enlace del informe exige la sesión de Microsoft de la cuenta a la que llegó.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(34);

set local role postgres;
update privado.configuracion_envio set modo = 'pruebas';
delete from privado.intento_enlace;

-- Cuentas: una de Niage con perfil, la de emergencia del Colegio, la del destinatario de prueba (Mark, con perfil) y la
-- cuenta «solo informe» de un docente.
insert into auth.users (id, email, aud, role, raw_app_meta_data) values
  ('00000000-0000-0000-0000-000000000020', 'rodrigo@niage.es', 'authenticated', 'authenticated', '{}'),
  ('00000000-0000-0000-0000-000000000021', 'emergencia@sfpaula.com', 'authenticated', 'authenticated', '{}'),
  ('00000000-0000-0000-0000-000000000022', 'mark.polko@sfpaula.com', 'authenticated', 'authenticated', '{}'),
  ('00000000-0000-0000-0000-000000000023', 'docente.uno@sfpaula.com', 'authenticated', 'authenticated', '{"solo_informe": true}'),
  ('00000000-0000-0000-0000-000000000024', 'docente.dos@niage.es', 'authenticated', 'authenticated', '{"solo_informe": true}');
insert into public.usuario_perfil (id, nombre, rol, etapa, activo) values
  ('00000000-0000-0000-0000-000000000020', 'Rodrigo', 'administrador', null, true),
  ('00000000-0000-0000-0000-000000000021', 'Emergencia', 'administrador', null, true),
  ('00000000-0000-0000-0000-000000000022', 'Mark', 'direccion', null, true);
insert into auth.identities (provider_id, user_id, identity_data, provider) values
  ('ms-mark', '00000000-0000-0000-0000-000000000022', '{"email": "mark.polko@sfpaula.com", "sub": "ms-mark"}', 'azure'),
  ('ms-dir', '00000000-0000-0000-0000-00000000000b', '{"email": "direccion@ejemplo.test", "sub": "ms-dir"}', 'azure');

-- Evento del gancho: usuario y métodos de la sesión (amr), como lo manda Supabase Auth.
create function pg_temp.evento(p_id text, variadic p_metodos text[]) returns jsonb language sql as $$
  select jsonb_build_object('user_id', p_id, 'authentication_method', p_metodos[1], 'claims',
    jsonb_build_object('sub', p_id, 'role', 'authenticated', 'aal', 'aal1',
      'amr', (select jsonb_agg(jsonb_build_object('method', m, 'timestamp', 1)) from unnest(p_metodos) m)));
$$;
create function pg_temp.rechazo(p_evento jsonb) returns text language sql as $$
  select privado.gancho_acceso(p_evento) -> 'error' ->> 'message';
$$;
create function pg_temp.sesion(p_id text, p_correo text, p_metodo text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_id, 'role', 'authenticated', 'aal', 'aal1', 'email', p_correo,
    'amr', jsonb_build_array(jsonb_build_object('method', p_metodo, 'timestamp', 1)))::text, true);
$$;

-- 1. Interruptor apagado: como hoy ----------------------------------------------------------------------------------
select is(privado.gancho_acceso(pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'password')),
  pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'password'), 'apagado: el gancho no cambia nada');
set local role anon;
select is(public.acceso_microsoft(), false, 'apagado: la pantalla de acceso no enseña Microsoft');
set local role postgres;

-- Un enlace de prueba a Mark (el informe de Uno), antes de encender
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table env as select public.admin_envio_crear('2000/01', format('{"tipo":"docente","valores":["%s"]}',
  (select id from public.persona_responsable where apellidos = 'Uno'))::jsonb, 'mark.polko@sfpaula.com') as r;
set local role postgres;
create temp table tok as select p ->> 'token' as token
  from env, jsonb_array_elements(public.envio_pendientes((select (r ->> 'envio')::bigint from env))) p;
grant select on tok to anon, authenticated;
select set_config('request.jwt.claims', '', true);
set local role anon;
create temp table antes as select public.informe_enlace((select token from tok)) as r;
set local role postgres;
select is((select r ->> 'estado' from antes), 'ok', 'apagado: el enlace se abre sin sesión, como hoy');
grant select on antes to authenticated;
delete from privado.apertura_enlace;

-- Encendido
update privado.configuracion_acceso set microsoft = true, correos_contrasena = '{emergencia@sfpaula.com}';

-- 2. Al iniciar sesión (gancho) ---------------------------------------------------------------------------------------
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'password')),
  'Las cuentas del Colegio entran con Microsoft.', 'Dirección con contraseña: rechazado');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000a', 'totp', 'password')),
  'Las cuentas del Colegio entran con Microsoft.', 'administración con contraseña y código: rechazado igual');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'recovery')),
  'Las cuentas del Colegio entran con Microsoft.', 'ni con el enlace de recuperar la contraseña');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000020', 'password')), null, 'Niage con contraseña: entra');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000021', 'password')), null, 'la cuenta de emergencia con contraseña: entra');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'oauth')), null, 'Dirección con Microsoft: entra');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000a', 'totp', 'oauth')), null,
  'administración con Microsoft y nuestro código: entra');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000a', 'token_refresh', 'oauth')), null,
  'al renovar la sesión de Microsoft: sigue');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-00000000000f', 'oauth')),
  'Su acceso está desactivado. Pídalo a Dirección.', 'perfil desactivado: rechazado');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000010', 'oauth')),
  'No tiene acceso a la plataforma. Pídalo a Dirección.', 'sin perfil: rechazado');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000023', 'oauth')), null,
  'cuenta «solo informe» con Microsoft: entra (solo le sirve para su informe)');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000023', 'password')),
  'Las cuentas del Colegio entran con Microsoft.', 'cuenta «solo informe» con contraseña: rechazada');
select is(pg_temp.rechazo(pg_temp.evento('00000000-0000-0000-0000-000000000024', 'password')),
  'No tiene acceso a la plataforma. Pídalo a Dirección.', 'cuenta «solo informe» de Niage con contraseña: tampoco');
select ok(not has_function_privilege('anon', 'privado.gancho_acceso(jsonb)', 'execute')
          and not has_function_privilege('authenticated', 'privado.gancho_acceso(jsonb)', 'execute'), 'nadie más llama al gancho');
select ok(has_function_privilege('supabase_auth_admin', 'privado.gancho_acceso(jsonb)', 'execute')
          and has_schema_privilege('supabase_auth_admin', 'privado', 'usage')
          and privado.gancho_acceso(pg_temp.evento('00000000-0000-0000-0000-00000000000b', 'password')) -> 'error' ->> 'http_code' = '403',
  'Supabase Auth sí puede llamarlo, y rechaza con 403');
set local role anon;
select is(public.acceso_microsoft(), true, 'encendido: la pantalla de acceso enseña Microsoft');
select throws_ok($$ select public.acceso_cuenta('x@sfpaula.com') $$, '42501', null, 'acceso_cuenta, solo para las Edge Functions');
set local role service_role;
select is(public.acceso_cuenta('Rodrigo@Niage.es'), '{"microsoft": true, "contrasena": true}', 'Niage: invitación con contraseña');
select is(public.acceso_cuenta('profesor@sfpaula.com'), '{"microsoft": true, "contrasena": false}', 'el Colegio: con Microsoft');
set local role postgres;

-- 3. El enlace del informe -------------------------------------------------------------------------------------------
select set_config('request.jwt.claims', '', true);
set local role anon;
select is(public.informe_enlace((select token from tok)), '{"estado": "microsoft"}', 'sin sesión: pide Microsoft, sin informe');
select is(public.descarga_enlace((select token from tok), 'x.pdf'), '{"estado": "microsoft"}', '... ni PDF');
set local role postgres;
select is((select count(*)::int from privado.apertura_enlace), 0, '... y no cuenta como apertura');

select pg_temp.sesion('00000000-0000-0000-0000-00000000000b', 'direccion@ejemplo.test', 'oauth'); set local role authenticated;
select is(public.informe_enlace((select token from tok)) ->> 'estado', 'otra_cuenta', 'otra cuenta de Microsoft (Dirección): no abre');
set local role postgres;
select is((select detalle ->> 'cuenta' from public.registro_actividad where accion = 'enlace_otra_cuenta' order by id desc limit 1),
  'direccion@ejemplo.test', '... y queda en el registro con la cuenta que lo intentó');

select pg_temp.sesion('00000000-0000-0000-0000-000000000022', 'mark.polko@sfpaula.com', 'password'); set local role authenticated;
select is(public.informe_enlace((select token from tok)) ->> 'estado', 'otra_cuenta',
  'la cuenta del destinatario, pero con contraseña: no abre');
set local role postgres;

update auth.identities set identity_data = '{"email": "otro@sfpaula.com", "sub": "ms-mark"}' where provider_id = 'ms-mark';
select pg_temp.sesion('00000000-0000-0000-0000-000000000022', 'mark.polko@sfpaula.com', 'oauth'); set local role authenticated;
select is(public.informe_enlace((select token from tok)) ->> 'estado', 'otra_cuenta',
  'con Microsoft, pero la identidad de Microsoft es de otro correo: no abre');
set local role postgres;
update auth.identities set identity_data = '{"email": "mark.polko@sfpaula.com", "sub": "ms-mark"}' where provider_id = 'ms-mark';

select pg_temp.sesion('00000000-0000-0000-0000-000000000022', 'mark.polko@sfpaula.com', 'oauth'); set local role authenticated;
create temp table despues as select public.informe_enlace((select token from tok)) as r;
select is((select r ->> 'estado' from despues), 'ok', 'con la sesión de Microsoft del destinatario: abre');
select is((select r -> 'informe' from despues), (select r -> 'informe' from antes),
  '... el mismo informe que sin sesión: versión docente con el mínimo de 5, aunque Mark sea de Dirección');
select is(current_setting('encuestas.enlace', true), '', '... y no queda ningún permiso abierto en la sesión');
select ok(public.descarga_enlace((select token from tok), 'x.pdf') ? 'codigo', '... y se descarga el PDF con su código');
set local role postgres;
select is((select count(*)::int from privado.apertura_enlace), 2, '... una apertura y una descarga registradas');

select * from finish();
rollback;
