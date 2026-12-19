// Edge Function: invitaciones de usuarios (§7.5). Necesita la clave de servicio de Supabase,
// que nunca llega al navegador. Solo la usa un administrador activo con doble factor (aal2).
//
// POST { accion: "invitar", nombre, correo, rol, etapa }  -> invita y crea el perfil
// POST { accion: "reenviar", id }                         -> reenvía la invitación pendiente
// POST { accion: "restablecer_mfa", id }                  -> borra su doble factor, cierra sus sesiones y la avisa por correo
//
// Restablecer el doble factor (Fase 2, decisión del 17/12/2026): lo hace la RPC admin_restablecer_doble_factor con la sesión
// de quien lo pide (las comprobaciones son las de la base de datos: administración con doble factor, nunca el propio).
// Después se avisa por correo a la persona (SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS y REMITENTE, los mismos que
// enviar-informes; en local, el buzón de pruebas) y el registro anota si el aviso salió.
//
// Con el acceso con Microsoft (§7.11), las cuentas del Colegio no reciben invitación: se crea la cuenta sin contraseña y
// la persona entra con Microsoft (se une sola por el correo). Solo Niage y la cuenta de emergencia reciben invitación.
// Si el correo ya tiene una cuenta «solo informe» (un docente al que se envió su informe), se le da el perfil.
//
// El correo lo envía Supabase Auth (en local, al buzón de pruebas; en producción, por Brevo).
// SITIO_URL: dirección de la aplicación a la que lleva el enlace de la invitación.

import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import nodemailer from "npm:nodemailer@6.9.16";

const URL_SUPABASE = Deno.env.get("SUPABASE_URL")!;
const CLAVE_SERVICIO = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SITIO = Deno.env.get("SITIO_URL") ?? "http://127.0.0.1:5173";
const ROLES = ["administrador", "direccion", "coordinacion"];
const ETAPAS = ["infantil", "primaria", "pai", "bachillerato"];
const LOCAL = URL_SUPABASE === "http://kong:8000";
const URL_ANON = Deno.env.get("SUPABASE_ANON_KEY")!;

