// Avisos por correo a administración (Fase 2): lo que se ha avisado y la lista de claves con su caducidad (solo el nombre,
// para qué sirve y la fecha; nunca el valor). Solo administración: el servidor lo comprueba en cada RPC.

import { supabase } from "./cliente";

export type TipoAviso = "sin_uso_90" | "fallo_envio" | "limite_intentos" | "clave_caduca" | "borrado_proximo" | "borrado_hecho";

export interface Aviso {
  id: number;
  tipo: TipoAviso;
  detalle: Record<string, string | number | boolean | null>;
  creado: string;
  enviado: string | null;
  intentos: number;
  error: string | null;
}

export interface Clave { nombre: string; para_que: string | null; caduca: string; dias: number }

export interface DatosAvisos { avisos: Aviso[]; claves: Clave[]; programado: boolean }

async function rpc<T>(nombre: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const avisos = () => rpc<DatosAvisos>("admin_avisos");
export const guardarClave = (nombre: string, para_que: string, caduca: string) =>
  rpc<void>("admin_clave_guardar", { p_nombre: nombre, p_para_que: para_que, p_caduca: caduca });
export interface Plazos {
  respuestas_cursos: number; descargas_anos: number;
  cursos: { curso: string; respuestas: number; abiertas: number; se_borra: string; vencido: boolean; aviso: string | null }[];
  descargas: number; descargas_vencidas: number; programado: boolean;
}
export const plazos = () => rpc<Plazos>("admin_plazos");
export const guardarPlazos = (respuestas: number, descargas: number) =>
  rpc<void>("admin_plazos_guardar", { p_respuestas_cursos: respuestas, p_descargas_anos: descargas });
export const borrarClave = (nombre: string) => rpc<void>("admin_clave_borrar", { p_nombre: nombre });
