-- Envío real preparado, sin activar (11/11/2026; docs/ENVIO_REAL.md).
--
-- El paso del modo «pruebas» al «activo» sigue siendo un cambio que hace Niage en la base de datos
-- (privado.configuracion_envio) junto con los secretos de la Edge Function, nunca un botón. Esta migración solo deja que
-- la pantalla de Envío sepa en qué modo está, para ofrecer el envío a cada destinatario cuando el modo sea «activo».
-- En modo «pruebas» la pantalla no cambia: todo va a uno de los dos correos de prueba.

create or replace function public.admin_envio_modo()
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return (select jsonb_build_object('modo', modo, 'dias', dias) from privado.configuracion_envio);
end $$;

revoke execute on function public.admin_envio_modo() from public, anon;
grant execute on function public.admin_envio_modo() to authenticated;
