-- Grupos concretos en las encuestas de alumnos (por defecto, todos los de los niveles), enlaces y asignación que siguen
-- la elección, propuesta al duplicar con «Confirmar grupos», avisos de dos o ninguna encuesta, solape por grupos, y
-- grupos del curso: nuevos desde la asignación (vista previa y aplicar) y a mano (crear y retirar; con respuestas, no).
begin;
\ir fixtures/datos_ejemplo.psql
select plan(43);

set local role postgres;
update public.cuestionario set estado = 'borrador' where codigo in ('PAI_T', 'FAM_T', 'PER_T');
create function pg_temp.id(p_codigo text) returns integer language sql as $$
  select q.id from public.cuestionario q join public.curso c on c.id = q.curso_id where q.codigo = p_codigo order by c.nombre limit 1 $$;
grant execute on function pg_temp.id(text) to authenticated;
create function pg_temp.enlaces(p_codigo text) returns text language sql security definer as $$
  select coalesce(string_agg(g.nombre, ', ' order by g.nombre), '') from public.enlace_respuesta e join public.grupo g on g.id = e.grupo_id
  where e.cuestionario_id = pg_temp.id(p_codigo) $$;
grant execute on function pg_temp.enlaces(text) to authenticated;
create function pg_temp.f(n integer, g text, a text, c text) returns jsonb language sql as $$
  select jsonb_build_object('fila', n, 'curso', '2000/01', 'grupo', g, 'asignatura', a, 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', c, 'departamento', 'Letras') $$;
grant execute on function pg_temp.f(integer, text, text, text) to authenticated;

-- Permisos
select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_grupo_crear('2000/01', 'Y7 F') $$, '42501', 'Solo para administración', 'dirección no crea grupos');
select throws_ok($$ select public.admin_cobertura_grupos('2000/01') $$, '42501', 'Solo para administración', 'ni ve la cobertura de grupos');

-- Por defecto, todos los grupos de los niveles
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_enlaces_generar(pg_temp.id('PAI_T')) $$, 'generar enlaces sin lista de grupos');
select is(pg_temp.enlaces('PAI_T'), 'Y7 A, Y7 B, Y7 C, Y7 D', 'sin lista de grupos: un enlace por cada grupo de los niveles');

-- Solo algunos grupos: se guardan con su nombre normalizado y los enlaces de los que salen se retiran
select lives_ok($$ select public.admin_cuestionario_guardar(pg_temp.id('PAI_T'), '{"grupos": ["y7-b", "Y7 A"]}') $$, 'elegir dos grupos');
select is((select grupos from public.cuestionario where id = pg_temp.id('PAI_T')), '{"Y7 A","Y7 B"}'::text[], 'la lista se guarda normalizada («y7-b» es «Y7 B»)');
select is(pg_temp.enlaces('PAI_T'), 'Y7 A, Y7 B', 'los enlaces de los grupos que salen se retiran');
set local role postgres;
select is((select detalle ->> 'enlaces_retirados' from public.registro_actividad where accion = 'cuestionario_editado' order by id desc limit 1), '2', 'y queda en el registro');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_cuestionario_guardar(pg_temp.id('PAI_T'), '{"grupos": []}') $$, '22023',
  'Elige al menos un grupo, o «Todos los grupos de estos niveles»', 'una lista vacía no vale');
select throws_ok($$ select public.admin_cuestionario_guardar(pg_temp.id('PAI_T'), '{"grupos": ["Clase Z"]}') $$, '22023', null, 'ni un nombre de grupo no válido');
select lives_ok($$ select public.admin_enlaces_generar(pg_temp.id('PAI_T')) $$, 'volver a generar enlaces');
select is(pg_temp.enlaces('PAI_T'), 'Y7 A, Y7 B', 'solo de los grupos elegidos');
select lives_ok($$ select public.admin_cuestionario_guardar(pg_temp.id('PAI_T'), '{"niveles": ["Y8"]}') $$, 'cambiar los niveles');
select is((select grupos from public.cuestionario where id = pg_temp.id('PAI_T')), '{}'::text[], 'los grupos que ya no son de los niveles salen de la lista');
select ok('No hay ningún grupo elegido en los grupos de la encuesta' = any(public.admin_problemas_publicar(pg_temp.id('PAI_T'))), 'y sin grupos no se publica');
select lives_ok($$ select public.admin_cuestionario_guardar(pg_temp.id('PAI_T'), '{"niveles": null, "grupos": ["Y7 A", "Y7 B", "Y7 E"]}') $$, 'un grupo que aún no existe');
select ok((select bool_or(x like 'Hay grupos de la encuesta que no existen en el curso: Y7 E%') from unnest(public.admin_problemas_publicar(pg_temp.id('PAI_T'))) x), 'bloquea la publicación');

