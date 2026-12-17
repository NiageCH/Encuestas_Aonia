// Edge Function: recepción de una respuesta del formulario (Fase 2, docs/FASE2_ESPECIFICACION.md §6.7).
// Quien responde no tiene sesión: esta función es la única puerta de entrada y llama, con la clave de
// servicio, a public.recibir_respuesta, que valida todo y guarda la respuesta en una sola transacción.
//
// No lee ni guarda la IP ni ninguna cabecera de quien envía, no escribe el contenido en los registros y
// devuelve solo «recibida» o un mensaje genérico. Nunca devuelve el identificador de la respuesta.

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const URL_SUPABASE = Deno.env.get("SUPABASE_URL")!;
const CLAVE_SERVICIO = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const TAMANO_MAXIMO = 200_000;   // bytes: de sobra para el cuestionario más largo

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respuesta(estado: number, cuerpo: Record<string, unknown>) {
  return new Response(JSON.stringify(cuerpo), { status: estado, headers: { ...cors, "Content-Type": "application/json" } });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return respuesta(405, { error: "Método no permitido" });

  const texto = await req.text();
  if (texto.length > TAMANO_MAXIMO) return respuesta(413, { error: "Envío demasiado grande" });
  let datos: unknown;
  try {
    datos = JSON.parse(texto);
  } catch {
    return respuesta(400, { error: "Envío no válido" });
  }
  if (!datos || typeof datos !== "object" || Array.isArray(datos)) return respuesta(400, { error: "Envío no válido" });

  const servicio = createClient(URL_SUPABASE, CLAVE_SERVICIO, { auth: { persistSession: false } });
  const { data, error } = await servicio.rpc("recibir_respuesta", { p: datos });
  if (error) {
    // P0429: rechazo que se puede reintentar (demasiado rápido, muchos envíos a la vez o reto caducado); el formulario
    // conserva las respuestas. P0001: rechazo definitivo con un mensaje que se puede mostrar. El resto, genérico.
    if (error.code === "P0429") return respuesta(429, { error: error.message, reintentar: true, motivo: error.details });
    if (error.code === "P0001") return respuesta(422, { error: error.message });
    return respuesta(500, { error: "No se ha podido guardar la respuesta", reintentar: true });
  }
  return respuesta(200, { estado: data });
});
