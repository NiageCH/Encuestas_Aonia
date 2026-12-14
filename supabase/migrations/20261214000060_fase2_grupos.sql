-- Fase 2: grupos concretos en las encuestas de alumnos y grupos del curso (decisiones del 27/10/2026).
--
-- * Cada encuesta de alumnos elige niveles y, si hace falta, grupos concretos (en PAI cada grupo contesta una sola
--   encuesta: la de competencias o la de asignaturas). Sin lista de grupos, entran todos los de los niveles elegidos.
--   Los grupos se guardan por nombre, como los niveles, para poder proponerlos antes de que existan en el curso.
-- * Enlaces y asignación docente siguen esa elección (privado.en_cuestionario).
-- * Al duplicar, la copia propone los grupos que contestaron la original si no fueron todos los de sus niveles, y
--   quedan «sin confirmar»: no se publica hasta confirmarlos en Contenido.
-- * Avisos (no bloquean): un grupo en dos encuestas de satisfacción o en ninguna. Bloquea solo una segunda encuesta de
--   satisfacción con exactamente los mismos grupos (antes, los mismos niveles; sin grupos en ninguna de las dos, igual).
-- * Grupos del curso: los nuevos salen en la vista previa de la asignación docente (plantilla o Alexia) y se crean al
--   aplicar; también a mano. Un grupo con respuestas no se retira. Con encuestas publicadas o cerradas, no se tocan.

alter table public.cuestionario
  add column grupos text[],
  add column grupos_confirmados boolean not null default true;

-- Etapa de un nivel: la de sus grupos de cualquier curso o, si no hay ninguno, la del plan de estudios.
create function privado.etapa_de_nivel(p_nivel text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select g.etapa from public.grupo g where g.nivel = p_nivel order by g.curso_id desc limit 1),
    case when p_nivel ~ '^Y[1-5]$' then 'primaria' when p_nivel ~ '^Y([6-9]|10)$' then 'pai' when p_nivel ~ '^Y1[1-3]$' then 'bachillerato' end)
$$;

-- Nombre de grupo válido para crearlo: «Y7 B» (nivel y letra), después de privado.nombre_grupo.
create function privado.grupo_valido(p text) returns boolean
language sql immutable set search_path = '' as $$ select coalesce(p ~ '^Y\d{1,2} [A-Z]$', false) $$;

-- ¿Entra el grupo en la encuesta? Etapa, niveles (sin niveles: toda la etapa) y grupos (sin lista: todos).
create function privado.en_cuestionario(q public.cuestionario, p_etapa text, p_nivel text, p_grupo text) returns boolean
language sql stable set search_path = '' as $$
  select q.etapa = p_etapa
     and (q.niveles is null or p_nivel = any(q.niveles))
     and (q.grupos is null or privado.clave(p_grupo) in (select privado.clave(x) from unnest(q.grupos) x))
$$;

-- ¿Cubre alguna encuesta de alumnos del curso el nivel (por sus niveles, sin mirar los grupos)?
create function privado.nivel_con_encuesta(p_curso smallint, p_etapa text, p_nivel text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cuestionario q where q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = p_etapa
                 and p_nivel = any(privado.niveles_normalizados(q.etapa, q.niveles)))
$$;

-- Grupos que entran en la encuesta: los del curso y los de su lista que aún no existen.
create function privado.grupos_efectivos(p_id integer) returns text[]
language sql stable security definer set search_path = '' as $$
  select array(
    select x from (
      select g.nombre as x from public.grupo g join public.cuestionario q on q.id = p_id
      where g.curso_id = q.curso_id and privado.en_cuestionario(q, g.etapa, g.nivel, g.nombre)
      union
      select n from public.cuestionario q, unnest(q.grupos) n where q.id = p_id) y
    order by privado.clave(x))
$$;

-- Solape: una sola encuesta de satisfacción por conjunto de grupos (sin listas en ninguna de las dos, por niveles).
create or replace function privado.conflicto_satisfaccion(p_id integer) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; o public.cuestionario;
begin
  select * into v from public.cuestionario where id = p_id;
  if v.tipo <> 'satisfaccion' then return null; end if;
  select * into o from public.cuestionario c
  where c.id <> v.id and c.curso_id = v.curso_id and c.colectivo = v.colectivo and c.tipo = 'satisfaccion'
    and c.estado in ('publicada', 'cerrada')
    and (v.colectivo <> 'alumnos' or (c.etapa = v.etapa and case
         when c.grupos is null and v.grupos is null
           then privado.niveles_normalizados(c.etapa, c.niveles) is not distinct from privado.niveles_normalizados(v.etapa, v.niveles)
         else privado.grupos_efectivos(c.id) = privado.grupos_efectivos(v.id) end))
  order by c.id limit 1;
  if not found then return null; end if;
  return case
    when v.colectivo = 'alumnos' and (o.grupos is not null or v.grupos is not null)
      then format('Ya hay una encuesta de satisfacción publicada con exactamente estos grupos (%s): solo puede haber una por conjunto de grupos. Cambia los grupos o márcala como «otra»', o.codigo)
    when v.colectivo = 'alumnos'
      then format('Ya hay una encuesta de satisfacción publicada con exactamente estos niveles (%s, %s): solo puede haber una por conjunto de niveles. Cambia los niveles o márcala como «otra»', o.codigo, coalesce(array_to_string(o.niveles, ', '), 'toda la etapa'))
    else format('Ya hay una encuesta de satisfacción de %s publicada en este curso (%s): solo puede haber una por colectivo y curso, para que los resultados no se mezclen. Márcala como «otra»', v.colectivo, o.codigo) end;