-- Avisos: un grupo en dos encuestas de satisfacción o en ninguna
set local role postgres;
update public.cuestionario set grupos = '{"Y7 A","Y7 B"}' where id = pg_temp.id('PAI_T');
insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, estado, tipo, grupos)
  select curso_id, 'alumnos', 'pai', 'PAI_2', 'Competencias', 'borrador', 'satisfaccion', '{"Y7 B"}' from public.cuestionario where id = pg_temp.id('PAI_T');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table cob as select x from jsonb_array_elements(public.admin_cobertura_grupos('2000/01')) x;
select is((select x -> 'encuestas' from cob where x ->> 'grupo' = 'Y7 B'), '["PAI_2", "PAI_T"]'::jsonb, 'grupo en dos encuestas de satisfacción');
select is((select jsonb_agg(x ->> 'grupo' order by x ->> 'grupo') from cob where jsonb_array_length(x -> 'encuestas') = 0), '["Y7 C", "Y7 D"]'::jsonb, 'grupos en ninguna');

-- Solape: bloquea solo una segunda encuesta de satisfacción con exactamente los mismos grupos
set local role postgres; update public.cuestionario set estado = 'publicada' where codigo = 'PAI_2';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select ok(not exists (select 1 from unnest(public.admin_problemas_publicar(pg_temp.id('PAI_T'))) x where x like 'Ya hay una encuesta de satisfacción%'), 'grupos distintos aunque se solapen: se puede publicar');
set local role postgres; update public.cuestionario set grupos = '{"Y7 A","Y7 B"}' where codigo = 'PAI_2';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select ok((select bool_or(x like 'Ya hay una encuesta de satisfacción publicada con exactamente estos grupos (PAI_2)%') from unnest(public.admin_problemas_publicar(pg_temp.id('PAI_T'))) x), 'los mismos grupos: no');
set local role postgres; delete from public.cuestionario where codigo = 'PAI_2';

-- Duplicar: propone los grupos que contestaron si no fueron todos, sin confirmar
update public.cuestionario set grupos = null where id = pg_temp.id('PAI_T');
insert into public.grupo (curso_id, etapa, nivel, nombre) select curso_id, 'pai', 'Y7', 'Y7 E' from public.cuestionario where id = pg_temp.id('PAI_T');
insert into public.curso (nombre) values ('2001/02');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_cuestionario_duplicar(pg_temp.id('PAI_T'), '2001/02', 'PAI_T') $$, 'duplicar en el curso siguiente');
select is((select grupos::text || ' · ' || grupos_confirmados from public.cuestionario q join public.curso c on c.id = q.curso_id where c.nombre = '2001/02'),
  '{"Y7 A","Y7 B","Y7 C","Y7 D"} · false', 'propone los grupos que contestaron (no contestó Y7 E), sin confirmar');
create temp table nuevo as select q.id from public.cuestionario q join public.curso c on c.id = q.curso_id where c.nombre = '2001/02';
grant select on nuevo to authenticated;
select ok((select bool_or(x like 'Faltan por confirmar los grupos de la encuesta%') from unnest(public.admin_problemas_publicar((select id from nuevo))) x), 'sin confirmar no se publica');
select lives_ok($$ select public.admin_grupos_confirmar((select id from nuevo)) $$, 'confirmar grupos');
select ok(not exists (select 1 from unnest(public.admin_problemas_publicar((select id from nuevo))) x where x like 'Faltan por confirmar%'), 'confirmados, ya no falta');
set local role postgres; delete from public.grupo where nombre = 'Y7 E';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$ select public.admin_cuestionario_duplicar(pg_temp.id('PAI_T'), '2001/02', 'PAI_T2') $$, 'duplicar otra vez');
select is((select (grupos is null) || ' · ' || grupos_confirmados from public.cuestionario where codigo = 'PAI_T2'), 'true · true', 'si contestaron todos los grupos, sin lista: todos');

-- Asignación: grupos nuevos en la vista previa, creados al aplicar
create temp table e1 as select jsonb_build_object('formato', 'plantilla', 'filas', jsonb_build_array(
  pg_temp.f(2, 'Y7 A', 'Matemáticas', 'docente.uno@ejemplo.test'),
  pg_temp.f(3, 'Y7-E', 'Matemáticas', 'docente.uno@ejemplo.test')), 'alumnos', '[{"grupo": "Y7 E", "alumnos": "20"}]'::jsonb) as e;
