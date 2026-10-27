-- Asignación docente desde la administración (Fase 2, decisión del 27/10/2026), por curso.
-- El navegador lee el Excel (plantilla o listado de Alexia) y manda las filas; el fichero no se sube ni se guarda.
-- Toda la comprobación está aquí, y la usan la pantalla y el script de Niage (etl/cargar_asignaciones.py):
--   privado.asignacion_previa: compara con lo guardado y devuelve docentes nuevos, que dejan de tener clases o cambian,
--     grupos sin docente, codocencias, materias de Alexia y errores fila a fila. No escribe nada.
--   privado.asignacion_aplicar: vuelve a comprobar y sustituye la asignación del curso en una sola operación.
-- Reglas: los errores bloquean; codocencias y materias «no se pregunta» solo informan. Con alguna encuesta del curso
-- publicada o cerrada, la web no aplica: solo Niage, con motivo, que queda en el registro.

-- Departamento por curso (la ficha de la persona solo guardaba uno; los informes de 2025/26 lo siguen leyendo de ahí).
create table public.docente_curso (
  curso_id        smallint not null references public.curso on delete cascade,
  docente_id      integer not null references public.persona_responsable on delete cascade,
  departamento_id integer references public.departamento,
  situacion       text not null default 'alta' check (situacion in ('alta', 'baja')),
  primary key (curso_id, docente_id)
);
alter table public.docente_curso enable row level security;
insert into public.docente_curso (curso_id, docente_id, departamento_id, situacion)
  select distinct a.curso_id, p.id, case when d.curso_id = a.curso_id then p.departamento_id end, p.situacion
  from public.asignacion_docente a join public.persona_responsable p on p.id = a.docente_id
  left join public.departamento d on d.id = p.departamento_id
on conflict do nothing;

-- Alumnos por grupo: fija el tope de cada enlace (alumnos más un 10 %, mínimo 2).
alter table public.grupo add column alumnos smallint check (alumnos between 0 and 999);
create function privado.tope(p_alumnos integer) returns integer
language sql immutable set search_path = '' as $$
  select case when p_alumnos is null then null else p_alumnos + greatest(2, ceil(p_alumnos * 0.1)::integer) end
$$;

