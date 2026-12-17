-- Fase 2: «Nueva encuesta» en el editor (decisión del 26/10/2026): desde cero (nombre, curso, colectivo, etapa y niveles
-- si es de alumnos, idiomas), duplicando una existente de cualquier curso o partiendo de una plantilla de 2025/26.
-- El curso de destino se crea si todavía no existe.

/** El curso con ese nombre (formato 2026/27); si no existe, se crea. */
create function privado.curso_o_crear(p_nombre text) returns smallint
language plpgsql security definer set search_path = '' as $$
declare v smallint;
begin
  if p_nombre is null or p_nombre !~ '^\d{4}/\d{2}$'
     or (substr(p_nombre, 6, 2))::int <> (substr(p_nombre, 1, 4)::int + 1) % 100 then
    raise exception 'Curso no válido (formato 2026/27)' using errcode = '22023';
  end if;
  select id into v from public.curso where nombre = p_nombre;
  if v is null then insert into public.curso (nombre) values (p_nombre) returning id into v; end if;
  return v;
end $$;

/** Encuesta nueva y vacía, en borrador. */
create function public.admin_cuestionario_nuevo(p_datos jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_curso smallint; v_id integer;
  v_col text := p_datos ->> 'colectivo';
  v_etapa text := nullif(p_datos ->> 'etapa', '');
  v_codigo text := upper(btrim(coalesce(p_datos ->> 'codigo', '')));
  v_idiomas text[] := coalesce((select array_agg(x order by x) from jsonb_array_elements_text(p_datos -> 'idiomas') x where x in ('es', 'en')), '{es}');
  v_niveles text[] := (select array_agg(x order by x) from jsonb_array_elements_text(nullif(p_datos -> 'niveles', 'null')) x);
begin
  perform privado.exigir_admin();
  if privado.vacio(p_datos ->> 'titulo') then raise exception 'La encuesta necesita un nombre' using errcode = '22023'; end if;
  if v_codigo !~ '^[A-Z0-9_]{2,30}$' then raise exception 'Código no válido (mayúsculas, números y guion bajo)' using errcode = '22023'; end if;
  if v_col is null or v_col not in ('alumnos', 'familias', 'personal') then raise exception 'Colectivo no válido' using errcode = '22023'; end if;
  if v_col = 'alumnos' and (v_etapa is null or v_etapa not in (select codigo from public.etapa)) then
    raise exception 'Una encuesta de alumnos necesita su etapa' using errcode = '22023';
  end if;
  v_idiomas := (select array_agg(distinct x order by x) from unnest(array_append(v_idiomas, 'es')) x);   -- el español siempre
  v_curso := privado.curso_o_crear(p_datos ->> 'curso');
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = v_codigo) then
    raise exception 'Ya hay una encuesta % en ese curso', v_codigo using errcode = 'P0001';
  end if;
  insert into public.cuestionario (curso_id, colectivo, etapa, codigo, titulo, titulo_en, idiomas_cargados, niveles, estado)
    values (v_curso, v_col, case when v_col = 'alumnos' then v_etapa end, v_codigo, btrim(p_datos ->> 'titulo'),
            nullif(btrim(p_datos ->> 'titulo_en'), ''), v_idiomas, case when v_col = 'alumnos' then v_niveles end, 'borrador')
    returning id into v_id;
  perform privado.registrar('cuestionario_creado', jsonb_build_object('id', v_id, 'curso', p_datos ->> 'curso', 'codigo', v_codigo, 'modo', 'desde_cero'));
  return v_id;
end $$;

/** Duplicar (o partir de una plantilla): el curso de destino se crea si no existe y se puede dar otro nombre. */
create function public.admin_cuestionario_copiar(p_id integer, p_curso text, p_codigo text, p_titulo text default null, p_modo text default 'duplicado')
returns integer
language plpgsql security definer set search_path = '' as $$
declare v_curso smallint; v_nuevo integer; v_codigo text := upper(btrim(coalesce(p_codigo, '')));
begin
  perform privado.exigir_admin();
  if not exists (select 1 from public.cuestionario where id = p_id) then raise exception 'El cuestionario no existe' using errcode = 'P0002'; end if;
  if v_codigo !~ '^[A-Z0-9_]{2,30}$' then raise exception 'Código no válido (mayúsculas, números y guion bajo)' using errcode = '22023'; end if;
  if p_modo not in ('duplicado', 'plantilla') then raise exception 'Modo no válido' using errcode = '22023'; end if;
  v_curso := privado.curso_o_crear(p_curso);
  if exists (select 1 from public.cuestionario where curso_id = v_curso and codigo = v_codigo) then
    raise exception 'Ya hay una encuesta % en ese curso', v_codigo using errcode = 'P0001';
  end if;
  v_nuevo := privado.duplicar(p_id, v_curso, v_codigo);
  if not privado.vacio(p_titulo) then update public.cuestionario set titulo = btrim(p_titulo) where id = v_nuevo; end if;
  perform privado.registrar('cuestionario_duplicado', jsonb_build_object('origen', p_id, 'nuevo', v_nuevo, 'curso', p_curso, 'codigo', v_codigo, 'modo', p_modo));
  return v_nuevo;
end $$;

revoke execute on function public.admin_cuestionario_nuevo(jsonb) from public, anon;
grant execute on function public.admin_cuestionario_nuevo(jsonb) to authenticated;
revoke execute on function public.admin_cuestionario_copiar(integer, text, text, text, text) from public, anon;
grant execute on function public.admin_cuestionario_copiar(integer, text, text, text, text) to authenticated;
