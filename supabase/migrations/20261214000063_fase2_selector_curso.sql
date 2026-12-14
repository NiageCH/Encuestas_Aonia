-- Selector de curso en las vistas e informes (Fase 2): los cursos que se pueden consultar.
--
-- Un curso aparece si tiene alguna encuesta de satisfacción cerrada que el perfil pueda ver: la coordinación, las del
-- alumnado de su etapa y la de familias. Con cada curso, cuántas están cerradas y cuántas siguen abiertas (para el aviso
-- «faltan por cerrar»). Las consultas de resultados ya reciben el curso y solo cuentan las cerradas: no cambian.
-- Antes cierra las encuestas cuyo plazo ha vencido, para que un curso recién terminado aparezca sin esperar.

create function public.cursos_con_resultados() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir();
begin
  perform privado.cerrar_vencidos();
  return coalesce((select jsonb_agg(jsonb_build_object('curso', x.nombre, 'cerradas', x.cerradas, 'abiertas', x.abiertas) order by x.nombre)
    from (select cu.nombre,
                 count(*) filter (where c.estado = 'cerrada')::int as cerradas,
                 count(*) filter (where c.estado = 'publicada')::int as abiertas
          from public.curso cu join public.cuestionario c on c.curso_id = cu.id
          where c.tipo = 'satisfaccion'
            and (v_perfil.rol <> 'coordinacion' or c.colectivo = 'familias' or (c.colectivo = 'alumnos' and c.etapa = v_perfil.etapa))
          group by cu.nombre) x
    where x.cerradas > 0), '[]');
end $$;

revoke execute on function public.cursos_con_resultados() from public, anon;
grant execute on function public.cursos_con_resultados() to authenticated;