-- Materia de Alexia -> asignatura de la encuesta, por cuestionario (por su código, estable de un curso a otro).
-- asignatura nula: «no se pregunta» en esa encuesta. Copiada de etl/convertir_alexia_2526.py (CORRESPONDENCIA).
create table public.correspondencia_materia (
  cuestionario_codigo text not null,
  materia_clave       text not null,
  asignatura          text,
  actualizado_en      timestamptz not null default now(),
  primary key (cuestionario_codigo, materia_clave)
);
alter table public.correspondencia_materia enable row level security;
insert into public.correspondencia_materia (cuestionario_codigo, materia_clave, asignatura) values
  ('ALU_Y2Y5', 'adquisicion de lengua espanola', 'Español'),
  ('ALU_Y2Y5', 'ajedrez', 'Ajedrez o conjunto instrumental o mateolímpicos o teatro'),
  ('ALU_Y2Y5', 'arabe', 'Árabe'),
  ('ALU_Y2Y5', 'artes visuales', 'Artes visuales'),
  ('ALU_Y2Y5', 'chino', 'Chino'),
  ('ALU_Y2Y5', 'ciencias naturales y sociales', 'Ciencias'),
  ('ALU_Y2Y5', 'conjunto instrumental', 'Ajedrez o conjunto instrumental o mateolímpicos o teatro'),
  ('ALU_Y2Y5', 'dramatizacion', 'Dramatización'),
  ('ALU_Y2Y5', 'educacion personal, social y fisica', 'Educación física'),
  ('ALU_Y2Y5', 'exposicion', 'Exposición pep'),
  ('ALU_Y2Y5', 'frances', 'Francés'),
  ('ALU_Y2Y5', 'lengua espanola y literatura', 'Lengua española'),
  ('ALU_Y2Y5', 'lengua inglesa y literatura', 'Inglés'),
  ('ALU_Y2Y5', 'matematicas', 'Matemáticas'),
  ('ALU_Y2Y5', 'mateolimpicos', 'Ajedrez o conjunto instrumental o mateolímpicos o teatro'),
  ('ALU_Y2Y5', 'musica', 'Música (grupo completo)'),
  ('ALU_Y2Y5', 'steam', 'Steam'),
  ('ALU_Y2Y5', 'teatro', 'Ajedrez o conjunto instrumental o mateolímpicos o teatro'),
  ('ALU_Y6Y9', 'adquisicion de lengua espanola', 'Español'),
  ('ALU_Y6Y9', 'adquisicion de lengua inglesa', 'Inglés o adquisición de inglés'),
  ('ALU_Y6Y9', 'aleman', 'Alemán'),
  ('ALU_Y6Y9', 'artes visuales', 'Artes visuales'),
  ('ALU_Y6Y9', 'chino', 'Chino'),
  ('ALU_Y6Y9', 'ciencias', 'Ciencias'),
  ('ALU_Y6Y9', 'diseno', 'Diseño'),
  ('ALU_Y6Y9', 'educacion fisica y de la salud', 'Educación física'),
  ('ALU_Y6Y9', 'educacion fisica y para la salud', 'Educación física'),
  ('ALU_Y6Y9', 'frances', 'Francés'),
  ('ALU_Y6Y9', 'individuos y sociedades (ciencias sociales)', 'Individuos y sociedades'),
  ('ALU_Y6Y9', 'lengua espanola y literatura', 'Lengua española o lengua adaptada'),
  ('ALU_Y6Y9', 'lengua espanola y literatura- adaptada', 'Lengua española o lengua adaptada'),
  ('ALU_Y6Y9', 'lengua inglesa y literatura', 'Inglés o adquisición de inglés'),
  ('ALU_Y6Y9', 'matematicas', 'Matemáticas'),
  ('ALU_Y6Y9', 'musica', 'Música o música pim'),
  ('ALU_Y6Y9', 'musica pim', 'Música o música pim'),
  ('ALU_Y6Y10', 'adquisicion de lengua espanola', 'Francés o alemán o chino o árabe o español b'),
  ('ALU_Y6Y10', 'adquisicion de lengua inglesa', 'Adquisición de inglés o lengua inglesa y literatura'),
  ('ALU_Y6Y10', 'aleman', 'Francés o alemán o chino o árabe o español b'),
  ('ALU_Y6Y10', 'arabe', 'Francés o alemán o chino o árabe o español b'),
  ('ALU_Y6Y10', 'artes visuales', 'Artes visuales o música o pim'),
  ('ALU_Y6Y10', 'chino', 'Francés o alemán o chino o árabe o español b'),
  ('ALU_Y6Y10', 'ciencias', 'Ciencias'),
  ('ALU_Y6Y10', 'diseno', 'Diseño'),
  ('ALU_Y6Y10', 'educacion fisica y de la salud', 'Educación física en español o en inglés'),
  ('ALU_Y6Y10', 'educacion fisica y para la salud', 'Educación física en español o en inglés'),
  ('ALU_Y6Y10', 'frances', 'Francés o alemán o chino o árabe o español b'),
  ('ALU_Y6Y10', 'individuos y sociedades (ciencias sociales)', 'Individuos y sociedades'),
  ('ALU_Y6Y10', 'lengua espanola y literatura', 'Lengua española y literatura o lengua adaptada'),
  ('ALU_Y6Y10', 'lengua espanola y literatura- adaptada', 'Lengua española y literatura o lengua adaptada'),
  ('ALU_Y6Y10', 'lengua inglesa y literatura', 'Adquisición de inglés o lengua inglesa y literatura'),
  ('ALU_Y6Y10', 'matematicas', 'Matemáticas'),
  ('ALU_Y6Y10', 'musica', 'Artes visuales o música o pim'),
  ('ALU_Y6Y10', 'musica pim', 'Artes visuales o música o pim'),
  ('ALU_Y6Y10', 'planificacion y reflexion', 'Planificación y reflexión'),
  ('ALU_Y6Y10', 'programacion', 'Programación'),
  ('ALU_Y6Y10', 'proyecto personal', 'Proyecto personal'),
  ('ALU_Y10', 'adquisicion de lengua espanola', 'Lengua española b'),
  ('ALU_Y10', 'adquisicion de lengua inglesa', 'Inglés o adquisición de lengua inglesa'),
  ('ALU_Y10', 'aleman', 'Alemán'),
  ('ALU_Y10', 'artes visuales', 'Artes visuales'),
  ('ALU_Y10', 'chino', 'Chino'),
  ('ALU_Y10', 'ciencias', 'Ciencias'),
  ('ALU_Y10', 'diseno', 'Diseño'),
  ('ALU_Y10', 'educacion fisica y de la salud', 'Educación física'),
  ('ALU_Y10', 'educacion fisica y para la salud', 'Educación física'),
  ('ALU_Y10', 'frances', 'Francés'),
  ('ALU_Y10', 'individuos y sociedades (ciencias sociales)', 'Individuos y sociedades'),
  ('ALU_Y10', 'lengua espanola y literatura', 'Lengua española'),
  ('ALU_Y10', 'lengua espanola y literatura- adaptada', 'Lengua española'),
  ('ALU_Y10', 'lengua inglesa y literatura', 'Inglés o adquisición de lengua inglesa'),
  ('ALU_Y10', 'matematicas', 'Matemáticas'),
  ('ALU_Y10', 'musica', 'Música'),
  ('ALU_Y11', 'anatomia aplicada i', 'Anatomía aplicada'),
  ('ALU_Y11', 'biologia i hsd', 'Biología i o biología ns'),
  ('ALU_Y11', 'biologia ns', 'Biología i o biología ns'),
  ('ALU_Y11', 'creatividad, actividad y servicio', 'Cas'),
  ('ALU_Y11', 'derecho y relaciones internacionales', 'Derecho y relaciones internacionales'),
  ('ALU_Y11', 'dibujo tecnico i', 'Dibujo técnico i'),
  ('ALU_Y11', 'diseno asistido por ordenador (cad)', 'Diseño asistido por ordenador (cad)'),
  ('ALU_Y11', 'economia', 'Economía'),
  ('ALU_Y11', 'espanol a literatura nm', 'Lengua española y literatura o español a literatura nm o español b'),
  ('ALU_Y11', 'espanol b adquisicion nm', 'Lengua española y literatura o español a literatura nm o español b'),
  ('ALU_Y11', 'fisica i hsd', 'Física i o física ns'),
  ('ALU_Y11', 'fisica ns', 'Física i o física ns'),
  ('ALU_Y11', 'frances i', 'Francés'),
  ('ALU_Y11', 'historia de america', 'Historia de américa o historia nm'),
  ('ALU_Y11', 'historia nm', 'Historia de américa o historia nm'),
  ('ALU_Y11', 'ingles a lengua y literatura ns', 'Inglés'),
  ('ALU_Y11', 'ingles b adquisicion ns', 'Inglés'),
  ('ALU_Y11', 'ingles i hsd', 'Inglés'),
  ('ALU_Y11', 'lengua espanola y literatura', 'Lengua española y literatura o español a literatura nm o español b'),
  ('ALU_Y11', 'matematicas aplicadas a las cc.ss. i', 'Matemáticas i o matemáticas apl. cc.ss. i o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y11', 'matematicas i hsd', 'Matemáticas i o matemáticas apl. cc.ss. i o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y11', 'matematicas: analisis y enfoques nm', 'Matemáticas i o matemáticas apl. cc.ss. i o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y11', 'matematicas: analisis y enfoques ns', 'Matemáticas i o matemáticas apl. cc.ss. i o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y11', 'quimica i hsd', 'Química'),
  ('ALU_Y11', 'quimica nm', 'Química'),
  ('ALU_Y11', 'quimica ns', 'Química'),
  ('ALU_Y11', 'teoria del conocimiento', 'Teoría del conocimiento'),
  ('ALU_Y12', 'ampliacion mataplccss', 'Ampliación de matemáticas aplicadas a las cc.ss.'),
  ('ALU_Y12', 'biologia ii hsd', 'Biología o biología nm o biología ns'),
  ('ALU_Y12', 'biologia nm', 'Biología o biología nm o biología ns'),
  ('ALU_Y12', 'biologia ns', 'Biología o biología nm o biología ns'),
  ('ALU_Y12', 'dibujo artistico ii', 'Dibujo artístico ii'),
  ('ALU_Y12', 'dibujo tecnico ii', 'Dibujo técnico ii'),
  ('ALU_Y12', 'diseno asistido por ordenador (cad)', 'Diseño asistido por ordenador (cad)'),
  ('ALU_Y12', 'empresa y diseno de modelos de negocio', 'Empresa y diseño de modelos de negocio o gestión empresarial nm'),
  ('ALU_Y12', 'espanol a literatura nm', 'Lengua española y literatura o literatura nm o literatura ns'),
  ('ALU_Y12', 'espanol a literatura ns', 'Lengua española y literatura o literatura nm o literatura ns'),
  ('ALU_Y12', 'espanol b adquisicion ns', 'Español b ns'),
  ('ALU_Y12', 'fisica ii hsd', 'Física o física ns'),
  ('ALU_Y12', 'fisica ns', 'Física o física ns'),
  ('ALU_Y12', 'frances ii', 'Francés'),
  ('ALU_Y12', 'fundamentos artisticos ii', 'Fundamentos artísticos ii'),
  ('ALU_Y12', 'geografia ii hsd', 'Geografía ii'),
  ('ALU_Y12', 'gestion empresarial nm', 'Empresa y diseño de modelos de negocio o gestión empresarial nm'),
  ('ALU_Y12', 'historia del arte ii', 'Historia del arte'),
  ('ALU_Y12', 'ingles a lengua y literatura ns', 'Inglés o inglés a ns o inglés b ns'),
  ('ALU_Y12', 'ingles b adquisicion ns', 'Inglés o inglés a ns o inglés b ns'),
  ('ALU_Y12', 'ingles ii hsd', 'Inglés o inglés a ns o inglés b ns'),
  ('ALU_Y12', 'lengua espanola y literatura hsd', 'Lengua española y literatura o literatura nm o literatura ns'),
  ('ALU_Y12', 'matematicas aplicadas a las ciencias sociales ii', 'Matemáticas ii o matemáticas apl. cc.ss. ii o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y12', 'matematicas ii hsd', 'Matemáticas ii o matemáticas apl. cc.ss. ii o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y12', 'matematicas: analisis y enfoques nm', 'Matemáticas ii o matemáticas apl. cc.ss. ii o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y12', 'matematicas: analisis y enfoques ns', 'Matemáticas ii o matemáticas apl. cc.ss. ii o matemáticas: análisis y enfoques nm o matemáticas: análisis y enfoques ns'),
  ('ALU_Y12', 'politica global ns', 'Política global ns'),
  ('ALU_Y12', 'quimica ii hsd', 'Química o química nm o química ns'),
  ('ALU_Y12', 'quimica nm', 'Química o química nm o química ns'),
  ('ALU_Y12', 'quimica ns', 'Química o química nm o química ns'),
  ('ALU_Y12', 'teoria del conocimiento', 'Teoría del conocimiento');