end $$;

-- Lo que falta para publicar: además, grupos sin confirmar, sin elegir o que no existen en el curso.
create or replace function privado.problemas_publicar(p_id integer) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; v_p jsonb; r text[] := '{}'; v_otra text; v_faltan text;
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
end $$;

-- Duplicar: la copia propone los grupos. Los de la lista de la original o, si no tiene, los que le respondieron
-- cuando no fueron todos los de sus niveles (en 2025/26, cada programa de PAI). Propuestos: sin confirmar.
create or replace function privado.duplicar(p_origen integer, p_curso smallint, p_codigo text) returns integer
language plpgsql security definer set search_path = '' as $$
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
  return v_nuevo;
end $$;

-- Guardar datos: también los grupos (lista vacía no vale; null: todos los de los niveles). Guardar la lista la confirma.
-- Al cambiar niveles o grupos se retiran los enlaces de los grupos que salen (es un borrador: no tienen respuestas).
create or replace function public.admin_cuestionario_guardar(p_id integer, p_datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; n public.cuestionario; v_fuera integer := 0;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  if p_datos ? 'titulo' and privado.vacio(p_datos ->> 'titulo') then raise exception 'El título no puede quedar vacío' using errcode = '22023'; end if;
  if p_datos ? 'tipo' and p_datos ->> 'tipo' not in ('satisfaccion', 'otra') then raise exception 'Tipo de encuesta no válido' using errcode = '22023'; end if;
  if p_datos ? 'grupos' and jsonb_typeof(p_datos -> 'grupos') = 'array' then
    if jsonb_array_length(p_datos -> 'grupos') = 0 then
      raise exception 'Elige al menos un grupo, o «Todos los grupos de estos niveles»' using errcode = '22023';
    end if;
    if exists (select 1 from jsonb_array_elements_text(p_datos -> 'grupos') x where not privado.grupo_valido(privado.nombre_grupo(x))) then
      raise exception 'Nombre de grupo no válido: %', (select string_agg(x, ', ') from jsonb_array_elements_text(p_datos -> 'grupos') x
                                                       where not privado.grupo_valido(privado.nombre_grupo(x))) using errcode = '22023';
    end if;
  end if;
  update public.cuestionario set
    tipo = coalesce(p_datos ->> 'tipo', tipo),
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
    grupos = case when p_datos ? 'grupos' and colectivo = 'alumnos'
                  then (select array_agg(distinct privado.nombre_grupo(x) order by privado.nombre_grupo(x))
                        from jsonb_array_elements_text(nullif(p_datos -> 'grupos', 'null')) x)
                  else grupos end,
    grupos_confirmados = case when p_datos ? 'grupos' then true else grupos_confirmados end,
    idiomas_cargados = case when p_datos ? 'idiomas'
                            then (select array_agg(x order by x) from jsonb_array_elements_text(p_datos -> 'idiomas') x where x in ('es', 'en'))
                            else idiomas_cargados end
  where id = p_id
  returning * into n;
  -- Los grupos de la lista que ya no son de los niveles elegidos salen de ella.
  if n.grupos is not null and n.niveles is not null then
    update public.cuestionario set grupos = (select coalesce(array_agg(x order by x), '{}') from unnest(n.grupos) x where split_part(x, ' ', 1) = any(n.niveles))
    where id = p_id returning * into n;
  end if;
  if n.colectivo = 'alumnos' then
    delete from public.enlace_respuesta e using public.grupo g
      where e.cuestionario_id = p_id and g.id = e.grupo_id and not privado.en_cuestionario(n, g.etapa, g.nivel, g.nombre);
    get diagnostics v_fuera = row_count;
  end if;
  perform privado.registrar('cuestionario_editado', jsonb_strip_nulls(jsonb_build_object('id', p_id, 'codigo', v.codigo, 'cambio', 'datos',
    'grupos', case when p_datos ? 'grupos' then to_jsonb(n.grupos) end, 'enlaces_retirados', nullif(v_fuera, 0))));
end $$;

-- Confirmar los grupos propuestos sin cambiarlos.
create function public.admin_grupos_confirmar(p_id integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario;
begin
  perform privado.exigir_admin();
  v := privado.exigir_borrador(p_id);
  update public.cuestionario set grupos_confirmados = true where id = p_id;
  perform privado.registrar('grupos_confirmados', jsonb_build_object('id', p_id, 'codigo', v.codigo, 'grupos', to_jsonb(v.grupos)));
end $$;

-- Niveles y grupos para el editor: lo elegido y lo disponible en el curso.
create or replace function public.admin_niveles(p_cuestionario integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.cuestionario;
begin
  perform privado.exigir_admin();
  select * into c from public.cuestionario where id = p_cuestionario;
  return jsonb_build_object(
    'niveles', to_jsonb(c.niveles),
    'disponibles', coalesce((select jsonb_agg(distinct g.nivel) from public.grupo g where g.curso_id = c.curso_id and g.etapa = c.etapa), '[]'),
    'grupos', to_jsonb(c.grupos),
    'grupos_confirmados', c.grupos_confirmados,
    'grupos_disponibles', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'nivel', g.nivel)
                                     order by length(g.nivel), g.nivel, g.nombre)
                                    from public.grupo g where g.curso_id = c.curso_id and g.etapa = c.etapa), '[]'));
