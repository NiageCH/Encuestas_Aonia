-- Fase 2, pasos 4 a 7 (docs/FASE2_ESPECIFICACION.md §5 a §7): enlaces por grupo o colectivo (nunca por persona),
-- publicación, estructura del formulario para quien responde sin sesión, recepción de respuestas con las
-- protecciones contra envíos automáticos (sin servicios externos y sin IP) y seguimiento de la participación.
--
-- Nada de lo que llega identifica a la persona: ni IP, ni fecha u hora de la respuesta, ni identificadores. Los
-- contadores de abuso y de seguimiento son agregados por enlace y no están unidos a ninguna respuesta.

-- Niveles de cada cuestionario de alumnos ------------------------------------------------------------------------
-- Varios cuestionarios comparten etapa (en PAI hay tres): los niveles dicen qué grupos reciben enlace.
alter table public.cuestionario add column niveles text[];

create or replace function privado.duplicar(p_origen integer, p_curso smallint, p_codigo text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_nuevo integer;
begin
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, estado, origen_id,
                                   dispositivo_compartido, asignaturas_matriz, niveles)
    select p_curso, c.colectivo, c.etapa, p_codigo, c.titulo, c.titulo_en, c.idiomas_cargados, 'borrador', c.id, c.dispositivo_compartido,
           c.asignaturas_matriz,
           -- Los niveles del original o, si no los tiene, los de los grupos que le respondieron.
           coalesce(c.niveles, (select array_agg(distinct g.nivel order by g.nivel) from privado.respuesta r join public.grupo g on g.id = r.grupo_id
                                where r.cuestionario_id = c.id))
    from public.cuestionario c where c.id = p_origen
    returning id into v_nuevo;
  insert into public.bloque (cuestionario_id, codigo, nombre, nombre_en, orden, entra_en_media)
    select v_nuevo, codigo, nombre, nombre_en, orden, entra_en_media from public.bloque where cuestionario_id = p_origen;
  insert into public.pregunta_cuestionario (cuestionario_id, pregunta_id, bloque_id, orden, por_asignatura, por_departamento, version, condicion)
    select v_nuevo, pc.pregunta_id, nb.id, pc.orden, pc.por_asignatura, pc.por_departamento, p.version_actual, pc.condicion
    from public.pregunta_cuestionario pc
    join public.bloque ob on ob.id = pc.bloque_id
    join public.bloque nb on nb.cuestionario_id = v_nuevo and nb.codigo = ob.codigo
    join public.pregunta p on p.id = pc.pregunta_id
    where pc.cuestionario_id = p_origen;
  return v_nuevo;
end $$;

-- Borradores ya duplicados antes de esta migración.
update public.cuestionario n set niveles = (
  select array_agg(distinct g.nivel order by g.nivel) from privado.respuesta r join public.grupo g on g.id = r.grupo_id
  where r.cuestionario_id = n.origen_id)
where n.estado = 'borrador' and n.colectivo = 'alumnos' and n.niveles is null and n.origen_id is not null;

-- Ajustes y secreto del servidor -----------------------------------------------------------------------------------

create table privado.ajuste (clave text primary key, valor text not null);
insert into privado.ajuste values
  ('dificultad_reto', '14'),            -- bits a cero de la prueba de trabajo (unos segundos en un móvil)
  ('segundos_por_respuesta', '0.5'),    -- tiempo mínimo: segundos por valoración contestada
  ('envios_por_minuto', '20'),          -- por enlace
  ('horas_validez_reto', '6');
-- Secreto para firmar los retos. Nunca sale de la base de datos.
insert into privado.ajuste values ('secreto_reto', encode(extensions.gen_random_bytes(32), 'hex'));
alter table privado.ajuste enable row level security;

create function privado.ajuste(p_clave text) returns text
language sql stable security definer set search_path = '' as $$ select valor from privado.ajuste where clave = p_clave $$;

-- Enlaces ---------------------------------------------------------------------------------------------------------

create table public.enlace_respuesta (
  id              integer generated always as identity primary key,
  cuestionario_id integer not null references public.cuestionario (id) on delete cascade,
  token           text not null unique check (length(token) >= 22),
  grupo_id        integer references public.grupo (id),
  etapa           text references public.etapa (codigo),
  tope            integer check (tope > 0),
  recibidas       integer not null default 0,
  activo          boolean not null default true,
  check (grupo_id is null or etapa is null),
  unique nulls not distinct (cuestionario_id, grupo_id, etapa)
);
alter table public.enlace_respuesta enable row level security;
revoke all on public.enlace_respuesta from anon;
revoke insert, update, delete, truncate on public.enlace_respuesta from authenticated;
-- Sin políticas: solo se lee por RPC.

