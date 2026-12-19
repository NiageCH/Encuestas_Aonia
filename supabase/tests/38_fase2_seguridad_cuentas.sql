-- Fase 2: seguridad de las cuentas. Restablecer el doble factor de otra persona (solo administración con su doble factor,
-- nunca el propio; borra los factores, cierra las sesiones y queda en el registro) y al menos dos administradores activos.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(22);

set local role postgres;
-- Solo cuentan los administradores de la prueba: la base local puede tener otros (usuarios de prueba de preparar_local.sh).
update public.usuario_perfil set activo = false where rol = 'administrador' and id <> '00000000-0000-0000-0000-00000000000a';
-- Segundo administrador; doble factor para él y para Dirección, con dos sesiones abiertas de Dirección.
insert into auth.users (id, email, aud, role) values ('00000000-0000-0000-0000-000000000011', 'admin2@ejemplo.test', 'authenticated', 'authenticated');
insert into public.usuario_perfil (id, nombre, rol, etapa, activo) values ('00000000-0000-0000-0000-000000000011', 'Admin Dos', 'administrador', null, true);
insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at) values
  (gen_random_uuid(), '00000000-0000-0000-0000-000000000011', 'móvil', 'totp', 'verified', now(), now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-00000000000b', 'móvil', 'totp', 'verified', now(), now());
insert into auth.sessions (id, user_id, created_at, updated_at) values
  (gen_random_uuid(), '00000000-0000-0000-0000-00000000000b', now(), now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-00000000000b', now(), now());

create function pg_temp.factores(p uuid) returns int language sql security definer as $$ select count(*)::int from auth.mfa_factors where user_id = p $$;
create function pg_temp.sesiones(p uuid) returns int language sql security definer as $$ select count(*)::int from auth.sessions where user_id = p $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Restablecer el doble factor ---------------------------------------------------------------------------------------
select pg_temp.como('direccion', 'aal2');
set local role authenticated;
select throws_ok($$select public.admin_restablecer_doble_factor('00000000-0000-0000-0000-000000000011')$$, '42501', null,
  'Dirección no puede restablecer el doble factor de nadie');

reset role; set local role postgres; select pg_temp.como('admin', 'aal1'); set local role authenticated;
select throws_ok($$select public.admin_restablecer_doble_factor('00000000-0000-0000-0000-00000000000b')$$, '42501', null,
  'administración sin su propio doble factor (aal1): no');

reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$select public.admin_restablecer_doble_factor('00000000-0000-0000-0000-00000000000a')$$, '42501',
  'No puedes restablecer tu propio doble factor: pídeselo a otra cuenta de administración', 'nunca el propio');
select throws_ok($$select public.admin_restablecer_doble_factor(gen_random_uuid())$$, 'P0002', null, 'usuario inexistente');
select is(public.admin_restablecer_doble_factor('00000000-0000-0000-0000-00000000000b') ->> 'nombre', 'Dirección',
  'administración con doble factor restablece el de Dirección');
select is(pg_temp.factores('00000000-0000-0000-0000-00000000000b'), 0, 'sus factores se borran');
select is(pg_temp.sesiones('00000000-0000-0000-0000-00000000000b'), 0, 'y se cierran sus sesiones');
select is(pg_temp.factores('00000000-0000-0000-0000-000000000011'), 1, 'los de los demás no se tocan');
reset role; set local role postgres;
select is((select detalle - 'usuario' from public.registro_actividad where accion = 'restablecer_doble_factor'),
  '{"rol": "direccion", "nombre": "Dirección", "factores": 1, "sesiones_cerradas": 2}'::jsonb,
  'queda en el registro, con quién, cuántos factores y cuántas sesiones');
select is((select usuario_id from public.registro_actividad where accion = 'restablecer_doble_factor'),
  '00000000-0000-0000-0000-00000000000a'::uuid, 'a nombre de quien lo hizo');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$select public.admin_restablecer_doble_factor('00000000-0000-0000-0000-00000000000b')$$, '22023', null,
  'sin doble factor no hay nada que restablecer');
select throws_ok($$select public.admin_registrar_aviso_doble_factor('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b', true)$$,
  '42501', null, 'el resultado del aviso solo lo anota la Edge Function');
reset role; set local role postgres; set local request.jwt.claims = ''; set local role anon;
select throws_ok($$select public.admin_restablecer_doble_factor('00000000-0000-0000-0000-000000000011')$$, '42501', null, 'sin sesión: no');

-- Al menos dos administradores activos ------------------------------------------------------------------------------
reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(public.admin_admins_activos(), 2, 'hay dos administradores activos');
select throws_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-000000000011', 'administrador', null, false)$$,
  '23514', null, 'con dos, no se puede desactivar a uno');
select throws_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-000000000011', 'direccion', null, true)$$,
  '23514', null, 'ni quitarle el rol');
select throws_ok($$select public.admin_eliminar_usuario('00000000-0000-0000-0000-000000000011', 'admin2@ejemplo.test')$$,
  '23514', null, 'ni eliminarlo');
select lives_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-00000000000b', 'administrador', null, true)$$,
  'dar de alta a un tercero, sí');
select lives_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-000000000011', 'administrador', null, false)$$,
  'con tres, se puede desactivar a uno');
select is(public.admin_admins_activos(), 2, 'y quedan dos');
select throws_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-00000000000b', 'direccion', null, true)$$,
  '23514', null, 'otra vez en dos: no se puede bajar de ahí');
-- Si hoy hay menos de dos (un único administrador), se puede cambiar a cualquier otra persona: la regla solo impide quitar.
select lives_ok($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-00000000000c', 'coordinacion', 'primaria', true)$$,
  'cambiar a quien no es administrador no depende de la regla');

select * from finish();
rollback;
