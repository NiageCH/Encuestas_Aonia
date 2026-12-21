-- Fase 2: preguntas de texto libre en el editor y el formulario (decisión del 17/12/2026, que sustituye a la
-- recomendación de FASE2_ESPECIFICACION.md §6.3 de no incluirlas).
--
-- Mismas reglas que las respuestas abiertas de la Fase 1 (ESPECIFICACION.md §7.9):
-- - solo las ven Dirección y administración (public.abiertas y abiertas_preguntas, con privado.exigir_abiertas), nunca la
--   coordinación ni los informes del profesorado, y solo de encuestas cerradas;
-- - cada texto va suelto en privado.respuesta_abierta: sin enlace con la respuesta cerrada de la misma persona (sin
--   respuesta_id, identificador aleatorio), con solo lo que piden los filtros (grupo, etapas, docente, antigüedad);
-- - cada consulta y exportación queda en el registro (sin cambios).
-- En el editor: se añaden, se corrigen y se borran mientras la encuesta es un borrador; se desactivan (y se vuelven a
-- activar) también con la encuesta publicada: el formulario deja de mostrarlas y el servidor deja de aceptarlas. Las
-- respuestas ya recibidas se conservan.

alter table public.pregunta_abierta
  add column texto_en text,
  add column activa boolean not null default true;

-- Máximo de preguntas abiertas por encuesta y de caracteres por respuesta.
create function privado.abiertas_maximo() returns integer language sql immutable set search_path = '' as $$ select 5 $$;
create function privado.abierta_caracteres() returns integer language sql immutable set search_path = '' as $$ select 2000 $$;

-- Código a partir del texto: minúsculas sin tildes y guiones bajos (el de la Fase 1 agrupa por código en la pantalla de
-- respuestas abiertas, así que el mismo texto en varias encuestas comparte código).
create function privado.codigo_abierta(p text) returns text language sql immutable set search_path = '' as $$
  select left(btrim(regexp_replace(lower(translate(p, 'áéíóúüñÁÉÍÓÚÜÑ¿?¡!', 'aeiouunaeiouun')), '[^a-z]+', '_', 'g'), '_'), 40)
$$;

create function privado.abierta_editable(p_cuestionario integer, p_solo_borrador boolean) returns public.cuestionario
language plpgsql stable security definer set search_path = '' as $$
declare c public.cuestionario;
begin
  select * into c from public.cuestionario where id = p_cuestionario;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if p_solo_borrador and c.estado <> 'borrador' then
    raise exception 'Las preguntas abiertas solo se cambian en un borrador (publicada, solo se activan o desactivan)' using errcode = 'P0001';
  end if;
  if c.estado = 'cerrada' then raise exception 'La encuesta está cerrada' using errcode = 'P0001'; end if;
  return c;
end $$;

