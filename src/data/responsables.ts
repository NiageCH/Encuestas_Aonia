// Responsables del curso (Fase 2): jefes de departamento (uno por departamento oficial) y Equipo de Individuación (por
// tramo). Vista previa y aplicar con registro; solo administración y bloqueado con encuestas publicadas o cerradas.

import { supabase } from "./cliente";

export type TipoResponsable = "jefe_departamento" | "jefe_equipo";
export interface Persona { correo: string; nombre: string; apellidos: string }
export interface FilaResponsable { tipo: TipoResponsable; ambito: string; personas: Persona[] }
export interface EstadoResponsables {
  curso: string; bloqueo: string | null; filas: FilaResponsable[]; personas: Persona[];
  ultima: { fecha: string; usuario: string } | null;
}
/** Lo que se manda: una fila por ámbito; correo vacío, sin responsable; nombre y apellidos solo para quien es nuevo. */
export interface EntradaResponsable { tipo: TipoResponsable; ambito: string; correo: string; nombre?: string; apellidos?: string }
export interface PreviaResponsables {
  bloqueo: string | null; puede_aplicar: boolean; errores: string[];
  cambios: { tipo: TipoResponsable; ambito: string; antes: string | null; despues: string | null }[];
  personas_nuevas: Persona[];
  sin_responsable: { tipo: TipoResponsable; ambito: string }[];
}

async function rpc<T>(nombre: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const estadoResponsables = (curso: string) => rpc<EstadoResponsables>("admin_responsables_estado", { p_curso: curso });
export const previaResponsables = (curso: string, filas: EntradaResponsable[]) => rpc<PreviaResponsables>("admin_responsables_previa", { p_curso: curso, p_entrada: { filas } });
export const aplicarResponsables = (curso: string, filas: EntradaResponsable[]) => rpc<PreviaResponsables>("admin_responsables_aplicar", { p_curso: curso, p_entrada: { filas } });
