-- Departamento y situación por curso: un curso nuevo usa los suyos y el curso anterior sigue dando lo mismo.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(6);

set local role postgres;
-- Desde main (migración 47), la tabla de personas no se lee con la sesión: el id se toma antes, como postgres.
select id as uno_id from public.persona_responsable where correo = 'docente.uno@ejemplo.test' \gset
create temp table antes as select public.listar_profesores('2000/01') as v from (select pg_temp.como('direccion')) x;
grant select on antes to authenticated;
insert into public.curso (nombre) values ('2001/02');
insert into public.departamento (curso_id, nombre) select id, 'Letras' from public.curso where nombre = '2001/02';
insert into public.grupo (curso_id, etapa, nivel, nombre) select id, 'pai', 'Y8', 'Y8 A' from public.curso where nombre = '2001/02';
insert into public.asignatura (curso_id, nombre) select id, 'Matemáticas' from public.curso where nombre = '2001/02';
insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
  select c.id, g.id, a.id, p.id from public.curso c join public.grupo g on g.curso_id = c.id join public.asignatura a on a.curso_id = c.id
  join public.persona_responsable p on p.correo = 'docente.uno@ejemplo.test' where c.nombre = '2001/02';
insert into public.docente_curso (curso_id, docente_id, departamento_id, situacion)
  select c.id, p.id, d.id, 'baja' from public.curso c join public.departamento d on d.curso_id = c.id
  join public.persona_responsable p on p.correo = 'docente.uno@ejemplo.test' where c.nombre = '2001/02';

select pg_temp.como('direccion'); set local role authenticated;
create temp table nuevo as select e from jsonb_array_elements(public.listar_profesores('2001/02')) e where e ->> 'apellidos' = 'Uno';
select is((select e ->> 'departamento' from nuevo), 'Letras', 'en el curso nuevo, el departamento de ese curso');
select is((select e ->> 'situacion' from nuevo), 'baja', 'y su situación en ese curso');
select is((select e ->> 'departamento' from jsonb_array_elements(public.listar_profesores('2000/01')) e where e ->> 'apellidos' = 'Uno'), 'Ciencias',
  'en el curso anterior, el de siempre (el de la ficha, que es de ese curso)');
select is(public.listar_profesores('2000/01'), (select v from antes), 'la lista de profesores del curso anterior no cambia en nada');
select is((public.resultados_profesor('2001/02', :uno_id) -> 'docente' ->> 'situacion'), 'baja',
  'el informe del profesor muestra la situación del curso');
select is((public.resultados_profesor('2000/01', :uno_id) -> 'docente' ->> 'situacion'), 'alta',
  'y en el curso anterior, la de siempre');

select * from finish();
rollback;