-- Contador por enlace y minuto para frenar ráfagas. Sin nada de la persona; las filas se borran a los pocos minutos.
create table privado.envio_control (
  enlace_id integer not null references public.enlace_respuesta (id) on delete cascade,
  periodo   text not null check (periodo = 'minuto'),
  inicio    timestamptz not null,
  n         integer not null default 0,
  primary key (enlace_id, periodo, inicio)
);
-- Retos ya usados (huella del reto, no de la persona), para que una prueba de trabajo resuelta no sirva dos veces.
-- La caducidad se guarda redondeada al día: no queda la hora de ningún envío.
create table privado.reto_usado (huella text primary key, caduca date not null);
-- Respuestas por día de cada cuestionario, para el seguimiento: solo el total del cuestionario, nunca por grupo.
create table privado.envio_dia (
  cuestionario_id integer not null references public.cuestionario (id) on delete cascade,
  dia             date not null,
  n               integer not null default 0,
  primary key (cuestionario_id, dia)
);
alter table privado.envio_dia enable row level security;
alter table privado.envio_control enable row level security;
alter table privado.reto_usado enable row level security;

create function privado.token() returns text language sql volatile set search_path = '' as $$
  select translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_')
$$;

/** Genera los enlaces que falten: uno por grupo (alumnos, según los niveles del cuestionario) o uno único
 *  (familias y personal). Los existentes no se tocan. */
create function public.admin_enlaces_generar(p_cuestionario integer) returns integer
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; v_n integer := 0;
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_cuestionario;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v.estado = 'cerrada' then raise exception 'Una encuesta cerrada no tiene enlaces nuevos' using errcode = 'P0001'; end if;
  if v.colectivo = 'alumnos' then
    if not exists (select 1 from public.grupo g where g.curso_id = v.curso_id and g.etapa = v.etapa
                   and (v.niveles is null or g.nivel = any(v.niveles))) then
      raise exception 'No hay grupos de este curso y etapa: carga primero los grupos del curso' using errcode = 'P0001';
    end if;
    insert into public.enlace_respuesta (cuestionario_id, token, grupo_id)
      select v.id, privado.token(), g.id from public.grupo g
      where g.curso_id = v.curso_id and g.etapa = v.etapa and (v.niveles is null or g.nivel = any(v.niveles))
        and not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = v.id and e.grupo_id = g.id)
      order by g.nombre;
    get diagnostics v_n = row_count;
  elsif not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = v.id) then
    insert into public.enlace_respuesta (cuestionario_id, token) values (v.id, privado.token());
    v_n := 1;
  end if;
  perform privado.registrar('enlaces_generados', jsonb_build_object('id', v.id, 'codigo', v.codigo, 'nuevos', v_n));
  return v_n;
end $$;

create function public.admin_enlaces(p_cuestionario integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'token', e.token, 'grupo', g.nombre, 'etapa', e.etapa, 'tope', e.tope,
                                        'recibidas', e.recibidas, 'activo', e.activo) order by g.nombre nulls first, e.id)
    from public.enlace_respuesta e left join public.grupo g on g.id = e.grupo_id
    where e.cuestionario_id = p_cuestionario), '[]');
end $$;

/** Tope de respuestas y activación de un enlace. Retirar un enlace queda en el registro. */
create function public.admin_enlace_guardar(p_enlace integer, p_tope integer, p_activo boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.enlace_respuesta;
begin
  perform privado.exigir_admin();
  select * into e from public.enlace_respuesta where id = p_enlace;
  if not found then raise exception 'El enlace no existe' using errcode = 'P0002'; end if;
  if p_tope is not null and p_tope < 1 then raise exception 'El tope debe ser mayor que cero' using errcode = '22023'; end if;
  update public.enlace_respuesta set tope = p_tope, activo = coalesce(p_activo, activo) where id = p_enlace;
  if e.activo and p_activo is false then
    perform privado.registrar('enlace_retirado', jsonb_build_object('cuestionario', e.cuestionario_id,
      'grupo', (select nombre from public.grupo where id = e.grupo_id)));
  end if;
end $$;

-- Publicación: además de lo anterior, al menos un enlace activo ------------------------------------------------------

create or replace function privado.problemas_publicar(p_id integer) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; v_p jsonb; r text[] := '{}';
begin
  select * into v from public.cuestionario where id = p_id;
  if v.estado <> 'borrador' then r := array_append(r, 'Solo se publica un borrador'); end if;
  if v.abre_en is null or v.cierra_en is null then r := array_append(r, 'Falta el periodo de apertura y cierre');
  elsif v.cierra_en <= now() then r := array_append(r, 'La fecha de cierre ya ha pasado'); end if;
  if not exists (select 1 from public.pregunta_cuestionario where cuestionario_id = p_id) then r := array_append(r, 'No tiene preguntas'); end if;
  if exists (select 1 from public.bloque b where b.cuestionario_id = p_id
             and not exists (select 1 from public.pregunta_cuestionario pc where pc.bloque_id = b.id)) then
    r := array_append(r, 'Hay bloques sin preguntas');
  end if;
  v_p := privado.paridad(p_id);
  if 'en' = any(v.idiomas_cargados) and (v_p ->> 'en')::int < (v_p ->> 'total')::int then
    r := array_append(r, format('Faltan textos en inglés (%s de %s)', v_p ->> 'en', v_p ->> 'total'));
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
             where pc.cuestionario_id = p_id and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6)
               and v.colectivo <> 'alumnos') then
    r := array_append(r, 'Hay escalas distintas de 1 a 6');
  end if;
  if not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.activo) then
    r := array_append(r, 'No tiene enlaces: genéralos antes de publicar');
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = p_id and pc.por_asignatura)
     and exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.grupo_id is not null
                 and not exists (select 1 from public.asignacion_docente ad where ad.grupo_id = e.grupo_id)) then
    r := array_append(r, 'Hay grupos sin asignación docente: las preguntas por asignatura no tendrían asignaturas');
  end if;
  return r;
