// Lo que falta para publicar una encuesta (lo dice el servidor, privado.problemas_publicar) y dónde se arregla en el
// editor: la pestaña y el apartado al que lleva el enlace del aviso, o la pantalla de asignación docente del curso.

import type { Pestana } from "./navegacion";

export interface Destino { pestana: Pestana; ancla: string }
export interface Problema { texto: string; destino: Destino | null; nota?: "asignacion" }
// La asignación docente tiene su propia pantalla, por curso (#/asignacion/<curso>): el editor enlaza allí.

const REGLAS: [RegExp, Destino | "asignacion"][] = [
  [/grupos de la encuesta|exactamente estos grupos/i, { pestana: "contenido", ancla: "en-grupos" }],
  [/periodo|fecha de cierre/i, { pestana: "publicacion", ancla: "en-periodo" }],
  [/enlaces/i, { pestana: "enlaces", ancla: "en-enlaces" }],
  [/asignación docente/i, "asignacion"],
  [/encuesta de satisfacción/i, { pestana: "contenido", ancla: "en-datos" }],
  [/inglés/i, { pestana: "contenido", ancla: "en-bloques" }],
  [/preguntas|bloques|escalas|etiquetas/i, { pestana: "contenido", ancla: "en-bloques" }],
];

export function clasificarProblema(texto: string): Problema {
  const regla = REGLAS.find(([re]) => re.test(texto));
  if (!regla) return { texto, destino: null };
  return regla[1] === "asignacion" ? { texto, destino: null, nota: "asignacion" } : { texto, destino: regla[1] };
}
