-- Curso nuevo: al duplicar se copian asignaturas (con su origen), departamentos y responsables; asignaturas nuevas
-- desde Alexia (vista previa y aplicar); asignaturas y departamentos a mano (nada con respuestas se borra);
-- responsables del curso con vista previa y registro; todo bloqueado con encuestas publicadas o cerradas.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(41);

set local role postgres;
update public.cuestionario set estado = 'borrador' where codigo in ('PAI_T', 'FAM_T', 'PER_T');
create function pg_temp.curso(p text) returns smallint language sql as $$ select id from public.curso where nombre = p $$;
grant execute on function pg_temp.curso(text) to authenticated;

-- Permisos
select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_asignatura_crear('2000/01', 'Física') $$, '42501', 'Solo para administración', 'dirección no crea asignaturas');
select throws_ok($$ select public.admin_responsables_estado('2000/01') $$, '42501', 'Solo para administración', 'ni ve los responsables');

-- Duplicar a un curso nuevo
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_duplicar_curso('2000/01', '2001/02') $$, 'duplicar el curso');
set local role postgres;
select is((select string_agg(nombre, ', ' order by nombre) from public.asignatura where curso_id = pg_temp.curso('2001/02')), 'Lengua, Matemáticas', 'se copian las asignaturas que usan las encuestas');
select is((select count(*)::int from public.asignatura_origen ao join public.asignatura a on a.id = ao.asignatura_id join public.asignatura o on o.id = ao.origen_id
           where a.curso_id = pg_temp.curso('2001/02') and o.curso_id = pg_temp.curso('2000/01') and o.nombre = a.nombre), 2, 'cada una con la del curso anterior de la que viene');
select is((select string_agg(nombre, ', ' order by nombre) from public.departamento where curso_id = pg_temp.curso('2001/02')), 'Artes, Ciencias, Letras', 'y los departamentos');
select is((select p.correo || ' · ' || c.ambito from public.cargo c join public.persona_responsable p on p.id = c.persona_id where c.curso_id = pg_temp.curso('2001/02')),
  'docente.uno@ejemplo.test · Ciencias', 'y los responsables');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_cuestionario_duplicar((select id from public.cuestionario where codigo = 'PAI_T' and curso_id = pg_temp.curso('2000/01')), '2001/02', 'PAI_T2') $$, 'duplicar otra vez al mismo curso');
set local role postgres;
select is((select count(*)::int from public.asignatura where curso_id = pg_temp.curso('2001/02')), 2, 'sin repetir asignaturas');
select is((select count(*)::int from public.departamento where curso_id = pg_temp.curso('2001/02')), 3, 'ni departamentos');
select is((select count(*)::int from public.cargo where curso_id = pg_temp.curso('2001/02')), 1, 'ni responsables');