end $$;

-- Cierre automático al pasar la fecha (lo comprueban el formulario, el envío y los listados) ---------------------------

create function privado.cerrar_vencidos() returns void
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  for c in update public.cuestionario set estado = 'cerrada'
           where estado = 'publicada' and cierra_en <= now() returning id, codigo loop
    perform privado.al_cerrar(c.id);
    insert into public.registro_actividad (usuario_id, accion, detalle)
      values (null, 'cuestionario_cerrado', jsonb_build_object('id', c.id, 'codigo', c.codigo, 'modo', 'automatico',
              'respuestas', (select count(*) from privado.respuesta where cuestionario_id = c.id)));
  end loop;
end $$;

/** Al cerrar: las respuestas del cuestionario se reescriben en orden aleatorio, en una sola transacción, para que ni el
 *  orden físico de las filas ni la transacción que escribió cada una conserven el orden de llegada; después, las
 *  respuestas incompletas (alguna pregunta sin contestar). */
create function privado.al_cerrar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v_total integer;
begin
  drop table if exists pg_temp.r_cierre, pg_temp.i_cierre, pg_temp.o_cierre, pg_temp.d_cierre, pg_temp.e_cierre, pg_temp.t_cierre;
  create temp table r_cierre on commit drop as select * from privado.respuesta where cuestionario_id = p_id;
  create temp table i_cierre on commit drop as select i.* from privado.respuesta_item i join r_cierre r on r.id = i.respuesta_id;
  create temp table o_cierre on commit drop as select o.* from privado.respuesta_opcion o join r_cierre r on r.id = o.respuesta_id;
  create temp table d_cierre on commit drop as select d.* from privado.respuesta_docente d join r_cierre r on r.id = d.respuesta_id;
  create temp table e_cierre on commit drop as select e.* from privado.respuesta_etapa e join r_cierre r on r.id = e.respuesta_id;
  create temp table t_cierre on commit drop as select t.* from privado.respuesta_tramo t join r_cierre r on r.id = t.respuesta_id;
  delete from privado.respuesta where cuestionario_id = p_id;
  insert into privado.respuesta select * from r_cierre order by random();
  insert into privado.respuesta_item select * from i_cierre order by random();
  insert into privado.respuesta_opcion select * from o_cierre order by random();
  insert into privado.respuesta_docente select * from d_cierre order by random();
  insert into privado.respuesta_etapa select * from e_cierre order by random();
  insert into privado.respuesta_tramo select * from t_cierre order by random();

  -- Preguntas sin asignatura que debía ver todo el mundo (sin condición).
  select count(*) into v_total from public.pregunta_cuestionario pc
  where pc.cuestionario_id = p_id and not pc.por_asignatura and not pc.por_departamento and pc.condicion is null;
  update public.cuestionario set respuestas_incompletas = (
    select count(*) from privado.respuesta r where r.cuestionario_id = p_id and (
      select count(distinct i.pregunta_id) from privado.respuesta_item i join public.pregunta_cuestionario pc
        on pc.cuestionario_id = p_id and pc.pregunta_id = i.pregunta_id and not pc.por_asignatura and not pc.por_departamento and pc.condicion is null
      where i.respuesta_id = r.id)
      + (select count(distinct o.pregunta_id) from privado.respuesta_opcion o join public.pregunta_cuestionario pc
           on pc.cuestionario_id = p_id and pc.pregunta_id = o.pregunta_id and pc.condicion is null
         where o.respuesta_id = r.id) < v_total)
  where id = p_id;
end $$;

create or replace function public.admin_cuestionario_cerrar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_id for update;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v.estado <> 'publicada' then raise exception 'Solo se cierra una encuesta publicada' using errcode = 'P0001'; end if;
  update public.cuestionario set estado = 'cerrada' where id = p_id;
  perform privado.al_cerrar(p_id);
  perform privado.registrar('cuestionario_cerrado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'modo', 'manual',
                                                                       'respuestas', (select count(*) from privado.respuesta where cuestionario_id = p_id)));
