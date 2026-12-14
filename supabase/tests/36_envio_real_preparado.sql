-- Envío real preparado, sin activar (docs/ENVIO_REAL.md): solo administración sabe el modo; en «pruebas» nada sale sin
-- un correo de prueba; en «activo», el tutor/a y el responsable de servicio reciben en su correo, y una prueba sigue
-- yendo solo a los correos de prueba. Datos inventados (fixtures/datos_ejemplo.psql).
begin;
\ir fixtures/datos_ejemplo.psql
select plan(14);

set local role postgres;
create temp table ids as select
  (select id from public.curso where nombre = '2000/01') as curso,
  (select id from public.persona_responsable where apellidos = 'Uno') as uno,
  (select id from public.grupo where nombre = 'Y7 B' and curso_id = (select id from public.curso where nombre = '2000/01')) as y7b;
grant select on ids to authenticated, anon, service_role;
update privado.configuracion_envio set modo = 'pruebas';
insert into public.tutoria (curso_id, grupo_id, persona_id) select curso, y7b, uno from ids;
insert into public.tutoria_pregunta (curso_id, pregunta_id, ambito, orden)
  select (select curso from ids), id, 'grupo', 1 from public.pregunta where codigo_diccionario = 'centro_ambiente';
insert into public.servicio (curso_id, codigo, nombre, orden) select curso, 'ambiente', 'Ambiente', 1 from ids;
insert into public.servicio_pregunta (servicio_id, pregunta_id, principal)
  select s.id, p.id, true from public.servicio s, public.pregunta p, ids
  where s.codigo = 'ambiente' and s.curso_id = ids.curso and p.codigo_diccionario = 'centro_ambiente';
create temp table sel as select
  format('{"informe":"tutoria","filtro":{"tipo":"grupo","valores":["%s"]}}', (select y7b from ids))::jsonb as tutoria,
  format('{"informe":"servicio","filtro":{"tipo":"servicio","valores":["%s"]}}',
         (select s.id from public.servicio s, ids where s.codigo = 'ambiente' and s.curso_id = ids.curso))::jsonb as servicio;
grant select on sel to authenticated;

-- Quién sabe el modo
select pg_temp.como('coord_pai'); set local role authenticated;
select throws_ok($$ select public.admin_envio_modo() $$, '42501', null, 'la coordinación no ve el modo de envío');
set local role postgres; select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_envio_modo() $$, '42501', null, 'Dirección tampoco: solo administración envía');
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(public.admin_envio_modo() ->> 'modo', 'pruebas', 'administración ve el modo: pruebas');

-- Modo de pruebas: sin correo de prueba no hay envío
select throws_ok($$ select public.admin_envio_crear('2000/01', (select tutoria from sel), null) $$,
  '22023', null, 'en modo de pruebas no se crea un envío sin correo de prueba');
select lives_ok($$ select public.admin_servicio_responsable('2000/01',
  (select s.id from public.servicio s join public.curso c on c.id = s.curso_id where s.codigo = 'ambiente' and c.nombre = '2000/01'),
  'Ana', 'Ejemplo', 'ana.servicio@ejemplo.test') $$, 'administración pone el responsable del servicio');
select is((public.admin_envio_destinatarios('2000/01', (select servicio from sel), 'rodrigo@niage.es') -> 'destinatarios' -> 0 ->> 'destinatario'),
  'rodrigo@niage.es', 'en pruebas, el informe del servicio va al correo de prueba');

-- Modo activo (lo pone Niage en la base de datos, nunca la aplicación)
set local role postgres; update privado.configuracion_envio set modo = 'activo'; set local role authenticated;
select is(public.admin_envio_modo() ->> 'modo', 'activo', 'administración ve el modo: activo');
select is((public.admin_envio_destinatarios('2000/01', (select tutoria from sel)) -> 'destinatarios' -> 0 ->> 'destinatario'),
  'docente.uno@ejemplo.test', 'en activo, la tutoría va al correo del tutor/a');
select is((public.admin_envio_destinatarios('2000/01', (select servicio from sel)) -> 'destinatarios' -> 0 ->> 'destinatario'),
  'ana.servicio@ejemplo.test', 'y el informe del servicio, al correo de su responsable');
select throws_ok($$ select public.admin_envio_crear('2000/01', (select tutoria from sel), 'otra.persona@ejemplo.test') $$,
  '22023', null, 'en activo, una prueba sigue yendo solo a los correos de prueba');
create temp table env as select public.admin_envio_crear('2000/01', (select tutoria from sel), null) as r;
select is((select (r ->> 'enlaces')::int from env), 1, 'envío real: un enlace');
set local role postgres;
select is((select destinatario from privado.enlace_informe where envio_id = (select (r ->> 'envio')::bigint from env)),
  'docente.uno@ejemplo.test', 'el enlace es para el tutor/a');
select is((select prueba from privado.enlace_informe where envio_id = (select (r ->> 'envio')::bigint from env)),
  false, 'y no está marcado como prueba (la Edge Function lo deja salir solo con ENVIO_PROFESORADO=activo)');

-- Volver atrás: modo de pruebas otra vez
update privado.configuracion_envio set modo = 'pruebas'; set local role authenticated;
select throws_ok($$ select public.admin_envio_crear('2000/01', (select servicio from sel), null) $$,
  '22023', null, 'de vuelta en pruebas, nada sale sin correo de prueba');

select * from finish();
rollback;