create temp table p1 as select public.admin_asignacion_previa('2000/01', (select e from e1)) as v;
select is((select v -> 'grupos_nuevos' from p1), '[{"etapa": "pai", "grupo": "Y7 E", "nivel": "Y7", "alumnos": 20, "encuestas": ["PAI_T"], "asignaciones": 1}]'::jsonb,
  'el grupo nuevo sale en la vista previa, con sus alumnos, encuestas y asignaciones');
select is((select jsonb_array_length(v -> 'errores') from p1), 0, 'y no es un error');
select is((select count(*)::int from public.grupo where nombre = 'Y7 E'), 0, 'la vista previa no lo crea');
select lives_ok($$ select public.admin_asignacion_aplicar('2000/01', (select e from e1)) $$, 'aplicar');
set local role postgres;
select is((select alumnos::int from public.grupo where nombre = 'Y7 E'), 20, 'al aplicar se crea, con sus alumnos');
select is((select detalle -> 'grupos_nuevos' from public.registro_actividad where accion = 'asignacion_docente' and detalle ->> 'curso' = '2000/01' order by id desc limit 1), '["Y7 E"]'::jsonb, 'y queda en el registro');
select pg_temp.como('admin', 'aal2'); set local role authenticated;

-- Grupos a mano
select is((public.admin_grupo_crear('2000/01', 'y7-f', 18)) ->> 'grupo', 'Y7 F', 'crear un grupo a mano');
select throws_ok($$ select public.admin_grupo_retirar('2000/01', 'Y7 A') $$, 'P0001', 'El grupo Y7 A tiene respuestas: no se puede retirar', 'un grupo con respuestas no se retira');

select throws_ok($$ select public.admin_grupo_crear('2000/01', 'Y7 F') $$, 'P0001', 'El grupo Y7 F ya existe en el curso 2000/01', 'no se repite');
select throws_ok($$ select public.admin_grupo_crear('2000/01', 'Clase F') $$, '22023', null, 'ni se crea con un nombre no válido');
set local role postgres; update public.cuestionario set grupos = '{"Y7 A","Y7 F"}' where id = pg_temp.id('PAI_T');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(public.admin_grupo_retirar('2000/01', 'Y7 F') -> 'encuestas', '["PAI_T"]'::jsonb, 'retirar un grupo sin respuestas');
select is((select grupos from public.cuestionario where id = pg_temp.id('PAI_T')), '{"Y7 A"}'::text[], 'y sale de las listas de grupos de las encuestas');

-- Asignación: un grupo que no se puede crear es un error en la plantilla; Alexia sigue los grupos de cada encuesta
select is((select v -> 'errores' -> 0 ->> 'motivo' from (select public.admin_asignacion_previa('2000/01', jsonb_build_object('formato', 'plantilla',
  'filas', jsonb_build_array(pg_temp.f(2, 'Y1 A', 'Matemáticas', 'docente.uno@ejemplo.test')))) as v) x),
  'El grupo «Y1 A» no existe en el curso y no es de ningún nivel con encuesta del alumnado', 'grupo de un nivel sin encuesta: error');
create temp table p5 as select public.admin_asignacion_previa('2000/01', jsonb_build_object('formato', 'alexia', 'filas', jsonb_build_array(
  jsonb_build_object('fila', 2, 'grupo', 'Y7-A', 'materia', 'Matemáticas-Y7', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test'),
  jsonb_build_object('fila', 3, 'grupo', 'Y7-B.Comp', 'materia', 'Matemáticas-Y7', 'apellidos', 'Uno', 'nombre', 'Docente', 'correo', 'docente.uno@ejemplo.test')),
  'correspondencias', '[{"cuestionario": "PAI_T", "materia": "Matemáticas-Y7", "asignatura": "Matemáticas"}]'::jsonb)) as v;
select is((select (v -> 'resumen' ->> 'asignaciones') || ' · ' || (v -> 'resumen' ->> 'filas_sin_encuesta') from p5), '1 · 1',
  'Alexia: solo se asigna a la encuesta en la que entra el grupo (Y7 B no está en PAI_T)');

-- Con encuestas publicadas o cerradas, los grupos no se tocan
set local role postgres; update public.cuestionario set estado = 'cerrada' where id = pg_temp.id('PAI_T');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_grupo_crear('2000/01', 'Y7 G') $$, 'P0001', null, 'con una encuesta cerrada no se crean grupos');

select * from finish();
rollback;