const fecha = (d: Date) =>
  d.toLocaleString("es-ES", { timeZone: "Europe/Madrid", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

/** Aviso a la persona cuyo doble factor se ha restablecido. Devuelve el error, o null si salió. */
async function avisarDobleFactor(correo: string, nombre: string, quien: string, esAdmin: boolean, sitio: string): Promise<string | null> {
  const remitente = Deno.env.get("REMITENTE") ?? (LOCAL ? "encuestas@niage.eu" : "");
  const host = Deno.env.get("SMTP_HOST") ?? (LOCAL ? "inbucket" : "");
  if (!remitente || !host) return "Falta configurar el servidor de correo o el remitente";
  const puerto = Number(Deno.env.get("SMTP_PORT") ?? (LOCAL ? "1025" : "465"));
  const transporte = nodemailer.createTransport({
    host, port: puerto, secure: puerto === 465,
    auth: Deno.env.get("SMTP_USER") ? { user: Deno.env.get("SMTP_USER"), pass: Deno.env.get("SMTP_PASS") } : undefined,
  });
  const siguiente = esAdmin
    ? "La próxima vez que entres, la plataforma te pedirá configurarlo de nuevo con tu aplicación de autenticación."
    : "La próxima vez que entres no te lo pedirá; si quieres volver a usarlo, configúralo desde tu cuenta.";
  const texto = [
    `Hola, ${nombre}:`, "",
    `${quien} ha restablecido el doble factor de tu acceso a Encuestas de satisfacción del Colegio el ${fecha(new Date())}.`,
    "Se han cerrado todas tus sesiones abiertas.", siguiente, "",
    "Si no lo has pedido tú, avisa cuanto antes a administración o a Dirección.", "",
    sitio ? `Encuestas de satisfacción: ${sitio}` : "Encuestas de satisfacción",
  ].join("\n");
  try {
    await transporte.sendMail({ from: `Encuestas de satisfacción <${remitente}>`, to: correo,
      subject: "Se ha restablecido tu doble factor", text: texto });
    return null;
  } catch (e) {
    return String((e as Error)?.message ?? e).slice(0, 200);
  } finally {
    transporte.close();
  }
}

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respuesta(estado: number, cuerpo: Record<string, unknown>) {
  return new Response(JSON.stringify(cuerpo), { status: estado, headers: { ...cors, "Content-Type": "application/json" } });
}

function nivelAcceso(jwt: string): string | null {
  try {
    const b64 = jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(atob(b64.padEnd(Math.ceil(b64.length / 4) * 4, "="))).aal ?? null;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return respuesta(405, { error: "Método no permitido" });

  const admin = createClient(URL_SUPABASE, CLAVE_SERVICIO, { auth: { persistSession: false, autoRefreshToken: false } });
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: sesion, error: errorSesion } = await admin.auth.getUser(jwt);
  if (errorSesion || !sesion.user) return respuesta(401, { error: "Sin sesión" });

  const { data: yo } = await admin.from("usuario_perfil").select("rol, activo").eq("id", sesion.user.id).maybeSingle();
  if (!yo?.activo || yo.rol !== "administrador") return respuesta(403, { error: "Solo para administración" });
  // Doble factor obligatorio salvo que la base de datos local lo tenga desactivado (desarrollo).
  const { data: mfa } = await admin.rpc("mfa_admin_obligatorio");
  if (mfa !== false && nivelAcceso(jwt) !== "aal2") return respuesta(403, { error: "Doble factor obligatorio para las cuentas de administración" });

  let cuerpo: Record<string, unknown>;
  try {
    cuerpo = await req.json();
  } catch {
    return respuesta(400, { error: "Petición no válida" });
  }

  if (cuerpo.accion === "invitar") {
    const nombre = String(cuerpo.nombre ?? "").trim();
    const correo = String(cuerpo.correo ?? "").trim().toLowerCase();
    const rol = String(cuerpo.rol ?? "");
    const etapa = cuerpo.etapa ? String(cuerpo.etapa) : null;
    if (!nombre || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(correo)) return respuesta(400, { error: "Nombre y correo válidos, por favor" });
    if (!ROLES.includes(rol)) return respuesta(400, { error: "Rol no válido" });
    if ((rol === "coordinacion") !== (etapa !== null) || (etapa && !ETAPAS.includes(etapa))) {
      return respuesta(400, { error: "La coordinación necesita etapa, y los demás roles no la llevan" });
    }

    // Antes de invitar: si el correo ya existe, no se invita (Supabase reenviaría al usuario
    // existente) y, sobre todo, no se deshace nada que no se haya creado en esta llamada.
    const { data: acceso } = await admin.rpc("acceso_cuenta", { p_correo: correo });
    const conMicrosoft = !!acceso?.microsoft && !acceso?.contrasena;
    const { data: existente } = await admin.rpc("admin_id_por_correo", { p_correo: correo });
    if (existente) {
      const { data: suPerfil } = await admin.from("usuario_perfil").select("id").eq("id", existente).maybeSingle();
      const { data: cuenta } = await admin.auth.admin.getUserById(String(existente));
      if (suPerfil || !conMicrosoft || cuenta.user?.app_metadata?.solo_informe !== true) {
        return respuesta(409, { error: "Ya existe un acceso con ese correo" });
      }
      const { error: errorPerfil } = await admin.rpc("admin_registrar_invitacion", {
        p_admin: sesion.user.id, p_usuario: existente, p_nombre: nombre, p_rol: rol, p_etapa: etapa, p_reenvio: false,
      });
      if (errorPerfil) return respuesta(400, { error: "No se ha podido crear el perfil" });
      await admin.auth.admin.updateUserById(String(existente), { app_metadata: { solo_informe: false }, user_metadata: { nombre } });
      return respuesta(200, { id: existente, microsoft: true });
    }

    if (conMicrosoft) {
      const { data: creada, error: errorAlta } = await admin.auth.admin.createUser({ email: correo, email_confirm: true, user_metadata: { nombre } });
      if (errorAlta || !creada.user) return respuesta(400, { error: "No se ha podido dar el acceso" });
      const { error: errorPerfil } = await admin.rpc("admin_registrar_invitacion", {
        p_admin: sesion.user.id, p_usuario: creada.user.id, p_nombre: nombre, p_rol: rol, p_etapa: etapa, p_reenvio: false,
      });
      if (errorPerfil) {
        await admin.auth.admin.deleteUser(creada.user.id);
        return respuesta(400, { error: "No se ha podido crear el perfil" });
      }
      return respuesta(200, { id: creada.user.id, microsoft: true });
    }

    const { data, error } = await admin.auth.admin.inviteUserByEmail(correo, { redirectTo: SITIO, data: { nombre } });
    if (error || !data.user) {
      const existe = /already|registered|exists/i.test(error?.message ?? "");
      return respuesta(existe ? 409 : 400, { error: existe ? "Ya existe un acceso con ese correo" : "No se ha podido enviar la invitación" });
    }
    const { error: errorPerfil } = await admin.rpc("admin_registrar_invitacion", {
      p_admin: sesion.user.id, p_usuario: data.user.id, p_nombre: nombre, p_rol: rol, p_etapa: etapa, p_reenvio: false,
    });
    if (errorPerfil) {
      // Sin perfil no se deja un usuario suelto: se deshace la invitación. El usuario se acaba
      // de crear en esta llamada (se ha comprobado arriba que el correo no existía).
      await admin.auth.admin.deleteUser(data.user.id);
      return respuesta(400, { error: "No se ha podido crear el perfil" });
    }
    return respuesta(200, { id: data.user.id });
  }

  if (cuerpo.accion === "reenviar") {
    const id = String(cuerpo.id ?? "");
    const { data: u, error } = await admin.auth.admin.getUserById(id);
    if (error || !u.user?.email) return respuesta(404, { error: "Acceso no encontrado" });
    if (u.user.last_sign_in_at) return respuesta(409, { error: "Esta persona ya ha entrado: no necesita invitación" });
    const { data: acceso } = await admin.rpc("acceso_cuenta", { p_correo: u.user.email });
    if (acceso?.microsoft && !acceso?.contrasena) return respuesta(409, { error: "Entra con su cuenta de Microsoft del Colegio: no necesita invitación" });
    const { data: perfil } = await admin.from("usuario_perfil").select("nombre, rol, etapa, activo").eq("id", id).maybeSingle();
    if (!perfil?.activo) return respuesta(409, { error: "El acceso está desactivado" });
    const { error: errorInv } = await admin.auth.admin.inviteUserByEmail(u.user.email, { redirectTo: SITIO, data: { nombre: perfil.nombre } });
    if (errorInv) return respuesta(400, { error: "No se ha podido reenviar la invitación" });
    await admin.rpc("admin_registrar_invitacion", {
      p_admin: sesion.user.id, p_usuario: id, p_nombre: perfil.nombre, p_rol: perfil.rol, p_etapa: perfil.etapa, p_reenvio: true,
    });
    return respuesta(200, { id });
  }

  if (cuerpo.accion === "restablecer_mfa") {
    const id = String(cuerpo.id ?? "");
    // Con la sesión de quien lo pide: la RPC comprueba el rol, el doble factor y que no sea el propio.
    const comoYo = createClient(URL_SUPABASE, URL_ANON, {
      auth: { persistSession: false, autoRefreshToken: false }, global: { headers: { Authorization: `Bearer ${jwt}` } },
    });
    const { data: hecho, error } = await comoYo.rpc("admin_restablecer_doble_factor", { p_id: id });
    if (error) return respuesta(400, { error: error.message });
    const persona = hecho as { nombre: string; correo: string | null; rol: string };
    const { data: quien } = await admin.from("usuario_perfil").select("nombre").eq("id", sesion.user.id).maybeSingle();
    const sitio = Deno.env.get("SITIO_URL") ?? (LOCAL ? (req.headers.get("origin") ?? "") : "");
    const fallo = persona.correo
      ? await avisarDobleFactor(persona.correo, persona.nombre, quien?.nombre ?? "Administración", persona.rol === "administrador", sitio)
      : "La cuenta no tiene correo";
    await admin.rpc("admin_registrar_aviso_doble_factor", {
      p_admin: sesion.user.id, p_usuario: id, p_enviado: fallo === null, p_error: fallo,
    });
    return respuesta(200, { id, aviso: fallo === null });
  }

  return respuesta(400, { error: "Acción no válida" });
});