end $$;

-- Grupos del curso y en qué encuestas de satisfacción de alumnos entran (para los avisos de dos o ninguna).
-- Solo grupos de niveles que alguna encuesta de alumnos incluye, más los de las listas que no existen.
create function privado.cobertura_grupos(p_curso smallint) returns jsonb
language sql stable security definer set search_path = '' as $$
  with sat as (
    select q.* from public.cuestionario q where q.curso_id = p_curso and q.colectivo = 'alumnos' and q.tipo = 'satisfaccion'),
  g as (
    select g.nombre, g.etapa, g.nivel, true as existe from public.grupo g where g.curso_id = p_curso
    union
    select n, privado.etapa_de_nivel(split_part(n, ' ', 1)), split_part(n, ' ', 1), false
    from public.cuestionario q, unnest(q.grupos) n
    where q.curso_id = p_curso and q.colectivo = 'alumnos'
      and not exists (select 1 from public.grupo x where x.curso_id = p_curso and privado.clave(x.nombre) = privado.clave(n)))
  select coalesce(jsonb_agg(jsonb_build_object('grupo', g.nombre, 'etapa', g.etapa, 'nivel', g.nivel, 'existe', g.existe,
      'encuestas', coalesce((select jsonb_agg(s.codigo order by s.codigo) from sat s where privado.en_cuestionario(s, g.etapa, g.nivel, g.nombre)), '[]'))
      order by (select orden from public.etapa e where e.codigo = g.etapa), length(g.nivel), g.nivel, g.nombre), '[]')
  from g
  where privado.nivel_con_encuesta(p_curso, g.etapa, g.nivel)
$$;

