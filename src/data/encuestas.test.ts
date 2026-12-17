import { describe, expect, it, vi } from "vitest";

vi.mock("./cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import { codigoDesde, cursoSiguiente, duracionMinutos, mover, type BloqueEditor, type PreguntaEditor } from "./encuestas";

const p = (x: Partial<PreguntaEditor>): PreguntaEditor => ({
  id: 1, codigo: "x", texto_es: "X", texto_en: null, tipo: "escala", escala_min: 1, escala_max: 6, etiquetas: null, orden: 1, por_asignatura: false,
  por_departamento: false, condicion: null, version: 1, version_actual: 1, publicada: false, anterior: null, cambio: null, opciones: [], ...x,
});
const b = (preguntas: PreguntaEditor[]): BloqueEditor => ({ id: 1, codigo: "b", nombre: "B", nombre_en: null, orden: 1, entra_en_media: true, preguntas });

describe("editor de encuestas", () => {
  it("código a partir del nombre", () => {
    expect(codigoDesde("Autoevaluación del IB")).toBe("AUTOEVALUACION_DEL_IB");
    expect(codigoDesde("  Familias · 2026/27 ")).toBe("FAMILIAS_2026_27");
  });
  it("curso siguiente", () => {
    expect(cursoSiguiente("2025/26")).toBe("2026/27");
    expect(cursoSiguiente("2099/00")).toBe("2100/01");
  });
  it("mover una posición sin salirse de la lista", () => {
    expect(mover([1, 2, 3], 0, 1)).toEqual([2, 1, 3]);
    expect(mover([1, 2, 3], 2, -1)).toEqual([1, 3, 2]);
    expect(mover([1, 2, 3], 0, -1)).toEqual([1, 2, 3]);
    expect(mover([1, 2, 3], 2, 1)).toEqual([1, 2, 3]);
  });
  it("duración estimada: las preguntas por asignatura pesan por cada asignatura", () => {
    const sueltas = { bloques: [b(Array.from({ length: 10 }, () => p({})))], colectivo: "familias" as const, etapa: null, asignaturas_matriz: null };
    expect(duracionMinutos(sueltas)).toBe(Math.round((30 + 10 * 6) / 60));
    const matriz = { bloques: [b(Array.from({ length: 10 }, () => p({ por_asignatura: true })))], colectivo: "alumnos" as const, etapa: "pai", asignaturas_matriz: null };
    expect(duracionMinutos(matriz)).toBe(Math.round((30 + 10 * 10 * 4) / 60));
    expect(duracionMinutos({ ...matriz, asignaturas_matriz: ["A", "B"] })).toBe(Math.round((30 + 10 * 2 * 4) / 60));
  });
});
