-- Fase 3: evolución entre cursos. Cada curso lleva el mismo criterio de anonimato que su vista (mínimo de 5 con
-- supresión complementaria para la coordinación; «menos de 5» para Dirección), solo cursos con la encuesta cerrada,
-- los cambios de escala se enseñan con la marca y la evolución no se pide nunca sin sesión.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(15);

set local role postgres;
-- 1999/00 (anterior): familias con la recomendación de 0 a 10 (otra pregunta, enlazada como cambio de escala).
-- Infantil 6 · Primaria 3 · PAI 7. 2002/03: encuesta de familias todavía abierta (no debe salir nunca).
do $$
declare v_c smallint; v_q integer; v_b integer; v_b2 integer; q_e integer; r bigint; g record; s integer;
  q_amb integer := (select id from public.pregunta where codigo_diccionario = 'centro_ambiente');
  q_frec integer := (select id from public.pregunta where codigo_diccionario = 'rec_familias');
begin
  insert into public.pregunta (codigo_diccionario, texto_es, tipo, escala_min, escala_max)
    values ('rec_familias_e0_10', 'Recomendaría el colegio', 'recomendacion', 0, 10) returning id into q_e;
  update public.pregunta set anterior_id = q_e, cambio_respecto_anterior = 'escala' where id = q_frec;
  insert into public.curso (nombre) values ('1999/00') returning id into v_c;
  insert into public.cuestionario (curso_id, colectivo, codigo, titulo) values (v_c, 'familias', 'FAM_T', 'Familias 1999') returning id into v_q;
  insert into public.bloque (cuestionario_id, codigo, nombre, orden) values (v_q, 'centro', 'Centro', 1) returning id into v_b;
  insert into public.bloque (cuestionario_id, codigo, nombre, orden, entra_en_media) values (v_q, 'recomendacion', 'Recomendación', 2, false) returning id into v_b2;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden) values (v_q, q_amb, v_b, 1), (v_q, q_e, v_b2, 1);
  for g in select * from (values ('infantil', 6), ('primaria', 3), ('pai', 7)) t(etapa, tam) loop
    for s in 1 .. g.tam loop
      insert into privado.respuesta (cuestionario_id) values (v_q) returning id into r;
      insert into privado.respuesta_etapa values (r, g.etapa);
      insert into privado.respuesta_item (respuesta_id, pregunta_id, valor, ns_nc) values (r, q_amb, 1 + (s % 6), false), (r, q_e, s % 11, false);
    end loop;
  end loop;
  insert into public.curso (nombre) values ('2002/03') returning id into v_c;
  insert into public.cuestionario (curso_id, colectivo, codigo, titulo, estado) values (v_c, 'familias', 'FAM_T', 'Familias abierta', 'publicada') returning id into v_q;
  insert into public.bloque (cuestionario_id, codigo, nombre, orden) values (v_q, 'centro', 'Centro', 1) returning id into v_b;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden) values (v_q, q_amb, v_b, 1);
  for s in 1 .. 8 loop
    insert into privado.respuesta (cuestionario_id) values (v_q) returning id into r;
    insert into privado.respuesta_etapa values (r, 'primaria');
    insert into privado.respuesta_item (respuesta_id, pregunta_id, valor, ns_nc) values (r, q_amb, 6, false);
  end loop;
end $$;

create function pg_temp.ev(p_f text, p_m text, p_d text[] default '{}') returns jsonb language sql as $$
  select public.evolucion(p_f::jsonb, p_m::jsonb, p_d) $$;
create function pg_temp.del(p_ev jsonb, p_curso text) returns jsonb language sql as $$
  select x from jsonb_array_elements(p_ev -> 'serie') x where x ->> 'curso' = p_curso $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Dirección
select pg_temp.como('direccion');
set local role authenticated;
select is((select jsonb_agg(x ->> 'curso') from jsonb_array_elements(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}') -> 'serie') x
            where x ->> 'curso' < '2003'),   -- la base local puede tener además los cursos reales
  '["1999/00", "2000/01"]'::jsonb, 'solo los cursos con la encuesta cerrada, en orden (la abierta de 2002/03 no sale)');
select is(pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"rec_familias"}'), '1999/00') ->> 'pregunta',
  'rec_familias_e0_10', 'con otra escala, el curso anterior sale con la pregunta de su escala');
select is(pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"rec_familias"}'), '1999/00') -> 'escala',
  '[0, 10]'::jsonb, 'y con su escala');
select is(pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"rec_familias"}'), '1999/00') ->> 'cambio_escala',
  'true', 'marcada como cambio de escala');
select ok(not pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"rec_familias"}'), '2000/01') ? 'cambio_escala',
  'el curso con la escala actual, sin marca');
select is((select (p -> 'menos_de_5')::boolean from jsonb_array_elements(pg_temp.del(
    pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}', '{etapa}'), '1999/00') -> 'partes') p
    where p -> 'clave' ->> 'etapa' = 'primaria'), true, 'Dirección: Primaria 1999/00 (3 familias) visible con la marca «menos de 5»');
select is((select jsonb_build_object('total', x -> 'total', 'partes', x -> 'partes')
            from pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}', '{etapa}'), '2000/01') x),
  (select jsonb_build_object('total', r -> 'total', 'partes', r -> 'partes')
   from public.resultados('{"colectivo":"familias","curso":"2000/01"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}', '{etapa}') r),
  'cada curso es exactamente el resultado de la vista de ese curso');
select is(pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"recomendacion"}'), '1999/00') -> 'escalas',
  '[[0, 10]]'::jsonb, 'recomendación: cada curso dice la escala de sus preguntas, para avisar si cambió');
select throws_ok($$select pg_temp.ev('{"colectivo":"familias","curso":"2000/01"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}')$$,
  '22023', null, 'la evolución no lleva filtro de curso');

-- Coordinación de Primaria: solo las familias de su etapa, con el mínimo de 5
reset role; set local role postgres;
select pg_temp.como('coord_primaria');
set local role authenticated;
select is((pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}'), '1999/00') -> 'total' ->> 'suprimido'),
  'true', 'coordinación: Primaria 1999/00 (3 familias) suprimida');
select ok(pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}'), '1999/00') -> 'total' -> 'media' is null
  or pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}'), '1999/00') -> 'total' -> 'media' = 'null',
  'sin media en la celda suprimida');
select is((pg_temp.del(pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}'), '2000/01') -> 'total' ->> 'n')::int,
  11, 'coordinación: Primaria 2000/01 (11 familias) visible');
select throws_ok($$select pg_temp.ev('{"colectivo":"familias","etapa":"pai"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}')$$,
  '42501', null, 'coordinación: no puede pedir la evolución de otra etapa');

-- Sin sesión o con perfil inactivo
reset role; set local role postgres;
select pg_temp.como('inactivo');
set local role authenticated;
select throws_ok($$select pg_temp.ev('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}')$$,
  '42501', null, 'perfil inactivo: sin acceso');
reset role; set local role postgres;
set local request.jwt.claims = '';
set local role anon;
select throws_ok($$select public.evolucion('{"colectivo":"familias"}', '{"tipo":"pregunta","codigo":"centro_ambiente"}', '{}')$$,
  '42501', null, 'sin sesión: sin acceso');

select * from finish();
rollback;