create function public.admin_cobertura_grupos(p_curso text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.cobertura_grupos(privado.curso_por_nombre(p_curso));
end $$;

-- Enlaces: uno por grupo que entra en la encuesta.
create or replace function public.admin_enlaces_generar(p_cuestionario integer) returns integer
language plpgsql security definer set search_path = '' as $$
declare v public.cuestionario; v_n integer := 0;
begin
  perform privado.exigir_admin();
  select * into v from public.cuestionario where id = p_cuestionario;
  if not found then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v.estado = 'cerrada' then raise exception 'Una encuesta cerrada no tiene enlaces nuevos' using errcode = 'P0001'; end if;
  if v.colectivo = 'alumnos' then
    if not exists (select 1 from public.grupo g where g.curso_id = v.curso_id and privado.en_cuestionario(v, g.etapa, g.nivel, g.nombre)) then
      raise exception 'No hay grupos del curso para los niveles y grupos de la encuesta: créalos en Asignación docente' using errcode = 'P0001';
    end if;
    insert into public.enlace_respuesta (cuestionario_id, token, grupo_id, tope)
      select v.id, privado.token(), g.id, privado.tope(g.alumnos) from public.grupo g
      where g.curso_id = v.curso_id and privado.en_cuestionario(v, g.etapa, g.nivel, g.nombre)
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

-- Asignación docente: grupos nuevos (vista previa y aplicar) y grupos de cada encuesta -------------------------------
/*
Grupos de la entrada que no existen en el curso:
  * con nombre válido («Y7 B», también «Y7-B» o «Y7 B.Comp») y de un nivel que alguna encuesta de alumnos del curso
    incluye: grupo nuevo, en la vista previa (grupos_nuevos); se crea al aplicar.
  * si no: en la plantilla es un error; en Alexia (vienen todos los grupos del colegio) la fila se ignora.
Mientras no se aplica, los grupos nuevos tienen identificadores negativos en pg_temp.asg_gru.
*/
create or replace function privado.asignacion_previa(p_curso smallint, p_entrada jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  v_formato text := coalesce(p_entrada ->> 'formato', 'plantilla');
  v_curso_nombre text := (select nombre from public.curso where id = p_curso);
  v jsonb;
begin
  if v_formato not in ('plantilla', 'alexia') then raise exception 'Formato no válido: %', v_formato using errcode = '22023'; end if;
  if jsonb_typeof(coalesce(p_entrada -> 'filas', '[]')) <> 'array' then raise exception 'Faltan las filas' using errcode = '22023'; end if;

  drop table if exists pg_temp.asg_gru, pg_temp.asg_ent, pg_temp.asg_res, pg_temp.asg_err, pg_temp.asg_mat, pg_temp.asg_doc, pg_temp.asg_alu;
  -- Grupos: los del curso y los nuevos de la entrada.
  create temp table asg_gru on commit drop as
    select g.id, g.nombre, g.etapa, g.nivel, g.alumnos, false as nuevo from public.grupo g where g.curso_id = p_curso;
  insert into asg_gru
    select -row_number() over (order by length(nivel), nivel, nombre), nombre, etapa, nivel, null::smallint, true
    from (
      select distinct on (privado.clave(n)) n as nombre, split_part(n, ' ', 1) as nivel, privado.etapa_de_nivel(split_part(n, ' ', 1)) as etapa
      from (select privado.nombre_grupo(x ->> 'grupo') as n from jsonb_array_elements(p_entrada -> 'filas') x
            union all
            select privado.nombre_grupo(x ->> 'grupo') from jsonb_array_elements(coalesce(p_entrada -> 'alumnos', '[]')) x) e
      where privado.grupo_valido(n) and not exists (select 1 from asg_gru g where privado.clave(g.nombre) = privado.clave(e.n))) c
    where etapa is not null and privado.nivel_con_encuesta(p_curso, etapa, nivel);

  create temp table asg_ent on commit drop as
    select (x ->> 'fila')::integer as fila, x ->> 'curso' as curso_txt, trim(coalesce(x ->> 'grupo', '')) as grupo_txt,
           trim(coalesce(x ->> 'asignatura', x ->> 'materia', '')) as asig_txt,
           trim(coalesce(x ->> 'apellidos', '')) as apellidos, trim(coalesce(x ->> 'nombre', '')) as nombre,
           lower(trim(coalesce(x ->> 'correo', ''))) as correo, trim(coalesce(x ->> 'departamento', '')) as departamento_txt,
           g.id as grupo_id, g.nombre as grupo, g.etapa, g.nivel
    from jsonb_array_elements(p_entrada -> 'filas') x
    left join asg_gru g on privado.clave(g.nombre) = privado.clave(privado.nombre_grupo(x ->> 'grupo'));
  create temp table asg_err (fila integer, motivo text) on commit drop;
  create temp table asg_res (fila integer, grupo_id integer, asignatura_id integer, correo text) on commit drop;
  create temp table asg_mat (cuestionario text, materia text, materia_clave text, asignatura text, decidida boolean, filas integer) on commit drop;

  -- Errores de la fila (los dos formatos)
  insert into asg_err select fila, 'Falta el correo del docente' from asg_ent where correo = '';
  insert into asg_err select fila, format('Correo mal escrito: %s', correo) from asg_ent where correo <> '' and correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
  insert into asg_err select fila, 'Falta el nombre del docente' from asg_ent where correo <> '' and nombre = '' and apellidos = '';

  if v_formato = 'plantilla' then
    insert into asg_err select fila, format('La fila es del curso %s, no del %s', curso_txt, v_curso_nombre)
      from asg_ent where coalesce(curso_txt, '') <> '' and privado.clave(curso_txt) <> privado.clave(v_curso_nombre);
    insert into asg_err select fila, 'Falta el grupo' from asg_ent where grupo_txt = '';
    insert into asg_err select fila, case when privado.grupo_valido(privado.nombre_grupo(grupo_txt))
        then format('El grupo «%s» no existe en el curso y no es de ningún nivel con encuesta de alumnos', grupo_txt)
        else format('El grupo «%s» no existe en el curso y su nombre no es válido (por ejemplo, «Y7 B»)', grupo_txt) end
      from asg_ent where grupo_txt <> '' and grupo_id is null;
    insert into asg_err select fila, 'Falta la asignatura' from asg_ent where asig_txt = '';
    insert into asg_err select e.fila, format('La asignatura «%s» no está en las encuestas del curso', e.asig_txt) from asg_ent e
      where e.asig_txt <> '' and not exists (select 1 from public.asignatura a where a.curso_id = p_curso and privado.clave(a.nombre) = privado.clave(e.asig_txt));
    insert into asg_res select e.fila, e.grupo_id, a.id, e.correo from asg_ent e
      join public.asignatura a on a.curso_id = p_curso and privado.clave(a.nombre) = privado.clave(e.asig_txt)
      where e.grupo_id is not null and e.correo <> '';
    -- Filas repetidas: error en la segunda y siguientes.
    insert into asg_err
      select fila, format('Fila repetida (igual que la fila %s)', primera) from (
        select fila, min(fila) over (partition by grupo_id, asignatura_id, correo) as primera from asg_res) x where fila <> primera;
  else
    -- Alexia: cada materia va a la pregunta de cada encuesta de alumnos en la que entra el grupo, según la correspondencia.
    insert into asg_mat
      select q.codigo, min(e.asig_txt), privado.clave_materia(e.asig_txt),
             coalesce(d.asignatura, c.asignatura), (d.cuestionario is not null or c.cuestionario_codigo is not null), count(*)
      from asg_ent e
      join public.cuestionario q on q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, e.etapa, e.nivel, e.grupo)
      left join lateral (select x ->> 'cuestionario' as cuestionario, nullif(trim(x ->> 'asignatura'), '') as asignatura
                         from jsonb_array_elements(coalesce(p_entrada -> 'correspondencias', '[]')) x
                         where x ->> 'cuestionario' = q.codigo and privado.clave_materia(x ->> 'materia') = privado.clave_materia(e.asig_txt) limit 1) d on true
      left join public.correspondencia_materia c on c.cuestionario_codigo = q.codigo and c.materia_clave = privado.clave_materia(e.asig_txt)
      where e.grupo_id is not null and e.asig_txt <> ''
      group by q.codigo, privado.clave_materia(e.asig_txt), coalesce(d.asignatura, c.asignatura), (d.cuestionario is not null or c.cuestionario_codigo is not null);
    insert into asg_err select null, format('%s: la materia «%s» va a «%s», que no es una asignatura de las encuestas del curso', m.cuestionario, m.materia, m.asignatura)
      from asg_mat m where m.asignatura is not null
        and not exists (select 1 from public.asignatura a where a.curso_id = p_curso and privado.clave(a.nombre) = privado.clave(m.asignatura));
    insert into asg_res
      select distinct on (e.grupo_id, a.id, e.correo) e.fila, e.grupo_id, a.id, e.correo
      from asg_ent e
      join public.cuestionario q on q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, e.etapa, e.nivel, e.grupo)
      join asg_mat m on m.cuestionario = q.codigo and m.materia_clave = privado.clave_materia(e.asig_txt) and m.asignatura is not null
      join public.asignatura a on a.curso_id = p_curso and privado.clave(a.nombre) = privado.clave(m.asignatura)
      where e.grupo_id is not null and e.correo <> '' and e.correo ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
      order by e.grupo_id, a.id, e.correo, e.fila;
  end if;

  -- Docentes con alguna clase: nombre, departamento (elegido, de la fila, el del curso o el del curso anterior por nombre) y situación.
  create temp table asg_doc on commit drop as
    with filas as (
      select distinct on (e.correo) e.correo, e.nombre, e.apellidos, e.departamento_txt
      from asg_ent e where e.correo in (select correo from asg_res) order by e.correo, (e.departamento_txt = ''), e.fila),
    previo as (
      select f.*, p.id as docente_id, p.nombre as nombre_antes, p.apellidos as apellidos_antes,
             coalesce(dc.departamento_id, (select d0.id from public.departamento d0 where d0.id = p.departamento_id and d0.curso_id = p_curso)) as dep_curso_antes,
             coalesce(dc.situacion, p.situacion) as situacion_antes,
             (select d2.nombre from public.departamento d2 where d2.id = coalesce(dc.departamento_id, p.departamento_id)) as dep_nombre_antes
      from filas f left join public.persona_responsable p on p.correo = f.correo
      left join public.docente_curso dc on dc.curso_id = p_curso and dc.docente_id = p.id)
    select pr.*, coalesce(nullif(p_entrada -> 'departamentos' ->> pr.correo, ''), nullif(pr.departamento_txt, ''), pr.dep_nombre_antes) as dep_pedido,
           coalesce(lower(p_entrada -> 'situaciones' ->> pr.correo), pr.situacion_antes, 'alta') as situacion,
           (select d.id from public.departamento d where d.curso_id = p_curso
              and privado.clave(d.nombre) = privado.clave(coalesce(nullif(p_entrada -> 'departamentos' ->> pr.correo, ''), nullif(pr.departamento_txt, ''), pr.dep_nombre_antes))) as departamento_id
    from previo pr;
  insert into asg_err select null, format('El departamento «%s» de %s no existe en el curso', dep_pedido, correo) from asg_doc where dep_pedido is not null and departamento_id is null;
  insert into asg_err select null, format('Situación no válida para %s: %s', correo, situacion) from asg_doc where situacion not in ('alta', 'baja');

  -- Alumnos por grupo
  create temp table asg_alu on commit drop as
    select (x ->> 'fila')::integer as fila, x ->> 'grupo' as grupo_txt, x ->> 'alumnos' as alumnos_txt, g.id as grupo_id, g.nombre as grupo, g.alumnos as antes
    from jsonb_array_elements(coalesce(p_entrada -> 'alumnos', '[]')) x
    left join asg_gru g on privado.clave(g.nombre) = privado.clave(privado.nombre_grupo(x ->> 'grupo'));
  -- En la plantilla los alumnos los escribe una persona: un grupo que no existe ni se puede crear es un error. En Alexia
  -- vienen todos los grupos del colegio (Infantil, Y1…): los que no tienen encuesta se ignoran, como sus filas de asignación.
  insert into asg_err select fila, format('Alumnos: el grupo «%s» no existe en el curso', grupo_txt) from asg_alu where grupo_id is null and v_formato = 'plantilla';
  insert into asg_err select fila, format('Alumnos de %s: «%s» no es un número válido', grupo, alumnos_txt) from asg_alu
    where grupo_id is not null and coalesce(alumnos_txt, '') !~ '^\d{1,3}$';

  select jsonb_build_object(
    'curso', v_curso_nombre,
    'formato', v_formato,
    'bloqueo', privado.asignacion_bloqueo(p_curso),
    'resumen', jsonb_build_object(
      'filas', (select count(*) from asg_ent),
      'asignaciones', (select count(*) from asg_res),
      'docentes', (select count(*) from asg_doc),
      'grupos', (select count(distinct grupo_id) from asg_res),
      'antes', (select count(*) from public.asignacion_docente where curso_id = p_curso),
      'filas_sin_encuesta', (select count(*) from asg_ent where v_formato = 'alexia' and (grupo_id is null or not exists (
          select 1 from public.cuestionario q where q.curso_id = p_curso and q.colectivo = 'alumnos'
            and privado.en_cuestionario(q, asg_ent.etapa, asg_ent.nivel, asg_ent.grupo))))),
    'grupos_nuevos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'etapa', g.etapa, 'nivel', g.nivel,
        'alumnos', (select a.alumnos_txt::integer from asg_alu a where a.grupo_id = g.id and a.alumnos_txt ~ '^\d{1,3}$' limit 1),
        'asignaciones', (select count(*) from asg_res r where r.grupo_id = g.id),
        'encuestas', coalesce((select jsonb_agg(q.codigo order by q.codigo) from public.cuestionario q
                               where q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, g.etapa, g.nivel, g.nombre)), '[]'))
        order by length(g.nivel), g.nivel, g.nombre) from asg_gru g where g.nuevo), '[]'),
    'errores', coalesce((select jsonb_agg(jsonb_build_object('fila', fila, 'motivo', motivo) order by fila nulls first, motivo) from asg_err), '[]'),
    'docentes_nuevos', coalesce((select jsonb_agg(jsonb_build_object('correo', correo, 'nombre', nombre, 'apellidos', apellidos,
        'departamento', (select nombre from public.departamento where id = asg_doc.departamento_id)) order by apellidos, nombre)
      from asg_doc where docente_id is null), '[]'),
    'sin_departamento', coalesce((select jsonb_agg(jsonb_build_object('correo', correo, 'nombre', nombre, 'apellidos', apellidos) order by apellidos)
      from asg_doc where dep_pedido is null), '[]'),
    'docentes_cambian', coalesce((select jsonb_agg(x order by x ->> 'apellidos') from (
      select jsonb_strip_nulls(jsonb_build_object('correo', correo, 'apellidos', apellidos, 'nombre', nombre,
        'nombre_antes', case when (nombre, apellidos) is distinct from (nombre_antes, apellidos_antes) and (nombre <> '' or apellidos <> '') then concat_ws(' ', nombre_antes, apellidos_antes) end,
        'departamento_antes', case when departamento_id is distinct from dep_curso_antes and dep_curso_antes is not null then (select nombre from public.departamento where id = dep_curso_antes) end,
        'departamento', case when departamento_id is distinct from dep_curso_antes and dep_curso_antes is not null then (select nombre from public.departamento where id = asg_doc.departamento_id) end,
        'situacion_antes', case when situacion is distinct from situacion_antes and situacion_antes is not null then situacion_antes end,
        'situacion', case when situacion is distinct from situacion_antes and situacion_antes is not null then situacion end)) x
      from asg_doc where docente_id is not null) y where y.x ?| array['nombre_antes', 'departamento_antes', 'situacion_antes']), '[]'),
    'docentes_sin_clases', coalesce((select jsonb_agg(jsonb_build_object('correo', p.correo, 'nombre', p.nombre, 'apellidos', p.apellidos) order by p.apellidos)
      from public.persona_responsable p where exists (select 1 from public.asignacion_docente a where a.curso_id = p_curso and a.docente_id = p.id)
        and p.correo not in (select correo from asg_doc)), '[]'),
    'sin_docente', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'asignatura', s.asignatura) order by g.nombre, s.asignatura)
      from asg_gru g
      join lateral (
        select null::text as asignatura where exists (
            select 1 from public.cuestionario q join public.pregunta_cuestionario pc on pc.cuestionario_id = q.id
            where q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, g.etapa, g.nivel, g.nombre) and pc.por_asignatura)
          and not exists (select 1 from asg_res r where r.grupo_id = g.id)
        union all
        select distinct m.asignatura from public.cuestionario q, unnest(q.asignaturas_matriz) m(asignatura)
        where q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, g.etapa, g.nivel, g.nombre)
          and exists (select 1 from asg_res r0 where r0.grupo_id = g.id)
          and not exists (select 1 from asg_res r join public.asignatura a on a.id = r.asignatura_id where r.grupo_id = g.id and privado.clave(a.nombre) = privado.clave(m.asignatura))
      ) s on true), '[]'),
    'codocencias', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'asignatura', a.nombre, 'docentes', n) order by g.nombre, a.nombre)
      from (select grupo_id, asignatura_id, count(*) as n from asg_res group by 1, 2 having count(*) > 1) c
      join asg_gru g on g.id = c.grupo_id join public.asignatura a on a.id = c.asignatura_id), '[]'),
    'materias_no_se_pregunta', coalesce((select jsonb_agg(jsonb_build_object('cuestionario', cuestionario, 'materia', materia, 'filas', filas) order by cuestionario, materia)
      from asg_mat where decidida and asignatura is null), '[]'),
    'materias_sin_decidir', coalesce((select jsonb_agg(jsonb_build_object('cuestionario', cuestionario, 'materia', materia, 'filas', filas) order by cuestionario, materia)
      from asg_mat where not decidida), '[]'),
    'alumnos', coalesce((select jsonb_agg(jsonb_build_object('grupo', grupo, 'antes', antes, 'despues', alumnos_txt::integer, 'tope', privado.tope(alumnos_txt::integer)) order by grupo)
      from asg_alu where grupo_id is not null and alumnos_txt ~ '^\d{1,3}$' and antes is distinct from alumnos_txt::integer), '[]')
  ) into v;
  return v || jsonb_build_object('puede_aplicar',
    jsonb_array_length(v -> 'errores') = 0 and jsonb_array_length(v -> 'materias_sin_decidir') = 0 and jsonb_array_length(v -> 'sin_departamento') = 0
    and (v -> 'resumen' ->> 'asignaciones')::integer > 0);
