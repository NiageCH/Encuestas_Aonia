-- Fase 2: preguntas de texto libre. En el editor (solo administración; se cambian en borrador, se desactivan también
-- publicadas), en el formulario (solo las activas), al recibir (cada texto suelto, sin enlace con la respuesta cerrada) y
-- en la pantalla de respuestas abiertas (solo Dirección y administración, y solo con la encuesta cerrada).
begin;
\ir fixtures/datos_ejemplo.psql
select plan(33);

set local role postgres;
update privado.ajuste set valor = '4' where clave = 'dificultad_reto';
create function pg_temp.cid(p_codigo text) returns integer language sql as $$
  select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2001/02' and c.codigo = p_codigo $$;
create temp table tok (codigo text, token text);
create function pg_temp.token(p_codigo text) returns text language sql as $$ select token from tok where codigo = p_codigo $$;
create function pg_temp.reto() returns jsonb language plpgsql security definer as $$
declare r jsonb := privado.emitir_reto(extract(epoch from now())::bigint - 600); n integer := 0;
begin
  while privado.ceros_iniciales(encode(extensions.digest((r ->> 'a') || ':' || n, 'sha256'), 'hex')) < (r ->> 'd')::int loop n := n + 1; end loop;
  return r || jsonb_build_object('n', n::text);
end $$;
-- Respuesta de personal válida (docente, primer año) con los textos que se le pasen.
create function pg_temp.envio(p_abiertas jsonb) returns jsonb language sql as $$
  select jsonb_build_object('token', pg_temp.token('PER_T'), 'idioma', 'es', 'reto', pg_temp.reto(), 'trampa', '',
    'clasificacion', '{"docente": true, "antiguedad": "primer_ano"}'::jsonb,
    'valoraciones', '[{"pregunta": "sup_trato", "valor": 4}]'::jsonb, 'abiertas', p_abiertas) $$;
create function pg_temp.abierta(p_codigo text) returns integer language sql security definer as $$
  select id from public.pregunta_abierta where cuestionario_id = pg_temp.cid('PER_T') and codigo = p_codigo $$;
create function pg_temp.textos() returns int language sql security definer as $$
  select count(*)::int from privado.respuesta_abierta ra join public.pregunta_abierta pa on pa.id = ra.pregunta_id where pa.cuestionario_id = pg_temp.cid('PER_T') $$;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

select pg_temp.como('admin', 'aal2');
select public.admin_duplicar_curso('2000/01', '2001/02');

-- Editor -----------------------------------------------------------------------------------------------------------------
set local role authenticated;
select lives_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"¿Qué echas en falta en el Colegio?"}')$$, pg_temp.cid('PER_T')),
  'administración añade una pregunta abierta a un borrador');
select lives_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Comentarios","texto_en":"Comments"}')$$, pg_temp.cid('PER_T')),
  'y otra, con su texto en inglés');
select is((select string_agg(x ->> 'codigo', ',' order by (x ->> 'id')::int) from jsonb_array_elements(public.admin_cuestionario(pg_temp.cid('PER_T')) -> 'abiertas') x),
  'que_echas_en_falta_en_el_colegio,comentarios', 'el editor las ve, con su código sacado del texto');
select lives_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Comentarios finales"}')$$, pg_temp.cid('PER_T')), 'una tercera');
select is((select max(x ->> 'codigo') filter (where x ->> 'texto' = 'Comentarios finales') from jsonb_array_elements(public.admin_cuestionario(pg_temp.cid('PER_T')) -> 'abiertas') x),
  'comentarios_finales', 'cada una con su código');
select lives_ok(format($$select public.admin_abierta_borrar(%s, %s)$$, pg_temp.cid('PER_T'), pg_temp.abierta('comentarios_finales')), 'se borra en borrador');
select throws_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"x"}')$$, pg_temp.cid('PER_T')), '22023', null, 'sin texto: no');
select lives_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Uno"}'), public.admin_abierta_guardar(%s, '{"texto":"Dos"}'),
  public.admin_abierta_guardar(%s, '{"texto":"Tres"}')$$, pg_temp.cid('PER_T'), pg_temp.cid('PER_T'), pg_temp.cid('PER_T')), 'hasta cinco');
select throws_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Seis"}')$$, pg_temp.cid('PER_T')), 'P0001', null, 'la sexta, no');
select lives_ok(format($$select public.admin_abierta_borrar(%s, %s), public.admin_abierta_borrar(%s, %s), public.admin_abierta_borrar(%s, %s)$$,
  pg_temp.cid('PER_T'), pg_temp.abierta('uno'), pg_temp.cid('PER_T'), pg_temp.abierta('dos'), pg_temp.cid('PER_T'), pg_temp.abierta('tres')), 'se quitan las de prueba');
reset role; set local role postgres; select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Otra pregunta"}')$$, pg_temp.cid('PER_T')), '42501', null,
  'Dirección no edita encuestas');

-- Publicar: inglés de las activas ------------------------------------------------------------------------------------------
reset role; set local role postgres;
update public.cuestionario set idiomas_cargados = '{es,en}' where id = pg_temp.cid('PER_T');
select ok(exists (select 1 from unnest(privado.problemas_publicar(pg_temp.cid('PER_T'))) x where x like 'Faltan textos en inglés en las preguntas abiertas (1)%'),
  'en una encuesta en inglés, una pregunta abierta activa sin inglés no deja publicar');
