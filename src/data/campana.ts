// Página «Campaña» de un curso (Fase 2): participación de toda la campaña (administración, dirección y, de su etapa, la
// coordinación) y preparación con acciones en bloque (solo administración). Las RPC aplican los permisos y repiten las
// comprobaciones de cada encuesta; aquí solo se llaman.

import { supabase } from "./cliente";
import type { Estado, GrupoCobertura, TipoEncuesta } from "./encuestas";

type Colectivo = "alumnos" | "familias" | "personal";

export interface ParticipacionCampana {
  curso: string;
  encuestas: { id: number; codigo: string; titulo: string; colectivo: Colectivo; etapa: string | null; tipo: TipoEncuesta;
    estado: Estado; abre_en: string | null; cierra_en: string | null; total: number }[];
  grupos: { encuesta: string; grupo: string; etapa: string; nivel: string; alumnos: number | null; recibidas: number; activo: boolean }[];
  por_dia: { dia: string; n: number }[];
}

export interface EncuestaCampana {
  id: number; codigo: string; titulo: string; colectivo: Colectivo; etapa: string | null; tipo: TipoEncuesta; estado: Estado;
  abre_en: string | null; cierra_en: string | null; grupos_confirmados: boolean; enlaces: number; problemas: string[]; respuestas: number;
}

export interface PreparacionCampana {
  curso: string;
  duplicado: { origen: string; fecha: string } | null;
  copiado: { encuestas: number; asignaturas: number; departamentos: number; responsables: number };
  asignacion: { asignaciones: number; docentes: number; grupos: number; grupos_sin_alumnado: string[]; fecha: string | null };
  responsables: { departamentos: number; departamentos_sin: string[]; tramos: number; tramos_sin: string[] };
  encuestas: EncuestaCampana[];
  cobertura: GrupoCobertura[];
  grupos_pocos: { grupo: string; alumnos: number }[];
  sin_enlace: { encuesta: string; id: number; grupo: string }[];
}

/** Resultado de una acción en bloque para cada encuesta marcada. */
export interface ResultadoBloque { codigo: string; hecho: boolean; nuevos?: number; motivo?: string; motivos?: string[] }

async function rpc<T>(nombre: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const participacionCampana = (curso: string) => rpc<ParticipacionCampana>("campana_participacion", { p_curso: curso });
export const preparacionCampana = (curso: string) => rpc<PreparacionCampana>("admin_campana", { p_curso: curso });
export const periodoEnBloque = (curso: string, ids: number[], abreEn: string, cierraEn: string) =>
  rpc<number>("admin_campana_periodo", { p_curso: curso, p_ids: ids, p_abre_en: abreEn, p_cierra_en: cierraEn });
export const enlacesEnBloque = (curso: string, ids: number[]) => rpc<ResultadoBloque[]>("admin_campana_enlaces", { p_curso: curso, p_ids: ids });
export const publicarEnBloque = (curso: string, ids: number[]) => rpc<ResultadoBloque[]>("admin_campana_publicar", { p_curso: curso, p_ids: ids });
