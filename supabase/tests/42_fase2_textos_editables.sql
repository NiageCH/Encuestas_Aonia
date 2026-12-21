-- Fase 2: textos editables. Bienvenida, aviso de privacidad y texto de difusión de cada encuesta (en borrador y publicada,
-- no cerrada; se copian al duplicar), textos comunes (aviso por defecto y partes del correo de informes), lo que recibe el
-- formulario y quién puede cambiarlos.
begin;
\ir fixtures/datos_ejemplo.psql
select plan(24);

set local role postgres;
create function pg_temp.cid(p_curso text, p_codigo text) returns integer language sql as $$
  select c.id from public.cuestionario c join public.curso cu on cu.id = c.curso_id where cu.nombre = p_curso and c.codigo = p_codigo $$;
create function pg_temp.textos(p_id integer) returns privado.texto_cuestionario language sql security definer as $$
  select * from privado.texto_cuestionario where cuestionario_id = p_id $$;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

select pg_temp.como('admin', 'aal2');
select public.admin_duplicar_curso('2000/01', '2001/02');
set local role authenticated;

-- Por encuesta --------------------------------------------------------------------------------------------------------------
select is(public.admin_textos_cuestionario(pg_temp.cid('2001/02', 'PER_T')) ->> 'bienvenida', null, 'sin textos propios, la bienvenida está vacía');
select ok(public.admin_textos_cuestionario(pg_temp.cid('2001/02', 'PER_T')) ->> 'privacidad_comun' like 'Responsable: Colegio%', 'y se ve el aviso común');
select lives_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"bienvenida": "  Gracias por participar.  ", "difusion": "Responde aquí: {enlace}"}')$$,
  pg_temp.cid('2001/02', 'PER_T')), 'administración guarda la bienvenida y el texto de difusión');
select is((pg_temp.textos(pg_temp.cid('2001/02', 'PER_T'))).bienvenida, 'Gracias por participar.', 'sin espacios sobrantes');
select is((select count(*)::int from public.registro_actividad where accion = 'textos_encuesta'), 1, 'el cambio queda en el registro');
select lives_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"bienvenida": "Gracias por participar."}')$$, pg_temp.cid('2001/02', 'PER_T')),
  'guardar lo mismo no falla');
select is((select count(*)::int from public.registro_actividad where accion = 'textos_encuesta'), 1, 'ni anota nada');
select throws_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"titulo": "otro"}')$$, pg_temp.cid('2001/02', 'PER_T')), '22023', null,
  'solo los textos editables');
select throws_ok(format($$select public.admin_textos_cuestionario_guardar(%s, jsonb_build_object('bienvenida', repeat('x', 1501)))$$, pg_temp.cid('2001/02', 'PER_T')),
  '22001', null, 'con su límite de caracteres');

-- Publicar en inglés -------------------------------------------------------------------------------------------------------
reset role; set local role postgres;
update public.cuestionario set idiomas_cargados = '{es,en}' where id = pg_temp.cid('2001/02', 'PER_T');
select ok(exists (select 1 from unnest(privado.problemas_publicar(pg_temp.cid('2001/02', 'PER_T'))) x where x = 'Faltan textos en inglés en la bienvenida o el aviso de privacidad'),
  'en una encuesta en inglés, la bienvenida sin inglés no deja publicar');
update public.cuestionario set idiomas_cargados = '{es}' where id = pg_temp.cid('2001/02', 'PER_T');
select ok(not exists (select 1 from unnest(privado.problemas_publicar(pg_temp.cid('2001/02', 'PER_T'))) x where x like '%bienvenida%'),
  'en español solo, no hace falta');

-- Formulario ---------------------------------------------------------------------------------------------------------------
select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_enlaces_generar(pg_temp.cid('2001/02', 'PER_T'));
select public.admin_cuestionario_guardar(pg_temp.cid('2001/02', 'PER_T'), jsonb_build_object('abre_en', now() - interval '1 hour', 'cierra_en', now() + interval '10 days'));
select public.admin_cuestionario_publicar(pg_temp.cid('2001/02', 'PER_T'));
reset role; set local role postgres;
create temp table tok as select token from public.enlace_respuesta where cuestionario_id = pg_temp.cid('2001/02', 'PER_T') limit 1;
grant select on tok to anon;
set local role anon;
select is(public.formulario((select token from tok)) ->> 'bienvenida', 'Gracias por participar.', 'el formulario recibe la bienvenida');
select ok(public.formulario((select token from tok)) ->> 'privacidad' like 'Responsable: Colegio%', 'y el aviso común si la encuesta no tiene uno propio');
select ok(public.formulario((select token from tok)) ->> 'privacidad_en' like 'Controller:%', 'también en inglés');
select ok(not (public.formulario((select token from tok)) ? 'difusion'), 'el texto de difusión no llega al formulario');

reset role; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select lives_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"privacidad": "Aviso propio de esta encuesta."}')$$, pg_temp.cid('2001/02', 'PER_T')),
  'publicada, sus textos se pueden cambiar');
set local role anon;
select is(public.formulario((select token from tok)) ->> 'privacidad', 'Aviso propio de esta encuesta.', 'y el formulario muestra el aviso propio');

-- Duplicar y cerrada -------------------------------------------------------------------------------------------------------
reset role; select pg_temp.como('admin', 'aal2'); set local role authenticated;
select public.admin_cuestionario_duplicar(pg_temp.cid('2001/02', 'PER_T'), '2001/02', 'PER_COPIA');
select is((pg_temp.textos(pg_temp.cid('2001/02', 'PER_COPIA'))).privacidad, 'Aviso propio de esta encuesta.', 'al duplicar se copian los textos');
select throws_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"bienvenida": "x"}')$$, pg_temp.cid('2000/01', 'PER_T')), '42501', null,
  'cerrada, no se cambian');

-- Comunes ------------------------------------------------------------------------------------------------------------------
select lives_ok($$select public.admin_textos_comunes_guardar('correo_informes_firma', 'Dirección del Colegio', null)$$, 'administración cambia la firma del correo');
select throws_ok($$select public.admin_textos_comunes_guardar('privacidad', '   ', null)$$, '22023', null, 'el aviso común no puede quedar vacío');
set local role service_role;
select is(public.textos_correo_informes() ->> 'firma', 'Dirección del Colegio', 'la función de envío recibe la firma');

-- Permisos -----------------------------------------------------------------------------------------------------------------
reset role; select pg_temp.como('direccion', 'aal2'); set local role authenticated;
select throws_ok(format($$select public.admin_textos_cuestionario_guardar(%s, '{"bienvenida": "x"}')$$, pg_temp.cid('2001/02', 'PER_COPIA')), '42501', null,
  'Dirección no cambia textos');
select throws_ok($$select public.textos_correo_informes()$$, '42501', null, 'ni nadie con sesión lee los textos del correo por la vía de la función');

select * from finish();
rollback;
