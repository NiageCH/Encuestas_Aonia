-- Página «Campaña»: participación (administración y dirección; la coordinación, solo su etapa), preparación solo para
-- administración y acciones en bloque que repiten las comprobaciones de cada encuesta.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(28);

set local role postgres;
create function pg_temp.cid(p_codigo text) returns integer language sql as $$
  select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2001/02' and c.codigo = p_codigo $$;
create function pg_temp.ids(p_codigos text[]) returns integer[] language sql as $$ select array_agg(pg_temp.cid(x)) from unnest(p_codigos) x $$;
grant execute on all functions in schema pg_temp to authenticated;

-- Curso 2001/02 duplicado, con tres grupos (uno con 3 alumnos/as y otro sin el dato) y su asignación docente
select pg_temp.como('admin', 'aal2');
select public.admin_duplicar_curso('2000/01', '2001/02');
do $$
declare v smallint := (select id from public.curso where nombre = '2001/02');
begin
  insert into public.grupo (curso_id, etapa, nivel, nombre, alumnos) values (v, 'pai', 'Y7', 'Y7 A', 20), (v, 'pai', 'Y7', 'Y7 B', 3), (v, 'pai', 'Y8', 'Y8 A', null);
  insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
    select v, g.id, (select id from public.asignatura where curso_id = v and nombre = 'Matemáticas'),
           (select id from public.persona_responsable where correo = 'docente.uno@ejemplo.test') from public.grupo g where g.curso_id = v;
end $$;
select public.admin_pregunta_etiquetas((select id from public.pregunta where codigo_diccionario = 'ib_autoeval'), '{"es":["Nada","Poco","Bastante","Mucho"]}');

-- Permisos
select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_campana('2001/02') $$, '42501', 'Solo para administración', 'dirección no ve la preparación');
select throws_ok(format($$ select public.admin_campana_publicar('2001/02', array[%s]) $$, pg_temp.cid('PAI_T')), '42501', 'Solo para administración',
  'ni publica en bloque');

-- Preparación
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table prep as select public.admin_campana('2001/02') as p;
select is((select p -> 'duplicado' ->> 'origen' from prep), '2000/01', 'recuerda de qué curso se duplicó');
select is((select p -> 'copiado' from prep), '{"encuestas": 3, "asignaturas": 2, "departamentos": 3, "responsables": 1}'::jsonb, 'y lo que tiene el curso');
select is((select p -> 'asignacion' -> 'grupos_sin_alumnado' from prep), '["Y8 A"]'::jsonb, 'los grupos sin el número de alumnos/as');
select is((select p -> 'grupos_pocos' from prep), '[{"grupo": "Y7 B", "alumnos": 3}]'::jsonb, 'los grupos de una encuesta de satisfacción con menos de 5');
select is((select p -> 'responsables' -> 'tramos_sin' from prep), '["infantil", "y1_y5", "y6_y9", "y10_y12"]'::jsonb, 'las jefaturas de equipo sin nadie');
select ok((select 'Falta el periodo de apertura y cierre' = any(array(select jsonb_array_elements_text(e -> 'problemas')))
           from prep, jsonb_array_elements(p -> 'encuestas') e where e ->> 'codigo' = 'PAI_T'), 'cada encuesta dice lo que le falta para publicarse');

-- Mismo periodo
select throws_ok(format($$ select public.admin_campana_periodo('2001/02', array[%s, %s], now(), now() + interval '10 days') $$,
  pg_temp.cid('PAI_T'), (select id from public.cuestionario where codigo = 'FAM_T' and curso_id = (select id from public.curso where nombre = '2000/01'))),
  '22023', 'Hay encuestas que no son del curso 2001/02', 'solo encuestas del curso');
select throws_ok($$ select public.admin_campana_periodo('2001/02', '{}', now(), now() + interval '10 days') $$, '22023', 'Marca al menos una encuesta', 'al menos una');
select throws_ok(format($$ select public.admin_campana_periodo('2001/02', %L, now(), now() - interval '1 day') $$, pg_temp.ids(array['PAI_T', 'FAM_T'])),
  '22023', 'El cierre debe ser posterior a la apertura', 'el cierre después de la apertura');
select is(public.admin_campana_periodo('2001/02', pg_temp.ids(array['PAI_T', 'FAM_T', 'PER_T']), now() - interval '1 hour', now() + interval '10 days'), 3,
  'el mismo periodo para las tres');
set local role postgres;
select is((select count(*)::int from public.registro_actividad where accion = 'cuestionario_editado' and detalle ->> 'cambio' = 'periodo'
           and (detalle ->> 'id')::int = any(pg_temp.ids(array['PAI_T', 'FAM_T', 'PER_T']))), 3,
  'una entrada del registro por encuesta');

