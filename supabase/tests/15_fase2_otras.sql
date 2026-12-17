-- Fase 2: tipo de encuesta y «Otras encuestas». Una encuesta «otra» no cambia ningún resultado de la Fase 1 ni los
-- informes por profesor; se consulta sola con el filtro por cuestionario; sus preguntas por asignatura solo se ven
-- agregadas; una sola encuesta de satisfacción publicada por colectivo y curso.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(27);

set local role postgres;
select is((select count(*)::int from public.cuestionario where tipo <> 'satisfaccion'), 0, 'las encuestas cargadas son de satisfacción');

-- Lo que da hoy la Fase 1 (antes de añadir encuestas «otra»)
-- Desde main (migración 47), la tabla de personas no se lee con la sesión: el id se toma antes, como postgres.
select id as uno_id from public.persona_responsable where correo = 'docente.uno@ejemplo.test' \gset
select pg_temp.como('direccion'); set local role authenticated;
create temp table antes as select
  public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"personas"}') as fam_personas,
  public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}') as fam_ambiente,
  public.resultados('{"curso":"2000/01","colectivo":"alumnos","etapa":"pai"}', '{"tipo":"bloque","codigo":"profesorado"}', '{grupo}') as alu_prof,
  public.resultados_profesor('2000/01', :uno_id) as profesor,
  public.listar_profesores('2000/01') as profesores;

-- Dos encuestas «otra» cerradas en el mismo curso: de familias (con una pregunta de la de satisfacción) y de alumnos
-- con matriz de profesorado y atribuciones a un docente.
set local role postgres;
do $$
declare v smallint := (select id from public.curso where nombre = '2000/01'); f integer; a integer; bf integer; ba integer; r bigint; i integer;
  y7b integer := (select id from public.grupo where nombre = 'Y7 B' and curso_id = v);
  mat integer := (select id from public.asignatura where nombre = 'Matemáticas' and curso_id = v);
  uno integer := (select id from public.persona_responsable where correo = 'docente.uno@ejemplo.test');
begin
  insert into public.cuestionario (curso_id, colectivo, codigo, titulo, tipo) values (v, 'familias', 'COMEDOR', 'Comedor', 'otra') returning id into f;
  insert into public.bloque (cuestionario_id, codigo, nombre, orden) values (f, 'centro', 'Centro', 1) returning id into bf;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden)
    values (f, (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'), bf, 1);
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, tipo) values (v, 'alumnos', 'pai', 'IB_AUTO', 'Autoevaluación', 'otra') returning id into a;
  insert into public.bloque (cuestionario_id, codigo, nombre, orden) values (a, 'profesorado', 'Profesorado', 1) returning id into ba;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden, por_asignatura)
    values (a, (select id from public.pregunta where codigo_diccionario = 'prof_claridad'), ba, 1, true);
  for i in 1..8 loop
    insert into privado.respuesta (cuestionario_id) values (f) returning id into r;
    insert into privado.respuesta_item (respuesta_id, pregunta_id, valor, ns_nc) values (r, (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'), 1, false);
    insert into privado.respuesta (cuestionario_id, grupo_id) values (a, y7b) returning id into r;
    insert into privado.respuesta_item (respuesta_id, pregunta_id, asignatura_id, valor, ns_nc)
      values (r, (select id from public.pregunta where codigo_diccionario = 'prof_claridad'), mat, 1, false);
    insert into privado.respuesta_docente (respuesta_id, asignatura_id, docente_id) values (r, mat, uno);
  end loop;
end $$;

-- La Fase 1 no cambia --------------------------------------------------------------------------------------------------
select pg_temp.como('direccion'); set local role authenticated;
select is(public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"personas"}'), (select fam_personas from antes),
  'familias: las personas de la Fase 1 no cambian con otra encuesta de familias');
select is(public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}'), (select fam_ambiente from antes),
  'ni la pregunta que comparte con ella');
select is(public.resultados('{"curso":"2000/01","colectivo":"alumnos","etapa":"pai"}', '{"tipo":"bloque","codigo":"profesorado"}', '{grupo}'), (select alu_prof from antes),
  'alumnos: el profesorado por grupo de la etapa no cambia');
select is(public.resultados_profesor('2000/01', :uno_id), (select profesor from antes),
  'el informe del profesor sale solo de las encuestas de satisfacción');
select is(public.listar_profesores('2000/01'), (select profesores from antes), 'y la lista de profesores tampoco cambia');

-- La encuesta «otra» se consulta sola, con el mismo motor ------------------------------------------------------------
select is((public.resultados('{"curso":"2000/01","colectivo":"familias","cuestionario":"COMEDOR"}', '{"tipo":"personas"}') -> 'total' ->> 'n')::int, 8,
  'con el filtro por cuestionario, la encuesta de familias se ve sola');
select is((public.resultados('{"curso":"2000/01","colectivo":"familias","cuestionario":"COMEDOR"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}') -> 'total' ->> 'media')::numeric, 1::numeric,
  'con sus propias respuestas');
select is((public.resultados('{"curso":"2000/01","colectivo":"alumnos","cuestionario":"IB_AUTO"}', '{"tipo":"bloque","codigo":"profesorado"}') -> 'total' ->> 'media')::numeric, 1::numeric,
  'la matriz de profesorado se ve agregada');
select is((public.resultados('{"curso":"2000/01","colectivo":"alumnos","cuestionario":"IB_AUTO"}', '{"tipo":"bloque","codigo":"profesorado"}', '{grupo}')
           -> 'partes' -> 0 ->> 'n')::int, 8, 'también por grupo');
