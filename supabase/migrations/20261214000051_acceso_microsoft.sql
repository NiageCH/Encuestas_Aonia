-- Acceso con Microsoft (Entra ID) para el Colegio (decisión del 04/11/2026, especificación §7.11). Se construye en la rama
-- acceso-microsoft y se activa en el paso a producción en las cuentas del Colegio, no antes.
--
-- Un solo interruptor, privado.configuracion_acceso.microsoft (falso por defecto: todo sigue como hoy). Con él:
--   1. Al emitir cada token (también al renovarlo), privado.gancho_acceso (gancho «custom access token» de Supabase Auth):
--      - con correo y contraseña (o enlaces por correo) solo entran las cuentas de Niage y las de emergencia del Colegio;
--      - solo entra quien tiene perfil activo, o una cuenta «solo informe» de un docente, y esta solo con Microsoft.
--      Las altas libres siguen cerradas en Supabase ([auth] enable_signup = false): una cuenta de Microsoft que no exista
--      en la plataforma no se crea.
--   2. El enlace del informe de cada docente o jefatura exige la sesión de Microsoft de la cuenta a la que llegó el correo
--      (informe_enlace y descarga_enlace). Sin sesión, responde «microsoft»; con otra cuenta, «otra_cuenta» (registrado).
-- El doble factor de Microsoft lo garantiza el Colegio (acceso condicional o valores predeterminados de seguridad); el
-- nuestro sigue obligatorio para administración (aal2), como hasta ahora.

create table privado.configuracion_acceso (
  unica               boolean primary key default true check (unica),
  microsoft           boolean not null default false,
  -- Con contraseña: estos dominios (Niage) y estas cuentas (emergencia del Colegio), en minúsculas.
  dominios_contrasena text[] not null default '{niage.es,niage.eu}',
  correos_contrasena  text[] not null default '{}'
);
insert into privado.configuracion_acceso default values;
revoke all on privado.configuracion_acceso from public, anon, authenticated;

create or replace function privado.acceso_microsoft() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select microsoft from privado.configuracion_acceso), false);
$$;

-- Si la pantalla de acceso enseña «Entrar con Microsoft». No dice nada más.
create or replace function public.acceso_microsoft() returns boolean
language sql stable security definer set search_path = '' as $$
  select privado.acceso_microsoft();
$$;

create or replace function privado.contrasena_permitida(p_correo text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select lower(btrim(p_correo)) = any (c.correos_contrasena)
                       or split_part(lower(btrim(p_correo)), '@', 2) = any (c.dominios_contrasena)
                   from privado.configuracion_acceso c), false);
$$;

