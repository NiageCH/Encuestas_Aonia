-- Asignación docente desde la administración: vista previa sin escribir nada, errores que bloquean, aplicar con
-- registro, alumnos por grupo y topes, bloqueo con encuestas publicadas o cerradas (solo Niage, con motivo) y Alexia.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(34);

set local role postgres;
update public.cuestionario set estado = 'borrador' where codigo in ('PAI_T', 'FAM_T', 'PER_T');
create function pg_temp.plantilla(p_filas jsonb, p_extra jsonb default '{}') returns jsonb
language sql as $$ select jsonb_build_object('formato', 'plantilla', 'filas', p_filas) || p_extra $$;
grant execute on function pg_temp.plantilla(jsonb, jsonb) to authenticated, service_role;
-- Una fila de la plantilla: [curso, grupo, asignatura, apellidos, nombre, correo, departamento]
create function pg_temp.f(n integer, g text, a text, ap text, no text, c text, d text default '') returns jsonb
language sql as $$ select jsonb_build_object('fila', n, 'curso', '2000/01', 'grupo', g, 'asignatura', a, 'apellidos', ap, 'nombre', no, 'correo', c, 'departamento', d) $$;
grant execute on function pg_temp.f(integer, text, text, text, text, text, text) to authenticated, service_role;

-- Permisos
select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_asignacion_previa('2000/01', '{"filas": []}') $$, '42501', 'Solo para administración', 'dirección no ve la asignación');
set local role postgres; select pg_temp.como('admin', 'aal1'); set local role authenticated;
select throws_ok($$ select public.admin_asignacion_estado('2000/01') $$, '42501', 'Doble factor obligatorio para las cuentas de administración', 'un administrador sin doble factor tampoco');
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.niage_asignacion_aplicar('2000/01', '{"filas": []}', 'x') $$, '42501', null, 'la vía de Niage no está abierta a los usuarios');

