-- Fase 2: seguridad de las cuentas (18/12/2026).
--
-- 1. Restablecer el doble factor de otra persona (quien pierde el móvil). Solo administración, con su propio doble factor;
--    nunca el propio (lo hace otro administrador). Borra los factores y cierra todas sus sesiones: al volver a entrar, si es
--    de administración, la aplicación le pide configurarlo de nuevo. Queda en el registro, y la Edge Function admin-usuarios
--    avisa a la persona por correo (decisión del 17/12/2026) y anota si el aviso salió.
-- 2. Al menos dos administradores activos: ningún cambio (desactivar, cambiar de rol, eliminar) puede dejar menos de dos,
--    para que siempre haya otro que pueda restablecer el doble factor. Si hoy hay menos de dos, se puede añadir, no quitar;
--    la pantalla de Accesos avisa.

create or replace function privado.admins_activos() returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.usuario_perfil where rol = 'administrador' and activo
$$;
revoke execute on function privado.admins_activos() from public, anon, authenticated;

create or replace function privado.exigir_dos_admins(p_antes integer) returns void
language plpgsql stable security definer set search_path = '' as $$
declare v_ahora integer := privado.admins_activos();
begin
  if v_ahora < p_antes and v_ahora < 2 then
    raise exception 'Tiene que haber al menos dos cuentas de administración activas, para que una pueda restablecer el doble factor de la otra. Da antes de alta otra cuenta de administración.'
      using errcode = '23514';
  end if;
end $$;
revoke execute on function privado.exigir_dos_admins(integer) from public, anon, authenticated;

-- Migración 13 con la regla de dos administradores (antes: al menos uno).
create or replace function public.admin_actualizar_usuario(p_id uuid, p_rol public.rol_usuario, p_etapa text, p_activo boolean)
returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_yo     public.usuario_perfil := privado.exigir_admin();
  v_antes  public.usuario_perfil;
  v_admins integer;
begin
  -- Bloquea a los administradores para que dos cambios a la vez no dejen menos de dos.
  perform 1 from public.usuario_perfil where rol = 'administrador' for update;
  v_admins := privado.admins_activos();
  select * into v_antes from public.usuario_perfil where id = p_id for update;
  if not found then
    raise exception 'Acceso no encontrado' using errcode = 'P0002';
  end if;
  if p_id = v_yo.id and (p_rol <> 'administrador' or not p_activo) then
    raise exception 'No puedes quitarte el rol de administración ni desactivar tu propio acceso';
  end if;
  if (p_rol = 'coordinacion') <> (p_etapa is not null) then
    raise exception 'La coordinación necesita etapa, y los demás roles no la llevan';
  end if;

  update public.usuario_perfil set rol = p_rol, etapa = p_etapa, activo = p_activo where id = p_id;

  if privado.admins_activos() = 0 then
    raise exception 'Tiene que quedar al menos una cuenta de administración activa';
  end if;
  perform privado.exigir_dos_admins(v_admins);

  if v_antes.activo and not p_activo then
    perform privado.registrar('desactivacion', jsonb_build_object('usuario', p_id, 'nombre', v_antes.nombre));
  elsif not v_antes.activo and p_activo then
    perform privado.registrar('reactivacion', jsonb_build_object('usuario', p_id, 'nombre', v_antes.nombre));
  end if;
  if v_antes.rol is distinct from p_rol or v_antes.etapa is distinct from p_etapa then
    perform privado.registrar('cambio_rol', jsonb_build_object('usuario', p_id, 'nombre', v_antes.nombre,
      'antes', jsonb_build_object('rol', v_antes.rol, 'etapa', v_antes.etapa),
      'despues', jsonb_build_object('rol', p_rol, 'etapa', p_etapa)));
  end if;
end $$;

-- Migración 27 con la regla de dos administradores.
create or replace function public.admin_eliminar_usuario(p_id uuid, p_correo text)
returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_yo     public.usuario_perfil := privado.exigir_admin();
  v_perfil public.usuario_perfil;
  v_correo text;
  v_admins integer;
