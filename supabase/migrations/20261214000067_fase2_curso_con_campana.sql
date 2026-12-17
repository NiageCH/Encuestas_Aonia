-- Selector de curso: cada curso dice también si su campaña se hizo en la plataforma (tiene enlaces de respuesta). Inicio
-- solo enlaza a la página «Campaña» de esos cursos: 2025/26 vino de Encuesta Fácil y su participación no está aquí.

create or replace function public.cursos_con_resultados() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_perfil public.usuario_perfil := permisos.exigir();
begin
  perform privado.cerrar_vencidos();
  return coalesce((select jsonb_agg(jsonb_build_object('curso', x.nombre, 'cerradas', x.cerradas, 'abiertas', x.abiertas, 'campana', x.campana) order by x.nombre)
    from (select cu.nombre,
                 count(*) filter (where c.estado = 'cerrada')::int as cerradas,
                 count(*) filter (where c.estado = 'publicada')::int as abiertas,
                 bool_or(exists (select 1 from public.enlace_respuesta e where e.cuestionario_id = c.id)) as campana
          from public.curso cu join public.cuestionario c on c.curso_id = cu.id
          where c.tipo = 'satisfaccion'
            and (v_perfil.rol <> 'coordinacion' or c.colectivo = 'familias' or (c.colectivo = 'alumnos' and c.etapa = v_perfil.etapa))
          group by cu.nombre) x
    where x.cerradas > 0), '[]');
end $$;