end $$;

create or replace function privado.asignacion_aplicar(p_curso smallint, p_entrada jsonb, p_niage boolean, p_motivo text) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  v jsonb := privado.asignacion_previa(p_curso, p_entrada);
  v_bloqueo text := v ->> 'bloqueo';
begin
  if not (v ->> 'puede_aplicar')::boolean then
    raise exception 'No se puede aplicar: % error(es), % materia(s) sin decidir y % docente(s) sin departamento',
      jsonb_array_length(v -> 'errores'), jsonb_array_length(v -> 'materias_sin_decidir'), jsonb_array_length(v -> 'sin_departamento') using errcode = 'P0001';
  end if;
  if v_bloqueo is not null and not p_niage then raise exception '%', v_bloqueo using errcode = 'P0001'; end if;
  if v_bloqueo is not null and coalesce(trim(p_motivo), '') = '' then
    raise exception 'Con encuestas publicadas o cerradas hace falta un motivo para cambiar la asignación' using errcode = 'P0001';
  end if;

  -- Grupos nuevos, los de la vista previa: se crean ahora y sus filas pasan a apuntar a ellos.
  insert into public.grupo (curso_id, etapa, nivel, nombre) select p_curso, etapa, nivel, nombre from pg_temp.asg_gru where nuevo;
  update pg_temp.asg_res r set grupo_id = g.id
    from pg_temp.asg_gru n join public.grupo g on g.curso_id = p_curso and g.nombre = n.nombre where n.nuevo and r.grupo_id = n.id;
  update pg_temp.asg_alu a set grupo_id = g.id
    from pg_temp.asg_gru n join public.grupo g on g.curso_id = p_curso and g.nombre = n.nombre where n.nuevo and a.grupo_id = n.id;

  -- Correspondencias decididas en la vista previa: quedan para la próxima vez.
  insert into public.correspondencia_materia (cuestionario_codigo, materia_clave, asignatura)
    select x ->> 'cuestionario', privado.clave_materia(x ->> 'materia'), nullif(trim(x ->> 'asignatura'), '')
    from jsonb_array_elements(coalesce(p_entrada -> 'correspondencias', '[]')) x
  on conflict (cuestionario_codigo, materia_clave) do update set asignatura = excluded.asignatura, actualizado_en = now();

  -- Docentes: la ficha (nombre, situación; el departamento solo si apunta a este curso o no tiene) y su departamento en el curso.
  insert into public.persona_responsable (nombre, apellidos, correo, departamento_id, situacion)
    select nombre, apellidos, correo, departamento_id, situacion from pg_temp.asg_doc
  on conflict (correo) do update set
    nombre = case when excluded.nombre <> '' or excluded.apellidos <> '' then excluded.nombre else public.persona_responsable.nombre end,
    apellidos = case when excluded.nombre <> '' or excluded.apellidos <> '' then excluded.apellidos else public.persona_responsable.apellidos end,
    situacion = excluded.situacion,
    departamento_id = case when public.persona_responsable.departamento_id is null
                             or (select curso_id from public.departamento where id = public.persona_responsable.departamento_id) = p_curso
                           then excluded.departamento_id else public.persona_responsable.departamento_id end;
  delete from public.docente_curso where curso_id = p_curso;
  insert into public.docente_curso (curso_id, docente_id, departamento_id, situacion)
    select p_curso, p.id, d.departamento_id, d.situacion from pg_temp.asg_doc d join public.persona_responsable p on p.correo = d.correo;

  delete from public.asignacion_docente where curso_id = p_curso;
  insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
    select p_curso, r.grupo_id, r.asignatura_id, p.id from pg_temp.asg_res r join public.persona_responsable p on p.correo = r.correo
  on conflict do nothing;

  -- Alumnos por grupo y topes de los enlaces de encuestas todavía en borrador.
  update public.grupo g set alumnos = a.alumnos_txt::integer from pg_temp.asg_alu a
    where a.grupo_id = g.id and a.alumnos_txt ~ '^\d{1,3}$';
  perform privado.recalcular_topes(p_curso);

  perform privado.registrar('asignacion_docente', jsonb_strip_nulls(jsonb_build_object(
    'curso', v ->> 'curso', 'formato', v ->> 'formato', 'por', case when p_niage then 'Niage' end, 'motivo', nullif(trim(p_motivo), ''),
    'asignaciones', v -> 'resumen' -> 'asignaciones', 'docentes', v -> 'resumen' -> 'docentes',
    'nuevos', jsonb_array_length(v -> 'docentes_nuevos'), 'sin_clases', jsonb_array_length(v -> 'docentes_sin_clases'),
    'cambian', jsonb_array_length(v -> 'docentes_cambian'), 'alumnos', jsonb_array_length(v -> 'alumnos'),
    'grupos_nuevos', nullif((select jsonb_agg(x -> 'grupo') from jsonb_array_elements(v -> 'grupos_nuevos') x), '[]'::jsonb))));
  return v;