-- Asignaturas nuevas desde Alexia
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table alexia as select jsonb_build_object('formato', 'alexia', 'filas', jsonb_build_array(
  jsonb_build_object('fila', 2, 'grupo', 'Y7-A', 'materia', 'Programación-Y7', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 3, 'grupo', 'Y7-B', 'materia', 'Matemáticas-Y7', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 4, 'grupo', 'Y7-C', 'materia', 'Mates avanzadas', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test')),
  'correspondencias', '[{"cuestionario": "PAI_T", "materia": "Programación-Y7", "asignatura": "Programación", "nueva": true},
                        {"cuestionario": "PAI_T", "materia": "Matemáticas-Y7", "asignatura": "Matemáticas"},
                        {"cuestionario": "PAI_T", "materia": "Mates avanzadas", "asignatura": "matemáticas", "nueva": true}]'::jsonb) as e;
create temp table p1 as select public.admin_asignacion_previa('2000/01', (select e from alexia)) as v;
select is((select v -> 'asignaturas_nuevas' from p1), '[{"asignatura": "Programación", "encuestas": ["PAI_T"], "asignaciones": 1}]'::jsonb,
  'la asignatura nueva sale en la vista previa (una «nueva» que ya existe se usa sin crearla)');
select is((select jsonb_array_length(v -> 'errores') || ' · ' || (v -> 'resumen' ->> 'asignaciones') from p1), '0 · 3', 'sin errores y con sus asignaciones');
select is((select count(*)::int from public.asignatura where nombre = 'Programación' and curso_id = pg_temp.curso('2000/01')), 0, 'la vista previa no la crea');
select lives_ok($$ select public.admin_asignacion_aplicar('2000/01', (select e from alexia)) $$, 'aplicar');
set local role postgres;
select is((select count(*)::int from public.asignacion_docente ad join public.asignatura a on a.id = ad.asignatura_id where a.nombre = 'Programación' and a.curso_id = pg_temp.curso('2000/01')), 1,
  'al aplicar se crea y se asigna');
select is((select asignatura from public.correspondencia_materia where cuestionario_codigo = 'PAI_T' and materia_clave = 'programacion'), 'Programación', 'y la decisión queda para la próxima vez');
select is((select detalle -> 'asignaturas_nuevas' from public.registro_actividad where accion = 'asignacion_docente' and detalle ->> 'curso' = '2000/01' order by id desc limit 1),
  '["Programación"]'::jsonb, 'y en el registro');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is((select v -> 'errores' -> 0 ->> 'motivo' from (select public.admin_asignacion_previa('2000/01', jsonb_build_object('formato', 'alexia', 'filas', (select e -> 'filas' from alexia),
  'correspondencias', '[{"cuestionario": "PAI_T", "materia": "Programación-Y7", "asignatura": "Robótica"}]'::jsonb)) as v) x),
  'PAI_T: la materia «Programación-Y7» va a «Robótica», que no es una asignatura de las encuestas del curso', 'sin marcarla como nueva, una asignatura que no existe es un error');

-- Asignaturas a mano (en el curso nuevo, sin respuestas)
select is(public.admin_asignatura_crear('2001/02', '  Historia   del arte ') ->> 'asignatura', 'Historia del arte', 'crear una asignatura');
select throws_ok($$ select public.admin_asignatura_crear('2001/02', 'historia del ARTE') $$, 'P0001', null, 'no se repite');
select is(public.admin_asignatura_renombrar('2001/02', 'Historia del arte', 'Arte') -> 'unida', 'false'::jsonb, 'renombrar');
set local role postgres;
insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
  select pg_temp.curso('2001/02'), g.id, a.id, p.id from public.grupo g, public.asignatura a, public.persona_responsable p
  where g.curso_id = pg_temp.curso('2000/01') and g.nombre = 'Y7 A' and a.curso_id = pg_temp.curso('2001/02') and a.nombre = 'Arte' and p.correo = 'docente.dos@ejemplo.test';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(public.admin_asignatura_renombrar('2001/02', 'Arte', 'lengua') ->> 'asignatura', 'Lengua', 'renombrar con el nombre de otra: se unen');
set local role postgres;
select is((select count(*)::int from public.asignacion_docente ad join public.asignatura a on a.id = ad.asignatura_id where a.curso_id = pg_temp.curso('2001/02') and a.nombre = 'Lengua'), 1,
  'la asignación pasa a la asignatura que queda');
select is((select count(*)::int from public.asignatura where curso_id = pg_temp.curso('2001/02')), 2, 'y la otra desaparece');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_asignatura_renombrar('2000/01', 'Matemáticas', 'Mates') $$, 'P0001', 'La asignatura «Matemáticas» tiene respuestas: no se puede renombrar', 'con respuestas no se renombra');
select throws_ok($$ select public.admin_asignatura_borrar('2000/01', 'Lengua') $$, 'P0001', 'La asignatura «Lengua» tiene respuestas: no se puede borrar', 'ni se borra');
select is(public.admin_asignatura_borrar('2000/01', 'Programación') -> 'correspondencias', '1'::jsonb, 'borrar una sin respuestas: su correspondencia queda sin decidir');

-- Departamentos a mano
select is(public.admin_departamento_crear('2001/02', 'Filosofía', false) ->> 'departamento', 'Filosofía', 'crear un departamento');
select lives_ok($$ select public.admin_departamento_retirar('2001/02', 'Filosofía') $$, 'retirar uno sin uso');
select throws_ok($$ select public.admin_departamento_retirar('2001/02', 'Ciencias') $$, 'P0001',
  'El departamento «Ciencias» tiene jefatura en el curso: quítala antes en Responsables del curso', 'con jefe no se retira');
select throws_ok($$ select public.admin_departamento_retirar('2000/01', 'Letras') $$, 'P0001', 'El departamento «Letras» tiene respuestas: no se puede retirar', 'con respuestas tampoco');

-- Responsables del curso
create temp table r1 as select public.admin_responsables_previa('2001/02', '{"filas": [
  {"tipo": "jefe_departamento", "ambito": "Ciencias", "correo": "docente.dos@ejemplo.test"},
  {"tipo": "jefe_departamento", "ambito": "Letras", "correo": "jefa.nueva@ejemplo.test", "nombre": "Jefa", "apellidos": "Nueva"},
  {"tipo": "jefe_equipo", "ambito": "y6_y9", "correo": ""}]}') as v;
