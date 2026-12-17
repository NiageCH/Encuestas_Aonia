-- Fase 3: evolución entre cursos (preparada sin datos históricos; 17/12/2026).
--
-- public.evolucion devuelve, curso a curso, el mismo resultado que daría la vista de ese curso: cada curso se calcula con
-- public.resultados, así que lleva los mismos permisos y el mismo criterio de anonimato de cada rol (mínimo de 5 con
-- supresión complementaria para la coordinación; Dirección y administración con la marca «menos de 5»). Los cursos son
-- poblaciones distintas: un curso no permite despejar una celda oculta de otro.
--
-- Solo cursos con alguna encuesta de satisfacción cerrada del colectivo (una encuesta abierta no sale nunca).
-- Una pregunta se sigue entre cursos por su código. Si cambió de escala (pregunta.anterior_id con cambio «escala»), el
-- curso en que tenía la otra escala sale con esa pregunta y la marca cambio_escala, para enseñarla con aviso. Los
-- cambios de «sentido» y las «fusiones» no se unen: ese curso sale sin datos de esa pregunta.

create or replace function public.evolucion(p_filtro jsonb, p_metrica jsonb, p_dimensiones text[] default '{}')
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_perfil  public.usuario_perfil := permisos.exigir();   -- solo con sesión: nunca desde un enlace personal
  v_filtro  jsonb := coalesce(p_filtro, '{}');
  v_col     text := v_filtro ->> 'colectivo';
  v_tipo    text := p_metrica ->> 'tipo';
  v_serie   jsonb := '[]';
  v_curso   record;
  v_cod     text;
  v_usado   text;
  v_cambio  boolean;
  v_esc     jsonb;
  v_escs    jsonb;
  v_met     jsonb;
  v_r       jsonb;
  v_salto   integer;
begin
  if v_filtro ? 'curso' then
    raise exception 'La evolución recorre todos los cursos: el filtro no lleva curso' using errcode = '22023';
  end if;
  if v_col is null or v_col not in ('alumnos', 'familias', 'personal') then
    raise exception 'Colectivo no válido: %', coalesce(v_col, '(vacío)') using errcode = '22023';
  end if;
  if v_tipo is null or v_tipo not in ('pregunta', 'bloque', 'personas', 'recomendacion') then
    raise exception 'Métrica no válida para la evolución' using errcode = '22023';
  end if;

  for v_curso in
    select cu.id, cu.nombre from public.curso cu
    where exists (select 1 from public.cuestionario c
                  where c.curso_id = cu.id and c.colectivo = v_col and c.estado = 'cerrada' and c.tipo = 'satisfaccion')
    order by cu.nombre
  loop
    v_met := p_metrica;
    v_usado := null; v_cambio := false; v_esc := null; v_escs := null;
    if v_tipo = 'pregunta' then
      -- La pregunta en ese curso: la misma o, siguiendo los cambios de escala, la que la precedía.
      v_cod := p_metrica ->> 'codigo';
      v_salto := 0;
      loop
        exit when exists (
          select 1 from public.pregunta_cuestionario pc
          join public.pregunta p on p.id = pc.pregunta_id
          join public.cuestionario c on c.id = pc.cuestionario_id
          where c.curso_id = v_curso.id and c.colectivo = v_col and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
            and p.codigo_diccionario = v_cod);
        select a.codigo_diccionario into v_cod
        from public.pregunta p join public.pregunta a on a.id = p.anterior_id
        where p.codigo_diccionario = v_cod and p.cambio_respecto_anterior = 'escala';
        v_salto := v_salto + 1;
        if v_cod is null or v_salto > 10 then v_cod := null; exit; end if;
      end loop;
      if v_cod is null then
        v_serie := v_serie || jsonb_build_object('curso', v_curso.nombre, 'sin_datos', true);
        continue;
      end if;
      v_usado := v_cod;
      v_cambio := v_cod <> p_metrica ->> 'codigo';
      select jsonb_build_array(escala_min, escala_max) into v_esc from public.pregunta where codigo_diccionario = v_cod;
      v_met := p_metrica || jsonb_build_object('codigo', v_cod);
    elsif v_tipo = 'recomendacion' then
      -- Escalas de las preguntas de recomendación del colectivo en ese curso: si no son las del último curso, la web
      -- enseña ese curso aparte, con aviso (el NPS de 0 a 10 y el de 1 a 10 no se comparan directamente).
      select jsonb_agg(distinct jsonb_build_array(p.escala_min, p.escala_max)) into v_escs
      from public.pregunta_cuestionario pc
      join public.pregunta p on p.id = pc.pregunta_id
      join public.cuestionario c on c.id = pc.cuestionario_id
      where c.curso_id = v_curso.id and c.colectivo = v_col and c.estado = 'cerrada' and c.tipo = 'satisfaccion'
        and p.tipo = 'recomendacion';
    end if;
    begin
      v_r := public.resultados(v_filtro || jsonb_build_object('curso', v_curso.nombre), v_met, coalesce(p_dimensiones, '{}'));
    exception when sqlstate 'P0002' then
      -- Ese curso no tiene datos para este filtro o esta métrica.
      v_serie := v_serie || jsonb_build_object('curso', v_curso.nombre, 'sin_datos', true);
      continue;
    end;
    v_serie := v_serie || jsonb_strip_nulls(jsonb_build_object(
      'curso', v_curso.nombre, 'pregunta', v_usado, 'escala', v_esc, 'escalas', v_escs, 'cambio_escala', case when v_cambio then true end,
      'total', v_r -> 'total', 'partes', v_r -> 'partes'));
  end loop;

  return jsonb_build_object('metrica', p_metrica, 'filtro', v_filtro, 'dimensiones', to_jsonb(coalesce(p_dimensiones, '{}')),
                            'serie', v_serie);
end $$;

revoke execute on function public.evolucion(jsonb, jsonb, text[]) from public, anon;
grant execute on function public.evolucion(jsonb, jsonb, text[]) to authenticated;