/* p_datos: {id?, texto, texto_en?}. Sin id, añade una al final. Devuelve el id. */
create function public.admin_abierta_guardar(p_cuestionario integer, p_datos jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_id integer := nullif(p_datos ->> 'id', '')::integer;
  v_texto text := btrim(coalesce(p_datos ->> 'texto', ''));
  v_en text := nullif(btrim(coalesce(p_datos ->> 'texto_en', '')), '');
  v_codigo text;
  v_base text;
  i integer := 1;
begin
  perform privado.exigir_admin();
  perform privado.abierta_editable(p_cuestionario, true);
  if length(v_texto) < 3 then raise exception 'Escribe el texto de la pregunta' using errcode = '22023'; end if;
  if v_id is null then
    if (select count(*) from public.pregunta_abierta where cuestionario_id = p_cuestionario) >= privado.abiertas_maximo() then
      raise exception 'Como mucho % preguntas abiertas por encuesta', privado.abiertas_maximo() using errcode = 'P0001';
    end if;
    v_base := coalesce(nullif(privado.codigo_abierta(v_texto), ''), 'abierta');
    v_codigo := v_base;
    while exists (select 1 from public.pregunta_abierta where cuestionario_id = p_cuestionario and codigo = v_codigo) loop
      i := i + 1; v_codigo := v_base || '_' || chr(96 + i);   -- _b, _c…: solo letras y guiones bajos
    end loop;
    insert into public.pregunta_abierta (cuestionario_id, orden, codigo, texto, texto_en)
    values (p_cuestionario, coalesce((select max(orden) from public.pregunta_abierta where cuestionario_id = p_cuestionario), 0) + 1,
            v_codigo, v_texto, v_en)
    returning id into v_id;
    perform privado.registrar('abierta_creada', jsonb_build_object('cuestionario', p_cuestionario, 'pregunta', v_texto));
  else
    update public.pregunta_abierta set texto = v_texto, texto_en = v_en where id = v_id and cuestionario_id = p_cuestionario;
    if not found then raise exception 'La pregunta no es de esta encuesta' using errcode = 'P0002'; end if;
    perform privado.registrar('abierta_editada', jsonb_build_object('cuestionario', p_cuestionario, 'pregunta', v_texto));
  end if;
  return v_id;
end $$;

create function public.admin_abierta_activar(p_cuestionario integer, p_id integer, p_activa boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_texto text;
begin
  perform privado.exigir_admin();
  perform privado.abierta_editable(p_cuestionario, false);
  update public.pregunta_abierta set activa = coalesce(p_activa, true) where id = p_id and cuestionario_id = p_cuestionario
  returning texto into v_texto;
  if not found then raise exception 'La pregunta no es de esta encuesta' using errcode = 'P0002'; end if;
  perform privado.registrar(case when p_activa then 'abierta_activada' else 'abierta_desactivada' end,
                            jsonb_build_object('cuestionario', p_cuestionario, 'pregunta', v_texto));
end $$;

create function public.admin_abierta_borrar(p_cuestionario integer, p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v_texto text;
begin
  perform privado.exigir_admin();
  perform privado.abierta_editable(p_cuestionario, true);
  delete from public.pregunta_abierta where id = p_id and cuestionario_id = p_cuestionario returning texto into v_texto;
  if not found then raise exception 'La pregunta no es de esta encuesta' using errcode = 'P0002'; end if;
  -- Orden seguido, sin huecos.
  update public.pregunta_abierta pa set orden = x.n
  from (select id, row_number() over (order by orden) n from public.pregunta_abierta where cuestionario_id = p_cuestionario) x
  where pa.id = x.id and pa.orden <> x.n;
  perform privado.registrar('abierta_borrada', jsonb_build_object('cuestionario', p_cuestionario, 'pregunta', v_texto));
end $$;

revoke all on function public.admin_abierta_guardar(integer, jsonb), public.admin_abierta_activar(integer, integer, boolean),
  public.admin_abierta_borrar(integer, integer) from public, anon;
grant execute on function public.admin_abierta_guardar(integer, jsonb), public.admin_abierta_activar(integer, integer, boolean),
  public.admin_abierta_borrar(integer, integer) to authenticated;

-- Editor: las preguntas abiertas de la encuesta, con cuántas respuestas tienen (solo el número).
create or replace function public.admin_cuestionario(p_id integer)
 returns jsonb language plpgsql stable security definer set search_path to '' as $function$
declare v jsonb;
begin
  perform privado.exigir_admin();
  select jsonb_build_object(
    'id', c.id, 'curso', cu.nombre, 'colectivo', c.colectivo, 'etapa', c.etapa, 'codigo', c.codigo,
    'titulo', c.titulo, 'titulo_en', c.titulo_en, 'estado', c.estado, 'tipo', c.tipo, 'niveles', c.niveles, 'abre_en', c.abre_en, 'cierra_en', c.cierra_en,
    'dispositivo_compartido', c.dispositivo_compartido, 'asignaturas_matriz', c.asignaturas_matriz,
    'idiomas', c.idiomas_cargados, 'origen', o.codigo, 'paridad', privado.paridad(c.id),
    'respuestas', (select count(*) from privado.respuesta r where r.cuestionario_id = c.id),
    'abiertas', coalesce((select jsonb_agg(jsonb_build_object('id', pa.id, 'codigo', pa.codigo, 'texto', pa.texto, 'texto_en', pa.texto_en,
                                  'activa', pa.activa, 'respuestas', (select count(*) from privado.respuesta_abierta ra where ra.pregunta_id = pa.id))
                                  order by pa.orden)
                          from public.pregunta_abierta pa where pa.cuestionario_id = c.id), '[]'),
    'abiertas_maximo', privado.abiertas_maximo(),
    'bloques', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', b.id, 'codigo', b.codigo, 'nombre', b.nombre, 'nombre_en', b.nombre_en, 'orden', b.orden, 'entra_en_media', b.entra_en_media,
        'preguntas', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', p.id, 'codigo', p.codigo_diccionario, 'texto_es', p.texto_es, 'texto_en', p.texto_en, 'tipo', p.tipo,
            'escala_min', p.escala_min, 'escala_max', p.escala_max, 'etiquetas', p.etiquetas, 'orden', pc.orden, 'por_asignatura', pc.por_asignatura,
            'por_departamento', pc.por_departamento, 'condicion', pc.condicion, 'version', pc.version,
            'version_actual', p.version_actual, 'publicada', privado.pregunta_publicada(p.id),
            'anterior', (select a.codigo_diccionario from public.pregunta a where a.id = p.anterior_id),
            'cambio', p.cambio_respecto_anterior,
            'opciones', coalesce((select jsonb_agg(jsonb_build_object('id', op.id, 'codigo', op.codigo, 'texto_es', op.texto_es, 'texto_en', op.texto_en) order by op.id)
                                  from public.opcion op where op.pregunta_id = p.id), '[]')) order by pc.orden, p.id)
          from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
          where pc.bloque_id = b.id), '[]')) order by b.orden, b.id)
      from public.bloque b where b.cuestionario_id = c.id), '[]'))
  into v
  from public.cuestionario c join public.curso cu on cu.id = c.curso_id left join public.cuestionario o on o.id = c.origen_id
  where c.id = p_id;
  if v is null then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  return v;
