-- Fase 2: textos editables (inventario de autonomía del 04/11/2026; orden del 21/12/2026).
--
-- - Por encuesta: bienvenida y aviso de privacidad (español e inglés) que muestra el formulario, y el texto de difusión que
--   acompaña a los enlaces ({enlace} se cambia por cada dirección). Vacíos: sin bienvenida, el aviso común y el texto de
--   difusión por defecto de la pantalla.
-- - Comunes: el aviso de privacidad por defecto y las partes editables del correo de informes (un párrafo adicional y la
--   firma). Lo demás del correo (enlace personal, caducidad, no reenviar, cuenta de Microsoft) no se puede cambiar.
-- Se editan en borrador y con la encuesta publicada (no cambian ningún dato), no cerrada. Cada cambio queda en el registro.
-- Al duplicar una encuesta se copian sus textos (disparador: privado.duplicar no cambia).

create table privado.texto_cuestionario (
  cuestionario_id  integer primary key references public.cuestionario (id) on delete cascade,
  bienvenida text, bienvenida_en text, privacidad text, privacidad_en text, difusion text, difusion_en text,
  actualizado timestamptz not null default now(), actualizado_por uuid
);

create table privado.texto_comun (
  clave text primary key check (clave in ('privacidad', 'correo_informes_parrafo', 'correo_informes_firma')),
  es text, en text,
  actualizado timestamptz not null default now(), actualizado_por uuid
);

-- Borrador del aviso de privacidad, a revisar por el Colegio (FASE2_ESPECIFICACION.md §20). Describe lo que hace la
-- plataforma: sin nombre, correo, IP ni fecha de la respuesta; resultados agrupados; textos libres solo para Dirección y
-- administración; conservación de cinco cursos.
insert into privado.texto_comun (clave, es, en) values
('privacidad',
 'Responsable: Colegio Internacional de Sevilla, San Francisco de Paula. Finalidad: conocer la opinión de la comunidad educativa para mejorar el Colegio. La encuesta es anónima: no se pide tu nombre, tu correo ni ningún dato que te identifique, y no se guardan la dirección IP ni la fecha de tu respuesta. Los resultados se consultan siempre agrupados. Las respuestas libres solo las leen Dirección y administración, separadas del resto de tus respuestas; si escribes en ellas algún dato personal, se trata con la misma confidencialidad. Las respuestas se conservan cinco cursos escolares y después se borran. Para cualquier consulta sobre protección de datos, dirígete al Colegio.',
 'Controller: Colegio Internacional de Sevilla, San Francisco de Paula. Purpose: to learn the views of the school community in order to improve the School. The survey is anonymous: we do not ask for your name, your email or anything that identifies you, and neither your IP address nor the date of your answer is stored. Results are always viewed in aggregate. Free-text answers are read only by the School''s Management and administration, separately from the rest of your answers; if you write any personal data in them, it is treated with the same confidentiality. Answers are kept for five school years and then deleted. For any data protection query, please contact the School.'),
('correo_informes_parrafo', null, null),
('correo_informes_firma', 'Colegio Internacional de Sevilla, San Francisco de Paula', null);

create function privado.texto_maximo(p_campo text) returns integer language sql immutable set search_path = '' as $$
  select case p_campo when 'privacidad' then 4000 when 'firma' then 300 else 1500 end
$$;

