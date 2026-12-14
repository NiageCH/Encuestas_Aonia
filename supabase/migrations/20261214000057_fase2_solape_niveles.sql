-- Solape de niveles en alumnos (decisión del 26/10/2026, opción 2): solo se impide una segunda encuesta de satisfacción
-- con exactamente los mismos niveles de la misma etapa. Conjuntos distintos aunque se solapen (por ejemplo, Y7 a Y11 y
-- Y10 y Y11 en PAI) sí se pueden publicar: cada encuesta tiene sus resultados y quien la crea decide.
-- Sin niveles equivale a toda la etapa: choca con otra sin niveles o con la lista completa de la etapa.

create or replace function privado.niveles_normalizados(p_etapa text, p_niveles text[]) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select array_agg(distinct n order by n) from unnest(p_niveles) n),
    (select array_agg(distinct g.nivel order by g.nivel) from public.grupo g where g.etapa = p_etapa))
$$;

create or replace function privado.conflicto_satisfaccion(p_id integer) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v public.cuestionario; o public.cuestionario;
begin
  select * into v from public.cuestionario where id = p_id;
  if v.tipo <> 'satisfaccion' then return null; end if;
  select * into o from public.cuestionario c
  where c.id <> v.id and c.curso_id = v.curso_id and c.colectivo = v.colectivo and c.tipo = 'satisfaccion'
    and c.estado in ('publicada', 'cerrada')
    and (v.colectivo <> 'alumnos' or (c.etapa = v.etapa
         and privado.niveles_normalizados(c.etapa, c.niveles) is not distinct from privado.niveles_normalizados(v.etapa, v.niveles)))
  order by c.id limit 1;
  if not found then return null; end if;
  return case when v.colectivo = 'alumnos'
    then format('Ya hay una encuesta de satisfacción publicada con exactamente estos niveles (%s, %s): solo puede haber una por conjunto de niveles. Cambia los niveles o márcala como «otra»', o.codigo, coalesce(array_to_string(o.niveles, ', '), 'toda la etapa'))
    else format('Ya hay una encuesta de satisfacción de %s publicada en este curso (%s): solo puede haber una por colectivo y curso, para que los resultados no se mezclen. Márcala como «otra»', v.colectivo, o.codigo) end;
end $$;