update public.cuestionario set idiomas_cargados = '{es}' where id = pg_temp.cid('PER_T');
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_enlaces_generar(pg_temp.cid('PER_T'));
select public.admin_cuestionario_guardar(pg_temp.cid('PER_T'), jsonb_build_object('abre_en', now() - interval '1 hour', 'cierra_en', now() + interval '10 days'));
select lives_ok(format($$select public.admin_cuestionario_publicar(%s)$$, pg_temp.cid('PER_T')), 'se publica');
reset role; set local role postgres;
insert into tok select c.codigo, e.token from public.enlace_respuesta e join public.cuestionario c on c.id = e.cuestionario_id where c.id = pg_temp.cid('PER_T');
grant select on tok to anon, authenticated, service_role;
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_abierta_guardar(%s, '{"texto":"Nueva con la encuesta publicada"}')$$, pg_temp.cid('PER_T')), 'P0001', null,
  'publicada: no se añaden ni se cambian');

-- Formulario y recepción -----------------------------------------------------------------------------------------------------
reset role; set local role anon;
select is((select string_agg(x ->> 'codigo', ',') from jsonb_array_elements(public.formulario(pg_temp.token('PER_T')) -> 'abiertas') x),
  'que_echas_en_falta_en_el_colegio,comentarios', 'el formulario muestra las dos, al final');
reset role; set local role service_role;
select is(public.recibir_respuesta(pg_temp.envio('[{"pregunta":"que_echas_en_falta_en_el_colegio","texto":"  Más deporte  "},{"pregunta":"comentarios","texto":""}]')),
  'recibida', 'una respuesta con un texto (y otro vacío, que no cuenta)');
reset role; set local role postgres;
select is(pg_temp.textos(), 1, 'se guarda un texto');
select is((select texto || '|' || docente || '|' || antiguedad from privado.respuesta_abierta where pregunta_id = pg_temp.abierta('que_echas_en_falta_en_el_colegio')),
  'Más deporte|true|primer_ano', 'tal cual (sin espacios a los lados), con solo lo que piden los filtros de personal');
select is((select count(*)::int from information_schema.columns where table_schema = 'privado' and table_name = 'respuesta_abierta'
           and (column_name ~ 'respuesta|fecha|hora|enlace|token' or data_type ~ '(timestamp|date)')), 0,
  'sin enlace con la respuesta cerrada ni fecha');
set local role service_role;
select throws_ok(format($$select public.recibir_respuesta(pg_temp.envio('[{"pregunta":"comentarios","texto":%s}]'))$$, to_jsonb(repeat('a', 2001))::text),
  'P0001', null, 'un texto de más de 2000 caracteres: no');
select throws_ok($$select public.recibir_respuesta(pg_temp.envio('[{"pregunta":"otra_cosa","texto":"hola"}]'))$$, 'P0001', 'Pregunta no válida',
  'una pregunta que no es de la encuesta: no');
select throws_ok($$select public.recibir_respuesta(pg_temp.envio('[{"pregunta":"comentarios","texto":"a"},{"pregunta":"comentarios","texto":"b"}]'))$$,
  'P0001', 'Respuesta repetida', 'la misma pregunta dos veces: no');
reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok(format($$select public.admin_abierta_activar(%s, %s, false)$$, pg_temp.cid('PER_T'), pg_temp.abierta('comentarios')),
  'publicada, se desactiva desde el editor');
reset role; set local role anon;
select is((select string_agg(x ->> 'codigo', ',') from jsonb_array_elements(public.formulario(pg_temp.token('PER_T')) -> 'abiertas') x),
  'que_echas_en_falta_en_el_colegio', 'y el formulario deja de mostrarla');
reset role; set local role service_role;
select throws_ok($$select public.recibir_respuesta(pg_temp.envio('[{"pregunta":"comentarios","texto":"tarde"}]'))$$, 'P0001', 'Pregunta no válida',
  'ni el servidor la acepta');
select is(public.recibir_respuesta(pg_temp.envio('[{"pregunta":"que_echas_en_falta_en_el_colegio","texto":"Una biblioteca abierta por la tarde"}]')),
  'recibida', 'la otra sigue');
reset role; set local role postgres;
select is(pg_temp.textos(), 2, 'los rechazos no dejan textos');

-- Quién las ve -----------------------------------------------------------------------------------------------------------------
select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok($$select public.abiertas('{"curso":"2001/02","colectivo":"personal","pregunta":"que_echas_en_falta_en_el_colegio"}')$$, 'P0002', null,
  'con la encuesta abierta no se leen');
reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_cuestionario_cerrar(pg_temp.cid('PER_T'));
reset role; set local role postgres; select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select is((public.abiertas('{"curso":"2001/02","colectivo":"personal","pregunta":"que_echas_en_falta_en_el_colegio"}') ->> 'n')::int, 2,
  'cerrada, Dirección lee los textos');
select is((public.abiertas('{"curso":"2001/02","colectivo":"personal","pregunta":"que_echas_en_falta_en_el_colegio","docente":false}') ->> 'n')::int, 0,
  'con los filtros de personal');
reset role; set local role postgres; select pg_temp.como('coord_pai', 'aal2'); set local role authenticated;
select throws_ok($$select public.abiertas('{"curso":"2001/02","colectivo":"personal","pregunta":"que_echas_en_falta_en_el_colegio"}')$$, '42501', null,
  'la coordinación nunca');
reset role; set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_abierta_activar(%s, %s, true)$$, pg_temp.cid('PER_T'), pg_temp.abierta('comentarios')), 'P0001', null,
  'cerrada, ya no se toca');
reset role; set local role postgres;
select is((select count(*)::int from public.registro_actividad where accion in ('abierta_creada', 'abierta_editada', 'abierta_borrada', 'abierta_activada', 'abierta_desactivada')), 11, 'los cambios del editor quedan en el registro');

select * from finish();
rollback;