select is((select v -> 'cambios' from r1), '[{"tipo": "jefe_departamento", "antes": "Docente Uno", "ambito": "Ciencias", "despues": "Docente Dos"},
  {"tipo": "jefe_departamento", "antes": null, "ambito": "Letras", "despues": "Jefa Nueva"}]'::jsonb, 'la vista previa muestra los cambios');
select is((select (v -> 'personas_nuevas' -> 0 ->> 'correo') || ' · ' || (v ->> 'puede_aplicar') from r1), 'jefa.nueva@ejemplo.test · true', 'y quién es nuevo');
select is((select v -> 'errores' from (select public.admin_responsables_previa('2001/02', '{"filas": [
  {"tipo": "jefe_departamento", "ambito": "Cocina", "correo": "docente.dos@ejemplo.test"},
  {"tipo": "jefe_equipo", "ambito": "y6_y9", "correo": "x@ejemplo.test"}, {"tipo": "jefe_equipo", "ambito": "y6_y9", "correo": ""}]}') as v) x),
  '["«Cocina» no es un departamento oficial del curso", "Falta el nombre de x@ejemplo.test (no está en la plataforma)", "y6_y9 aparece más de una vez"]'::jsonb, 'errores');
set local role postgres;
select is((select count(*)::int from public.cargo where curso_id = pg_temp.curso('2001/02') and ambito = 'Letras'), 0, 'la vista previa no cambia nada');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_responsables_aplicar('2001/02', (select '{"filas": [
  {"tipo": "jefe_departamento", "ambito": "Ciencias", "correo": "docente.dos@ejemplo.test"},
  {"tipo": "jefe_departamento", "ambito": "Letras", "correo": "jefa.nueva@ejemplo.test", "nombre": "Jefa", "apellidos": "Nueva"}]}'::jsonb)) $$, 'aplicar');
set local role postgres;
select is((select string_agg(c.ambito || ':' || p.correo, ', ' order by c.ambito) from public.cargo c join public.persona_responsable p on p.id = c.persona_id where c.curso_id = pg_temp.curso('2001/02')),
  'Ciencias:docente.dos@ejemplo.test, Letras:jefa.nueva@ejemplo.test', 'los responsables del curso, sustituidos');
select is((select (detalle ->> 'cambios') || ' · ' || (detalle ->> 'nuevas') from public.registro_actividad where accion = 'responsables' order by id desc limit 1), '2 · 1', 'en el registro');

-- Bloqueo con encuestas publicadas o cerradas
update public.cuestionario set estado = 'publicada' where codigo = 'PAI_T2';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_asignatura_crear('2001/02', 'Física') $$, 'P0001', null, 'con una encuesta publicada no se crean asignaturas');
select throws_ok($$ select public.admin_responsables_aplicar('2001/02', '{"filas": []}') $$, 'P0001', null, 'ni se cambian los responsables');

select * from finish();
rollback;