end $function$;

-- Al duplicar o copiar una encuesta, también sus preguntas abiertas (con su estado: activa o no).
create or replace function privado.duplicar(p_origen integer, p_curso smallint, p_codigo text)
 returns integer language plpgsql security definer set search_path to '' as $function$
declare v_nuevo integer; v_niveles text[]; v_respondieron text[]; v_todos integer; v_grupos text[]; c public.cuestionario;
begin
  select * into c from public.cuestionario where id = p_origen;
  -- Los niveles del original o, si no los tiene, los de los grupos que le respondieron.
  v_niveles := coalesce(c.niveles, (select array_agg(distinct g.nivel order by g.nivel) from privado.respuesta r join public.grupo g on g.id = r.grupo_id
                                    where r.cuestionario_id = c.id));
  if c.colectivo = 'alumnos' then
    if c.grupos is not null then
      v_grupos := c.grupos;
    else
      -- Solo qué grupos contestaron, nunca cuántas respuestas ni cuáles.
      select array_agg(distinct g.nombre order by g.nombre) into v_respondieron
        from privado.respuesta r join public.grupo g on g.id = r.grupo_id where r.cuestionario_id = c.id;
      select count(*) into v_todos from public.grupo g
        where g.curso_id = c.curso_id and g.etapa = c.etapa and (v_niveles is null or g.nivel = any(v_niveles));
      if cardinality(v_respondieron) > 0 and cardinality(v_respondieron) < v_todos then v_grupos := v_respondieron; end if;
    end if;
  end if;
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, estado, origen_id,
                                   dispositivo_compartido, asignaturas_matriz, niveles, tipo, grupos, grupos_confirmados)
    values (p_curso, c.colectivo, c.etapa, p_codigo, c.titulo, c.titulo_en, c.idiomas_cargados, 'borrador', c.id, c.dispositivo_compartido,
            c.asignaturas_matriz, v_niveles, c.tipo, v_grupos, v_grupos is null)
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
  insert into public.pregunta_abierta (cuestionario_id, orden, codigo, texto, texto_en, nota, activa)
    select v_nuevo, orden, codigo, texto, texto_en, nota, activa from public.pregunta_abierta where cuestionario_id = p_origen;
  -- A otro curso: sus asignaturas y, si el curso aún no los tiene, departamentos y responsables del curso anterior.
  if p_curso <> c.curso_id then
    perform privado.copiar_asignaturas(c.id, p_curso);
    perform privado.preparar_curso(c.curso_id, p_curso);
  end if;
  return v_nuevo;
end $function$;

-- Publicar: las preguntas abiertas activas también necesitan su texto en inglés si la encuesta se ofrece en inglés.
create or replace function privado.problemas_publicar(p_id integer)
 returns text[] language plpgsql stable security definer set search_path to '' as $function$
declare v public.cuestionario; v_p jsonb; r text[] := '{}'; v_otra text; v_faltan text; v_sin_en integer;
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
  select count(*) into v_sin_en from public.pregunta_abierta where cuestionario_id = p_id and activa and privado.vacio(texto_en);
  if 'en' = any(v.idiomas_cargados) and v_sin_en > 0 then
    r := array_append(r, format('Faltan textos en inglés en las preguntas abiertas (%s)', v_sin_en));
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
             where pc.cuestionario_id = p_id and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6)
               and v.colectivo <> 'alumnos' and v.tipo = 'satisfaccion') then
    r := array_append(r, 'Hay escalas distintas de 1 a 6');
  end if;
  if v.colectivo = 'alumnos' then
    if not v.grupos_confirmados then
      r := array_append(r, 'Faltan por confirmar los grupos de la encuesta (propuestos al duplicarla a partir de los que contestaron)');
    end if;
    if v.grupos = '{}' then r := array_append(r, 'No hay ningún grupo elegido en los grupos de la encuesta'); end if;
    select string_agg(n, ', ' order by privado.clave(n)) into v_faltan from unnest(v.grupos) n
      where not exists (select 1 from public.grupo g where g.curso_id = v.curso_id and privado.clave(g.nombre) = privado.clave(n));
    if v_faltan is not null then
      r := array_append(r, format('Hay grupos de la encuesta que no existen en el curso: %s (créalos en Asignación docente o quítalos de la lista)', v_faltan));
    end if;
  end if;
  if not exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.activo) then
    r := array_append(r, 'No tiene enlaces: genéralos antes de publicar');
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc where pc.cuestionario_id = p_id and pc.por_asignatura)
     and exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = p_id and e.grupo_id is not null
                 and not exists (select 1 from public.asignacion_docente ad where ad.grupo_id = e.grupo_id)) then
    r := array_append(r, 'Hay grupos sin asignación docente: las preguntas por asignatura no tendrían asignaturas');
  end if;
  v_otra := privado.conflicto_satisfaccion(p_id);
  if v_otra is not null then
    r := array_append(r, v_otra);
  end if;
  if exists (select 1 from public.pregunta_cuestionario pc join public.pregunta p on p.id = pc.pregunta_id
             where pc.cuestionario_id = p_id and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6)
               and coalesce(jsonb_array_length(p.etiquetas -> 'es'), 0) <> p.escala_max - p.escala_min + 1) then
    r := array_append(r, 'Hay escalas distintas de 1 a 6 sin sus etiquetas');
  end if;
  return r;
