-- Fase 2, pasos 4 a 7: enlaces por grupo (nunca por persona), publicación, formulario sin sesión, recepción de
-- respuestas con sus protecciones (sin IP ni servicios externos), seguimiento sin resultados y cierre.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(64);

set local role postgres;
-- Prueba de trabajo fácil para los tests (en producción, 14 bits).
update privado.ajuste set valor = '4' where clave = 'dificultad_reto';

create function pg_temp.cid(p_codigo text) returns integer language sql as $$
  select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2001/02' and c.codigo = p_codigo $$;
-- Los tokens se copian a una tabla temporal (como postgres) para usarlos con los roles de la API.
create temp table tok (codigo text, grupo text, token text);
create function pg_temp.token(p_codigo text, p_grupo text default null) returns text language sql as $$
  select token from tok where codigo = p_codigo and grupo is not distinct from p_grupo $$;
-- Reto emitido hace p_segundos y resuelto (como haría el navegador).
create function pg_temp.reto(p_segundos integer default 600) returns jsonb language plpgsql security definer as $$
declare r jsonb := privado.emitir_reto(extract(epoch from now())::bigint - p_segundos); n integer := 0;
begin
  while privado.ceros_iniciales(encode(extensions.digest((r ->> 'a') || ':' || n, 'sha256'), 'hex')) < (r ->> 'd')::int loop n := n + 1; end loop;
  return r || jsonb_build_object('n', n::text);
end $$;
-- Reto con un número que NO lo resuelve (con la dificultad baja de los tests, un número cualquiera acierta a veces).
create function pg_temp.reto_sin_resolver() returns jsonb language plpgsql security definer as $$
declare r jsonb := privado.emitir_reto(extract(epoch from now())::bigint - 600); n integer := 0;
begin
  while privado.ceros_iniciales(encode(extensions.digest((r ->> 'a') || ':' || n, 'sha256'), 'hex')) >= (r ->> 'd')::int loop n := n + 1; end loop;
  return r || jsonb_build_object('n', n::text);