end $$;

-- Estado del curso: también respuestas, enlaces y encuestas de cada grupo (para retirarlo o no).
create or replace function public.admin_asignacion_estado(p_curso text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_curso smallint;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  return jsonb_build_object(
    'curso', p_curso,
    'bloqueo', privado.asignacion_bloqueo(v_curso),
    'asignaciones', (select count(*) from public.asignacion_docente where curso_id = v_curso),
    'docentes', (select count(distinct docente_id) from public.asignacion_docente where curso_id = v_curso),
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'etapa', g.etapa, 'nivel', g.nivel, 'alumnos', g.alumnos, 'tope', privado.tope(g.alumnos),
        'asignaciones', (select count(*) from public.asignacion_docente a where a.grupo_id = g.id),
        'enlaces', (select count(*) from public.enlace_respuesta e where e.grupo_id = g.id),
        'con_respuestas', exists (select 1 from privado.respuesta r where r.grupo_id = g.id))
        order by (select orden from public.etapa e where e.codigo = g.etapa), length(g.nivel), g.nivel, g.nombre)
      from public.grupo g where g.curso_id = v_curso), '[]'),
    'asignaturas', coalesce((select jsonb_agg(nombre order by nombre) from public.asignatura where curso_id = v_curso), '[]'),
    'departamentos', coalesce((select jsonb_agg(nombre order by nombre) from public.departamento where curso_id = v_curso), '[]'),
    'cuestionarios', coalesce((select jsonb_agg(codigo order by codigo) from public.cuestionario where curso_id = v_curso and colectivo = 'alumnos'), '[]'),
    'borradores', (select count(*) from public.cuestionario where curso_id = v_curso and estado = 'borrador'),
    'cobertura', privado.cobertura_grupos(v_curso),
    'ultima', (select jsonb_build_object('fecha', r.fecha, 'detalle', r.detalle, 'usuario', coalesce(p.nombre, r.usuario_nombre, 'Niage'))
               from public.registro_actividad r left join public.usuario_perfil p on p.id = r.usuario_id
               where r.accion = 'asignacion_docente' and r.detalle ->> 'curso' = p_curso order by r.fecha desc limit 1));
