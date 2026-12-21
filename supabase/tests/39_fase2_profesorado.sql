-- Fase 2: pantalla «Profesorado del curso». Alta, edición, baja y quitar del curso; solo administración; correo del
-- Colegio; el departamento no se cambia con encuestas publicadas o cerradas; no se quita a quien tiene valoraciones o
-- informes enviados; queda en el registro.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(26);

set local role postgres;
-- Curso propio de la prueba, sin encuestas publicadas, y otro anterior con una persona que vuelve.
insert into public.curso (nombre) values ('2098/99'), ('2099/00');
insert into public.departamento (curso_id, nombre) select id, 'Ciencias' from public.curso where nombre = '2099/00';
insert into public.departamento (curso_id, nombre) select id, 'Letras' from public.curso where nombre = '2099/00';
insert into public.persona_responsable (nombre, apellidos, correo) values ('Vuelve', 'Antigua', 'vuelve@sfpaula.com');
insert into public.docente_curso (curso_id, docente_id) select c.id, p.id from public.curso c, public.persona_responsable p
  where c.nombre = '2098/99' and p.correo = 'vuelve@sfpaula.com';
create function pg_temp.id_de(p text) returns integer language sql security definer as $$ select id from public.persona_responsable where correo = p $$;
create function pg_temp.curso(p text) returns smallint language sql security definer as $$ select id from public.curso where nombre = p $$;
grant execute on all functions in schema pg_temp to authenticated;

-- Permisos ------------------------------------------------------------------------------------------------------------
select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok($$select public.admin_profesorado('2099/00')$$, '42501', null, 'Dirección no gestiona el profesorado');
select throws_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"A","apellidos":"B"}')$$, '42501', null, 'ni da de alta');
reset role; set local role postgres; set local request.jwt.claims = ''; set local role anon;
select throws_ok($$select public.admin_profesorado('2099/00')$$, '42501', null, 'sin sesión: no');

-- Alta -----------------------------------------------------------------------------------------------------------------
reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(jsonb_array_length(public.admin_profesorado('2099/00') -> 'docentes'), 0, 'curso nuevo sin profesorado');
select is((public.admin_profesorado_guardar('2099/00',
  '{"nombre":" Ana ","apellidos":"Pérez","correo":" Ana.Perez@SFPaula.com ","departamento":"Ciencias"}') ->> 'alta')::boolean, true,
  'alta con correo del Colegio');
select is((select x ->> 'correo' from jsonb_array_elements(public.admin_profesorado('2099/00') -> 'docentes') x),
  'ana.perez@sfpaula.com', 'el correo se guarda en minúsculas y sin espacios');
select is((select x ->> 'departamento' from jsonb_array_elements(public.admin_profesorado('2099/00') -> 'docentes') x), 'Ciencias',
  'con el departamento del curso');
select throws_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"B","apellidos":"C","correo":"b@gmail.com"}')$$,
  '22023', null, 'correo de fuera del Colegio: no');
select throws_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"B","apellidos":"C","correo":"ana.perez@sfpaula.com"}')$$,
  '23505', null, 'el mismo correo dos veces en el curso: no');
select throws_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"","apellidos":"C"}')$$, '22023', null, 'sin nombre: no');
select throws_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"B","apellidos":"C","departamento":"Artes"}')$$,
  '22023', null, 'departamento de otro curso: no');
select lives_ok($$select public.admin_profesorado_guardar('2099/00', '{"nombre":"Sin","apellidos":"Correo"}')$$,
  'alta sin correo (el envío lo avisará y la dejará fuera)');
select is(public.admin_profesorado_guardar('2099/00', '{"nombre":"Vuelve","apellidos":"Casada","correo":"vuelve@sfpaula.com"}') ->> 'id',
  pg_temp.id_de('vuelve@sfpaula.com')::text, 'si el correo es de otro curso, es la misma persona');
select is((select x ->> 'otros_cursos' from jsonb_array_elements(public.admin_profesorado('2099/00') -> 'docentes') x
  where x ->> 'correo' = 'vuelve@sfpaula.com'), '1', 'y se ve que está en otro curso');
reset role; set local role postgres;
select is((select apellidos from public.persona_responsable where correo = 'vuelve@sfpaula.com'), 'Casada', 'con su nombre corregido');
select pg_temp.como('admin', 'aal2'); set local role authenticated;