end $$;
create function pg_temp.envio(p_token text, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('token', p_token, 'idioma', 'es', 'reto', pg_temp.reto(), 'trampa', '') || p_extra $$;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

-- Curso 2001/02 con sus grupos y su asignación docente (Lengua de Y7 B con dos docentes)
select pg_temp.como('admin', 'aal2');
select public.admin_duplicar_curso('2000/01', '2001/02');
do $$
declare v smallint := (select id from public.curso where nombre = '2001/02'); a_mat integer; a_len integer;
begin
  -- Al duplicar ya se copiaron las asignaturas y los departamentos del curso anterior.
  select id into a_mat from public.asignatura where curso_id = v and nombre = 'Matemáticas';
  select id into a_len from public.asignatura where curso_id = v and nombre = 'Lengua';
  insert into public.grupo (curso_id, etapa, nivel, nombre) values (v, 'pai', 'Y7', 'Y7 A'), (v, 'pai', 'Y7', 'Y7 B'), (v, 'pai', 'Y8', 'Y8 A');
  insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
    select v, g.id, a_mat, (select id from public.persona_responsable where correo = 'docente.uno@ejemplo.test') from public.grupo g where g.curso_id = v;
  insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
    select v, g.id, a_len, d.id from public.grupo g, public.persona_responsable d
    where g.curso_id = v and g.nombre = 'Y7 B' and d.correo in ('docente.uno@ejemplo.test', 'docente.dos@ejemplo.test');
end $$;

-- Enlaces ----------------------------------------------------------------------------------------------------------
select is((select niveles from public.cuestionario where id = pg_temp.cid('PAI_T')), array['Y7'], 'al duplicar, los niveles salen de los grupos que respondieron');
set local role authenticated;
select is(public.admin_enlaces_generar(pg_temp.cid('PAI_T')), 2, 'alumnos: un enlace por grupo de sus niveles (Y8 A no es de este cuestionario)');
select is(public.admin_enlaces_generar(pg_temp.cid('PAI_T')), 0, 'generar otra vez no duplica enlaces');
select is(public.admin_enlaces_generar(pg_temp.cid('FAM_T')), 1, 'familias: un único enlace');
select is(public.admin_enlaces_generar(pg_temp.cid('PER_T')), 1, 'personal: un único enlace');
set local role postgres;
insert into tok select c.codigo, g.nombre, e.token from public.enlace_respuesta e join public.cuestionario c on c.id = e.cuestionario_id
  left join public.grupo g on g.id = e.grupo_id where c.id in (pg_temp.cid('PAI_T'), pg_temp.cid('FAM_T'), pg_temp.cid('PER_T'));
grant select on tok to anon, authenticated, service_role;
select ok((select bool_and(length(token) >= 32) from tok), 'tokens largos (más de 128 bits)');
select is((select count(*)::int from information_schema.columns where table_schema = 'public' and table_name = 'enlace_respuesta'
           and column_name ~ '(correo|persona|nombre|usuario)'), 0, 'un enlace nunca apunta a una persona');
select pg_temp.como('direccion'); set local role authenticated;
select throws_ok(format($$ select public.admin_enlaces(%s) $$, pg_temp.cid('PAI_T')), '42501', 'Solo para administración', 'dirección no gestiona enlaces');

-- Publicar ------------------------------------------------------------------------------------------------------------
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_cuestionario_guardar(pg_temp.cid(x), jsonb_build_object('abre_en', now() - interval '1 hour', 'cierra_en', now() + interval '10 days'))
  from unnest(array['PAI_T', 'FAM_T', 'PER_T']) x;
select ok('Hay escalas distintas de 1 a 6 sin sus etiquetas' = any(public.admin_problemas_publicar(pg_temp.cid('PAI_T'))),
  'una escala de 1 a 4 sin etiquetas no se publica');
select public.admin_pregunta_etiquetas((select id from public.pregunta where codigo_diccionario = 'ib_autoeval'),
  '{"es":["Nada","Poco","Bastante","Mucho"]}');
select is(public.admin_problemas_publicar(pg_temp.cid('PAI_T')), '{}'::text[], 'con periodo y enlaces, se puede publicar');
select lives_ok(format($$ select public.admin_cuestionario_publicar(%s) $$, pg_temp.cid('PAI_T')), 'publicar alumnos');
select lives_ok(format($$ select public.admin_cuestionario_publicar(%s) $$, pg_temp.cid('FAM_T')), 'publicar familias');
select lives_ok(format($$ select public.admin_cuestionario_publicar(%s) $$, pg_temp.cid('PER_T')), 'publicar personal');

-- Formulario sin sesión --------------------------------------------------------------------------------------------------
set local role anon;
select is(public.formulario('no-existe') ->> 'estado', 'no_existe', 'un enlace desconocido no da nada');
select is(public.formulario(pg_temp.token('PAI_T', 'Y7 B')) ->> 'estado', 'abierta', 'el formulario se abre sin sesión');
select is(public.formulario(pg_temp.token('PAI_T', 'Y7 B')) ->> 'grupo', 'Y7 B', 'el enlace fija el grupo');
select is((select jsonb_array_length(x -> 'docentes') from jsonb_array_elements(public.formulario(pg_temp.token('PAI_T', 'Y7 B')) -> 'asignaturas') x
           where x ->> 'nombre' = 'Lengua'), 2, 'una asignatura con dos docentes ofrece la lista para elegir');
select is((select x -> 'docentes' from jsonb_array_elements(public.formulario(pg_temp.token('PAI_T', 'Y7 B')) -> 'asignaturas') x
           where x ->> 'nombre' = 'Matemáticas'), 'null'::jsonb, 'con un solo docente no se pregunta');
-- Sin los textos editables de prosa (aviso de privacidad y bienvenida), que hablan de «correo» y «respuestas».
select ok(not ((public.formulario(pg_temp.token('PAI_T', 'Y7 B')) - 'privacidad' - 'privacidad_en' - 'bienvenida' - 'bienvenida_en')::text ~* '(media|distribucion|"n"|respuestas|correo)'),
  'el formulario no lleva resultados ni datos de contacto');
select throws_ok($$ select count(*) from public.enlace_respuesta $$, '42501', null, 'anon no lee los enlaces');
select throws_ok($$ select public.recibir_respuesta('{}') $$, '42501', null, 'anon no puede llamar a la recepción directamente');
set local role authenticated;
select throws_ok($$ select public.recibir_respuesta('{}') $$, '42501', null, 'ni un usuario con sesión: solo la función de envío');

-- Recepción (como la Edge Function, con la clave de servicio) -----------------------------------------------------------
set local role service_role;
select is(public.recibir_respuesta(pg_temp.envio(pg_temp.token('PAI_T', 'Y7 B'), jsonb_build_object(
  'valoraciones', jsonb_build_array(
     jsonb_build_object('pregunta', 'prof_claridad', 'asignatura', 'Lengua', 'valor', 5),
     jsonb_build_object('pregunta', 'prof_claridad', 'asignatura', 'Matemáticas', 'valor', 4),
     jsonb_build_object('pregunta', 'centro_ambiente', 'nsnc', true),
     jsonb_build_object('pregunta', 'rec_alumnos', 'valor', 9)),
  'docentes', jsonb_build_array(jsonb_build_object('asignatura', 'Lengua', 'docente', (select id from public.persona_responsable where correo = 'docente.dos@ejemplo.test'))),
  'opciones', jsonb_build_array(jsonb_build_object('pregunta', 'test_mas_valorado', 'opciones', (select jsonb_agg(codigo) from (select codigo from public.opcion o join public.pregunta p on p.id = o.pregunta_id where p.codigo_diccionario = 'test_mas_valorado' order by o.id limit 2) t)))))),
  'recibida', 'una respuesta válida se guarda');
set local role postgres;
select is((select count(*)::int from privado.respuesta_item i join privado.respuesta r on r.id = i.respuesta_id where r.cuestionario_id = pg_temp.cid('PAI_T')), 4,
  'con todas sus valoraciones');
select is((select g.nombre from privado.respuesta r join public.grupo g on g.id = r.grupo_id where r.cuestionario_id = pg_temp.cid('PAI_T')), 'Y7 B', 'y el grupo del enlace');
select is((select count(*)::int from privado.respuesta_docente d join privado.respuesta r on r.id = d.respuesta_id where r.cuestionario_id = pg_temp.cid('PAI_T')), 1,
  'el docente elegido de la lista queda atribuido');
select is((select count(*)::int from information_schema.columns where table_schema = 'privado' and table_name = 'respuesta'
           and (data_type ~ '(timestamp|date|inet)' or column_name ~ '(^|_)(ip|fecha|hora|token|enlace|navegador)(_|$)')), 0,
  'la respuesta no guarda fecha, hora, IP, enlace ni nada del navegador');
select is((select recibidas from public.enlace_respuesta where token = pg_temp.token('PAI_T', 'Y7 B')), 1, 'el enlace cuenta la respuesta');
select is((select string_agg(table_name || '.' || column_name || ':' || data_type, ', ' order by table_name, column_name)
           from information_schema.columns where table_schema = 'privado' and table_name in ('reto_usado', 'envio_dia')
             and data_type ~ '(timestamp|time)'), null, 'ni los retos usados ni el recuento por día guardan una hora');
select is((select count(*)::int from information_schema.columns where table_schema = 'privado' and table_name = 'envio_dia' and column_name ~ '(enlace|grupo)'), 0,
  'el recuento por día es del cuestionario entero, no por grupo');

set local role service_role;
-- Rechazos: no se guarda nada
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"trampa":"x","valoraciones":[{"pregunta":"centro_ambiente","valor":3}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Envío no válido', 'campo trampa relleno');
select throws_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', pg_temp.reto(0), 'valoraciones', '[{"pregunta":"centro_ambiente","valor":3},{"pregunta":"rec_alumnos","valor":3}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0429', 'Espera unos segundos y vuelve a pulsar Enviar', 'demasiado rápido: rechazo que se puede reintentar');
set local role postgres;
create temp table retos_antes as select count(*) as n from privado.reto_usado;
grant select on retos_antes to service_role;
create temp table reto_lento as select pg_temp.reto(0) as r;
grant select on reto_lento to service_role;
set local role service_role;
select throws_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', (select r from reto_lento), 'valoraciones', '[{"pregunta":"centro_ambiente","valor":3}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0429', null, 'un envío demasiado rápido se rechaza');
set local role postgres;
select is((select count(*) from privado.reto_usado), (select n from retos_antes), 'y no gasta el reto: se puede reintentar con el mismo');
set local role service_role;
select lives_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', pg_temp.reto(2), 'valoraciones',
  '[{"pregunta":"centro_ambiente","valor":3},{"pregunta":"rec_alumnos","valor":7},{"pregunta":"prof_claridad","asignatura":"Matemáticas","valor":4}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'medio segundo por valoración basta (3 valoraciones en 2 segundos)');
select throws_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', pg_temp.reto() || '{"f":"falsa"}', 'valoraciones', '[{"pregunta":"centro_ambiente","valor":3}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Envío no válido', 'reto con firma falsa');
select throws_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', pg_temp.reto_sin_resolver(), 'valoraciones', '[{"pregunta":"centro_ambiente","valor":3}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Envío no válido', 'reto sin resolver');
create temp table reto_fijo as select pg_temp.reto() as r;
grant select on reto_fijo to service_role;
select lives_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', (select r from reto_fijo), 'valoraciones', '[{"pregunta":"centro_ambiente","valor":3}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'un reto resuelto sirve una vez');
select throws_ok(format($$ select public.recibir_respuesta(jsonb_build_object('token', %L, 'reto', (select r from reto_fijo), 'valoraciones', '[{"pregunta":"centro_ambiente","valor":4}]'::jsonb)) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Envío no válido', 'pero no dos');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente","valor":9}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Valor no válido', 'valor fuera de la escala');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"sup_trato","valor":3}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Pregunta no válida', 'una pregunta de otro cuestionario');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente"}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Valor no válido', 'una valoración sin valor');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente","valor":3.5}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Valor no válido', 'ni con decimales');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"opciones":[{"pregunta":"test_mas_valorado"}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Selección no válida', 'una selección sin opciones');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"opciones":[{"pregunta":"test_mas_valorado","opciones":["a","b","c","d"]}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Selección no válida', 'ni con más de 3');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"prof_claridad","asignatura":"Lengua","valor":3}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Asignatura no válida', 'una asignatura que el grupo no tiene');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, jsonb_build_object('valoraciones', '[{"pregunta":"centro_ambiente","valor":3}]'::jsonb,
  'docentes', jsonb_build_array(jsonb_build_object('asignatura', 'Lengua', 'docente', (select id from public.persona_responsable where correo = 'docente.dos@ejemplo.test')))))) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0001', 'Docente no válido', 'un docente que no da esa asignatura en ese grupo: se rechaza entera');
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"sup_trato","valor":3}]}')) $$,
  pg_temp.token('PER_T')), 'P0001', 'Indica si eres docente y tu antigüedad', 'personal sin segmento no se guarda (formaría un grupo identificable)');