end $$;

-- Grupos a mano --------------------------------------------------------------------------------------------------
create function public.admin_grupo_crear(p_curso text, p_grupo text, p_alumnos integer default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; v_nombre text := privado.nombre_grupo(p_grupo); v_nivel text; v_etapa text; v_bloqueo text;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  v_bloqueo := privado.asignacion_bloqueo(v_curso);
  if v_bloqueo is not null then raise exception '%', replace(v_bloqueo, 'la asignación ya no se cambia', 'los grupos ya no se cambian') using errcode = 'P0001'; end if;
  if not privado.grupo_valido(v_nombre) then
    raise exception 'Nombre de grupo no válido: «%» (nivel y letra, por ejemplo «Y7 B»)', coalesce(p_grupo, '') using errcode = '22023';
  end if;
  v_nivel := split_part(v_nombre, ' ', 1);
  v_etapa := privado.etapa_de_nivel(v_nivel);
  if v_etapa is null then raise exception 'El nivel % no es de ninguna etapa con encuestas de alumnos', v_nivel using errcode = '22023'; end if;
  if p_alumnos is not null and p_alumnos not between 0 and 999 then raise exception 'El número de alumnos debe ser un número de 0 a 999' using errcode = '22023'; end if;
  if exists (select 1 from public.grupo g where g.curso_id = v_curso and privado.clave(g.nombre) = privado.clave(v_nombre)) then
    raise exception 'El grupo % ya existe en el curso %', v_nombre, p_curso using errcode = 'P0001';
  end if;
  insert into public.grupo (curso_id, etapa, nivel, nombre, alumnos) values (v_curso, v_etapa, v_nivel, v_nombre, p_alumnos);
  perform privado.registrar('grupo_creado', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'grupo', v_nombre, 'etapa', v_etapa, 'alumnos', p_alumnos)));
  return jsonb_build_object('grupo', v_nombre, 'etapa', v_etapa, 'nivel', v_nivel);