begin
  -- Bloquea a los administradores para que dos eliminaciones a la vez no dejen menos de dos.
  perform 1 from public.usuario_perfil where rol = 'administrador' for update;
  v_admins := privado.admins_activos();
  select p.* into v_perfil from public.usuario_perfil p where p.id = p_id for update;
  if not found then
    raise exception 'Acceso no encontrado' using errcode = 'P0002';
  end if;
  select u.email into v_correo from auth.users u where u.id = p_id;
  if p_id = v_yo.id then
    raise exception 'No puedes eliminarte a ti mismo';
  end if;
  if lower(trim(coalesce(p_correo, ''))) <> lower(coalesce(v_correo, '')) then
    raise exception 'El correo escrito no coincide con el de la cuenta: no se ha eliminado' using errcode = '22023';
  end if;
  if v_perfil.rol = 'administrador' and v_perfil.activo
     and not exists (select 1 from public.usuario_perfil where rol = 'administrador' and activo and id <> p_id) then
    raise exception 'No se puede eliminar la última cuenta de administración activa';
  end if;

  update public.registro_actividad set usuario_nombre = v_perfil.nombre, usuario_correo = v_correo where usuario_id = p_id;
  update public.registro_actividad set detalle = detalle || jsonb_build_object('correo', v_correo)
  where detalle ->> 'usuario' = p_id::text and not detalle ? 'correo';
  delete from auth.users where id = p_id;
  perform privado.exigir_dos_admins(v_admins);
  perform privado.registrar('eliminacion', jsonb_build_object('usuario', p_id, 'nombre', v_perfil.nombre, 'correo', v_correo,
                                                              'rol', v_perfil.rol, 'etapa', v_perfil.etapa));
end $$;

-- Restablecer el doble factor de otra persona. La llama la Edge Function admin-usuarios con la sesión de quien lo pide
-- (así las comprobaciones de aquí valen también si se llamara directamente) y después avisa a la persona por correo.
create or replace function public.admin_restablecer_doble_factor(p_id uuid)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_yo       public.usuario_perfil := privado.exigir_admin();
  v_perfil   public.usuario_perfil;
  v_correo   text;
  v_factores integer;
  v_sesiones integer;
begin
  if p_id = v_yo.id then
    raise exception 'No puedes restablecer tu propio doble factor: pídeselo a otra cuenta de administración' using errcode = '42501';
  end if;
  select p.* into v_perfil from public.usuario_perfil p where p.id = p_id for update;
  if not found then
    raise exception 'Acceso no encontrado' using errcode = 'P0002';
  end if;
  select u.email into v_correo from auth.users u where u.id = p_id;
  delete from auth.mfa_factors where user_id = p_id;
  get diagnostics v_factores = row_count;
  if v_factores = 0 then
    raise exception 'Esta persona no tiene doble factor configurado: no hay nada que restablecer' using errcode = '22023';
  end if;
  -- Cierra sus sesiones (con ellas caen sus tokens de renovación): tiene que volver a entrar.
  delete from auth.sessions where user_id = p_id;
  get diagnostics v_sesiones = row_count;
  perform privado.registrar('restablecer_doble_factor', jsonb_build_object(
    'usuario', p_id, 'nombre', v_perfil.nombre, 'rol', v_perfil.rol, 'factores', v_factores, 'sesiones_cerradas', v_sesiones));
  return jsonb_build_object('nombre', v_perfil.nombre, 'correo', v_correo, 'rol', v_perfil.rol);
end $$;
revoke execute on function public.admin_restablecer_doble_factor(uuid) from public, anon;
grant execute on function public.admin_restablecer_doble_factor(uuid) to authenticated;

-- Resultado del aviso por correo, que anota la Edge Function (con la clave de servicio) después de intentarlo.
create or replace function public.admin_registrar_aviso_doble_factor(p_admin uuid, p_usuario uuid, p_enviado boolean, p_error text default null)
returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into public.registro_actividad (usuario_id, accion, detalle)
  values (p_admin, 'aviso_doble_factor', jsonb_strip_nulls(jsonb_build_object(
    'usuario', p_usuario, 'nombre', (select nombre from public.usuario_perfil where id = p_usuario),
    'enviado', p_enviado, 'error', left(p_error, 200))));
end $$;
revoke execute on function public.admin_registrar_aviso_doble_factor(uuid, uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.admin_registrar_aviso_doble_factor(uuid, uuid, boolean, text) to service_role;

-- Accesos: cuántos administradores activos hay (la pantalla avisa si son menos de dos).
create or replace function public.admin_admins_activos()
returns integer
language plpgsql stable security definer set search_path = '' as $$
begin
  perform privado.exigir_admin();
  return privado.admins_activos();
end $$;
revoke execute on function public.admin_admins_activos() from public, anon;
grant execute on function public.admin_admins_activos() to authenticated;