set local role postgres;
select is((select count(*)::int from privado.respuesta r where r.cuestionario_id in (pg_temp.cid('PAI_T'), pg_temp.cid('PER_T'))), 3,
  'los envíos rechazados no dejan nada');

-- Los contadores por minuto se borran a los pocos minutos
insert into privado.envio_control (enlace_id, periodo, inicio, n) select id, 'minuto', now() - interval '1 hour', 3 from public.enlace_respuesta limit 1;
set local role service_role;
select lives_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente","valor":2}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'otro envío válido');
set local role postgres;
select is((select count(*)::int from privado.envio_control where inicio < now() - interval '5 minutes'), 0, 'y los contadores antiguos ya no están');

-- Ráfagas: límite de envíos por enlace y minuto
update privado.ajuste set valor = '0' where clave = 'envios_por_minuto';
set local role service_role;
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente","valor":3}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 A')), 'P0429', 'Hay muchos envíos en este momento. Espera un minuto y vuelve a pulsar Enviar', 'una ráfaga de envíos se frena (y se puede reintentar)');
set local role postgres;
update privado.ajuste set valor = '20' where clave = 'envios_por_minuto';

-- Tope por enlace
update public.enlace_respuesta set tope = 1 where token = pg_temp.token('PAI_T', 'Y7 B');
set local role service_role;
select throws_ok(format($$ select public.recibir_respuesta(pg_temp.envio(%L, '{"valoraciones":[{"pregunta":"centro_ambiente","valor":3}]}')) $$,
  pg_temp.token('PAI_T', 'Y7 B')), 'P0001', 'Este enlace ya ha recibido todas sus respuestas', 'el tope por enlace se respeta');