create function privado.privacidad(p_cuestionario integer, p_idioma text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(
    nullif(btrim(case p_idioma when 'en' then t.privacidad_en else t.privacidad end), ''),
    (select case p_idioma when 'en' then coalesce(k.en, k.es) else k.es end from privado.texto_comun k where k.clave = 'privacidad'))
  from (select 1) x left join privado.texto_cuestionario t on t.cuestionario_id = p_cuestionario
$$;

create function privado.copiar_textos() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.origen_id is not null then
    insert into privado.texto_cuestionario (cuestionario_id, bienvenida, bienvenida_en, privacidad, privacidad_en, difusion, difusion_en)
    select new.id, bienvenida, bienvenida_en, privacidad, privacidad_en, difusion, difusion_en
    from privado.texto_cuestionario where cuestionario_id = new.origen_id
    on conflict do nothing;
  end if;
  return new;
end $$;
create trigger copiar_textos after insert on public.cuestionario for each row execute function privado.copiar_textos();

-- Editor: los textos de una encuesta y el aviso común (lo que se usa si se deja vacío).
create function public.admin_textos_cuestionario(p_id integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t privado.texto_cuestionario;
begin
  perform privado.exigir_admin();
  if not exists (select 1 from public.cuestionario where id = p_id) then raise exception 'No existe ese cuestionario' using errcode = 'P0002'; end if;
  select * into t from privado.texto_cuestionario where cuestionario_id = p_id;
  return jsonb_build_object(
    'bienvenida', t.bienvenida, 'bienvenida_en', t.bienvenida_en, 'privacidad', t.privacidad, 'privacidad_en', t.privacidad_en,
    'difusion', t.difusion, 'difusion_en', t.difusion_en,
    'privacidad_comun', (select es from privado.texto_comun where clave = 'privacidad'),
    'privacidad_comun_en', (select en from privado.texto_comun where clave = 'privacidad'));
end $$;

create function public.admin_textos_cuestionario_guardar(p_id integer, p_textos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_estado text;
  v_campo text;
  v_valor text;
  v_cambios text[] := '{}';
  v_antes jsonb;
begin
  perform privado.exigir_admin();
  select estado into v_estado from public.cuestionario where id = p_id;
  if not found then raise exception 'No existe ese cuestionario' using errcode = 'P0002'; end if;
  if v_estado = 'cerrada' then raise exception 'La encuesta está cerrada: sus textos ya no se cambian' using errcode = '42501'; end if;
  insert into privado.texto_cuestionario (cuestionario_id) values (p_id) on conflict do nothing;
  select to_jsonb(t) into v_antes from privado.texto_cuestionario t where cuestionario_id = p_id;
  for v_campo in select jsonb_object_keys(p_textos) loop
    if v_campo not in ('bienvenida', 'bienvenida_en', 'privacidad', 'privacidad_en', 'difusion', 'difusion_en') then
      raise exception 'Texto no válido: %', v_campo using errcode = '22023';
    end if;
    v_valor := nullif(btrim(p_textos ->> v_campo), '');
    if length(v_valor) > privado.texto_maximo(split_part(v_campo, '_', 1)) then
      raise exception 'Texto demasiado largo (como mucho % caracteres)', privado.texto_maximo(split_part(v_campo, '_', 1)) using errcode = '22001';
    end if;
    if (v_antes ->> v_campo) is distinct from v_valor then v_cambios := array_append(v_cambios, v_campo); end if;
  end loop;
  if cardinality(v_cambios) = 0 then return; end if;
  update privado.texto_cuestionario set
    bienvenida    = case when p_textos ? 'bienvenida'    then nullif(btrim(p_textos ->> 'bienvenida'), '')    else bienvenida end,
    bienvenida_en = case when p_textos ? 'bienvenida_en' then nullif(btrim(p_textos ->> 'bienvenida_en'), '') else bienvenida_en end,
    privacidad    = case when p_textos ? 'privacidad'    then nullif(btrim(p_textos ->> 'privacidad'), '')    else privacidad end,
    privacidad_en = case when p_textos ? 'privacidad_en' then nullif(btrim(p_textos ->> 'privacidad_en'), '') else privacidad_en end,
    difusion      = case when p_textos ? 'difusion'      then nullif(btrim(p_textos ->> 'difusion'), '')      else difusion end,
    difusion_en   = case when p_textos ? 'difusion_en'   then nullif(btrim(p_textos ->> 'difusion_en'), '')   else difusion_en end,
    actualizado = now(), actualizado_por = auth.uid()
  where cuestionario_id = p_id;
  perform privado.registrar('textos_encuesta', jsonb_build_object('cuestionario', p_id,
    'codigo', (select codigo from public.cuestionario where id = p_id), 'cambios', to_jsonb(v_cambios)));
end $$;

-- Textos comunes: aviso de privacidad por defecto y partes editables del correo de informes.
create function public.admin_textos_comunes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return (select jsonb_object_agg(clave, jsonb_build_object('es', es, 'en', en, 'actualizado', actualizado)) from privado.texto_comun);
end $$;

create function public.admin_textos_comunes_guardar(p_clave text, p_es text, p_en text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_es text := nullif(btrim(coalesce(p_es, '')), '');
  v_en text := nullif(btrim(coalesce(p_en, '')), '');
  v_max integer := privado.texto_maximo(case p_clave when 'privacidad' then 'privacidad' when 'correo_informes_firma' then 'firma' else 'parrafo' end);
begin
  perform privado.exigir_admin();
  if not exists (select 1 from privado.texto_comun where clave = p_clave) then raise exception 'Texto no válido' using errcode = '22023'; end if;
  if p_clave = 'privacidad' and v_es is null then raise exception 'El aviso de privacidad no puede quedar vacío' using errcode = '22023'; end if;
  if length(v_es) > v_max or length(v_en) > v_max then raise exception 'Texto demasiado largo (como mucho % caracteres)', v_max using errcode = '22001'; end if;
  if (select (es, en) is not distinct from (v_es, v_en) from privado.texto_comun where clave = p_clave) then return; end if;
  update privado.texto_comun set es = v_es, en = v_en, actualizado = now(), actualizado_por = auth.uid() where clave = p_clave;
  perform privado.registrar('textos_comunes', jsonb_build_object('clave', p_clave));
end $$;

-- Para la Edge Function enviar-informes (clave de servicio).
create function public.textos_correo_informes() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'parrafo', (select es from privado.texto_comun where clave = 'correo_informes_parrafo'),
    'firma', (select es from privado.texto_comun where clave = 'correo_informes_firma'))
$$;

revoke all on function public.admin_textos_cuestionario(integer), public.admin_textos_cuestionario_guardar(integer, jsonb),
  public.admin_textos_comunes(), public.admin_textos_comunes_guardar(text, text, text), public.textos_correo_informes() from public, anon;
grant execute on function public.admin_textos_cuestionario(integer), public.admin_textos_cuestionario_guardar(integer, jsonb),
  public.admin_textos_comunes(), public.admin_textos_comunes_guardar(text, text, text) to authenticated;
revoke all on function public.textos_correo_informes() from authenticated;
grant execute on function public.textos_correo_informes() to service_role;

-- El formulario recibe la bienvenida y el aviso de privacidad.
create or replace function public.formulario(p_token text)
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
    'abierta_caracteres', privado.abierta_caracteres(),
    -- Textos editables (Fase 2): la bienvenida de la encuesta (si la tiene) y su aviso de privacidad o, si no, el común.
    'bienvenida', (select t.bienvenida from privado.texto_cuestionario t where t.cuestionario_id = c.id),
    'bienvenida_en', (select t.bienvenida_en from privado.texto_cuestionario t where t.cuestionario_id = c.id),
    'privacidad', privado.privacidad(c.id, 'es'),
    'privacidad_en', privado.privacidad(c.id, 'en'));
end $function$;

-- Publicar pide el inglés de la bienvenida y del aviso propio si la encuesta va en inglés.
create or replace function privado.problemas_publicar(p_id integer)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if 'en' = any(v.idiomas_cargados) and exists (select 1 from privado.texto_cuestionario t where t.cuestionario_id = p_id
      and ((not privado.vacio(t.bienvenida) and privado.vacio(t.bienvenida_en)) or (not privado.vacio(t.privacidad) and privado.vacio(t.privacidad_en)))) then
    r := array_append(r, 'Faltan textos en inglés en la bienvenida o el aviso de privacidad');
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