end $$;

/** Ampliar el plazo de una encuesta publicada (lo único que se cambia tras publicar). */
create function public.admin_cuestionario_ampliar(p_id integer, p_cierra_en timestamptz) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_id for update;
  if not found or v.estado <> 'publicada' then raise exception 'Solo se amplía una encuesta publicada' using errcode = 'P0001'; end if;
  if p_cierra_en <= greatest(v.cierra_en, now()) then raise exception 'La nueva fecha debe ser posterior a la actual' using errcode = '22023'; end if;
  update public.cuestionario set cierra_en = p_cierra_en where id = p_id;
  perform privado.registrar('cuestionario_plazo_ampliado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'antes', v.cierra_en, 'despues', p_cierra_en));
end $$;

-- Retos (prueba de trabajo firmada) ------------------------------------------------------------------------------------

create function privado.firma_reto(p_t bigint, p_a text) returns text
language sql stable security definer set search_path = '' as $$
  select encode(extensions.hmac(p_t::text || ':' || p_a, privado.ajuste('secreto_reto'), 'sha256'), 'hex')
$$;

create function privado.emitir_reto(p_t bigint default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_t bigint := coalesce(p_t, extract(epoch from now())::bigint); v_a text := encode(extensions.gen_random_bytes(12), 'hex');
begin
  return jsonb_build_object('t', v_t, 'a', v_a, 'f', privado.firma_reto(v_t, v_a), 'd', privado.ajuste('dificultad_reto')::int);
end $$;

/** Bits a cero al principio de un resumen hexadecimal. */
create function privado.ceros_iniciales(p_hex text) returns integer
language plpgsql immutable as $$
declare n integer := 0; c integer; i integer;
begin
  for i in 1..length(p_hex) loop
    c := ('x' || substr(p_hex, i, 1))::bit(4)::integer;
    if c = 0 then n := n + 4;
    else return n + (case when c >= 8 then 0 when c >= 4 then 1 when c >= 2 then 2 else 3 end); end if;
  end loop;
  return n;
end $$;

-- Formulario: lo que ve quien responde (sin sesión) --------------------------------------------------------------------

/** Estructura del cuestionario de un enlace, sin ningún dato de resultados. Si el enlace no sirve, solo el motivo. */
create function public.formulario(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.enlace_respuesta; c public.cuestionario; g public.grupo;
begin
  perform privado.cerrar_vencidos();
  select * into e from public.enlace_respuesta where token = p_token;
  if not found or not e.activo then return jsonb_build_object('estado', 'no_existe'); end if;
  select * into c from public.cuestionario where id = e.cuestionario_id;
  if c.estado = 'borrador' then return jsonb_build_object('estado', 'no_existe'); end if;
  if c.estado = 'cerrada' or c.cierra_en <= now() then return jsonb_build_object('estado', 'cerrada', 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  if c.abre_en > now() then return jsonb_build_object('estado', 'no_abierta', 'abre_en', c.abre_en, 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  if e.tope is not null and e.recibidas >= e.tope then return jsonb_build_object('estado', 'completo', 'titulo', c.titulo, 'titulo_en', c.titulo_en); end if;
  select * into g from public.grupo where id = e.grupo_id;
  return jsonb_build_object(
    'estado', 'abierta', 'colectivo', c.colectivo, 'titulo', c.titulo, 'titulo_en', c.titulo_en, 'idiomas', c.idiomas_cargados,
    'grupo', g.nombre, 'dispositivo_compartido', c.dispositivo_compartido, 'cierra_en', c.cierra_en,
    'reto', privado.emitir_reto(),
    'bloques', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', b.codigo, 'nombre', b.nombre, 'nombre_en', b.nombre_en,
        'preguntas', (select jsonb_agg(jsonb_build_object(
            'codigo', p.codigo_diccionario, 'texto', coalesce(v.texto_es, p.texto_es), 'texto_en', coalesce(v.texto_en, p.texto_en),
            'tipo', p.tipo, 'min', p.escala_min, 'max', p.escala_max, 'por_asignatura', pc.por_asignatura,
            'por_departamento', pc.por_departamento, 'condicion', pc.condicion,
            'opciones', (select jsonb_agg(jsonb_build_object('codigo', o.codigo, 'texto', o.texto_es, 'texto_en', o.texto_en) order by o.id)
                         from public.opcion o where o.pregunta_id = p.id)) order by pc.orden, p.id)
          from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
          left join public.pregunta_version v on v.pregunta_id = p.id and v.version = pc.version
          where pc.bloque_id = b.id)) order by b.orden, b.id)
      from public.bloque b where b.cuestionario_id = c.id
        and exists (select 1 from public.pregunta_cuestionario pc where pc.bloque_id = b.id)), '[]'),
    -- Asignaturas del grupo y, solo si hay varios docentes en una, la lista para elegir (sustituye al nombre escrito).
    'asignaturas', case when g.id is null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('nombre', x.nombre, 'docentes', x.docentes) order by x.nombre) from (
        select a.nombre,
               case when count(distinct ad.docente_id) > 1 then jsonb_agg(distinct jsonb_build_object('id', d.id, 'nombre', d.nombre || ' ' || d.apellidos)) end as docentes
        from public.asignacion_docente ad join public.asignatura a on a.id = ad.asignatura_id join public.persona_responsable d on d.id = ad.docente_id
        where ad.grupo_id = g.id and (c.asignaturas_matriz is null or a.nombre = any(c.asignaturas_matriz))
        group by a.nombre) x), '[]') end,
    'departamentos', case when exists (select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id and pc.por_departamento)
                          then (select jsonb_agg(d.nombre order by d.nombre) from public.departamento d where d.curso_id = c.curso_id) else '[]'::jsonb end,
    'etapas', case when c.colectivo = 'familias' then (select jsonb_agg(codigo) from public.etapa) else '[]'::jsonb end);
