-- Selector de curso: cursos con alguna encuesta de satisfacción cerrada que ve cada perfil, con las cerradas y las abiertas.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(10);

set local role postgres;
insert into public.curso (nombre) values ('2001/02'), ('2002/03'), ('2003/04'), ('2004/05');
insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, estado, tipo, abre_en, cierra_en)
select cu.id, x.colectivo, x.etapa, x.codigo, x.codigo, x.estado::public.estado_cuestionario, x.tipo, x.abre::timestamptz, x.cierra::timestamptz
from (values ('2001/02', 'alumnos', 'pai', 'PAI_N', 'cerrada', 'satisfaccion', null, null),
             ('2001/02', 'alumnos', 'primaria', 'PRI_N', 'publicada', 'satisfaccion', '2001-09-01', '2999-01-01'),
             ('2002/03', 'familias', null, 'FAM_N', 'borrador', 'satisfaccion', null, null),
             ('2003/04', 'alumnos', 'pai', 'OTRA_N', 'cerrada', 'otra', null, null),
             ('2004/05', 'personal', null, 'PER_V', 'publicada', 'satisfaccion', '2004-09-01', '2005-01-01')) as x(curso, colectivo, etapa, codigo, estado, tipo, abre, cierra)
join public.curso cu on cu.nombre = x.curso;
-- Solo los cursos de prueba (la base local puede tener también los reales).
create function pg_temp.cursos() returns text language sql as $$
  select string_agg(e ->> 'curso', ', ') from jsonb_array_elements(public.cursos_con_resultados()) e where e ->> 'curso' < '2010' $$;
grant execute on function pg_temp.cursos() to authenticated;

select pg_temp.como('direccion'); set local role authenticated;
select is(pg_temp.cursos(),
  '2000/01, 2001/02, 2004/05', 'dirección: los cursos con alguna encuesta de satisfacción cerrada, del más antiguo al más reciente');
select is((select e from jsonb_array_elements(public.cursos_con_resultados()) e where e ->> 'curso' = '2001/02'),
  '{"curso": "2001/02", "cerradas": 1, "abiertas": 1, "campana": false}'::jsonb, 'con las cerradas y las que siguen abiertas');
select ok(not exists (select 1 from jsonb_array_elements(public.cursos_con_resultados()) e where e ->> 'curso' in ('2002/03', '2003/04')),
  'no aparece un curso solo con borradores ni uno con solo «otras encuestas» cerradas');
set local role postgres;
select is((select estado::text from public.cuestionario where codigo = 'PER_V'), 'cerrada', 'una encuesta con el plazo vencido se cierra al pedir la lista');

insert into public.enlace_respuesta (cuestionario_id, token) select id, 'token-de-prueba-0123456789abcdef' from public.cuestionario where codigo = 'PAI_N';
select pg_temp.como('direccion'); set local role authenticated;
select is((select (e ->> 'campana')::boolean from jsonb_array_elements(public.cursos_con_resultados()) e where e ->> 'curso' = '2001/02'), true,
  'un curso con enlaces de respuesta tuvo su campaña en la plataforma (hay página «Campaña»)');
set local role postgres;
select pg_temp.como('coord_pai'); set local role authenticated;
select is(pg_temp.cursos(),
  '2000/01, 2001/02', 'la coordinación de PAI ve el curso con su etapa cerrada');
set local role postgres; select pg_temp.como('coord_primaria'); set local role authenticated;
select is(pg_temp.cursos(),
  '2000/01', 'la de Primaria no ve 2001/02 (su encuesta sigue abierta) ni el curso con solo personal');
select is((select (e ->> 'abiertas')::int from jsonb_array_elements(public.cursos_con_resultados()) e where e ->> 'curso' = '2000/01'), 0,
  'y solo cuenta las encuestas que ve');

set local role postgres; select pg_temp.como('admin', 'aal1'); set local role authenticated;
select throws_ok($$ select public.cursos_con_resultados() $$, '42501', 'Doble factor obligatorio para las cuentas de administración',
  'un administrador sin doble factor recibe un error');
set local role anon;
select throws_ok($$ select public.cursos_con_resultados() $$, '42501', null, 'anon no puede llamarla');

select * from finish();
rollback;
