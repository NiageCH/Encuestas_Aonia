// Edge Function avisos-administracion (Fase 2): un resumen diario por correo a las cuentas de administración activas con
// los avisos pendientes (accesos sin uso en 90 días, informes que no salieron, límite de intentos en los enlaces de informe,
// claves que caducan y borrados por plazo). La llama pg_cron una vez al día (privado.programar_avisos); también se puede llamar a mano.
//
// POST {} con la cabecera x-clave-avisos = AVISOS_CLAVE (secreto de la función, el mismo que «avisos_clave» en Vault).
// Sin avisos pendientes no manda nada. Si el correo falla, los avisos siguen pendientes y se reintentan al día siguiente
// (hasta 5 veces); el registro de actividad anota cada envío y cada fallo.
//
// Variables: AVISOS_CLAVE, SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, REMITENTE y SITIO_URL (las de enviar-informes).
// En local, sin SMTP_HOST, va al buzón de pruebas.

import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import nodemailer from "npm:nodemailer@6.9.16";

const URL_SUPABASE = Deno.env.get("SUPABASE_URL")!;
const CLAVE_SERVICIO = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const LOCAL = URL_SUPABASE === "http://kong:8000";

interface Aviso { id: number; tipo: "sin_uso_90" | "fallo_envio" | "limite_intentos" | "clave_caduca" | "borrado_proximo" | "borrado_hecho"; detalle: Record<string, unknown>; creado: string }

const fecha = (s: unknown) => s ? new Date(String(s)).toLocaleDateString("es-ES", { timeZone: "Europe/Madrid", day: "numeric", month: "long", year: "numeric" }) : "";
const hora = (s: unknown) => s ? new Date(String(s)).toLocaleString("es-ES", { timeZone: "Europe/Madrid", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "";

const TITULOS: Record<Aviso["tipo"], string> = {
  sin_uso_90: "Accesos sin usar en más de 90 días (revisa si siguen en el Colegio; si no, desactívalos en Accesos)",
  fallo_envio: "Informes que no se han podido enviar por correo (revísalos en Informes por persona, Envío)",
  limite_intentos: "Demasiados intentos fallidos de abrir enlaces de informe (la plataforma los ha frenado)",
  clave_caduca: "Claves y certificados que caducan (renuévalos antes de esa fecha o dejará de funcionar lo que usan)",
  borrado_proximo: "Cursos que pasan el plazo de conservación (sus respuestas se borrarán en 30 días; para evitarlo, amplía el plazo en Accesos, pestaña Avisos)",
  borrado_hecho: "Respuestas borradas por plazo",
};

function linea(a: Aviso): string {
  const d = a.detalle;
  switch (a.tipo) {
    case "sin_uso_90": return `${d.nombre} (${d.correo}): último acceso el ${fecha(d.ultimo_acceso)}`;
    case "fallo_envio": return `Envío ${d.envio} de ${d.curso}${d.prueba ? " (de prueba)" : ""}: ${d.fallos} sin enviar. Error: ${d.error ?? "sin detalle"}`;
    case "limite_intentos": return `${hora(d.fecha)}: ${d.intentos ?? "varios"} intentos en ${d.minutos ?? 1} minuto`;
    case "borrado_proximo": return `${d.curso}: ${d.respuestas} respuestas y ${d.abiertas} respuestas abiertas se borrarán el ${fecha(d.fecha_borrado)} (plazo de ${d.cursos} cursos)`;
    case "borrado_hecho": return `${d.curso}: ${d.respuestas} respuestas y ${d.abiertas} respuestas abiertas borradas`;
    case "clave_caduca": return `${d.nombre}${d.para_que ? ` (${d.para_que})` : ""}: ${d.tramo === "caducada" ? "caducó" : "caduca"} el ${fecha(d.caduca)}`;
  }
}

function texto(avisos: Aviso[], sitio: string): string {
  const partes = ["Hola:", "", "Estos son los avisos de la plataforma de Encuestas de satisfacción del Colegio:"];
  for (const tipo of Object.keys(TITULOS) as Aviso["tipo"][]) {
    const de = avisos.filter((a) => a.tipo === tipo);
    if (!de.length) continue;
    partes.push("", `${TITULOS[tipo]}:`, ...de.map((a) => `- ${linea(a)}`));
  }
  partes.push("", "Cada aviso llega una sola vez. Los ves también en Accesos, pestaña Avisos.");
  if (sitio) partes.push("", `Encuestas de satisfacción: ${sitio}`);
  return partes.join("\n");
}

const respuesta = (estado: number, cuerpo: unknown) =>
  new Response(JSON.stringify(cuerpo), { status: estado, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return respuesta(405, { error: "Método no permitido" });
  const clave = Deno.env.get("AVISOS_CLAVE") ?? "";
  if (clave.length < 24 || req.headers.get("x-clave-avisos") !== clave) return respuesta(401, { error: "No autorizado" });

  const servicio = createClient(URL_SUPABASE, CLAVE_SERVICIO, { auth: { persistSession: false } });
  const { data, error } = await servicio.rpc("avisos_para_enviar");
  if (error) return respuesta(500, { error: "No se han podido leer los avisos" });
  const { avisos, destinatarios } = data as { avisos: Aviso[]; destinatarios: string[] };
  if (!avisos.length) return respuesta(200, { avisos: 0 });
  const ids = avisos.map((a) => a.id);

  const remitente = Deno.env.get("REMITENTE") ?? (LOCAL ? "encuestas@niage.eu" : "");
  const host = Deno.env.get("SMTP_HOST") ?? (LOCAL ? "inbucket" : "");
  let fallo: string | null = null;
  if (!destinatarios.length) fallo = "No hay ninguna cuenta de administración activa";
  else if (!remitente || !host) fallo = "Falta configurar el servidor de correo o el remitente";
  else {
    const puerto = Number(Deno.env.get("SMTP_PORT") ?? (LOCAL ? "1025" : "465"));
    const transporte = nodemailer.createTransport({
      host, port: puerto, secure: puerto === 465,
      auth: Deno.env.get("SMTP_USER") ? { user: Deno.env.get("SMTP_USER"), pass: Deno.env.get("SMTP_PASS") } : undefined,
    });
    try {
      await transporte.sendMail({
        from: `Encuestas de satisfacción <${remitente}>`, to: destinatarios,
        subject: `Avisos de Encuestas de satisfacción (${avisos.length})`, text: texto(avisos, Deno.env.get("SITIO_URL") ?? ""),
      });
    } catch (e) {
      fallo = String((e as Error)?.message ?? e).slice(0, 200);
    } finally {
      transporte.close();
    }
  }
  await servicio.rpc("avisos_marcar", { p_ids: ids, p_enviado: fallo === null, p_error: fallo });
  return respuesta(fallo ? 502 : 200, { avisos: avisos.length, enviado: fallo === null, ...(fallo ? { error: fallo } : {}) });
});