-- Claves de comparación: sin acentos, minúsculas, espacios simples (como etl/encuesta_facil.py).
create function privado.clave(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(lower(translate(trim(coalesce(p, '')),
    'áéíóúàèìòùâêîôûäëïöüñçÁÉÍÓÚÀÈÌÒÙÂÊÎÔÛÄËÏÖÜÑÇ', 'aeiouaeiouaeiouaeiouncAEIOUAEIOUAEIOUAEIOUNC')), '\s+', ' ', 'g')
$$;
-- Materia de Alexia sin el sufijo de nivel («Matemáticas-Y7»).
create function privado.clave_materia(p text) returns text
language sql immutable set search_path = '' as $$
  select privado.clave(regexp_replace(coalesce(p, ''), '-\s*Y\d{1,2}\s*$', ''))
$$;
-- Grupo escrito de cualquier forma («Y7-B», «Y7B», «Y7 B.Comp») -> «Y7 B».
create function privado.nombre_grupo(p text) returns text
language sql immutable set search_path = '' as $$
  select coalesce((select upper(m[1]) || ' ' || upper(m[2]) from regexp_match(trim(coalesce(p, '')), '^(Y\d{1,2})[-\s]*([A-Za-z])(\.Comp)?$', 'i') m), trim(coalesce(p, '')))
$$;

create function privado.curso_por_nombre(p_curso text) returns smallint
language plpgsql stable set search_path = '' as $$
declare v smallint;
begin
  select id into v from public.curso where nombre = p_curso;
  if v is null then raise exception 'El curso % no existe', p_curso using errcode = 'P0002'; end if;
  return v;
end $$;

create function privado.asignacion_bloqueo(p_curso smallint) returns text
language sql stable set search_path = '' as $$
  select case when count(*) = 0 then null else
    format('Hay %s encuesta(s) del curso publicada(s) o cerrada(s) (%s): la asignación ya no se cambia desde aquí', count(*), string_agg(codigo, ', ' order by codigo)) end
  from public.cuestionario where curso_id = p_curso and estado in ('publicada', 'cerrada')
$$;

/*
Entrada (jsonb):
  formato:          'plantilla' | 'alexia'
  filas:            plantilla: [{fila, curso, grupo, asignatura, apellidos, nombre, correo, departamento}]
                    alexia:    [{fila, grupo, materia, apellidos, nombre, correo}]
  alumnos:          [{fila?, grupo, alumnos}]
  departamentos:    {correo: departamento}   (elegidos en la vista previa para quien no lo tiene)
  situaciones:      {correo: 'alta' | 'baja'}
  correspondencias: [{cuestionario, materia, asignatura | null}]   (decididas en la vista previa)
*/
create function privado.asignacion_previa(p_curso smallint, p_entrada jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  v_formato text := coalesce(p_entrada ->> 'formato', 'plantilla');
  v_curso_nombre text := (select nombre from public.curso where id = p_curso);
  v jsonb;
begin
  if v_formato not in ('plantilla', 'alexia') then raise exception 'Formato no válido: %', v_formato using errcode = '22023'; end if;
  if jsonb_typeof(coalesce(p_entrada -> 'filas', '[]')) <> 'array' then raise exception 'Faltan las filas' using errcode = '22023'; end if;

  drop table if exists pg_temp.asg_ent, pg_temp.asg_res, pg_temp.asg_err, pg_temp.asg_mat, pg_temp.asg_doc, pg_temp.asg_alu;
  create temp table asg_ent on commit drop as
    select (x ->> 'fila')::integer as fila, x ->> 'curso' as curso_txt, trim(coalesce(x ->> 'grupo', '')) as grupo_txt,
           trim(coalesce(x ->> 'asignatura', x ->> 'materia', '')) as asig_txt,
           trim(coalesce(x ->> 'apellidos', '')) as apellidos, trim(coalesce(x ->> 'nombre', '')) as nombre,
           lower(trim(coalesce(x ->> 'correo', ''))) as correo, trim(coalesce(x ->> 'departamento', '')) as departamento_txt,
           g.id as grupo_id, g.nombre as grupo, g.etapa, g.nivel
    from jsonb_array_elements(p_entrada -> 'filas') x
    left join public.grupo g on g.curso_id = p_curso and privado.clave(g.nombre) = privado.clave(privado.nombre_grupo(x ->> 'grupo'));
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
    insert into asg_err select fila, format('El grupo «%s» no existe en el curso', grupo_txt) from asg_ent where grupo_txt <> '' and grupo_id is null;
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
    -- Alexia: cada materia va a la pregunta de cada encuesta de alumnos del grupo, según la correspondencia.
    insert into asg_mat
      select q.codigo, min(e.asig_txt), privado.clave_materia(e.asig_txt),
             coalesce(d.asignatura, c.asignatura), (d.cuestionario is not null or c.cuestionario_codigo is not null), count(*)
      from asg_ent e
      join public.cuestionario q on q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = e.etapa
                                 and (q.niveles is null or e.nivel = any(q.niveles))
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
      join public.cuestionario q on q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = e.etapa and (q.niveles is null or e.nivel = any(q.niveles))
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
    left join public.grupo g on g.curso_id = p_curso and privado.clave(g.nombre) = privado.clave(privado.nombre_grupo(x ->> 'grupo'));
  -- En la plantilla los alumnos los escribe una persona: un grupo que no existe es un error. En Alexia vienen todos los
  -- grupos del colegio (Infantil, Y1…): los que no tienen encuesta se ignoran, como sus filas de asignación.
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
          select 1 from public.cuestionario q where q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = asg_ent.etapa
            and (q.niveles is null or asg_ent.nivel = any(q.niveles)))))),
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
      from public.grupo g
      join lateral (
        select null::text as asignatura where exists (
            select 1 from public.cuestionario q join public.pregunta_cuestionario pc on pc.cuestionario_id = q.id
            where q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = g.etapa and (q.niveles is null or g.nivel = any(q.niveles)) and pc.por_asignatura)
          and not exists (select 1 from asg_res r where r.grupo_id = g.id)
        union all
        select distinct m.asignatura from public.cuestionario q, unnest(q.asignaturas_matriz) m(asignatura)
        where q.curso_id = p_curso and q.colectivo = 'alumnos' and q.etapa = g.etapa and (q.niveles is null or g.nivel = any(q.niveles))
          and exists (select 1 from asg_res r0 where r0.grupo_id = g.id)
          and not exists (select 1 from asg_res r join public.asignatura a on a.id = r.asignatura_id where r.grupo_id = g.id and privado.clave(a.nombre) = privado.clave(m.asignatura))
      ) s on true
      where g.curso_id = p_curso), '[]'),
    'codocencias', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'asignatura', a.nombre, 'docentes', n) order by g.nombre, a.nombre)
      from (select grupo_id, asignatura_id, count(*) as n from asg_res group by 1, 2 having count(*) > 1) c
      join public.grupo g on g.id = c.grupo_id join public.asignatura a on a.id = c.asignatura_id), '[]'),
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