end $$;

-- Retirar un grupo: nunca con respuestas. Se van su asignación docente y sus enlaces (de borradores), y sale de las
-- listas de grupos de las encuestas del curso.
create function public.admin_grupo_retirar(p_curso text, p_grupo text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; g public.grupo; v_bloqueo text; v_asig integer; v_enl integer; v_enc text[];
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  select * into g from public.grupo x where x.curso_id = v_curso and privado.clave(x.nombre) = privado.clave(privado.nombre_grupo(p_grupo));
  if not found then raise exception 'El grupo % no existe en el curso %', p_grupo, p_curso using errcode = 'P0002'; end if;
  if exists (select 1 from privado.respuesta r where r.grupo_id = g.id) then
    raise exception 'El grupo % tiene respuestas: no se puede retirar', g.nombre using errcode = 'P0001';
  end if;
  v_bloqueo := privado.asignacion_bloqueo(v_curso);
  if v_bloqueo is not null then raise exception '%', replace(v_bloqueo, 'la asignación ya no se cambia', 'los grupos ya no se cambian') using errcode = 'P0001'; end if;
  delete from public.asignacion_docente where grupo_id = g.id;
  get diagnostics v_asig = row_count;
  delete from public.enlace_respuesta where grupo_id = g.id;
  get diagnostics v_enl = row_count;
  with q as (
    update public.cuestionario set grupos = array(select x from unnest(grupos) x where privado.clave(x) <> privado.clave(g.nombre))
    where curso_id = v_curso and grupos is not null and privado.clave(g.nombre) in (select privado.clave(x) from unnest(grupos) x)
    returning codigo)
  select array_agg(codigo order by codigo) into v_enc from q;
  delete from public.grupo where id = g.id;
  perform privado.registrar('grupo_retirado', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'grupo', g.nombre,
    'asignaciones', v_asig, 'enlaces', v_enl, 'encuestas', to_jsonb(v_enc))));
  return jsonb_build_object('grupo', g.nombre, 'asignaciones', v_asig, 'enlaces', v_enl, 'encuestas', coalesce(to_jsonb(v_enc), '[]'));
end $$;

revoke execute on function privado.etapa_de_nivel(text), privado.nivel_con_encuesta(smallint, text, text), privado.grupos_efectivos(integer),
  privado.cobertura_grupos(smallint), privado.en_cuestionario(public.cuestionario, text, text, text), privado.grupo_valido(text) from public, anon, authenticated;
revoke execute on function public.admin_grupos_confirmar(integer), public.admin_cobertura_grupos(text),
  public.admin_grupo_crear(text, text, integer), public.admin_grupo_retirar(text, text) from public, anon;
grant execute on function public.admin_grupos_confirmar(integer), public.admin_cobertura_grupos(text),
  public.admin_grupo_crear(text, text, integer), public.admin_grupo_retirar(text, text) to authenticated;
