-- Fase 2: asignaturas, departamentos y responsables de un curso nuevo (decisiones del 27/10/2026).
--
-- * Al duplicar una encuesta a otro curso se copian las asignaturas que usa (respuestas, correspondencia de Alexia de su
--   código, lista de la matriz y asignación de sus grupos) y, si el curso de destino aún no los tiene, sus departamentos
--   (con su correspondencia con la encuesta de personal) y sus responsables (jefes de departamento y Equipo de
--   Individuación). Cada asignatura copiada guarda de cuál viene (asignatura_origen), para comparar entre cursos.
-- * En la vista previa de la asignación, una materia nueva de Alexia puede ir a una asignatura existente, a una nueva
--   (se crea al aplicar) o a «no se pregunta».
-- * Asignaturas y departamentos se crean, renombran (o unen) y retiran a mano; responsables, con vista previa y
--   registro. Nada con respuestas se borra. Con encuestas del curso publicadas o cerradas, no se cambian.

create table public.asignatura_origen (
  asignatura_id integer not null references public.asignatura on delete cascade,
  origen_id     integer not null references public.asignatura on delete cascade,
  primary key (asignatura_id, origen_id)
);
alter table public.asignatura_origen enable row level security;

create function privado.asignatura_con_respuestas(p_id integer) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from privado.respuesta_item where asignatura_id = p_id)
      or exists (select 1 from privado.respuesta_docente where asignatura_id = p_id)
$$;

create function privado.cursos_bloqueo(p_curso smallint, p_que text) returns void
language plpgsql stable set search_path = '' as $$
declare v text := privado.asignacion_bloqueo(p_curso);
begin
  if v is not null then raise exception '%', replace(v, 'la asignación ya no se cambia', p_que || ' ya no se cambian') using errcode = 'P0001'; end if;
end $$;

-- Asignaturas que usa una encuesta, copiadas (por nombre) en otro curso, con su origen.
create function privado.copiar_asignaturas(p_cuestionario integer, p_destino smallint) returns integer
language plpgsql security definer set search_path = '' as $$
declare c public.cuestionario; v_n integer;
begin
  select * into c from public.cuestionario where id = p_cuestionario;
  drop table if exists pg_temp.cop_asi;
  create temp table cop_asi (origen_id integer, nombre text) on commit drop;
  insert into cop_asi
    select a.id, a.nombre from public.asignatura a where a.id in (
      select ri.asignatura_id from privado.respuesta_item ri join privado.respuesta r on r.id = ri.respuesta_id where r.cuestionario_id = c.id
      union select rd.asignatura_id from privado.respuesta_docente rd join privado.respuesta r on r.id = rd.respuesta_id where r.cuestionario_id = c.id
      union select ad.asignatura_id from public.asignacion_docente ad join public.grupo g on g.id = ad.grupo_id
            where ad.curso_id = c.curso_id and c.colectivo = 'alumnos' and privado.en_cuestionario(c, g.etapa, g.nivel, g.nombre))
    union
    select (select a.id from public.asignatura a where a.curso_id = c.curso_id and privado.clave(a.nombre) = privado.clave(n)), n
    from (select m.asignatura as n from public.correspondencia_materia m where m.cuestionario_codigo = c.codigo and m.asignatura is not null
          union select x from unnest(c.asignaturas_matriz) x) y;
  insert into public.asignatura (curso_id, nombre)
    select distinct on (privado.clave(nombre)) p_destino, nombre from cop_asi x
    where not exists (select 1 from public.asignatura a where a.curso_id = p_destino and privado.clave(a.nombre) = privado.clave(x.nombre))
    order by privado.clave(nombre), origen_id nulls last;
  get diagnostics v_n = row_count;
  insert into public.asignatura_origen (asignatura_id, origen_id)
    select a.id, x.origen_id from cop_asi x join public.asignatura a on a.curso_id = p_destino and privado.clave(a.nombre) = privado.clave(x.nombre)
    where x.origen_id is not null
  on conflict do nothing;
  return v_n;
