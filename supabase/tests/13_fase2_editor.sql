-- Fase 2, pasos 1 a 3: estados del cuestionario, duplicado de un curso, editor, banco de preguntas con
-- versiones y permisos. Las funciones de resultados solo ven cuestionarios cerrados.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(70);

create function pg_temp.cid(p_curso text, p_codigo text) returns integer language sql as $$
  select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = p_curso and c.codigo = p_codigo $$;
grant execute on function pg_temp.cid(text, text) to authenticated;

-- Lo que ya existe ---------------------------------------------------------------------------------------------
select is((select count(*)::int from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2000/01' and c.estado <> 'cerrada'), 0,
  'los cuestionarios cargados quedan cerrados');
select ok((select dispositivo_compartido from public.cuestionario where codigo = 'PAI_T')
          and not (select dispositivo_compartido from public.cuestionario where codigo = 'FAM_T'),
          'aparato compartido por defecto en alumnos y no en familias');
select is((select count(*)::int from public.pregunta p
            where not exists (select 1 from public.pregunta_version v where v.pregunta_id = p.id and v.version = 1)), 0,
          'cada pregunta tiene su versión 1');

-- Permisos ------------------------------------------------------------------------------------------------------
set local role anon;
select throws_ok($$ select public.admin_encuestas() $$, '42501', null, 'anon no entra en el editor');
set local role postgres; select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.admin_encuestas() $$, '42501', 'Solo para administración', 'dirección no entra en el editor');
select throws_ok($$ select public.admin_duplicar_curso('2000/01', '2001/02') $$, '42501', 'Solo para administración', 'ni duplica cursos');
select is((select count(*)::int from public.pregunta_version), 0, 'dirección no lee el histórico de textos');
set local role postgres; select pg_temp.como('admin', 'aal1'); set local role authenticated;
select throws_ok($$ select public.admin_encuestas() $$, '42501', 'Doble factor obligatorio para las cuentas de administración', 'el administrador necesita el doble factor');
set local role postgres; select pg_temp.como('coord_pai'); set local role authenticated;
select throws_ok($$ select public.admin_cuestionario(1) $$, '42501', 'Solo para administración', 'coordinación no entra en el editor');

-- Duplicar 2000/01 en 2001/02 ---------------------------------------------------------------------------------------
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select is(public.admin_duplicar_curso('2000/01', '2001/02'), 3, 'se duplican los tres cuestionarios del curso');
set local role postgres;
select is((select count(*)::int from public.cuestionario c join public.curso cu on cu.id = c.curso_id
           where cu.nombre = '2001/02' and c.estado = 'borrador' and c.origen_id is not null), 3, 'como borradores, con su origen');
select is((select count(*)::int from public.pregunta_cuestionario where cuestionario_id = pg_temp.cid('2001/02', 'PAI_T')),
          (select count(*)::int from public.pregunta_cuestionario where cuestionario_id = pg_temp.cid('2000/01', 'PAI_T')),
          'con las mismas preguntas');
select is((select array_agg(pregunta_id order by pregunta_id) from public.pregunta_cuestionario where cuestionario_id = pg_temp.cid('2001/02', 'PER_T')),
          (select array_agg(pregunta_id order by pregunta_id) from public.pregunta_cuestionario where cuestionario_id = pg_temp.cid('2000/01', 'PER_T')),
          'las preguntas conservan su identificador (se comparan entre años)');
select is((select array_agg(codigo || ':' || orden order by orden) from public.bloque where cuestionario_id = pg_temp.cid('2001/02', 'PAI_T')),
          (select array_agg(codigo || ':' || orden order by orden) from public.bloque where cuestionario_id = pg_temp.cid('2000/01', 'PAI_T')),
          'y los mismos bloques en el mismo orden');