end $$;
revoke execute on function public.formulario(text) from public;
grant execute on function public.formulario(text) to anon, authenticated;

-- Recepción de una respuesta (solo la Edge Function, con la clave de servicio) -----------------------------------------

/** Valida y guarda una respuesta completa en una sola transacción, o no guarda nada. Devuelve solo «recibida»;
 *  los rechazos dan un mensaje genérico salvo los que la persona puede corregir. Formato en docs/FASE2_ESPECIFICACION.md §6. */
create function public.recibir_respuesta(p jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  e public.enlace_respuesta; c public.cuestionario;
  v_reto jsonb := p -> 'reto'; v_t bigint; v_huella text; v_n integer; v_resp bigint;
  v_clas jsonb := coalesce(p -> 'clasificacion', '{}');
  v_items integer := jsonb_array_length(coalesce(p -> 'valoraciones', '[]'));
  x jsonb; q record; v_asig integer; v_dep integer; v_op integer; v_doc integer;
begin
  perform privado.cerrar_vencidos();
  -- Enlace y periodo
  select * into e from public.enlace_respuesta where token = p ->> 'token' for update;
  if not found or not e.activo then raise exception 'Enlace no válido' using errcode = 'P0001'; end if;
  select * into c from public.cuestionario where id = e.cuestionario_id;
  if c.estado <> 'publicada' or now() < c.abre_en or now() >= c.cierra_en then
    raise exception 'La encuesta no está abierta' using errcode = 'P0001';
  end if;
  if e.tope is not null and e.recibidas >= e.tope then raise exception 'Este enlace ya ha recibido todas sus respuestas' using errcode = 'P0001'; end if;

  -- Envíos automáticos: campo trampa, reto firmado y resuelto, no reutilizado, tiempo mínimo y ventana por minuto.
  -- Los rechazos que se pueden reintentar usan el código P0429 (el formulario conserva las respuestas y deja volver a
  -- enviar); como toda la función es una transacción, un rechazo no gasta el reto ni cuenta en la ventana.
  if coalesce(p ->> 'trampa', '') <> '' then raise exception 'Envío no válido' using errcode = 'P0001'; end if;
  v_t := case when v_reto ->> 't' ~ '^\d{1,12}$' then (v_reto ->> 't')::bigint end;
  if v_reto is null or v_t is null or privado.firma_reto(v_t, v_reto ->> 'a') <> v_reto ->> 'f'
     or privado.ceros_iniciales(encode(extensions.digest(coalesce(v_reto ->> 'a', '') || ':' || coalesce(v_reto ->> 'n', ''), 'sha256'), 'hex'))
        < privado.ajuste('dificultad_reto')::int then
    raise exception 'Envío no válido' using errcode = 'P0001';
  end if;
  if now() - to_timestamp(v_t) > make_interval(hours => privado.ajuste('horas_validez_reto')::int) then
    -- El formulario lleva abierto muchas horas: pide un reto nuevo y vuelve a enviar.
    raise exception 'Vuelve a pulsar Enviar' using errcode = 'P0429', detail = 'reto_caducado';
  end if;
  if extract(epoch from now()) - v_t < v_items * privado.ajuste('segundos_por_respuesta')::numeric then
    raise exception 'Espera unos segundos y vuelve a pulsar Enviar' using errcode = 'P0429', detail = 'rapido';
  end if;
  delete from privado.reto_usado where caduca < current_date;
  delete from privado.envio_control where inicio < now() - interval '5 minutes';
  v_huella := encode(extensions.digest(v_reto ->> 'f', 'sha256'), 'hex');
  insert into privado.reto_usado values (v_huella, current_date + 2) on conflict do nothing;
  if not found then raise exception 'Envío no válido' using errcode = 'P0001'; end if;
  insert into privado.envio_control (enlace_id, periodo, inicio, n) values (e.id, 'minuto', date_trunc('minute', now()), 1)
    on conflict (enlace_id, periodo, inicio) do update set n = privado.envio_control.n + 1 returning n into v_n;
  if v_n > privado.ajuste('envios_por_minuto')::int then
    raise exception 'Hay muchos envíos en este momento. Espera un minuto y vuelve a pulsar Enviar' using errcode = 'P0429', detail = 'rafaga';
  end if;

  -- Clasificación
  if c.colectivo = 'personal' and (coalesce(jsonb_typeof(v_clas -> 'docente'), '') <> 'boolean'
                                  or coalesce(v_clas ->> 'antiguedad', '') not in ('primer_ano', 'mas_de_un_ano')) then
    raise exception 'Indica si eres docente y tu antigüedad' using errcode = 'P0001';
  end if;
  insert into privado.respuesta (cuestionario_id, grupo_id, idioma_origen, docente, antiguedad)
    values (c.id, e.grupo_id, case when p ->> 'idioma' = 'en' and 'en' = any(c.idiomas_cargados) then 'en' else 'es' end,
            case when c.colectivo = 'personal' then (v_clas ->> 'docente')::boolean end,
            case when c.colectivo = 'personal' then v_clas ->> 'antiguedad' end)
    returning id into v_resp;
  if c.colectivo = 'familias' and jsonb_typeof(v_clas -> 'etapas') = 'array' then
    insert into privado.respuesta_etapa (respuesta_id, etapa)
      select distinct v_resp, x2 from jsonb_array_elements_text(v_clas -> 'etapas') x2 where x2 in (select codigo from public.etapa);
  end if;

  -- Valoraciones
  for x in select * from jsonb_array_elements(coalesce(p -> 'valoraciones', '[]')) loop
    select pq.*, pr.tipo, pr.escala_min, pr.escala_max into q
    from public.pregunta pr join public.pregunta_cuestionario pq on pq.pregunta_id = pr.id and pq.cuestionario_id = c.id
    where pr.codigo_diccionario = x ->> 'pregunta';
    if not found or q.tipo not in ('escala', 'recomendacion') then raise exception 'Pregunta no válida' using errcode = 'P0001'; end if;
    -- Condiciones sobre la clasificación: no llegan respuestas a preguntas que no debían verse.
    if q.condicion ->> 'tipo' = 'etapa' and not exists (
         select 1 from privado.respuesta_etapa re where re.respuesta_id = v_resp and re.etapa in (select jsonb_array_elements_text(q.condicion -> 'valores'))) then
      raise exception 'Pregunta no válida' using errcode = 'P0001';
    end if;
    if (q.condicion ->> 'tipo' = 'docente' and (q.condicion ->> 'valor')::boolean is distinct from (v_clas ->> 'docente')::boolean)
       or (q.condicion ->> 'tipo' = 'antiguedad' and q.condicion ->> 'valor' is distinct from v_clas ->> 'antiguedad') then
      raise exception 'Pregunta no válida' using errcode = 'P0001';
    end if;
    v_asig := null; v_dep := null;
    if q.por_asignatura then
      select a.id into v_asig from public.asignatura a
      where a.curso_id = c.curso_id and a.nombre = x ->> 'asignatura'
        and exists (select 1 from public.asignacion_docente ad where ad.grupo_id = e.grupo_id and ad.asignatura_id = a.id)
        and (c.asignaturas_matriz is null or a.nombre = any(c.asignaturas_matriz));
      if v_asig is null then raise exception 'Asignatura no válida' using errcode = 'P0001'; end if;
    end if;
    if q.por_departamento then
      select d.id into v_dep from public.departamento d where d.curso_id = c.curso_id and d.nombre = x ->> 'departamento';
      if v_dep is null then raise exception 'Departamento no válido' using errcode = 'P0001'; end if;
    end if;
    if coalesce(x ->> 'nsnc', 'false') = 'true' then
      if q.tipo <> 'escala' then raise exception 'Valor no válido' using errcode = 'P0001'; end if;
      insert into privado.respuesta_item (respuesta_id, pregunta_id, asignatura_id, departamento_id, valor, ns_nc)
        values (v_resp, q.pregunta_id, v_asig, v_dep, null, true);
    else
      if coalesce(jsonb_typeof(x -> 'valor'), '') <> 'number' or (x ->> 'valor')::numeric <> trunc((x ->> 'valor')::numeric)
         or (x ->> 'valor')::int not between q.escala_min and q.escala_max then
        raise exception 'Valor no válido' using errcode = 'P0001';
      end if;
      insert into privado.respuesta_item (respuesta_id, pregunta_id, asignatura_id, departamento_id, valor, ns_nc)
        values (v_resp, q.pregunta_id, v_asig, v_dep, (x ->> 'valor')::smallint, false);
    end if;
  end loop;
  if exists (select 1 from privado.respuesta_item where respuesta_id = v_resp
             group by pregunta_id, asignatura_id, departamento_id having count(*) > 1) then
    raise exception 'Respuesta repetida' using errcode = 'P0001';
  end if;

  -- Selecciones: opción única (una) o elige hasta 3
  for x in select * from jsonb_array_elements(coalesce(p -> 'opciones', '[]')) loop
    select pq.*, pr.tipo into q
    from public.pregunta pr join public.pregunta_cuestionario pq on pq.pregunta_id = pr.id and pq.cuestionario_id = c.id
    where pr.codigo_diccionario = x ->> 'pregunta';
    if not found or q.tipo not in ('seleccion_multiple', 'opcion_unica') or coalesce(jsonb_typeof(x -> 'opciones'), '') <> 'array'
       or jsonb_array_length(x -> 'opciones') = 0
       or jsonb_array_length(x -> 'opciones') > (case when q.tipo = 'opcion_unica' then 1 else 3 end) then
      raise exception 'Selección no válida' using errcode = 'P0001';
    end if;
    for v_op in select o.id from public.opcion o where o.pregunta_id = q.pregunta_id and o.codigo in (select jsonb_array_elements_text(x -> 'opciones')) loop
      insert into privado.respuesta_opcion (respuesta_id, pregunta_id, opcion_id) values (v_resp, q.pregunta_id, v_op);
    end loop;
    if (select count(*) from privado.respuesta_opcion where respuesta_id = v_resp and pregunta_id = q.pregunta_id) <> jsonb_array_length(x -> 'opciones') then
      raise exception 'Selección no válida' using errcode = 'P0001';
    end if;
  end loop;

  -- Docente elegido de la lista cuando la asignatura tiene varios (el disparador comprueba que la imparte)
  for x in select * from jsonb_array_elements(coalesce(p -> 'docentes', '[]')) loop
    select a.id into v_asig from public.asignatura a where a.curso_id = c.curso_id and a.nombre = x ->> 'asignatura';
    v_doc := (x ->> 'docente')::int;
    if v_asig is null or v_doc is null or not exists (
         select 1 from public.asignacion_docente ad where ad.grupo_id = e.grupo_id and ad.asignatura_id = v_asig and ad.docente_id = v_doc) then
      raise exception 'Docente no válido' using errcode = 'P0001';
    end if;
    insert into privado.respuesta_docente (respuesta_id, asignatura_id, docente_id) values (v_resp, v_asig, v_doc);
  end loop;

  -- Tramo de tutoría: solo si contesta el bloque del Equipo de Individuación
  if c.colectivo = 'personal' and v_clas ->> 'tramo' in ('infantil', 'y1_y5', 'y6_y9', 'y10_y12')
     and exists (select 1 from privado.respuesta_item i join public.pregunta_cuestionario pc on pc.pregunta_id = i.pregunta_id and pc.cuestionario_id = c.id
                 join public.bloque b on b.id = pc.bloque_id where i.respuesta_id = v_resp and b.codigo = 'equipo_individualizacion') then
    insert into privado.respuesta_tramo (respuesta_id, tramo) values (v_resp, v_clas ->> 'tramo');
  end if;

  if not exists (select 1 from privado.respuesta_item where respuesta_id = v_resp)
     and not exists (select 1 from privado.respuesta_opcion where respuesta_id = v_resp) then
    raise exception 'La respuesta está vacía' using errcode = 'P0001';
  end if;

  update public.enlace_respuesta set recibidas = recibidas + 1 where id = e.id;
  insert into privado.envio_dia (cuestionario_id, dia, n) values (c.id, (now() at time zone 'Europe/Madrid')::date, 1)
    on conflict (cuestionario_id, dia) do update set n = privado.envio_dia.n + 1;
  return 'recibida';
end $$;
revoke execute on function public.recibir_respuesta(jsonb) from public, anon, authenticated;
grant execute on function public.recibir_respuesta(jsonb) to service_role;

-- Seguimiento de la participación (sin resultados) ----------------------------------------------------------------------

/** Respuestas por enlace (grupo o colectivo) y por día del cuestionario. Administración y dirección ven todo;
 *  la coordinación, solo los cuestionarios de alumnos de su etapa. */
create function public.seguimiento(p_cuestionario integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir(); c public.cuestionario;
begin
  perform privado.cerrar_vencidos();
  select * into c from public.cuestionario where id = p_cuestionario;
  if not found or c.estado = 'borrador' then raise exception 'El cuestionario no existe o no se ha publicado' using errcode = 'P0002'; end if;
  if v_perfil.rol = 'coordinacion' and (c.colectivo <> 'alumnos' or c.etapa <> v_perfil.etapa) then
    raise exception 'Sin acceso al seguimiento de este cuestionario' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'estado', c.estado, 'cierra_en', c.cierra_en,
    'enlaces', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'recibidas', e.recibidas, 'tope', e.tope, 'activo', e.activo)
                                          order by g.nombre nulls first)
                         from public.enlace_respuesta e left join public.grupo g on g.id = e.grupo_id where e.cuestionario_id = c.id), '[]'),
    'total', (select coalesce(sum(recibidas), 0) from public.enlace_respuesta where cuestionario_id = c.id),
    -- Por día, solo del cuestionario entero (no por grupo), para no cruzar horas con grupos pequeños.
    'por_dia', coalesce((select jsonb_agg(jsonb_build_object('dia', to_char(d.dia, 'YYYY-MM-DD'), 'n', d.n) order by d.dia)
                         from privado.envio_dia d where d.cuestionario_id = c.id), '[]'));
