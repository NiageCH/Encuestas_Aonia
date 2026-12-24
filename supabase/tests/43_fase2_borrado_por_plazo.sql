-- Fase 2: borrado automático por plazos. Aviso 30 días antes de borrar las respuestas de un curso vencido, sin borrar nada
-- si se amplía el plazo, borrado de respuestas, abiertas y enlaces de informe (queda la estructura), registro de descargas
-- por plazo y solo por esa vía, y plazos configurables solo por administración.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(23);

set local role postgres;
delete from privado.aviso_admin;
create function pg_temp.respuestas() returns int language sql security definer as $$
  select count(*)::int from privado.respuesta r join public.cuestionario c on c.id = r.cuestionario_id
  join public.curso cu on cu.id = c.curso_id where cu.nombre = '2000/01' $$;
grant execute on all functions in schema pg_temp to authenticated;

select ok(pg_temp.respuestas() > 0, 'el curso 2000/01 del ejemplo tiene respuestas');
select ok((select vencido from privado.cursos_con_respuestas() where curso = '2000/01'), 'y ha pasado el plazo de 5 cursos');
select is((select se_borra from privado.cursos_con_respuestas() where curso = '2000/01'), '2005-09-01'::date, 'desde el 1 de septiembre del quinto curso');

-- Aviso antes de borrar (con el histórico cargado, sus cursos vencidos también se avisan: aquí solo se mira 2000/01) ------------------------------------------------------------------------------------------------------
select ok((select r -> 'avisados' ? '2000/01' and r -> 'borrados' = '[]'::jsonb from (select privado.borrar_por_plazo() r) s), 'la primera vez solo avisa');
select ok(pg_temp.respuestas() > 0, 'sin borrar nada');
select is((select detalle ->> 'fecha_borrado' from privado.aviso_admin where clave = 'borrado_proximo:2000/01'), (current_date + 30)::text,
  'el aviso dice cuándo se borrará');
select is(privado.borrar_por_plazo(), '{"descargas": 0, "avisados": [], "borrados": []}'::jsonb, 'al día siguiente, nada nuevo');

-- Ampliar el plazo lo para --------------------------------------------------------------------------------------------------
update privado.ajuste set valor = '30' where clave = 'plazo_respuestas_cursos';
update privado.aviso_admin set creado = now() - interval '40 days' where clave = 'borrado_proximo:2000/01';
select is(privado.borrar_por_plazo() -> 'borrados', '[]'::jsonb, 'si se amplía el plazo, no se borra');
select ok(not exists (select 1 from privado.aviso_admin where clave = 'borrado_proximo:2000/01'), 'y el aviso se quita');
update privado.ajuste set valor = '5' where clave = 'plazo_respuestas_cursos';
select ok((select r -> 'avisados' ? '2000/01' and r -> 'borrados' = '[]'::jsonb from (select privado.borrar_por_plazo() r) s), 'si vuelve a vencer, se avisa de nuevo con 30 días');
select ok(pg_temp.respuestas() > 0, 'y sigue sin borrarse');

-- Borrado a los 30 días -----------------------------------------------------------------------------------------------------
update privado.aviso_admin set creado = now() - interval '31 days' where clave = 'borrado_proximo:2000/01';
select is(privado.borrar_por_plazo() -> 'borrados', '["2000/01"]'::jsonb, 'a los 30 días del aviso, se borra');
select is(pg_temp.respuestas(), 0, 'sin respuestas del curso');
select ok(exists (select 1 from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = '2000/01'),
  'la estructura del curso se queda');
select ok(exists (select 1 from privado.aviso_admin where clave = 'borrado_hecho:2000/01'), 'administración recibe el aviso de que se ha borrado');
select is((select (detalle ->> 'respuestas')::int > 0 from public.registro_actividad where accion = 'borrado_plazo' and detalle ->> 'curso' = '2000/01'), true,
  'y queda en el registro con cuántas respuestas');

-- Registro de descargas --------------------------------------------------------------------------------------------------------
insert into public.registro_actividad (usuario_id, accion, detalle, fecha) values
  (null, 'descarga', '{"codigo": "VIEJO-1"}', now() - interval '3 years'),
  (null, 'descarga', '{"codigo": "NUEVO-1"}', now() - interval '1 year');
select throws_ok($$delete from public.registro_actividad where detalle ->> 'codigo' = 'VIEJO-1'$$, '42501', null,
  'el registro de descargas sigue sin poder borrarse a mano');
select is((privado.borrar_por_plazo() ->> 'descargas')::int, 1, 'por plazo, solo las de más de 2 años');
select ok(exists (select 1 from public.registro_actividad where detalle ->> 'codigo' = 'NUEVO-1'), 'la reciente se queda');

-- Plazos configurables -----------------------------------------------------------------------------------------------------
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok($$select public.admin_plazos_guardar(6, 3)$$, 'administración cambia los plazos');
select throws_ok($$select public.admin_plazos_guardar(0, 2)$$, '22023', null, 'de 1 a 10 cursos');
select is((public.admin_plazos() ->> 'respuestas_cursos')::int, 6, 'la pestaña muestra el plazo');
reset role; select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok($$select public.admin_plazos_guardar(5, 2)$$, '42501', null, 'Dirección no cambia los plazos');

select * from finish();
rollback;