select is((select count(*)::int from public.registro_actividad where accion = 'curso_duplicado' and fecha = now()), 1, 'queda en el registro');
set local role authenticated;
select throws_ok($$ select public.admin_duplicar_curso('2000/01', '2001/02') $$, 'P0001', null, 'no se duplica dos veces en el mismo curso');
select throws_ok($$ select public.admin_duplicar_curso('2000/01', '2001') $$, '22023', null, 'el curso de destino tiene formato 2026/27');

-- Las funciones de resultados no ven borradores ni publicadas ------------------------------------------------------
set local role postgres; select pg_temp.como('direccion'); set local role authenticated;
select throws_ok($$ select public.resultados('{"curso":"2001/02","colectivo":"familias"}', '{"tipo":"personas"}') $$,
  'P0002', 'No hay datos para este filtro', 'un borrador no da resultados');
select is(jsonb_array_length(public.listar_profesores('2001/02')), 0, 'ni profesores');
set local role postgres;
update public.cuestionario set estado = 'publicada' where id = pg_temp.cid('2000/01', 'FAM_T');
set local role authenticated;
select throws_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"personas"}') $$,
  'P0002', 'No hay datos para este filtro', 'una encuesta publicada (abierta) no da resultados hasta el cierre');
set local role postgres;
update public.cuestionario set estado = 'cerrada' where id = pg_temp.cid('2000/01', 'FAM_T');
set local role authenticated;
select lives_ok($$ select public.resultados('{"curso":"2000/01","colectivo":"familias"}', '{"tipo":"personas"}') $$, 'al cerrarla vuelve a dar resultados');

-- Editor ------------------------------------------------------------------------------------------------------------
set local role postgres; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select throws_ok(format($$ select public.admin_cuestionario_guardar(%s, '{"titulo":"Otro"}') $$, pg_temp.cid('2000/01', 'FAM_T')),
  'P0001', 'Una encuesta publicada o cerrada no se edita: duplícala', 'una encuesta cerrada no se edita');
select lives_ok(format($$ select public.admin_cuestionario_guardar(%s, '{"titulo":"Familias 2001/02","titulo_en":"Families","dispositivo_compartido":false}') $$,
  pg_temp.cid('2001/02', 'FAM_T')), 'un borrador sí');
select is((select titulo_en from public.cuestionario where id = pg_temp.cid('2001/02', 'FAM_T')), 'Families', 'con su título en inglés');
select throws_ok(format($$ select public.admin_bloque_guardar(%s, '{"codigo":"Mal Código","nombre":"X"}') $$, pg_temp.cid('2001/02', 'FAM_T')),
  '22023', null, 'código de bloque con formato');