end $$;

/** Cuestionarios publicados o cerrados que cada rol puede seguir. */
create function public.seguimiento_lista() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir();
begin
  perform privado.cerrar_vencidos();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'curso', cu.nombre, 'codigo', c.codigo, 'titulo', c.titulo, 'estado', c.estado,
                                                       'cierra_en', c.cierra_en) order by cu.nombre desc, c.id)
                   from public.cuestionario c join public.curso cu on cu.id = c.curso_id
                   where c.estado = 'publicada'
                     and (v_perfil.rol <> 'coordinacion' or (c.colectivo = 'alumnos' and c.etapa = v_perfil.etapa))), '[]');
end $$;

-- Datos del cuestionario: también los niveles ---------------------------------------------------------------------------
create or replace function public.admin_cuestionario_guardar(p_id integer, p_datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  if p_datos ? 'titulo' and privado.vacio(p_datos ->> 'titulo') then raise exception 'El título no puede quedar vacío' using errcode = '22023'; end if;
  update public.cuestionario set
    titulo = coalesce(p_datos ->> 'titulo', titulo),
    titulo_en = case when p_datos ? 'titulo_en' then nullif(btrim(p_datos ->> 'titulo_en'), '') else titulo_en end,
    abre_en = case when p_datos ? 'abre_en' then (p_datos ->> 'abre_en')::timestamptz else abre_en end,
    cierra_en = case when p_datos ? 'cierra_en' then (p_datos ->> 'cierra_en')::timestamptz else cierra_en end,
    dispositivo_compartido = coalesce((p_datos ->> 'dispositivo_compartido')::boolean, dispositivo_compartido),
    asignaturas_matriz = case when p_datos ? 'asignaturas_matriz'
                              then (select array_agg(x) from jsonb_array_elements_text(nullif(p_datos -> 'asignaturas_matriz', 'null')) x)
                              else asignaturas_matriz end,
    niveles = case when p_datos ? 'niveles'
                   then (select array_agg(x) from jsonb_array_elements_text(nullif(p_datos -> 'niveles', 'null')) x)
                   else niveles end,
    idiomas_cargados = case when p_datos ? 'idiomas'
                            then (select array_agg(x order by x) from jsonb_array_elements_text(p_datos -> 'idiomas') x where x in ('es', 'en'))
                            else idiomas_cargados end
  where id = p_id;
  perform privado.registrar('cuestionario_editado', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'cambio', 'datos'));