-- Para las Edge Functions (clave de servicio): si hay que crear la cuenta de Microsoft de un docente al enviar, y si un
-- alta de usuario lleva invitación con contraseña (Niage, emergencia) o entra con Microsoft.
create or replace function public.acceso_cuenta(p_correo text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('microsoft', privado.acceso_microsoft(), 'contrasena', privado.contrasena_permitida(p_correo));
$$;

-- La sesión actual entró con Microsoft (método «oauth» en el token) y su cuenta tiene la identidad de Microsoft de ese
-- correo. Una sesión con contraseña del mismo correo no vale.
create or replace function privado.sesion_microsoft(p_correo text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() -> 'amr' @> '[{"method": "oauth"}]', false)
     and exists (select 1 from auth.identities i
                 where i.user_id = auth.uid() and i.provider = 'azure' and lower(btrim(i.email)) = lower(btrim(p_correo)));
$$;

create or replace function privado.rechazo_acceso(p_mensaje text) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('error', jsonb_build_object('http_code', 403, 'message', p_mensaje));
$$;

-- Gancho de Supabase Auth: se ejecuta antes de emitir cada token. Devuelve el evento sin cambios o un rechazo.
create or replace function privado.gancho_acceso(p_evento jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid       uuid := (p_evento ->> 'user_id')::uuid;
  v_microsoft boolean := coalesce(p_evento -> 'claims' -> 'amr', '[]') @> '[{"method": "oauth"}]';
  v_correo    text;
  v_informe   boolean;
  v_perfil    public.usuario_perfil;
begin
  if not privado.acceso_microsoft() then
    return p_evento;
  end if;
  select lower(u.email), coalesce(u.raw_app_meta_data ->> 'solo_informe', '') = 'true' into v_correo, v_informe
    from auth.users u where u.id = v_uid;
  if not v_microsoft and not privado.contrasena_permitida(v_correo) then
    return privado.rechazo_acceso('Las cuentas del Colegio entran con Microsoft.');
  end if;
  select * into v_perfil from public.usuario_perfil where id = v_uid;
  if v_perfil.id is not null then
    if not v_perfil.activo then
      return privado.rechazo_acceso('Su acceso está desactivado. Pídalo a Dirección.');
    end if;
    return p_evento;
  end if;
  if v_microsoft and v_informe then
    return p_evento;
  end if;
  return privado.rechazo_acceso('No tiene acceso a la plataforma. Pídalo a Dirección.');
end $$;

grant usage on schema privado to supabase_auth_admin;
revoke execute on function privado.gancho_acceso(jsonb) from public, anon, authenticated;
grant execute on function privado.gancho_acceso(jsonb) to supabase_auth_admin;

-- El enlace personal con el acceso con Microsoft: null si puede abrirse; si no, la respuesta para la página.
create or replace function privado.enlace_sin_microsoft(p_e privado.enlace_informe) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.acceso_microsoft() then
    return null;
  end if;
  if auth.uid() is null then
    return jsonb_build_object('estado', 'microsoft');
  end if;
  if not privado.sesion_microsoft(p_e.destinatario) then
    insert into public.registro_actividad (usuario_id, accion, detalle)
      values (null, 'enlace_otra_cuenta', jsonb_build_object('enlace', p_e.id::text, 'persona', p_e.persona_id, 'cuenta', lower(auth.email())));
    return jsonb_build_object('estado', 'otra_cuenta');
  end if;
  return null;
end $$;

-- Con sesión (la de Microsoft del docente, sin perfil) el informe del enlace también va con el mínimo de 5: el ajuste
-- de la transacción basta, haya o no sesión. Solo lo pone informe_enlace, después de validar el enlace y la cuenta.
create or replace function privado.exigir_o_enlace() returns public.usuario_perfil
language plpgsql stable security definer set search_path = '' as $$
begin
  if coalesce(current_setting('encuestas.enlace', true), '') = 'on' then
    return null::public.usuario_perfil;
  end if;
  return permisos.exigir();
end $$;

-- Las dos funciones del enlace personal parten de la versión de la migración 20261111000049 (tutoría y servicios) y
-- solo añaden la comprobación de la sesión de Microsoft (14/12/2026; antes partían de la 32 y perdían tutoría y servicios).
create or replace function public.informe_enlace(p_token text)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_e       privado.enlace_informe;
  v_pr      public.persona_responsable;
  v_dep     text;
  v_curso   text;
  v_informe jsonb;
  v_ms      jsonb;
begin
  if privado.enlace_limitado() then
    return jsonb_build_object('estado', 'limitado');
  end if;
  v_e := privado.enlace_valido(p_token);
  if v_e.id is null then
    perform privado.fallo_enlace('no_valido');
    return jsonb_build_object('estado', 'no_valido');
  end if;
  if v_e.caduca < now() then
    return jsonb_build_object('estado', 'caducado', 'caduca', v_e.caduca);
  end if;
  -- Con el acceso con Microsoft, solo con la sesión de Microsoft de la cuenta a la que llegó el correo.
  v_ms := privado.enlace_sin_microsoft(v_e);
  if v_ms is not null then return v_ms; end if;
  select * into v_pr from public.persona_responsable where id = v_e.persona_id;
  select d.nombre into v_dep from public.departamento d where d.id = v_pr.departamento_id;
  select nombre into v_curso from public.curso where id = v_e.curso_id;
  insert into privado.apertura_enlace (enlace_id, tipo) values (v_e.id, 'apertura');
  insert into public.registro_actividad (usuario_id, accion, detalle)
    values (null, 'apertura_enlace', jsonb_build_object('enlace', v_e.id::text, 'persona', v_pr.id, 'informe', v_e.tipo,
            'nombre', v_pr.nombre || ' ' || v_pr.apellidos, 'prueba', v_e.prueba));
  -- Siempre con el mínimo de 5: sin sesión no hay criterio de Dirección, y además se fuerza.
  perform set_config('encuestas.version_docente', 'on', true);
  perform set_config('encuestas.enlace', 'on', true);
  v_informe := case v_e.tipo
    when 'profesor' then privado.informe_profesor(v_e.curso_id, v_e.persona_id, null)
    when 'jefatura_departamento' then privado.informe_jefatura_departamento(v_curso, v_e.persona_id) || '{"version": "jefatura"}'
    when 'jefatura_equipo' then privado.informe_jefatura_equipo(v_curso, array[v_e.tramo], true) || '{"version": "jefatura"}'
    when 'tutoria' then privado.informe_tutoria(v_curso, v_e.grupo_id)
    else privado.informe_servicio(v_curso, v_e.servicio_id) end;
  perform set_config('encuestas.enlace', '', true);
  return jsonb_build_object('estado', 'ok', 'caduca', v_e.caduca, 'curso', v_curso, 'tipo', v_e.tipo,
    'profesor', jsonb_build_object('nombre', v_pr.nombre, 'apellidos', v_pr.apellidos, 'departamento', v_dep),
    'informe', v_informe);
end $$;

-- Descarga del PDF desde el enlace: también el de tutoría y el de servicio.
create or replace function public.descarga_enlace(p_token text, p_archivo text)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_e      privado.enlace_informe;
  v_pr     public.persona_responsable;
  v_nombre text;
  v_codigo text;
  v_fecha  timestamptz := now();
  v_ms     jsonb;
begin
  if privado.enlace_limitado() then
    return jsonb_build_object('estado', 'limitado');
  end if;
  v_e := privado.enlace_valido(p_token);
  if v_e.id is null then
    perform privado.fallo_enlace('no_valido');
    return jsonb_build_object('estado', 'no_valido');
  end if;
  if v_e.caduca < now() then
    return jsonb_build_object('estado', 'caducado');
  end if;
  -- Con el acceso con Microsoft, solo con la sesión de Microsoft de la cuenta a la que llegó el correo.
  v_ms := privado.enlace_sin_microsoft(v_e);
  if v_ms is not null then return v_ms; end if;
  select * into v_pr from public.persona_responsable where id = v_e.persona_id;
  v_nombre := v_pr.nombre || ' ' || v_pr.apellidos;
  v_codigo := privado.codigo_descarga_libre('{}');
  insert into privado.apertura_enlace (enlace_id, tipo, codigo) values (v_e.id, 'descarga', v_codigo);
  insert into public.registro_actividad (usuario_id, accion, detalle, fecha)
    values (null, 'descarga', jsonb_strip_nulls(jsonb_build_object('codigo', v_codigo,
            'tipo', case v_e.tipo when 'profesor' then 'informe_profesor' when 'jefatura_departamento' then 'informe_jefatura'
                                  when 'jefatura_equipo' then 'informe_equipo' when 'tutoria' then 'informe_tutoria' else 'informe_servicio' end,
            'curso', (select nombre from public.curso where id = v_e.curso_id), 'objeto', v_nombre,
            'docente', case when v_e.tipo = 'profesor' then v_pr.id end, 'persona', case when v_e.tipo <> 'profesor' then v_pr.id end,
            'tramos', case when v_e.tramo is not null then jsonb_build_array(v_e.tramo) end,
            'grupo', (select g.nombre from public.grupo g where g.id = v_e.grupo_id),
            'servicio', (select s.nombre from public.servicio s where s.id = v_e.servicio_id),
            'archivo', left(coalesce(p_archivo, ''), 200),
            'version', case v_e.tipo when 'profesor' then 'docente' when 'tutoria' then 'tutor' when 'servicio' then 'responsable' else 'jefatura' end,
            'enlace', v_e.id::text, 'nombre', v_nombre)), v_fecha);
  return jsonb_build_object('codigo', v_codigo, 'nombre', v_nombre, 'fecha', v_fecha, 'informes', '[]'::jsonb);
end $$;

revoke execute on function privado.exigir_o_enlace(), privado.acceso_microsoft(), privado.contrasena_permitida(text),
  privado.sesion_microsoft(text), privado.rechazo_acceso(text), privado.enlace_sin_microsoft(privado.enlace_informe)
  from public, anon, authenticated;
revoke execute on function public.acceso_cuenta(text) from public, anon, authenticated;
grant execute on function public.acceso_cuenta(text) to service_role;
revoke execute on function public.acceso_microsoft() from public;
grant execute on function public.acceso_microsoft() to anon, authenticated;
revoke execute on function public.informe_enlace(text), public.descarga_enlace(text, text) from public;
grant execute on function public.informe_enlace(text), public.descarga_enlace(text, text) to anon, authenticated;
