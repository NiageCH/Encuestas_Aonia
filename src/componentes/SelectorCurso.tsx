// Selector de curso de las vistas de resultados e informes (Fase 2). App decide el curso (el de la dirección, el último
// elegido o el último con alguna encuesta cerrada) y lo reparte con este contexto. La cabecera de cada vista lo enseña
// junto al «Encuestas de satisfacción» de siempre: como desplegable si hay más de un curso y como texto si hay uno.

import { createContext, useContext, type ReactNode } from "react";
import type { CursoConResultados } from "../data/resultados";
import { t } from "../i18n";

interface Curso {
  curso: string;
  cursos: CursoConResultados[];
  cambiar: (curso: string) => void;
}

const Contexto = createContext<Curso>({ curso: "", cursos: [], cambiar: () => {} });

export function ProveedorCurso({ valor, children }: { valor: Curso; children: ReactNode }) {
  return <Contexto.Provider value={valor}>{children}</Contexto.Provider>;
}

export const useCurso = () => useContext(Contexto).curso;
/** ¿La campaña del curso elegido se hizo en la plataforma? (Si no, no hay página «Campaña».) */
export function useCampanaEnPlataforma(): boolean {
  const { curso, cursos } = useContext(Contexto);
  return !!cursos.find((c) => c.curso === curso)?.campana;
}

/** «Encuestas de satisfacción · 2026/27», con el selector si hay varios cursos, y el aviso si faltan encuestas por cerrar. */
export function CabeceraCurso() {
  const { curso, cursos, cambiar } = useContext(Contexto);
  const abiertas = cursos.find((c) => c.curso === curso)?.abiertas ?? 0;
  return (
    <>
      <p className="eyebrow en-curso-eyebrow">
        {t.alu_eyebrow}
        {curso && " · "}
        {cursos.length > 1
          ? (
            <select className="en-curso-select" aria-label={t.curso_elegir} value={curso} onChange={(e) => cambiar(e.target.value)}>
              {[...cursos].reverse().map((c) => <option key={c.curso} value={c.curso}>{c.curso}</option>)}
            </select>
          )
          : curso}
      </p>
      {abiertas > 0 && <p className="notice en-alerta" role="note">{t.curso_faltan(abiertas)}</p>}
    </>
  );
}