end $$;

-- El editor devuelve también los niveles; los listados cierran lo vencido
create or replace function public.admin_encuestas(p_curso text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  perform privado.cerrar_vencidos();
  return jsonb_build_object(
    'cursos', coalesce((select jsonb_agg(nombre order by nombre) from public.curso), '[]'),
    'cuestionarios', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo, 'titulo', c.titulo,
        'estado', c.estado, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en, 'origen', o.codigo,
        'preguntas', (select count(*) from public.pregunta_cuestionario pc where pc.cuestionario_id = c.id),
        'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
        'paridad', privado.paridad(c.id)) order by cu.nombre desc, c.colectivo, c.id)
      from public.cuestionario c join public.curso cu on cu.id = c.curso_id
      left join public.cuestionario o on o.id = c.origen_id
      where p_curso is null or cu.nombre = p_curso), '[]'));
end $$;

create function public.admin_niveles(p_cuestionario integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.cuestionario;
begin
  perform privado.exigir_admin();
  select * into c from public.cuestionario where id = p_cuestionario;
  return jsonb_build_object(
    'niveles', to_jsonb(c.niveles),
    'disponibles', coalesce((select jsonb_agg(distinct g.nivel) from public.grupo g where g.curso_id = c.curso_id and g.etapa = c.etapa), '[]'));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.admin_enlaces_generar(integer)', 'public.admin_enlaces(integer)', 'public.admin_enlace_guardar(integer, integer, boolean)',
                           'public.admin_cuestionario_ampliar(integer, timestamptz)', 'public.seguimiento(integer)', 'public.seguimiento_lista()',
                           'public.admin_niveles(integer)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
