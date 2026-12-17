// Serie de la evolución entre cursos: tipos y cálculo sin acceso a datos (se prueba sin navegador).

import type { Fila } from "./data/resultados";

export interface PuntoEvolucion {
  curso: string;
  sin_datos?: true;
  /** Pregunta usada en ese curso (otra si cambió de escala). */
  pregunta?: string;
  escala?: [number, number];
  /** Recomendación: escalas de las preguntas de recomendación de ese curso. */
  escalas?: [number, number][];
  cambio_escala?: true;
  total?: Fila;
  partes?: Fila[];
}

/** Cursos en que la escala no es la del curso más reciente con datos (se enseñan con aviso, sin unir la serie). */
export function cursosConOtraEscala(serie: PuntoEvolucion[]): Set<string> {
  const clave = (p: PuntoEvolucion) => JSON.stringify(p.escala ?? p.escalas ?? null);
  const conDatos = serie.filter((p) => !p.sin_datos);
  const ultima = conDatos.length ? clave(conDatos[conDatos.length - 1]) : null;
  return new Set(conDatos.filter((p) => p.cambio_escala || clave(p) !== ultima).map((p) => p.curso));
}
