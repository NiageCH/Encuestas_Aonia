// Formulario de respuesta (Fase 2, §6): quien responde no tiene sesión. Se pide la estructura por el enlace
// y se envía a la Edge Function enviar-respuesta, que valida todo en el servidor. No se envía ni se guarda
// nada que identifique a la persona.

import { FunctionsHttpError } from "@supabase/supabase-js";
import { supabase } from "./cliente";
import type { Condicion, TipoPregunta } from "./encuestas";

export interface Reto { t: number; a: string; f: string; d: number; n?: string }

export interface PreguntaFormulario {
  codigo: string;
  texto: string;
  texto_en: string | null;
  tipo: TipoPregunta;
  min: number | null;
  max: number | null;
  etiquetas: { es: string[]; en?: string[] } | null;
  por_asignatura: boolean;
  por_departamento: boolean;
  condicion: Condicion | null;
  opciones: { codigo: string; texto: string; texto_en: string | null }[] | null;
}

export interface Formulario {
  estado: "abierta" | "no_existe" | "cerrada" | "no_abierta" | "completo";
  titulo?: string;
  titulo_en?: string | null;
  abre_en?: string;
  colectivo?: "alumnos" | "familias" | "personal";
  idiomas?: string[];
  grupo?: string | null;
  dispositivo_compartido?: boolean;
  reto?: Reto;
  bloques?: { codigo: string; nombre: string; nombre_en: string | null; preguntas: PreguntaFormulario[] }[];
  asignaturas?: { nombre: string; docentes: { id: number; nombre: string }[] | null }[];
  departamentos?: string[];
  etapas?: string[];
  /** Preguntas de texto libre activas (Fase 2): cada texto se guarda suelto, sin enlace con el resto de la respuesta. */
  abiertas?: { codigo: string; texto: string; texto_en: string | null }[];
  abierta_caracteres?: number;
  /** Textos editables (Fase 2): la bienvenida (si la hay) y el aviso de privacidad de la encuesta o el común. */
  bienvenida?: string | null;
  bienvenida_en?: string | null;
  privacidad?: string | null;
  privacidad_en?: string | null;
}

export interface Envio {
  token: string;
  idioma: "es" | "en";
  reto: Reto;
  trampa: string;
  clasificacion: { etapas?: string[]; docente?: boolean; antiguedad?: string; tramo?: string };
  valoraciones: { pregunta: string; valor?: number; nsnc?: boolean; asignatura?: string; departamento?: string }[];
  opciones: { pregunta: string; opciones: string[] }[];
  docentes: { asignatura: string; docente: number }[];
  abiertas: { pregunta: string; texto: string }[];
}

export async function obtener(token: string): Promise<Formulario> {
  const { data, error } = await supabase.rpc("formulario", { p_token: token });
  if (error) throw new Error(error.message);
  return data as Formulario;
}

/** Un envío rechazado. Si se puede reintentar, el formulario conserva las respuestas y deja volver a pulsar Enviar;
 *  si el reto ha caducado, hace falta pedir uno nuevo antes. */
export class RechazoEnvio extends Error {
  constructor(mensaje: string, readonly reintentar: boolean, readonly retoCaducado = false) {
    super(mensaje);
  }
}

/** Clasifica la respuesta de la función de envío (código HTTP y cuerpo). Sin respuesta (sin conexión): se reintenta. */
export function clasificarRechazo(estado: number | null, cuerpo: { error?: string; reintentar?: boolean; motivo?: string } | null): RechazoEnvio {
  if (estado === null) return new RechazoEnvio("", true);
  if (estado === 429 || cuerpo?.reintentar || estado >= 500) return new RechazoEnvio(cuerpo?.error ?? "", true, cuerpo?.motivo === "reto_caducado");
  return new RechazoEnvio(cuerpo?.error ?? "", false);
}

export async function enviar(envio: Envio): Promise<void> {
  const { error } = await supabase.functions.invoke("enviar-respuesta", { body: envio });
  if (!error) return;
  if (error instanceof FunctionsHttpError) {
    const cuerpo = await error.context.json().catch(() => null);
    throw clasificarRechazo(error.context.status, cuerpo);
  }
  throw clasificarRechazo(null, null);   // sin conexión o la función no responde
}

/** Bits a cero al principio de un resumen. */
export function cerosIniciales(bytes: Uint8Array): number {
  let n = 0;
  for (const b of bytes) {
    if (b === 0) { n += 8; continue; }
    return n + Math.clz32(b) - 24;
  }
  return n;
}

/** Prueba de trabajo: busca n tal que sha256(«a:n») empiece por d bits a cero. Unos segundos en un móvil. */
export async function resolverReto(reto: Reto, cancelado: () => boolean = () => false): Promise<Reto> {
  const cod = new TextEncoder();
  for (let n = 0; ; n++) {
    if (n % 2000 === 0 && cancelado()) throw new Error("cancelado");
    const h = new Uint8Array(await crypto.subtle.digest("SHA-256", cod.encode(`${reto.a}:${n}`)));
    if (cerosIniciales(h) >= reto.d) return { ...reto, n: String(n) };
  }
}
