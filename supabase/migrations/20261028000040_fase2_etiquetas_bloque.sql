-- Mismas etiquetas para todo un bloque (simulacro del 27/10/2026): la autoevaluación del IB de Y12 tiene 30 preguntas de
-- 1 a 3 sin etiquetas, y había que ponerlas una a una. Ahora se ponen de una vez a todas las preguntas de escala del bloque
-- con el mismo número de valores y una escala distinta de 1 a 6 (las de 1 a 6 ya tienen las suyas).
-- Como en admin_pregunta_etiquetas, las etiquetas son de presentación: no crean una versión nueva de la pregunta. Una sola
-- entrada en el registro de actividad, con el bloque y cuántas preguntas.

create function public.admin_bloque_etiquetas(p_cuestionario integer, p_bloque integer, p_etiquetas jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_b public.bloque; v_n integer; v_valores integer;
begin
  perform privado.exigir_admin();
  perform privado.exigir_borrador(p_cuestionario);
  select * into v_b from public.bloque where id = p_bloque and cuestionario_id = p_cuestionario;
  if not found then raise exception 'El bloque no es de este cuestionario' using errcode = 'P0002'; end if;
  v_valores := coalesce(jsonb_array_length(case when jsonb_typeof(p_etiquetas -> 'es') = 'array' then p_etiquetas -> 'es' end), 0);
  if v_valores < 2 or (p_etiquetas ? 'en' and coalesce(jsonb_array_length(case when jsonb_typeof(p_etiquetas -> 'en') = 'array' then p_etiquetas -> 'en' end), 0) <> v_valores)
     or exists (select 1 from jsonb_array_elements_text(p_etiquetas -> 'es') x where btrim(x) = '') then
    raise exception 'Escribe una etiqueta por cada valor de la escala, en el mismo número en los dos idiomas' using errcode = '22023';
  end if;
  update public.pregunta p set etiquetas = p_etiquetas
  from public.pregunta_cuestionario pc
  where pc.cuestionario_id = p_cuestionario and pc.bloque_id = p_bloque and pc.pregunta_id = p.id
    and p.tipo = 'escala' and (p.escala_min, p.escala_max) is distinct from (1, 6) and p.escala_max - p.escala_min + 1 = v_valores;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'Ninguna pregunta de este bloque tiene una escala de % valores distinta de 1 a 6', v_valores using errcode = 'P0001';
  end if;
  perform privado.registrar('bloque_etiquetas', jsonb_build_object('cuestionario', p_cuestionario, 'bloque', v_b.codigo, 'preguntas', v_n));
  return v_n;
end $$;

revoke execute on function public.admin_bloque_etiquetas(integer, integer, jsonb) from public, anon;
grant execute on function public.admin_bloque_etiquetas(integer, integer, jsonb) to authenticated;