-- Enlaces en bloque
set local role authenticated;
select is((select jsonb_agg(e ->> 'nuevos' order by e ->> 'codigo') from jsonb_array_elements(public.admin_campana_enlaces('2001/02', pg_temp.ids(array['PAI_T', 'FAM_T', 'PER_T']))) e),
  '["1", "2", "1"]'::jsonb, 'enlaces de las tres: uno para familias, uno por grupo de Y7 y uno para personal');
set local role postgres;
insert into public.grupo (curso_id, etapa, nivel, nombre, alumnos) select id, 'pai', 'Y7', 'Y7 C', 22 from public.curso where nombre = '2001/02';
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is((select public.admin_campana('2001/02') -> 'sin_enlace' -> 0 ->> 'grupo'), 'Y7 C', 'aviso: un grupo creado después de generar los enlaces');

-- Publicar las que estén listas
set local role postgres;
update public.enlace_respuesta set activo = false where cuestionario_id = pg_temp.cid('FAM_T');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
create temp table pub as select public.admin_campana_publicar('2001/02', pg_temp.ids(array['PAI_T', 'FAM_T'])) as r;
select is((select jsonb_agg(e ->> 'codigo') from pub, jsonb_array_elements(r) e where (e ->> 'hecho')::boolean), '["PAI_T"]'::jsonb, 'publica la que está lista');
select is((select e -> 'motivos' from pub, jsonb_array_elements(r) e where e ->> 'codigo' = 'FAM_T'), '["No tiene enlaces: genéralos antes de publicar"]'::jsonb,
  'y de la otra dice por qué no');
set local role postgres;
select is((select string_agg(estado::text, ', ' order by codigo) from public.cuestionario where curso_id = (select id from public.curso where nombre = '2001/02')),
  'borrador, publicada, borrador', 'FAM_T y PER_T siguen en borrador');
select is((select count(*)::int from public.registro_actividad where accion = 'cuestionario_publicado'
           and (detalle ->> 'id')::int = any(pg_temp.ids(array['PAI_T', 'FAM_T', 'PER_T']))), 1, 'la publicación queda en el registro, como siempre');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$ select public.admin_campana_periodo('2001/02', %L, now(), now() + interval '20 days') $$, pg_temp.ids(array['PAI_T', 'FAM_T'])),
  'P0001', 'El periodo solo se cambia en borradores, y no lo son: PAI_T. No se ha cambiado ninguna', 'periodo: todas o ninguna');
set local role postgres;
select ok((select cierra_en < now() + interval '11 days' from public.cuestionario where id = pg_temp.cid('FAM_T')), 'y FAM_T no ha cambiado');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is((select e ->> 'motivo' from jsonb_array_elements(public.admin_campana_enlaces('2001/02', pg_temp.ids(array['PAI_T']))) e),
  'Solo se generan en bloque los enlaces de los borradores', 'los enlaces de una publicada, uno a uno en su pestaña');

-- Participación
set local role postgres; select pg_temp.como('direccion'); set local role authenticated;
create temp table par as select public.campana_participacion('2001/02') as p;
select is((select jsonb_agg(e ->> 'codigo') from par, jsonb_array_elements(p -> 'encuestas') e), '["PAI_T"]'::jsonb, 'dirección: las encuestas publicadas o cerradas');
select is((select jsonb_agg(jsonb_build_array(e ->> 'grupo', e -> 'alumnos', e -> 'recibidas') order by e ->> 'grupo') from par, jsonb_array_elements(p -> 'grupos') e),
  '[["Y7 A", 20, 0], ["Y7 B", 3, 0]]'::jsonb, 'con las respuestas y el alumnado de cada grupo');
set local role postgres; select pg_temp.como('coord_pai'); set local role authenticated;
select is(jsonb_array_length(public.campana_participacion('2001/02') -> 'encuestas'), 1, 'la coordinación de PAI ve la de su etapa');
set local role postgres; select pg_temp.como('coord_primaria'); set local role authenticated;
select is(public.campana_participacion('2001/02') -> 'grupos', '[]'::jsonb, 'la de Primaria, nada de PAI');
set local role postgres; select pg_temp.como('admin', 'aal1'); set local role authenticated;
select throws_ok($$ select public.campana_participacion('2001/02') $$, '42501', 'Doble factor obligatorio para las cuentas de administración', 'administración, con doble factor');
set local role anon;
select throws_ok($$ select public.campana_participacion('2001/02') $$, '42501', null, 'anon no puede llamarla');

select * from finish();
rollback;