create function privado.asignacion_aplicar(p_curso smallint, p_entrada jsonb, p_niage boolean, p_motivo text) returns jsonb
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
  update public.grupo g set alumnos = a.alumnos_txt::integer from pg_temp.asg_alu a where a.grupo_id = g.id;
  perform privado.recalcular_topes(p_curso);

  perform privado.registrar('asignacion_docente', jsonb_strip_nulls(jsonb_build_object(
    'curso', v ->> 'curso', 'formato', v ->> 'formato', 'por', case when p_niage then 'Niage' end, 'motivo', nullif(trim(p_motivo), ''),
    'asignaciones', v -> 'resumen' -> 'asignaciones', 'docentes', v -> 'resumen' -> 'docentes',
    'nuevos', jsonb_array_length(v -> 'docentes_nuevos'), 'sin_clases', jsonb_array_length(v -> 'docentes_sin_clases'),
    'cambian', jsonb_array_length(v -> 'docentes_cambian'), 'alumnos', jsonb_array_length(v -> 'alumnos'))));
  return v;
end $$;

create function privado.recalcular_topes(p_curso smallint) returns void
language sql volatile set search_path = '' as $$
  update public.enlace_respuesta e set tope = privado.tope(g.alumnos)
  from public.grupo g, public.cuestionario q
  where e.grupo_id = g.id and q.id = e.cuestionario_id and q.curso_id = p_curso and q.estado = 'borrador' and g.alumnos is not null