set local role anon;
select is(public.formulario(pg_temp.token('PAI_T', 'Y7 B')) ->> 'estado', 'completo', 'y el formulario lo dice');

-- Seguimiento sin resultados --------------------------------------------------------------------------------------------
set local role postgres; select pg_temp.como('direccion'); set local role authenticated;
select is((public.seguimiento(pg_temp.cid('PAI_T')) ->> 'total')::int, 4, 'seguimiento: respuestas recibidas');
select ok(not (public.seguimiento(pg_temp.cid('PAI_T'))::text ~* '(media|distribucion|valor)'), 'sin ningún resultado');
select throws_ok($$ select public.resultados('{"curso":"2001/02","colectivo":"alumnos"}', '{"tipo":"personas"}') $$,
  'P0002', 'No hay datos para este filtro', 'mientras está abierta, no hay resultados');
set local role postgres; select pg_temp.como('coord_primaria'); set local role authenticated;
select throws_ok(format($$ select public.seguimiento(%s) $$, pg_temp.cid('PAI_T')), '42501', null, 'la coordinación solo sigue su etapa');

-- Cierre automático al pasar la fecha ---------------------------------------------------------------------------------------
set local role postgres;
update public.cuestionario set cierra_en = now() - interval '1 second' where id = pg_temp.cid('PAI_T');
set local role anon;
select is(public.formulario(pg_temp.token('PAI_T', 'Y7 A')) ->> 'estado', 'cerrada', 'al pasar la fecha, el formulario está cerrado');
set local role postgres;
select is((select estado::text from public.cuestionario where id = pg_temp.cid('PAI_T')), 'cerrada', 'y la encuesta pasa a cerrada sola');
select is((select count(*)::int from privado.respuesta where cuestionario_id = pg_temp.cid('PAI_T')), 4, 'al cerrar se conservan todas las respuestas (reescritas en orden aleatorio)');
select pg_temp.como('direccion'); set local role authenticated;
select lives_ok($$ select public.resultados('{"curso":"2001/02","colectivo":"alumnos"}', '{"tipo":"personas"}') $$, 'al cerrar, los resultados aparecen');
-- Criterio del 28/10/2026 (§5.0): Dirección ve también los de menos de 5, con la marca; la coordinación, ocultos.
select is((public.resultados('{"curso":"2001/02","colectivo":"alumnos"}', '{"tipo":"personas"}') -> 'total' ->> 'menos_de_5')::boolean, true,
  'con 4 respuestas, Dirección los ve con la marca «menos de 5»');
set local role postgres; select pg_temp.como('coord_pai'); set local role authenticated;
select is((public.resultados('{"curso":"2001/02","colectivo":"alumnos","etapa":"pai"}', '{"tipo":"personas"}') -> 'total' ->> 'suprimido')::boolean, true,
  'y la coordinación los ve ocultos por el mínimo de 5');

select * from finish();
rollback;