end $$;

-- Departamentos y responsables del curso anterior, si el curso nuevo aún no tiene.
create function privado.preparar_curso(p_origen smallint, p_destino smallint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_origen = p_destino then return; end if;
  if not exists (select 1 from public.departamento where curso_id = p_destino) then
    insert into public.departamento (curso_id, nombre, oficial) select p_destino, nombre, oficial from public.departamento where curso_id = p_origen;
    insert into public.departamento_equivalencia (departamento_encuesta_id, departamento_id)
      select dn1.id, dn2.id from public.departamento_equivalencia e
      join public.departamento d1 on d1.id = e.departamento_encuesta_id join public.departamento d2 on d2.id = e.departamento_id
      join public.departamento dn1 on dn1.curso_id = p_destino and dn1.nombre = d1.nombre
      join public.departamento dn2 on dn2.curso_id = p_destino and dn2.nombre = d2.nombre
      where d1.curso_id = p_origen
    on conflict do nothing;
  end if;
  if not exists (select 1 from public.cargo where curso_id = p_destino and tipo in ('jefe_departamento', 'jefe_equipo')) then
    insert into public.cargo (persona_id, curso_id, tipo, ambito)
      select persona_id, p_destino, tipo, ambito from public.cargo where curso_id = p_origen and tipo in ('jefe_departamento', 'jefe_equipo');
  end if;
end $$;

-- Duplicar: a otro curso, también asignaturas, departamentos y responsables.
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
  -- A otro curso: sus asignaturas y, si el curso aún no los tiene, departamentos y responsables del curso anterior.
  if p_curso <> c.curso_id then
    perform privado.copiar_asignaturas(c.id, p_curso);
    perform privado.preparar_curso(c.curso_id, p_curso);
  end if;
  return v_nuevo;
end $$;

-- Vista previa: también asignaturas nuevas para materias de Alexia.
create or replace function privado.asignacion_previa(p_curso smallint, p_entrada jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  v_formato text := coalesce(p_entrada ->> 'formato', 'plantilla');
  v_curso_nombre text := (select nombre from public.curso where id = p_curso);
  v jsonb;
begin
  if v_formato not in ('plantilla', 'alexia') then raise exception 'Formato no válido: %', v_formato using errcode = '22023'; end if;
  if jsonb_typeof(coalesce(p_entrada -> 'filas', '[]')) <> 'array' then raise exception 'Faltan las filas' using errcode = '22023'; end if;

  drop table if exists pg_temp.asg_asi, pg_temp.asg_gru, pg_temp.asg_ent, pg_temp.asg_res, pg_temp.asg_err, pg_temp.asg_mat, pg_temp.asg_doc, pg_temp.asg_alu;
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

  -- Asignaturas: las del curso y las nuevas decididas en la vista previa para materias de Alexia («nueva»: se crean al aplicar).
  create temp table asg_asi on commit drop as select a.id, a.nombre, false as nuevo from public.asignatura a where a.curso_id = p_curso;
  insert into asg_asi
    select -row_number() over (order by nombre), nombre, true from (
      select distinct on (privado.clave(n)) n as nombre from (
        select btrim(regexp_replace(x ->> 'asignatura', '\s+', ' ', 'g')) as n from jsonb_array_elements(coalesce(p_entrada -> 'correspondencias', '[]')) x
        where coalesce((x ->> 'nueva')::boolean, false) and btrim(coalesce(x ->> 'asignatura', '')) <> '') y
      where length(n) <= 200 and not exists (select 1 from asg_asi a where privado.clave(a.nombre) = privado.clave(y.n))) z;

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
        and not exists (select 1 from asg_asi a where privado.clave(a.nombre) = privado.clave(m.asignatura));
    insert into asg_res
      select distinct on (e.grupo_id, a.id, e.correo) e.fila, e.grupo_id, a.id, e.correo
      from asg_ent e
      join public.cuestionario q on q.curso_id = p_curso and q.colectivo = 'alumnos' and privado.en_cuestionario(q, e.etapa, e.nivel, e.grupo)
      join asg_mat m on m.cuestionario = q.codigo and m.materia_clave = privado.clave_materia(e.asig_txt) and m.asignatura is not null
      join asg_asi a on privado.clave(a.nombre) = privado.clave(m.asignatura)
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
    'asignaturas_nuevas', coalesce((select jsonb_agg(jsonb_build_object('asignatura', a.nombre,
        'encuestas', coalesce((select jsonb_agg(distinct m.cuestionario) from asg_mat m where privado.clave(m.asignatura) = privado.clave(a.nombre)), '[]'),
        'asignaciones', (select count(*) from asg_res r where r.asignatura_id = a.id)) order by a.nombre) from asg_asi a where a.nuevo), '[]'),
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
          and not exists (select 1 from asg_res r join asg_asi a on a.id = r.asignatura_id where r.grupo_id = g.id and privado.clave(a.nombre) = privado.clave(m.asignatura))
      ) s on true), '[]'),
    'codocencias', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'asignatura', a.nombre, 'docentes', n) order by g.nombre, a.nombre)
      from (select grupo_id, asignatura_id, count(*) as n from asg_res group by 1, 2 having count(*) > 1) c
      join asg_gru g on g.id = c.grupo_id join asg_asi a on a.id = c.asignatura_id), '[]'),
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

  -- Asignaturas nuevas de la vista previa.
  insert into public.asignatura (curso_id, nombre) select p_curso, nombre from pg_temp.asg_asi where nuevo;
  update pg_temp.asg_res r set asignatura_id = a.id
    from pg_temp.asg_asi n join public.asignatura a on a.curso_id = p_curso and a.nombre = n.nombre where n.nuevo and r.asignatura_id = n.id;

  -- Correspondencias decididas en la vista previa: quedan para la próxima vez.
  insert into public.correspondencia_materia (cuestionario_codigo, materia_clave, asignatura)
    select x ->> 'cuestionario', privado.clave_materia(x ->> 'materia'), nullif(btrim(regexp_replace(x ->> 'asignatura', '\s+', ' ', 'g')), '')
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
    'grupos_nuevos', nullif((select jsonb_agg(x -> 'grupo') from jsonb_array_elements(v -> 'grupos_nuevos') x), '[]'::jsonb),
    'asignaturas_nuevas', nullif((select jsonb_agg(x -> 'asignatura') from jsonb_array_elements(v -> 'asignaturas_nuevas') x), '[]'::jsonb))));
  return v;