select throws_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"alumnos","cuestionario":"IB_AUTO"}', '{"tipo":"bloque","codigo":"profesorado"}', '{asignatura}') $$,
  '42501', 'En las encuestas que no son de satisfacción, las preguntas por asignatura solo se ven agregadas', 'nunca por asignatura');
select throws_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"alumnos","cuestionario":"IB_AUTO","asignatura":"Matemáticas"}', '{"tipo":"bloque","codigo":"profesorado"}') $$,
  '42501', null, 'ni filtrando una asignatura');
select throws_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"alumnos","cuestionario":"IB_AUTO"}', '{"tipo":"bloque","codigo":"profesorado"}', '{docente_atribuido}') $$,
  'P0001', 'Dimensión no válida para alumnos: docente_atribuido', 'ni por docente (no es un reparto que se pueda pedir)');
select throws_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"familias","cuestionario":"NO_EXISTE"}', '{"tipo":"personas"}') $$,
  'P0002', 'No hay datos para este filtro', 'un cuestionario que no existe no da nada');

-- «Otras encuestas»: quién ve cuáles -------------------------------------------------------------------------------------
select is(jsonb_array_length(public.otras_encuestas()), 2, 'dirección ve las dos encuestas «otra» cerradas');
set local role postgres; select pg_temp.como('coord_primaria'); set local role authenticated;
select is((select string_agg(x ->> 'codigo', ',') from jsonb_array_elements(public.otras_encuestas()) x), 'COMEDOR',
  'la coordinación de Primaria ve la de familias y no la de alumnos de PAI');
select is((public.resultados('{"curso":"2000/01","colectivo":"familias","cuestionario":"COMEDOR"}', '{"tipo":"personas"}') -> 'total' ->> 'clave'),
          '{"etapa": "primaria"}', 'y solo con las familias de su etapa');
select lives_ok($$ select public.registrar_exportacion('otras', 'csv', '{"Encuesta":"Comedor"}') $$, 'y puede exportarla');

-- Una sola encuesta de satisfacción por colectivo y curso -----------------------------------------------------------------
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_cuestionario_copiar((select id from public.cuestionario where codigo = 'FAM_T'), '2000/01', 'FAM_T2', 'Familias otra vez');
select is((select tipo from public.cuestionario where codigo = 'FAM_T2'), 'satisfaccion', 'la copia hereda el tipo');
select public.admin_cuestionario_guardar((select id from public.cuestionario where codigo = 'FAM_T2'),
  jsonb_build_object('abre_en', now() - interval '1 hour', 'cierra_en', now() + interval '5 days'));
select public.admin_enlaces_generar((select id from public.cuestionario where codigo = 'FAM_T2'));
select ok((select bool_or(x like 'Ya hay una encuesta de satisfacción de familias publicada en este curso (FAM_T)%')
           from unnest(public.admin_problemas_publicar((select id from public.cuestionario where codigo = 'FAM_T2'))) x),
  'una segunda encuesta de satisfacción de familias en el mismo curso no se publica, y se explica por qué');
select public.admin_cuestionario_guardar((select id from public.cuestionario where codigo = 'FAM_T2'), '{"tipo":"otra"}');
select is(public.admin_problemas_publicar((select id from public.cuestionario where codigo = 'FAM_T2')), '{}'::text[],
  'marcada como «otra», sí');
select public.admin_cuestionario_copiar((select id from public.cuestionario where codigo = 'PAI_T'), '2000/01', 'PAI_T2', null, 'duplicado', 'otra');
select is((select tipo from public.cuestionario where codigo = 'PAI_T2'), 'otra', 'al duplicar se puede elegir que la copia sea «otra»');

-- Alumnos: sin solapar niveles
set local role postgres;
insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, estado, niveles)
  values ((select id from public.curso where nombre = '2000/01'), 'alumnos', 'pai', 'PAI_Y8', 'PAI Y8', 'borrador', '{Y8}');
update public.cuestionario set niveles = '{Y7}' where codigo = 'PAI_T';
select ok(privado.conflicto_satisfaccion((select id from public.cuestionario where codigo = 'PAI_Y8')) is null,
  'alumnos: otros niveles de la misma etapa no chocan');
set local role postgres;
update public.cuestionario set niveles = '{Y7,Y8}' where codigo = 'PAI_Y8';
select ok(privado.conflicto_satisfaccion((select id from public.cuestionario where codigo = 'PAI_Y8')) is null,
  'alumnos: niveles que se solapan sin ser los mismos no chocan (opción 2)');
update public.cuestionario set niveles = '{Y8,Y7,Y7}' where codigo = 'PAI_Y8';
update public.cuestionario set niveles = '{Y7,Y8}' where codigo = 'PAI_T';
select ok(privado.conflicto_satisfaccion((select id from public.cuestionario where codigo = 'PAI_Y8')) like 'Ya hay una encuesta de satisfacción publicada con exactamente estos niveles (PAI_T, Y7, Y8)%',
  'exactamente los mismos niveles, en otro orden, sí chocan');
update public.cuestionario set niveles = null where codigo = 'PAI_T';
update public.cuestionario set niveles = (select array_agg(distinct nivel) from public.grupo where etapa = 'pai') where codigo = 'PAI_Y8';
select ok(privado.conflicto_satisfaccion((select id from public.cuestionario where codigo = 'PAI_Y8')) is not null,
  'sin niveles es toda la etapa: choca con la lista completa');

-- Etiquetas de escala
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok($$ select public.admin_pregunta_etiquetas((select id from public.pregunta where codigo_diccionario = 'ib_autoeval'), '{"es":["a","b"]}') $$,
  '22023', null, 'una etiqueta por valor de la escala');

select * from finish();
rollback;
