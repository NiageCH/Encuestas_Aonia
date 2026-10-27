// Avisos de grupos de alumnos (no bloquean la publicación): un grupo en dos encuestas de satisfacción o en ninguna.
// La cobertura la calcula el servidor (privado.cobertura_grupos): solo grupos de niveles que alguna encuesta de
// alumnos del curso incluye, con las encuestas de satisfacción en las que entra cada uno.

import type { GrupoCobertura } from "./data/encuestas";

export interface AvisosGrupos { dos: GrupoCobertura[]; ninguna: GrupoCobertura[] }

export function avisosGrupos(cobertura: GrupoCobertura[]): AvisosGrupos {
  return {
    dos: cobertura.filter((g) => g.encuestas.length > 1),
    ninguna: cobertura.filter((g) => g.encuestas.length === 0),
  };
}

/** Avisos que tocan a una encuesta: sus grupos que están también en otra, y los de sus niveles que no están en ninguna. */
export function avisosDeEncuesta(cobertura: GrupoCobertura[], codigo: string, etapa: string | null, niveles: string[] | null): AvisosGrupos {
  const suyo = (g: GrupoCobertura) => g.etapa === etapa && (!niveles?.length || niveles.includes(g.nivel));
  return {
    dos: cobertura.filter((g) => g.encuestas.includes(codigo) && g.encuestas.length > 1),
    ninguna: cobertura.filter((g) => suyo(g) && g.encuestas.length === 0),
  };
}

/** Orden natural de grupos: por nivel (Y2 antes que Y10) y letra. */
export function ordenGrupos(a: string, b: string): number {
  const n = (x: string) => Number(/^Y(\d+)/i.exec(x)?.[1] ?? 99);
  return n(a) - n(b) || a.localeCompare(b, "es");
}