end $function$;

-- Formulario: las preguntas de texto libre activas.
CREATE OR REPLACE FUNCTION public.formulario(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
            'tipo', p.tipo, 'min', p.escala_min, 'max', p.escala_max, 'etiquetas', p.etiquetas, 'por_asignatura', pc.por_asignatura,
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
    'etapas', case when c.colectivo = 'familias' then (select jsonb_agg(codigo) from public.etapa) else '[]'::jsonb end,
    -- Preguntas de texto libre activas (Fase 2), al final del formulario.
    'abiertas', coalesce((select jsonb_agg(jsonb_build_object('codigo', pa.codigo, 'texto', pa.texto, 'texto_en', pa.texto_en) order by pa.orden)
                          from public.pregunta_abierta pa where pa.cuestionario_id = c.id and pa.activa), '[]'),
    'abierta_caracteres', privado.abierta_caracteres());
end $function$;

-- Recibir: los textos, sueltos.
CREATE OR REPLACE FUNCTION public.recibir_respuesta(p jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  e public.enlace_respuesta; c public.cuestionario;
  v_reto jsonb := p -> 'reto'; v_t bigint; v_huella text; v_n integer; v_resp bigint;
  v_clas jsonb := coalesce(p -> 'clasificacion', '{}');
  v_items integer := jsonb_array_length(coalesce(p -> 'valoraciones', '[]'));
  x jsonb; q record; v_asig integer; v_dep integer; v_op integer; v_doc integer;
  v_texto text; v_abierta integer; v_abiertas_vistas integer[] := '{}';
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

  -- Texto libre (Fase 2): cada texto va suelto, sin enlace con esta respuesta (sin respuesta_id, identificador aleatorio),
  -- con solo lo que piden los filtros de la pantalla de respuestas abiertas. Una pregunta desactivada no se acepta.
  if coalesce(jsonb_typeof(p -> 'abiertas'), 'array') <> 'array' then raise exception 'Envío no válido' using errcode = 'P0001'; end if;
  for x in select * from jsonb_array_elements(coalesce(p -> 'abiertas', '[]')) loop
    v_texto := btrim(coalesce(x ->> 'texto', ''));
    continue when v_texto = '';
    select pa.id into v_abierta from public.pregunta_abierta pa
    where pa.cuestionario_id = c.id and pa.codigo = x ->> 'pregunta' and pa.activa;
    if v_abierta is null then raise exception 'Pregunta no válida' using errcode = 'P0001'; end if;
    if length(v_texto) > privado.abierta_caracteres() then
      raise exception 'El texto es demasiado largo (como mucho % caracteres)', privado.abierta_caracteres() using errcode = 'P0001';
    end if;
    if v_abiertas_vistas @> array[v_abierta] then raise exception 'Respuesta repetida' using errcode = 'P0001'; end if;
    v_abiertas_vistas := v_abiertas_vistas || v_abierta;
    insert into privado.respuesta_abierta (pregunta_id, grupo_id, etapas, docente, antiguedad, texto)
    values (v_abierta, e.grupo_id,
            case when c.colectivo = 'familias' then coalesce((select array_agg(re.etapa order by re.etapa) from privado.respuesta_etapa re where re.respuesta_id = v_resp), '{}')
                 else '{}' end,
            case when c.colectivo = 'personal' then (v_clas ->> 'docente')::boolean end,
            case when c.colectivo = 'personal' then v_clas ->> 'antiguedad' end,
            v_texto);
  end loop;

  update public.enlace_respuesta set recibidas = recibidas + 1 where id = e.id;
  insert into privado.envio_dia (cuestionario_id, dia, n) values (c.id, (now() at time zone 'Europe/Madrid')::date, 1)
    on conflict (cuestionario_id, dia) do update set n = privado.envio_dia.n + 1;
  return 'recibida';
end $function$;