-- Vista previa con errores fila a fila (no escribe nada)
create temp table p1 as select public.admin_asignacion_previa('2000/01', pg_temp.plantilla(jsonb_build_array(
  pg_temp.f(2, 'Y7 A', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test'),
  pg_temp.f(3, 'Y7-B', 'matematicas', 'Uno', 'Docente', 'docente.uno@ejemplo.test'),
  pg_temp.f(4, 'Clase Z', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test'),
  pg_temp.f(5, 'Y7 A', 'Física', 'Uno', 'Docente', 'docente.uno@ejemplo.test'),
  pg_temp.f(6, 'Y7 A', 'Lengua', 'Nueva', 'Profesora', 'profesora.nueva@ejemplo', 'Letras'),
  pg_temp.f(7, 'Y7 A', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test'),
  pg_temp.f(8, 'Y7 A', 'Lengua', 'Tres', 'Docente', 'docente.tres@ejemplo.test')))) as v;
select is((select jsonb_agg(e ->> 'motivo' order by (e ->> 'fila')::int) from p1, jsonb_array_elements(v -> 'errores') e where e ->> 'fila' is not null),
  '["El grupo «Clase Z» no existe en el curso y su nombre no es válido (por ejemplo, «Y7 B»)", "La asignatura «Física» no está en las encuestas del curso", "Correo mal escrito: profesora.nueva@ejemplo", "Fila repetida (igual que la fila 2)"]'::jsonb,
  'errores fila a fila: grupo, asignatura, correo y fila repetida; «Y7-B» y «matematicas» se reconocen');
select is((select v -> 'sin_departamento' -> 0 ->> 'correo' from p1), 'docente.tres@ejemplo.test', 'un docente nuevo sin departamento hay que elegírselo');
select is((select v -> 'docentes_sin_clases' -> 0 ->> 'correo' from p1), 'docente.dos@ejemplo.test', 'quien tenía clases y ya no aparece');
select is((select (v ->> 'puede_aplicar')::boolean from p1), false, 'con errores no se puede aplicar');
select throws_ok($$ select public.admin_asignacion_aplicar('2000/01', (select v2 from (select pg_temp.plantilla(jsonb_build_array(pg_temp.f(4, 'Clase Z', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test'))) v2) x)) $$,
  'P0001', null, 'y si se intenta, el servidor lo rechaza');
set local role postgres;
select is((select count(*)::int from public.asignacion_docente where curso_id = (select id from public.curso where nombre = '2000/01')), 5, 'la vista previa no cambia nada');

-- Una versión correcta: nuevos, cambios, codocencia, grupos sin docente, alumnos y topes
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table buena as select pg_temp.plantilla(jsonb_build_array(
  pg_temp.f(2, 'Y7 A', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test', 'Letras'),
  pg_temp.f(3, 'Y7 B', 'Matemáticas', 'Uno', 'Docente', 'docente.uno@ejemplo.test', 'Letras'),
  pg_temp.f(4, 'Y7 B', 'Matemáticas', 'Nueva', 'Profesora', 'profesora.nueva@ejemplo.test', 'Ciencias'),
  pg_temp.f(5, 'Y7 C', 'Lengua', 'Dos', 'Docente', 'docente.dos@ejemplo.test', 'Letras')),
  '{"alumnos": [{"grupo": "Y7 A", "alumnos": "22"}, {"grupo": "Y7-B", "alumnos": "10"}]}') as e;
grant select on buena to service_role;
create temp table p2 as select public.admin_asignacion_previa('2000/01', (select e from buena)) as v;
select is((select v -> 'docentes_nuevos' -> 0 ->> 'correo' from p2), 'profesora.nueva@ejemplo.test', 'docentes nuevos');
select is((select v -> 'docentes_cambian' -> 0 ->> 'departamento_antes' || ' -> ' || (v -> 'docentes_cambian' -> 0 ->> 'departamento') from p2), 'Ciencias -> Letras', 'docentes que cambian de departamento en el curso');
select is((select v -> 'codocencias' -> 0 from p2), '{"grupo": "Y7 B", "docentes": 2, "asignatura": "Matemáticas"}'::jsonb, 'codocencia: informa, no bloquea');
select is((select jsonb_agg(x ->> 'grupo') from p2, jsonb_array_elements(v -> 'sin_docente') x), '["Y7 D"]'::jsonb, 'grupos de la encuesta sin ningún docente');
select is((select v -> 'alumnos' from p2), '[{"antes": null, "tope": 25, "grupo": "Y7 A", "despues": 22}, {"antes": null, "tope": 12, "grupo": "Y7 B", "despues": 10}]'::jsonb,
  'alumnos por grupo con su tope: un 10 % más, mínimo 2 (22 -> 25, 10 -> 12)');
select is((select (v ->> 'puede_aplicar')::boolean from p2), true, 'sin errores se puede aplicar');

-- Aplicar
set local role postgres;
insert into public.enlace_respuesta (cuestionario_id, token, grupo_id) select q.id, privado.token(), g.id from public.cuestionario q, public.grupo g where q.codigo = 'PAI_T' and g.curso_id = q.curso_id;
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_asignacion_aplicar('2000/01', (select e from buena)) $$, 'aplicar la versión correcta');
set local role postgres;
select is((select count(*)::int from public.asignacion_docente where curso_id = (select id from public.curso where nombre = '2000/01')), 4, 'sustituye toda la asignación del curso');
select is((select d.nombre from public.docente_curso dc join public.persona_responsable p on p.id = dc.docente_id join public.departamento d on d.id = dc.departamento_id
           where p.correo = 'profesora.nueva@ejemplo.test'), 'Ciencias', 'el docente nuevo, con su departamento en el curso');
select is((select e.tope from public.enlace_respuesta e join public.grupo g on g.id = e.grupo_id where g.nombre = 'Y7 A' and e.cuestionario_id = (select id from public.cuestionario where codigo = 'PAI_T')), 25, 'el tope de los enlaces de una encuesta en borrador sigue al número de alumnos');
select is((select detalle ->> 'asignaciones' || ' · ' || (detalle ->> 'nuevos') from public.registro_actividad where accion = 'asignacion_docente' and detalle ->> 'curso' = '2000/01'), '4 · 1', 'queda en el registro de actividad');
select is((select usuario_id from public.registro_actividad where accion = 'asignacion_docente' and detalle ->> 'curso' = '2000/01'), '00000000-0000-0000-0000-00000000000a'::uuid, 'con quién lo aplicó');

-- Enlaces nuevos: con el tope de su grupo
select pg_temp.como('admin', 'aal2'); set local role authenticated;
set local role postgres; delete from public.enlace_respuesta; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_enlaces_generar((select id from public.cuestionario where codigo = 'PAI_T')) $$, 'generar los enlaces');
set local role postgres;
select is((select string_agg(g.nombre || ':' || coalesce(e.tope::text, '-'), ', ' order by g.nombre) from public.enlace_respuesta e join public.grupo g on g.id = e.grupo_id),
  'Y7 A:25, Y7 B:12, Y7 C:-, Y7 D:-', 'los enlaces nuevos llevan el tope de su grupo (sin dato, sin tope)');

-- Bloqueo: con una encuesta del curso cerrada, la web no aplica; Niage sí, con motivo
update public.cuestionario set estado = 'cerrada' where codigo = 'PAI_T';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select ok((select public.admin_asignacion_previa('2000/01', (select e from buena)) ->> 'bloqueo') like 'Hay 1 encuesta(s) del curso publicada(s) o cerrada(s) (PAI_T)%', 'la vista previa avisa del bloqueo');
select throws_ok($$ select public.admin_asignacion_aplicar('2000/01', (select e from buena)) $$, 'P0001', null, 'y la web no aplica');
set local role service_role;
select throws_ok($$ select public.niage_asignacion_aplicar('2000/01', (select e from buena), '') $$, 'P0001',
  'Con encuestas publicadas o cerradas hace falta un motivo para cambiar la asignación', 'Niage necesita un motivo');
select lives_ok($$ select public.niage_asignacion_aplicar('2000/01', (select e from buena), 'Corrección de Y7 C pedida por dirección') $$, 'con motivo, Niage corrige');
set local role postgres;
select is((select detalle ->> 'por' || ' · ' || (detalle ->> 'motivo') from public.registro_actividad where accion = 'asignacion_docente' and detalle ->> 'curso' = '2000/01' and detalle ? 'motivo'),
  'Niage · Corrección de Y7 C pedida por dirección', 'y queda en el registro con su motivo');
update public.cuestionario set estado = 'borrador' where codigo in ('PAI_T', 'FAM_T', 'PER_T');

-- Alexia: materias con correspondencia, sin decidir y «no se pregunta»
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table alexia as select jsonb_build_object('formato', 'alexia', 'filas', jsonb_build_array(
  jsonb_build_object('fila', 2, 'grupo', 'Y7-A', 'materia', 'Matemáticas-Y7', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 3, 'grupo', 'Y7-B', 'materia', 'Lengua Española', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 4, 'grupo', 'Y7-B', 'materia', 'Tutoría', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 5, 'grupo', 'EI-A', 'materia', 'Psicomotricidad', 'apellidos', 'Dos', 'nombre', 'Docente', 'correo', 'docente.dos@ejemplo.test'))) as e;
create temp table p3 as select public.admin_asignacion_previa('2000/01', (select e from alexia)) as v;
select is((select jsonb_agg(x ->> 'materia' order by x ->> 'materia') from p3, jsonb_array_elements(v -> 'materias_sin_decidir') x),
  '["Lengua Española", "Matemáticas-Y7", "Tutoría"]'::jsonb, 'materias de Alexia sin correspondencia: hay que decidir a qué pregunta van');
select is((select (v -> 'resumen' ->> 'filas_sin_encuesta')::int from p3), 1, 'las filas de grupos sin encuesta de alumnos se ignoran (y se cuentan)');
select is((select jsonb_array_length(v -> 'errores') from (select public.admin_asignacion_previa('2000/01', (select e from alexia) || '{"alumnos": [{"grupo": "EI-A", "alumnos": "18"}]}') as v) x), 0,
  'en Alexia, los alumnos de grupos sin encuesta se ignoran (en la plantilla serían un error)');
create temp table p4 as select public.admin_asignacion_previa('2000/01', (select e from alexia) || '{"correspondencias": [
  {"cuestionario": "PAI_T", "materia": "Matemáticas-Y7", "asignatura": "Matemáticas"},
  {"cuestionario": "PAI_T", "materia": "Lengua Española", "asignatura": "Lengua"},
  {"cuestionario": "PAI_T", "materia": "Tutoría", "asignatura": null}]}') as v;
select is((select (v ->> 'puede_aplicar')::boolean || ' · ' || (v -> 'resumen' ->> 'asignaciones') || ' · ' || (v -> 'materias_no_se_pregunta' -> 0 ->> 'materia') from p4),
  'true · 2 · Tutoría', 'decididas: se asignan las que van a una pregunta; «no se pregunta» solo informa');
select lives_ok($$ select public.admin_asignacion_aplicar('2000/01', (select e from alexia) || '{"correspondencias": [
  {"cuestionario": "PAI_T", "materia": "Matemáticas-Y7", "asignatura": "Matemáticas"},
  {"cuestionario": "PAI_T", "materia": "Lengua Española", "asignatura": "Lengua"},
  {"cuestionario": "PAI_T", "materia": "Tutoría", "asignatura": null}]}') $$, 'aplicar desde Alexia');
set local role postgres;
select is((select count(*)::int from public.correspondencia_materia where cuestionario_codigo = 'PAI_T'), 3, 'las decisiones quedan guardadas para la próxima vez');

select * from finish();
rollback;
