// Evolución entre cursos (Fase 3). Cada curso llega ya calculado por el servidor con el mismo criterio de anonimato
// que su vista (public.evolucion llama a public.resultados curso a curso).

import { supabase } from "./cliente";
import type { Colectivo } from "./resultados";
import type { PuntoEvolucion } from "../evolucionSerie";
export type { PuntoEvolucion };

export type MetricaEvolucion =
  | { tipo: "personas" }
  | { tipo: "recomendacion" }
  | { tipo: "bloque"; codigo: string }
  | { tipo: "pregunta"; codigo: string };

export interface Evolucion { serie: PuntoEvolucion[] }

export async function evolucion(filtro: { colectivo: Colectivo; etapa?: string }, metrica: MetricaEvolucion,
                                dimensiones: string[] = []): Promise<Evolucion> {
  const { data, error } = await supabase.rpc("evolucion", { p_filtro: filtro, p_metrica: metrica, p_dimensiones: dimensiones });
  if (error) throw error;
  return data as Evolucion;
}