$$;

-- Públicas: administración con doble factor (web) y servicio (script de Niage) -----------------------------------
create function public.admin_asignacion_previa(p_curso text, p_entrada jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.asignacion_previa(privado.curso_por_nombre(p_curso), p_entrada);
end $$;

create function public.admin_asignacion_aplicar(p_curso text, p_entrada jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.asignacion_aplicar(privado.curso_por_nombre(p_curso), p_entrada, false, null);
end $$;

create function public.niage_asignacion_previa(p_curso text, p_entrada jsonb) returns jsonb
language sql volatile security definer set search_path = '' as $$
  select privado.asignacion_previa(privado.curso_por_nombre(p_curso), p_entrada)
$$;

create function public.niage_asignacion_aplicar(p_curso text, p_entrada jsonb, p_motivo text) returns jsonb
language sql volatile security definer set search_path = '' as $$
  select privado.asignacion_aplicar(privado.curso_por_nombre(p_curso), p_entrada, true, p_motivo)
$$;

-- Estado del curso para la pantalla: lo cargado, alumnos por grupo, listas para la plantilla y la última carga.
create function public.admin_asignacion_estado(p_curso text) returns jsonb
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
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.nombre, 'etapa', g.etapa, 'alumnos', g.alumnos, 'tope', privado.tope(g.alumnos),
        'asignaciones', (select count(*) from public.asignacion_docente a where a.grupo_id = g.id)) order by g.etapa, length(g.nivel), g.nivel, g.nombre)
      from public.grupo g where g.curso_id = v_curso), '[]'),
    'asignaturas', coalesce((select jsonb_agg(nombre order by nombre) from public.asignatura where curso_id = v_curso), '[]'),
    'departamentos', coalesce((select jsonb_agg(nombre order by nombre) from public.departamento where curso_id = v_curso), '[]'),
    'cuestionarios', coalesce((select jsonb_agg(codigo order by codigo) from public.cuestionario where curso_id = v_curso and colectivo = 'alumnos'), '[]'),
    'ultima', (select jsonb_build_object('fecha', r.fecha, 'detalle', r.detalle, 'usuario', coalesce(p.nombre, r.usuario_nombre, 'Niage'))
               from public.registro_actividad r left join public.usuario_perfil p on p.id = r.usuario_id
               where r.accion = 'asignacion_docente' and r.detalle ->> 'curso' = p_curso order by r.fecha desc limit 1));
