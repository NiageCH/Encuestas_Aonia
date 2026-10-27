// Avisos de la página «Campaña»: encuestas del curso con periodos distintos. Módulo puro, con tests.

import type { EncuestaCampana } from "./data/campana";

/** Periodos distintos entre las encuestas que aún no se han cerrado y ya tienen uno. */
export function periodosDistintos(encuestas: Pick<EncuestaCampana, "codigo" | "estado" | "abre_en" | "cierra_en">[]): { periodo: string; codigos: string[] }[] {
  const grupos = new Map<string, string[]>();
  for (const e of encuestas) {
    if (e.estado === "cerrada" || !e.abre_en || !e.cierra_en) continue;
    const k = `${new Date(e.abre_en).toISOString()}|${new Date(e.cierra_en).toISOString()}`;
    grupos.set(k, [...(grupos.get(k) ?? []), e.codigo]);
  }
  return grupos.size > 1 ? [...grupos].map(([k, codigos]) => ({ periodo: k, codigos })) : [];
}