select ok(public.admin_bloque_guardar(pg_temp.cid('2001/02', 'FAM_T'), '{"codigo":"servicios","nombre":"Servicios","nombre_en":"Services"}') > 0, 'bloque nuevo');
select is((select orden::int from public.bloque where cuestionario_id = pg_temp.cid('2001/02', 'FAM_T') and codigo = 'servicios'), 4, 'al final');
select throws_ok(format($$ select public.admin_pregunta_poner(%s, (select id from public.bloque where cuestionario_id = %1$s and codigo = 'servicios'),
                          (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'), true) $$, pg_temp.cid('2001/02', 'FAM_T')),
  '22023', 'Las preguntas por asignatura solo existen en las encuestas del alumnado', 'por asignatura solo en alumnos');
select lives_ok(format($$ select public.admin_pregunta_poner(%s, (select id from public.bloque where cuestionario_id = %1$s and codigo = 'servicios'),
                          (select id from public.pregunta where codigo_diccionario = 'centro_ambiente')) $$, pg_temp.cid('2001/02', 'FAM_T')),
  'mover una pregunta a otro bloque');
select is((select b.codigo from public.pregunta_cuestionario pc join public.bloque b on b.id = pc.bloque_id
           where pc.cuestionario_id = pg_temp.cid('2001/02', 'FAM_T') and pc.pregunta_id = (select id from public.pregunta where codigo_diccionario = 'centro_ambiente')),
          'servicios', 'ya está en el bloque nuevo');
select throws_ok(format($$ select public.admin_bloques_ordenar(%s, array[1, 2]) $$, pg_temp.cid('2001/02', 'FAM_T')), '22023', null,
  'ordenar exige la lista completa de bloques');
select lives_ok(format($$ select public.admin_bloques_ordenar(%s, (select array_agg(id order by orden desc) from public.bloque where cuestionario_id = %1$s)) $$,
  pg_temp.cid('2001/02', 'FAM_T')), 'ordenar los bloques');
select is((select codigo from public.bloque where cuestionario_id = pg_temp.cid('2001/02', 'FAM_T') and orden = 1), 'servicios', 'el último pasa a primero');

-- Condiciones
select lives_ok(format($$ select public.admin_pregunta_condicion(%s, (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'),
                          '{"tipo":"uso","texto_es":"¿Usas el comedor?"}') $$, pg_temp.cid('2001/02', 'FAM_T')), 'condición de uso');
select lives_ok(format($$ select public.admin_pregunta_condicion(%s, (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'),
                          '{"tipo":"etapa","valores":["bachillerato"]}') $$, pg_temp.cid('2001/02', 'FAM_T')), 'condición por etapa en familias');
select throws_ok(format($$ select public.admin_pregunta_condicion(%s, (select pregunta_id from public.pregunta_cuestionario where cuestionario_id = %1$s limit 1),
                          '{"tipo":"etapa","valores":["pai"]}') $$, pg_temp.cid('2001/02', 'PER_T')), '22023', null, 'la etapa no vale en personal');
select throws_ok(format($$ select public.admin_pregunta_condicion(%s, (select id from public.pregunta where codigo_diccionario = 'centro_ambiente'),
                          '{"tipo":"respuesta","pregunta":"centro_ambiente","valor":1}') $$, pg_temp.cid('2001/02', 'FAM_T')),
  '22023', 'Una condición solo puede depender de un dato de clasificación o de una pregunta de uso', 'ni condiciones sobre otras valoraciones');

-- Banco de preguntas -----------------------------------------------------------------------------------------------
select throws_ok($$ select public.admin_pregunta_crear('{"codigo":"serv_x","texto_es":"X","tipo":"escala","escala_min":1,"escala_max":5}') $$,
  '22023', 'Una escala que no es de 1 a 6 necesita una etiqueta por valor', 'una escala que no es de 1 a 6 necesita sus etiquetas');
select ok(public.admin_pregunta_crear('{"codigo":"ib_x","texto_es":"Autoevaluación","tipo":"escala","escala_min":1,"escala_max":3,
                                        "etiquetas":{"es":["Poco","Bastante","Mucho"],"en":["Little","Quite","A lot"]}}') > 0, 'con ellas, se crea');
select throws_ok($$ select public.admin_pregunta_crear('{"codigo":"rec_x","texto_es":"X","tipo":"recomendacion","escala_min":1,"escala_max":10}') $$,
  '22023', 'La recomendación va de 0 a 10', 'recomendación de 0 a 10');
select ok(public.admin_pregunta_crear('{"codigo":"rec_familias_2","texto_es":"Recomendaría el colegio","tipo":"recomendacion","escala_min":0,"escala_max":10,
                                        "anterior":"rec_familias","cambio":"escala"}') > 0, 'recomendación nueva que sustituye a la de 1 a 10');
select is((select a.codigo_diccionario || ':' || p.cambio_respecto_anterior from public.pregunta p join public.pregunta a on a.id = p.anterior_id
           where p.codigo_diccionario = 'rec_familias_2'), 'rec_familias:escala', 'queda marcada como cambio de escala respecto a la anterior');
select throws_ok($$ select public.admin_pregunta_crear('{"codigo":"cls_x","texto_es":"X","tipo":"opcion_unica","opciones":[{"codigo":"si","texto_es":"Sí"}]}') $$,
  '22023', null, 'una opción única necesita al menos dos opciones');
select ok(public.admin_pregunta_crear('{"codigo":"cls_uso","texto_es":"¿Usas el comedor?","tipo":"opcion_unica",
                                        "opciones":[{"codigo":"si","texto_es":"Sí","texto_en":"Yes"},{"codigo":"no","texto_es":"No"}]}') > 0, 'opción única con sus opciones');
select throws_ok($$ select public.admin_pregunta_crear('{"codigo":"rec_familias_2","texto_es":"Y","tipo":"escala","escala_min":1,"escala_max":6}') $$,
  'P0001', null, 'el código es único');

-- Versiones: una pregunta solo en borradores se corrige; una ya publicada se versiona
select is(public.admin_pregunta_textos((select id from public.pregunta where codigo_diccionario = 'rec_familias_2'), 'Recomendarías el Colegio', 'Would you recommend'), 1::int,
  'una pregunta que no se ha publicado se corrige sin versión nueva');
select throws_ok($$ select public.admin_pregunta_textos((select id from public.pregunta where codigo_diccionario = 'centro_ambiente'), 'El ambiente es bueno', null) $$,
  '22023', 'Indica por qué cambia el texto de una pregunta ya publicada', 'una pregunta publicada exige motivo');
select is(public.admin_pregunta_textos((select id from public.pregunta where codigo_diccionario = 'centro_ambiente'),
          'El ambiente del Colegio es de respeto y buena convivencia', 'The school atmosphere is respectful', 'Redacción común'), 2::int, 'y pasa a la versión 2');
set local role postgres;
select is((select pc.version::int from public.pregunta_cuestionario pc where pc.cuestionario_id = pg_temp.cid('2000/01', 'FAM_T')
           and pc.pregunta_id = (select id from public.pregunta where codigo_diccionario = 'centro_ambiente')), 1,
          'el cuestionario cerrado conserva la versión con la que se contestó');
select is((select pc.version::int from public.pregunta_cuestionario pc where pc.cuestionario_id = pg_temp.cid('2001/02', 'FAM_T')
           and pc.pregunta_id = (select id from public.pregunta where codigo_diccionario = 'centro_ambiente')), 2,
          'el borrador pasa a la versión nueva');
select is((select texto_es from public.pregunta_version where pregunta_id = (select id from public.pregunta where codigo_diccionario = 'centro_ambiente') and version = 1),
          'El ambiente del Colegio es de respeto y convivencia', 'el texto anterior queda en el histórico');

-- Nueva encuesta: desde cero, duplicando o desde una plantilla ------------------------------------------------------
select throws_ok($$ select public.admin_cuestionario_nuevo('{"curso":"2003/04","colectivo":"alumnos","codigo":"IB_AUTO","titulo":"Autoevaluación"}') $$,
  '22023', 'Una encuesta del alumnado necesita su etapa', 'alumnos exige la etapa');
select throws_ok($$ select public.admin_cuestionario_nuevo('{"curso":"2003/05","colectivo":"familias","codigo":"FAM_X","titulo":"X"}') $$,
  '22023', 'Curso no válido (formato 2026/27)', 'el curso tiene que ser de un año al siguiente');
select throws_ok($$ select public.admin_cuestionario_nuevo('{"curso":"2003/04","colectivo":"familias","codigo":"mal código","titulo":"X"}') $$,
  '22023', null, 'código con formato');
select ok(public.admin_cuestionario_nuevo('{"curso":"2003/04","colectivo":"alumnos","etapa":"bachillerato","niveles":["Y12"],"codigo":"ib_auto","titulo":"Autoevaluación IB","idiomas":["en"]}') > 0,
  'encuesta nueva desde cero, en un curso que todavía no existía');
set local role postgres;
select is((select estado::text || ' ' || etapa || ' ' || array_to_string(niveles, ',') || ' ' || array_to_string(idiomas_cargados, ',') || ' ' ||
                  (select count(*) from public.bloque b where b.cuestionario_id = c.id)
           from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2003/04' and c.codigo = 'IB_AUTO'),
          'borrador bachillerato Y12 en,es 0', 'vacía, en borrador, con etapa, niveles e idiomas (el español siempre)');
set local role authenticated;
select ok(public.admin_cuestionario_copiar(pg_temp.cid('2000/01', 'FAM_T'), '2004/05', 'fam_t', 'Familias de prueba 2004/05', 'plantilla') > 0,
  'desde una plantilla, en otro curso que se crea');
set local role postgres;
select is((select titulo || ' ' || (select count(*) from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id)
           from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2004/05' and c.codigo = 'FAM_T'),
          'Familias de prueba 2004/05 ' || (select count(*) from public.pregunta_cuestionario where cuestionario_id = pg_temp.cid('2000/01', 'FAM_T')),
          'con el nombre nuevo y todas las preguntas de la plantilla');
select is((select detalle ->> 'modo' from public.registro_actividad where accion = 'cuestionario_duplicado' and fecha = now() and detalle ->> 'curso' = '2004/05'),
          'plantilla', 'el registro dice de dónde salió');
set local role authenticated;
select throws_ok(format($$ select public.admin_cuestionario_copiar(%s, '2004/05', 'FAM_T') $$, pg_temp.cid('2000/01', 'FAM_T')),
  'P0001', null, 'no se repite el código en un curso');

-- Estados -------------------------------------------------------------------------------------------------------------
set local role authenticated;
select ok('Falta el periodo de apertura y cierre' = any(public.admin_problemas_publicar(pg_temp.cid('2001/02', 'PER_T'))), 'sin periodo no se publica');
select throws_ok(format($$ select public.admin_cuestionario_publicar(%s) $$, pg_temp.cid('2001/02', 'PER_T')), 'P0001', null, 'publicar comprueba lo que falta');
select lives_ok(format($$ select public.admin_cuestionario_guardar(%s, jsonb_build_object('abre_en', now() + interval '1 day', 'cierra_en', now() + interval '15 days')) $$,
  pg_temp.cid('2001/02', 'PER_T')), 'fijar el periodo');
select public.admin_enlaces_generar(pg_temp.cid('2001/02', 'PER_T'));
select lives_ok(format($$ select public.admin_cuestionario_publicar(%s) $$, pg_temp.cid('2001/02', 'PER_T')), 'publicar');
select throws_ok(format($$ select public.admin_bloque_guardar(%s, '{"codigo":"otro","nombre":"Otro"}') $$, pg_temp.cid('2001/02', 'PER_T')),
  'P0001', 'Una encuesta publicada o cerrada no se edita: duplícala', 'una encuesta publicada no se edita');
select lives_ok(format($$ select public.admin_cuestionario_cerrar(%s) $$, pg_temp.cid('2001/02', 'PER_T')), 'cerrar');
select throws_ok(format($$ select public.admin_cuestionario_cerrar(%s) $$, pg_temp.cid('2001/02', 'PER_T')), 'P0001', 'Solo se cierra una encuesta publicada',
  'una cerrada no se vuelve a cerrar ni se reabre');
select throws_ok(format($$ select public.admin_cuestionario_borrar(%s) $$, pg_temp.cid('2000/01', 'PAI_T')), 'P0001', null, 'una cerrada no se borra');
select lives_ok(format($$ select public.admin_cuestionario_borrar(%s) $$, pg_temp.cid('2001/02', 'PAI_T')), 'un borrador sin respuestas sí');

set local role postgres;
select ok((select array_agg(distinct accion) from public.registro_actividad where fecha = now())
          @> array['curso_duplicado', 'cuestionario_editado', 'pregunta_creada', 'pregunta_versionada', 'cuestionario_publicado', 'cuestionario_cerrado', 'cuestionario_borrado'],
          'cada acción del editor queda en el registro de actividad');

select * from finish();
rollback;