-- Edición y baja ---------------------------------------------------------------------------------------------------------
select lives_ok(format($$select public.admin_profesorado_guardar('2099/00', '{"id":%s,"nombre":"Ana","apellidos":"Pérez Gil","correo":"ana.perezgil@sfpaula.com","departamento":"Letras","situacion":"baja"}')$$,
  pg_temp.id_de('ana.perez@sfpaula.com')), 'edición: nombre, correo, departamento y baja');
select is((select x ->> 'situacion' || ' · ' || (x ->> 'departamento') from jsonb_array_elements(public.admin_profesorado('2099/00') -> 'docentes') x
  where x ->> 'correo' = 'ana.perezgil@sfpaula.com'), 'baja · Letras', 'queda con los datos nuevos');
select throws_ok(format($$select public.admin_profesorado_guardar('2099/00', '{"id":%s,"nombre":"Ana","apellidos":"P","correo":"vuelve@sfpaula.com"}')$$,
  pg_temp.id_de('ana.perezgil@sfpaula.com')), '23505', null, 'no puede quedarse con el correo de otra persona');
reset role; set local role postgres;
select is((select detalle -> 'cambios' -> 'departamento' from public.registro_actividad where accion = 'profesorado_edicion'),
  '{"antes": "Ciencias", "despues": "Letras"}'::jsonb, 'el registro guarda qué cambió');

-- Con encuestas publicadas: el departamento no, el correo sí -----------------------------------------------------------
insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, estado)
  values (pg_temp.curso('2099/00'), 'alumnos', 'pai', 'PRUEBA_PROF', 'Prueba', 'publicada');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_profesorado_guardar('2099/00', '{"id":%s,"nombre":"Ana","apellidos":"Pérez Gil","correo":"ana.perezgil@sfpaula.com","departamento":"Ciencias"}')$$,
  pg_temp.id_de('ana.perezgil@sfpaula.com')), 'P0001', null, 'con encuestas publicadas, el departamento no se cambia');
select lives_ok(format($$select public.admin_profesorado_guardar('2099/00', '{"id":%s,"nombre":"Ana","apellidos":"Pérez Gil","correo":"ana.pg@sfpaula.com","departamento":"Letras","situacion":"alta"}')$$,
  pg_temp.id_de('ana.perezgil@sfpaula.com')), 'pero el correo y la situación sí (un correo mal escrito antes del envío)');
select throws_ok(format($$select public.admin_profesorado_quitar('2099/00', %s)$$, pg_temp.id_de('ana.pg@sfpaula.com')),
  'P0001', null, 'ni se quita a nadie del curso');

-- Quitar del curso -------------------------------------------------------------------------------------------------------
reset role; set local role postgres;
update public.cuestionario set estado = 'borrador' where codigo = 'PRUEBA_PROF';
insert into privado.respuesta (cuestionario_id) select id from public.cuestionario where codigo = 'PRUEBA_PROF';
insert into public.asignatura (curso_id, nombre) values (pg_temp.curso('2099/00'), 'Matemáticas');
insert into privado.respuesta_docente (respuesta_id, docente_id, asignatura_id)
  select r.id, pg_temp.id_de('ana.pg@sfpaula.com'), (select a.id from public.asignatura a where a.curso_id = c.curso_id) from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id where c.codigo = 'PRUEBA_PROF';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_profesorado_quitar('2099/00', %s)$$, pg_temp.id_de('ana.pg@sfpaula.com')),
  'P0001', null, 'con valoraciones en el curso no se quita: se da de baja');
select is((public.admin_profesorado_quitar('2099/00', pg_temp.id_de('vuelve@sfpaula.com')) ->> 'persona_borrada')::boolean, false,
  'quien está en otro curso sale de este y la persona se conserva');
select is((public.admin_profesorado_quitar('2099/00',
  (select (x ->> 'id')::int from jsonb_array_elements(public.admin_profesorado('2099/00') -> 'docentes') x where x ->> 'apellidos' = 'Correo'))
  ->> 'persona_borrada')::boolean, true, 'quien no tiene nada más se borra del todo');
reset role; set local role postgres;
select is((select count(*)::int from public.registro_actividad where accion in ('profesorado_alta', 'profesorado_quitado')), 5,
  'altas y salidas en el registro');

select * from finish();
rollback;
