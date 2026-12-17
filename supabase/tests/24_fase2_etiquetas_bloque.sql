-- Mismas etiquetas para todo el bloque: escalas distintas de 1 a 6, de una vez, sin versión nueva de las preguntas.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(10);

set local role postgres;
update public.cuestionario set estado = 'borrador' where codigo in ('PAI_T', 'FAM_T');
create function pg_temp.cid(p text) returns integer language sql as $$ select id from public.cuestionario where codigo = p $$;
create function pg_temp.bid(p_c text, p_b text) returns integer language sql as $$
  select b.id from public.bloque b join public.cuestionario c on c.id = b.cuestionario_id where c.codigo = p_c and b.codigo = p_b $$;
grant execute on all functions in schema pg_temp to authenticated;
create temp table antes as select version_actual from public.pregunta where codigo_diccionario = 'ib_autoeval';

select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('PAI_T', 'autoevaluacion'), '{"es": ["Nada", "Poco", "Bastante", "Mucho"]}') $$,
  '42501', 'Solo para administración', 'solo administración');

set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('PAI_T', 'autoevaluacion'), '{"es": ["Poco", "Bastante", "Mucho"]}') $$,
  'P0001', 'Ninguna pregunta de este bloque tiene una escala de 3 valores distinta de 1 a 6', 'el número de etiquetas tiene que ser el de la escala');
select throws_ok($$ select public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('PAI_T', 'autoevaluacion'), '{"es": ["Nada", "Poco", "Bastante", "Mucho"], "en": ["None"]}') $$,
  '22023', 'Escribe una etiqueta por cada valor de la escala, en el mismo número en los dos idiomas', 'y el mismo en inglés');
select throws_ok($$ select public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('PAI_T', 'profesorado'), '{"es": ["1", "2", "3", "4", "5", "6"]}') $$,
  'P0001', 'Ninguna pregunta de este bloque tiene una escala de 6 valores distinta de 1 a 6', 'las de 1 a 6 no cambian (tienen las de acuerdo)');
select throws_ok($$ select public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('FAM_T', 'centro'), '{"es": ["a", "b"]}') $$,
  'P0002', 'El bloque no es de este cuestionario', 'un bloque de otro cuestionario');
select ok('Hay escalas distintas de 1 a 6 sin sus etiquetas' = any(public.admin_problemas_publicar(pg_temp.cid('PAI_T'))), 'antes, faltan las etiquetas');
select is(public.admin_bloque_etiquetas(pg_temp.cid('PAI_T'), pg_temp.bid('PAI_T', 'autoevaluacion'),
  '{"es": ["Nada", "Poco", "Bastante", "Mucho"], "en": ["Not at all", "A little", "Quite", "A lot"]}'), 1, 'se ponen a las preguntas del bloque con esa escala');
select ok(not 'Hay escalas distintas de 1 a 6 sin sus etiquetas' = any(public.admin_problemas_publicar(pg_temp.cid('PAI_T'))), 'y ya no faltan');
set local role postgres;
select is((select version_actual from public.pregunta where codigo_diccionario = 'ib_autoeval'), (select version_actual from antes), 'sin versión nueva de la pregunta');
select is((select detalle ->> 'preguntas' from public.registro_actividad where accion = 'bloque_etiquetas' and (detalle ->> 'cuestionario')::int = pg_temp.cid('PAI_T')),
  '1', 'una entrada del registro');

select * from finish();
rollback;
