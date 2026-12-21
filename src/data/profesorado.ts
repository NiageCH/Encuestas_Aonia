// Profesorado del curso (Fase 2): alta, edición, baja y quitar del curso sin subir ficheros. Solo administración; el
// servidor lo comprueba todo (correo del Colegio, departamento bloqueado con encuestas publicadas o cerradas, no quitar a
// quien tiene valoraciones o informes enviados) y lo anota en el registro.

import { supabase } from "./cliente";

export type Situacion = "alta" | "baja";
export interface Docente {
  id: number; nombre: string; apellidos: string; correo: string | null; departamento: string | null; situacion: Situacion;
  clases: number; otros_cursos: number; no_quitable: "valoraciones" | "informes" | null;
}
export interface EstadoProfesorado { bloqueo: string | null; dominio: string; departamentos: string[]; docentes: Docente[] }
export interface DatosDocente { id?: number; nombre: string; apellidos: string; correo: string; departamento: string; situacion: Situacion }

async function rpc<T>(nombre: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const estadoProfesorado = (curso: string) => rpc<EstadoProfesorado>("admin_profesorado", { p_curso: curso });
export const guardarDocente = (curso: string, d: DatosDocente) =>
  rpc<{ id: number; alta: boolean }>("admin_profesorado_guardar", { p_curso: curso, p_docente: d });
export const quitarDocente = (curso: string, id: number) =>
  rpc<{ persona_borrada: boolean }>("admin_profesorado_quitar", { p_curso: curso, p_id: id });