end $$;

-- Asignaturas a mano -----------------------------------------------------------------------------------------------
create function public.admin_asignatura_crear(p_curso text, p_nombre text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; v_nombre text := btrim(regexp_replace(coalesce(p_nombre, ''), '\s+', ' ', 'g'));
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  perform privado.cursos_bloqueo(v_curso, 'las asignaturas');
  if v_nombre = '' or length(v_nombre) > 200 then raise exception 'Escribe el nombre de la asignatura (hasta 200 caracteres)' using errcode = '22023'; end if;
  if exists (select 1 from public.asignatura where curso_id = v_curso and privado.clave(nombre) = privado.clave(v_nombre)) then
    raise exception 'La asignatura «%» ya existe en el curso %', v_nombre, p_curso using errcode = 'P0001';
  end if;
  insert into public.asignatura (curso_id, nombre) values (v_curso, v_nombre);
  perform privado.registrar('asignatura_creada', jsonb_build_object('curso', p_curso, 'asignatura', v_nombre));
  return jsonb_build_object('asignatura', v_nombre);
end $$;

-- Renombrar; si el nombre nuevo ya es otra asignatura del curso, se unen (asignaciones, origen y correspondencias).
create function public.admin_asignatura_renombrar(p_curso text, p_nombre text, p_nuevo text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; a public.asignatura; o public.asignatura; v_nuevo text := btrim(regexp_replace(coalesce(p_nuevo, ''), '\s+', ' ', 'g'));
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  perform privado.cursos_bloqueo(v_curso, 'las asignaturas');
  select * into a from public.asignatura where curso_id = v_curso and nombre = p_nombre;
  if not found then raise exception 'La asignatura «%» no existe en el curso %', p_nombre, p_curso using errcode = 'P0002'; end if;
  if v_nuevo = '' or length(v_nuevo) > 200 then raise exception 'Escribe el nombre nuevo (hasta 200 caracteres)' using errcode = '22023'; end if;
  if privado.asignatura_con_respuestas(a.id) then raise exception 'La asignatura «%» tiene respuestas: no se puede renombrar', a.nombre using errcode = 'P0001'; end if;
  select * into o from public.asignatura where curso_id = v_curso and id <> a.id and privado.clave(nombre) = privado.clave(v_nuevo);
  if found then
    if privado.asignatura_con_respuestas(o.id) then raise exception 'La asignatura «%» tiene respuestas: no se le puede unir otra', o.nombre using errcode = 'P0001'; end if;
    insert into public.asignacion_docente (curso_id, grupo_id, asignatura_id, docente_id)
      select curso_id, grupo_id, o.id, docente_id from public.asignacion_docente where asignatura_id = a.id on conflict do nothing;
    delete from public.asignacion_docente where asignatura_id = a.id;
    insert into public.asignatura_origen (asignatura_id, origen_id) select o.id, origen_id from public.asignatura_origen where asignatura_id = a.id on conflict do nothing;
    delete from public.asignatura where id = a.id;
    v_nuevo := o.nombre;
  else
    update public.asignatura set nombre = v_nuevo where id = a.id;
  end if;
  -- La correspondencia de Alexia y las listas de la matriz de las encuestas del curso siguen al nombre nuevo.
  update public.correspondencia_materia set asignatura = v_nuevo, actualizado_en = now()
    where asignatura = a.nombre and cuestionario_codigo in (select codigo from public.cuestionario where curso_id = v_curso);
  update public.cuestionario set asignaturas_matriz = array(select distinct case when x = a.nombre then v_nuevo else x end from unnest(asignaturas_matriz) x)
    where curso_id = v_curso and a.nombre = any(asignaturas_matriz);
  perform privado.registrar('asignatura_renombrada', jsonb_strip_nulls(jsonb_build_object('curso', p_curso, 'antes', a.nombre, 'despues', v_nuevo,
    'unida', case when o.id is not null then true end)));
  return jsonb_build_object('asignatura', v_nuevo, 'unida', o.id is not null);
end $$;

-- Borrar: nunca con respuestas. Se van sus asignaciones; las correspondencias que iban a ella quedan sin decidir.
create function public.admin_asignatura_borrar(p_curso text, p_nombre text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; a public.asignatura; v_asig integer; v_corr integer;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  select * into a from public.asignatura where curso_id = v_curso and nombre = p_nombre;
  if not found then raise exception 'La asignatura «%» no existe en el curso %', p_nombre, p_curso using errcode = 'P0002'; end if;
  if privado.asignatura_con_respuestas(a.id) then raise exception 'La asignatura «%» tiene respuestas: no se puede borrar', a.nombre using errcode = 'P0001'; end if;
  perform privado.cursos_bloqueo(v_curso, 'las asignaturas');
  delete from public.asignacion_docente where asignatura_id = a.id;
  get diagnostics v_asig = row_count;
  delete from public.correspondencia_materia
    where asignatura = a.nombre and cuestionario_codigo in (select codigo from public.cuestionario where curso_id = v_curso);
  get diagnostics v_corr = row_count;
  update public.cuestionario set asignaturas_matriz = nullif(array_remove(asignaturas_matriz, a.nombre), '{}')
    where curso_id = v_curso and a.nombre = any(asignaturas_matriz);
  delete from public.asignatura where id = a.id;
  perform privado.registrar('asignatura_borrada', jsonb_build_object('curso', p_curso, 'asignatura', a.nombre, 'asignaciones', v_asig, 'correspondencias', v_corr));
  return jsonb_build_object('asignatura', a.nombre, 'asignaciones', v_asig, 'correspondencias', v_corr);
end $$;

-- Departamentos a mano ---------------------------------------------------------------------------------------------
create function public.admin_departamento_crear(p_curso text, p_nombre text, p_oficial boolean default true) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; v_nombre text := btrim(regexp_replace(coalesce(p_nombre, ''), '\s+', ' ', 'g'));
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  perform privado.cursos_bloqueo(v_curso, 'los departamentos');
  if v_nombre = '' or length(v_nombre) > 120 then raise exception 'Escribe el nombre del departamento (hasta 120 caracteres)' using errcode = '22023'; end if;
  if exists (select 1 from public.departamento where curso_id = v_curso and privado.clave(nombre) = privado.clave(v_nombre)) then
    raise exception 'El departamento «%» ya existe en el curso %', v_nombre, p_curso using errcode = 'P0001';
  end if;
  insert into public.departamento (curso_id, nombre, oficial) values (v_curso, v_nombre, coalesce(p_oficial, true));
  perform privado.registrar('departamento_creado', jsonb_build_object('curso', p_curso, 'departamento', v_nombre, 'oficial', coalesce(p_oficial, true)));
  return jsonb_build_object('departamento', v_nombre);
end $$;

-- Retirar: nunca con respuestas, profesores o jefe en el curso.
create function public.admin_departamento_retirar(p_curso text, p_nombre text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; d public.departamento;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  select * into d from public.departamento where curso_id = v_curso and nombre = p_nombre;
  if not found then raise exception 'El departamento «%» no existe en el curso %', p_nombre, p_curso using errcode = 'P0002'; end if;
  if exists (select 1 from privado.respuesta_item where departamento_id = d.id) then
    raise exception 'El departamento «%» tiene respuestas: no se puede retirar', d.nombre using errcode = 'P0001';
  end if;
  perform privado.cursos_bloqueo(v_curso, 'los departamentos');
  if exists (select 1 from public.docente_curso where departamento_id = d.id) or exists (select 1 from public.persona_responsable where departamento_id = d.id) then
    raise exception 'El departamento «%» tiene profesores en el curso: cámbialos de departamento con la asignación docente antes de retirarlo', d.nombre using errcode = 'P0001';
  end if;
  if exists (select 1 from public.cargo where curso_id = v_curso and tipo = 'jefe_departamento' and ambito = d.nombre) then
    raise exception 'El departamento «%» tiene jefe en el curso: quítalo antes en Responsables del curso', d.nombre using errcode = 'P0001';
  end if;
  delete from public.departamento where id = d.id;
  perform privado.registrar('departamento_retirado', jsonb_build_object('curso', p_curso, 'departamento', d.nombre));
  return jsonb_build_object('departamento', d.nombre);
end $$;

-- Estado del curso: también la lista de asignaturas y de departamentos, con su uso.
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
    'lista_asignaturas', coalesce((select jsonb_agg(jsonb_build_object('asignatura', a.nombre,
        'asignaciones', (select count(*) from public.asignacion_docente x where x.asignatura_id = a.id),
        'con_respuestas', privado.asignatura_con_respuestas(a.id),
        'encuestas', coalesce((select jsonb_agg(distinct m.cuestionario_codigo) from public.correspondencia_materia m
                               where privado.clave(m.asignatura) = privado.clave(a.nombre)
                                 and m.cuestionario_codigo in (select codigo from public.cuestionario where curso_id = v_curso)), '[]'),
        'origen', coalesce((select jsonb_agg(o.nombre || ' (' || cu.nombre || ')' order by cu.nombre, o.nombre) from public.asignatura_origen ao
                            join public.asignatura o on o.id = ao.origen_id join public.curso cu on cu.id = o.curso_id where ao.asignatura_id = a.id), '[]'))
        order by privado.clave(a.nombre)) from public.asignatura a where a.curso_id = v_curso), '[]'),
    'lista_departamentos', coalesce((select jsonb_agg(jsonb_build_object('departamento', d.nombre, 'oficial', d.oficial,
        'docentes', (select count(*) from public.docente_curso dc where dc.departamento_id = d.id),
        'con_respuestas', exists (select 1 from privado.respuesta_item ri where ri.departamento_id = d.id),
        'jefe', (select string_agg(p.nombre || ' ' || p.apellidos, ', ') from public.cargo ca join public.persona_responsable p on p.id = ca.persona_id
                 where ca.curso_id = v_curso and ca.tipo = 'jefe_departamento' and ca.ambito = d.nombre))
        order by not d.oficial, d.nombre) from public.departamento d where d.curso_id = v_curso), '[]'),
    'cuestionarios', coalesce((select jsonb_agg(codigo order by codigo) from public.cuestionario where curso_id = v_curso and colectivo = 'alumnos'), '[]'),
    'borradores', (select count(*) from public.cuestionario where curso_id = v_curso and estado = 'borrador'),
    'cobertura', privado.cobertura_grupos(v_curso),
    'ultima', (select jsonb_build_object('fecha', r.fecha, 'detalle', r.detalle, 'usuario', coalesce(p.nombre, r.usuario_nombre, 'Niage'))
               from public.registro_actividad r left join public.usuario_perfil p on p.id = r.usuario_id
               where r.accion = 'asignacion_docente' and r.detalle ->> 'curso' = p_curso order by r.fecha desc limit 1));
end $$;

-- Responsables del curso: jefes de departamento (uno por departamento oficial) y Equipo de Individuación (por tramo) ---
/*
Entrada: {"filas": [{"tipo": "jefe_departamento" | "jefe_equipo", "ambito": departamento o tramo, "correo", "nombre", "apellidos"}]}
Una fila por ámbito; sin correo, el ámbito queda sin responsable. Una persona puede tener varios ámbitos. Quien no existe
se crea con su nombre (no tiene clases ni departamento: solo el cargo).
*/
create function privado.responsables_previa(p_curso smallint, p_entrada jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare v jsonb; v_tramos text[] := array['infantil', 'y1_y5', 'y6_y9', 'y10_y12'];
begin
  drop table if exists pg_temp.rsp_ent, pg_temp.rsp_err;
  create temp table rsp_ent on commit drop as
    select row_number() over () as n, x ->> 'tipo' as tipo, btrim(coalesce(x ->> 'ambito', '')) as ambito,
           lower(btrim(coalesce(x ->> 'correo', ''))) as correo, btrim(coalesce(x ->> 'nombre', '')) as nombre, btrim(coalesce(x ->> 'apellidos', '')) as apellidos,
           p.id as persona_id, p.nombre as nombre_actual, p.apellidos as apellidos_actual
    from jsonb_array_elements(coalesce(p_entrada -> 'filas', '[]')) x
    left join public.persona_responsable p on p.correo = lower(btrim(coalesce(x ->> 'correo', '')));
  create temp table rsp_err (motivo text) on commit drop;
  insert into rsp_err select format('Tipo de responsable no válido: %s', coalesce(tipo, '(vacío)')) from rsp_ent where tipo is null or tipo not in ('jefe_departamento', 'jefe_equipo');
  insert into rsp_err select format('«%s» no es un departamento oficial del curso', ambito) from rsp_ent e
    where tipo = 'jefe_departamento' and not exists (select 1 from public.departamento d where d.curso_id = p_curso and d.oficial and d.nombre = e.ambito);
  insert into rsp_err select format('«%s» no es un tramo del Equipo de Individuación', ambito) from rsp_ent where tipo = 'jefe_equipo' and not (ambito = any(v_tramos));
  insert into rsp_err select format('%s aparece más de una vez', ambito) from rsp_ent group by tipo, ambito having count(*) > 1;
  insert into rsp_err select format('Correo mal escrito: %s', correo) from rsp_ent where correo <> '' and correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
  insert into rsp_err select format('Falta el nombre de %s (no está en la plataforma)', correo) from rsp_ent
    where correo <> '' and persona_id is null and nombre = '' and apellidos = '';
  with actual as (
    select ca.tipo::text as tipo, ca.ambito, string_agg(p.nombre || ' ' || p.apellidos, ', ') as quien, string_agg(p.correo, ',') as correo
    from public.cargo ca join public.persona_responsable p on p.id = ca.persona_id
    where ca.curso_id = p_curso and ca.tipo in ('jefe_departamento', 'jefe_equipo') group by 1, 2),
  nuevo as (
    select tipo, ambito, nullif(correo, '') as correo,
           case when correo = '' then null when persona_id is not null then nombre_actual || ' ' || apellidos_actual else concat_ws(' ', nombre, apellidos) end as quien
    from rsp_ent),
  cambios as (
    select coalesce(n.tipo, a.tipo) as tipo, coalesce(n.ambito, a.ambito) as ambito, a.quien as antes, n.quien as despues
    from nuevo n full join actual a on a.tipo = n.tipo and a.ambito = n.ambito
    where a.correo is distinct from n.correo)
  select jsonb_build_object(
    'bloqueo', privado.asignacion_bloqueo(p_curso),
    'cambios', coalesce((select jsonb_agg(jsonb_build_object('tipo', tipo, 'ambito', ambito, 'antes', antes, 'despues', despues) order by tipo, ambito) from cambios), '[]'),
    'personas_nuevas', coalesce((select jsonb_agg(distinct jsonb_build_object('correo', correo, 'nombre', nombre, 'apellidos', apellidos))
                                 from rsp_ent where correo <> '' and persona_id is null), '[]'),
    'sin_responsable', coalesce((select jsonb_agg(jsonb_build_object('tipo', tipo, 'ambito', ambito) order by tipo, ambito) from rsp_ent where correo = ''), '[]'),
    'errores', coalesce((select jsonb_agg(motivo order by motivo) from rsp_err), '[]')) into v;
  return v || jsonb_build_object('puede_aplicar', jsonb_array_length(v -> 'errores') = 0 and v ->> 'bloqueo' is null);
end $$;

create function privado.responsables_aplicar(p_curso smallint, p_entrada jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare v jsonb := privado.responsables_previa(p_curso, p_entrada);
begin
  if v ->> 'bloqueo' is not null then raise exception '%', replace(v ->> 'bloqueo', 'la asignación ya no se cambia', 'los responsables ya no se cambian') using errcode = 'P0001'; end if;
  if jsonb_array_length(v -> 'errores') > 0 then raise exception 'No se puede aplicar: % error(es)', jsonb_array_length(v -> 'errores') using errcode = 'P0001'; end if;
  insert into public.persona_responsable (nombre, apellidos, correo)
    select distinct on (correo) nombre, apellidos, correo from pg_temp.rsp_ent where correo <> '' and persona_id is null
  on conflict (correo) do nothing;
  delete from public.cargo where curso_id = p_curso and tipo in ('jefe_departamento', 'jefe_equipo');
  insert into public.cargo (persona_id, curso_id, tipo, ambito)
    select p.id, p_curso, e.tipo::public.tipo_cargo, e.ambito from pg_temp.rsp_ent e join public.persona_responsable p on p.correo = e.correo
    where e.correo <> ''
  on conflict do nothing;
  perform privado.registrar('responsables', jsonb_build_object('curso', (select nombre from public.curso where id = p_curso),
    'cambios', jsonb_array_length(v -> 'cambios'), 'nuevas', jsonb_array_length(v -> 'personas_nuevas')));
  return v;
end $$;

create function public.admin_responsables_estado(p_curso text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_curso smallint;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  return jsonb_build_object(
    'curso', p_curso,
    'bloqueo', privado.asignacion_bloqueo(v_curso),
    'filas', coalesce((select jsonb_agg(f order by f ->> 'orden') from (
        select jsonb_build_object('orden', '1' || d.nombre, 'tipo', 'jefe_departamento', 'ambito', d.nombre,
          'personas', coalesce((select jsonb_agg(jsonb_build_object('correo', p.correo, 'nombre', p.nombre, 'apellidos', p.apellidos))
                                from public.cargo ca join public.persona_responsable p on p.id = ca.persona_id
                                where ca.curso_id = v_curso and ca.tipo = 'jefe_departamento' and ca.ambito = d.nombre), '[]')) as f
        from public.departamento d where d.curso_id = v_curso and d.oficial
        union all
        select jsonb_build_object('orden', '2' || t.o, 'tipo', 'jefe_equipo', 'ambito', t.a,
          'personas', coalesce((select jsonb_agg(jsonb_build_object('correo', p.correo, 'nombre', p.nombre, 'apellidos', p.apellidos))
                                from public.cargo ca join public.persona_responsable p on p.id = ca.persona_id
                                where ca.curso_id = v_curso and ca.tipo = 'jefe_equipo' and ca.ambito = t.a), '[]'))
        from unnest(array['infantil', 'y1_y5', 'y6_y9', 'y10_y12']) with ordinality t(a, o)) x), '[]'),
    -- Para elegir: los profesores del curso y quien ya tenga algún cargo en este curso o el anterior.
    'personas', coalesce((select jsonb_agg(jsonb_build_object('correo', p.correo, 'nombre', p.nombre, 'apellidos', p.apellidos) order by p.apellidos, p.nombre)
      from public.persona_responsable p where p.correo is not null and (
        exists (select 1 from public.docente_curso dc where dc.curso_id = v_curso and dc.docente_id = p.id)
        or exists (select 1 from public.cargo ca where ca.persona_id = p.id))), '[]'),
    'ultima', (select jsonb_build_object('fecha', r.fecha, 'usuario', coalesce(u.nombre, r.usuario_nombre, 'Niage'))
               from public.registro_actividad r left join public.usuario_perfil u on u.id = r.usuario_id
               where r.accion = 'responsables' and r.detalle ->> 'curso' = p_curso order by r.fecha desc limit 1));
end $$;

create function public.admin_responsables_previa(p_curso text, p_entrada jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.responsables_previa(privado.curso_por_nombre(p_curso), p_entrada);
end $$;

create function public.admin_responsables_aplicar(p_curso text, p_entrada jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.responsables_aplicar(privado.curso_por_nombre(p_curso), p_entrada);
end $$;

revoke execute on function privado.asignatura_con_respuestas(integer), privado.cursos_bloqueo(smallint, text), privado.copiar_asignaturas(integer, smallint),
  privado.preparar_curso(smallint, smallint), privado.responsables_previa(smallint, jsonb), privado.responsables_aplicar(smallint, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_asignatura_crear(text, text), public.admin_asignatura_renombrar(text, text, text), public.admin_asignatura_borrar(text, text),
  public.admin_departamento_crear(text, text, boolean), public.admin_departamento_retirar(text, text),
  public.admin_responsables_estado(text), public.admin_responsables_previa(text, jsonb), public.admin_responsables_aplicar(text, jsonb) from public, anon;
grant execute on function public.admin_asignatura_crear(text, text), public.admin_asignatura_renombrar(text, text, text), public.admin_asignatura_borrar(text, text),
  public.admin_departamento_crear(text, text, boolean), public.admin_departamento_retirar(text, text),
  public.admin_responsables_estado(text), public.admin_responsables_previa(text, jsonb), public.admin_responsables_aplicar(text, jsonb) to authenticated;
