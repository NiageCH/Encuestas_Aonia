// Textos editables (Fase 2): bienvenida, aviso de privacidad y texto de difusión de cada encuesta, y los textos comunes
// (aviso de privacidad por defecto y partes editables del correo de informes). Solo administración.

import { supabase } from "./cliente";

export interface TextosEncuesta {
  bienvenida: string | null; bienvenida_en: string | null;
  privacidad: string | null; privacidad_en: string | null;
  difusion: string | null; difusion_en: string | null;
  /** El aviso común: lo que se usa si la encuesta no tiene uno propio. */
  privacidad_comun: string; privacidad_comun_en: string | null;
}
export type CampoTexto = "bienvenida" | "privacidad" | "difusion";

export type ClaveComun = "privacidad" | "correo_informes_parrafo" | "correo_informes_firma";
export type TextosComunes = Record<ClaveComun, { es: string | null; en: string | null; actualizado: string }>;

/** Límites del servidor (privado.texto_maximo). */
export const MAXIMO: Record<string, number> = { bienvenida: 1500, difusion: 1500, privacidad: 4000, correo_informes_parrafo: 1500, correo_informes_firma: 300 };

async function rpc<T>(nombre: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const textosEncuesta = (id: number) => rpc<TextosEncuesta>("admin_textos_cuestionario", { p_id: id });
export const guardarTextosEncuesta = (id: number, textos: Partial<Record<`${CampoTexto}` | `${CampoTexto}_en`, string>>) =>
  rpc<void>("admin_textos_cuestionario_guardar", { p_id: id, p_textos: textos });
export const textosComunes = () => rpc<TextosComunes>("admin_textos_comunes");
export const guardarTextoComun = (clave: ClaveComun, es: string, en: string) =>
  rpc<void>("admin_textos_comunes_guardar", { p_clave: clave, p_es: es, p_en: en });

/** El texto de difusión con la dirección del enlace: {enlace} se cambia por ella; si no está, se añade al final. */
export function textoDifusion(texto: string, direccion: string): string {
  return texto.includes("{enlace}") ? texto.split("{enlace}").join(direccion) : `${texto.trim()}\n\n${direccion}`;
}