end $$;

-- Contenido de la plantilla del curso, rellena con lo que hay (para corregir y volver a subir).
create function public.admin_asignacion_plantilla(p_curso text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_curso smallint;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  return jsonb_build_object(
    'filas', coalesce((select jsonb_agg(jsonb_build_array(p_curso, g.nombre, a.nombre, p.apellidos, p.nombre, p.correo, d.nombre)
        order by length(g.nivel), g.nivel, g.nombre, a.nombre, p.apellidos)
      from public.asignacion_docente x join public.grupo g on g.id = x.grupo_id join public.asignatura a on a.id = x.asignatura_id
      join public.persona_responsable p on p.id = x.docente_id
      left join public.docente_curso dc on dc.curso_id = v_curso and dc.docente_id = p.id left join public.departamento d on d.id = dc.departamento_id
      where x.curso_id = v_curso), '[]'),
    'alumnos', coalesce((select jsonb_agg(jsonb_build_array(g.nombre, g.alumnos) order by length(g.nivel), g.nivel, g.nombre)
      from public.grupo g where g.curso_id = v_curso), '[]'));
end $$;

-- Alumnos por grupo editados en la pantalla (sin subir fichero).
create function public.admin_alumnos_guardar(p_curso text, p_alumnos jsonb) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare v_curso smallint; v_n integer;
begin
  perform privado.exigir_admin();
  v_curso := privado.curso_por_nombre(p_curso);
  if exists (select 1 from jsonb_array_elements(p_alumnos) x where coalesce(x ->> 'alumnos', '') !~ '^\d{1,3}$' and x ->> 'alumnos' is not null) then
    raise exception 'El número de alumnos debe ser un número de 0 a 999' using errcode = '22023';
  end if;
  update public.grupo g set alumnos = (x ->> 'alumnos')::smallint
  from jsonb_array_elements(p_alumnos) x where g.curso_id = v_curso and g.nombre = x ->> 'grupo' and g.alumnos is distinct from (x ->> 'alumnos')::smallint;
  get diagnostics v_n = row_count;
  perform privado.recalcular_topes(v_curso);
  if v_n > 0 then perform privado.registrar('alumnos_por_grupo', jsonb_build_object('curso', p_curso, 'grupos', v_n)); end if;
  return v_n;
end $$;

-- Enlaces nuevos: con el tope que fija el número de alumnos del grupo, si se conoce.
CREATE OR REPLACE FUNCTION public.admin_enlaces_generar(p_cuestionario integer)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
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
    insert into public.enlace_respuesta (cuestionario_id, token, grupo_id, tope)
      select v.id, privado.token(), g.id, privado.tope(g.alumnos) from public.grupo g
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
end $function$;

revoke execute on function public.admin_asignacion_previa(text, jsonb), public.admin_asignacion_aplicar(text, jsonb),
  public.admin_asignacion_estado(text), public.admin_asignacion_plantilla(text), public.admin_alumnos_guardar(text, jsonb) from public, anon;
grant execute on function public.admin_asignacion_previa(text, jsonb), public.admin_asignacion_aplicar(text, jsonb),
  public.admin_asignacion_estado(text), public.admin_asignacion_plantilla(text), public.admin_alumnos_guardar(text, jsonb) to authenticated;
revoke execute on function public.niage_asignacion_previa(text, jsonb), public.niage_asignacion_aplicar(text, jsonb, text) from public, anon, authenticated;
grant execute on function public.niage_asignacion_previa(text, jsonb), public.niage_asignacion_aplicar(text, jsonb, text) to service_role;
