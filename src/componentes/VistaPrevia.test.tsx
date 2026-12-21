import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";

vi.mock("../data/cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import type { CuestionarioEditor } from "../data/encuestas";
import { VistaPrevia } from "./VistaPrevia";

const c: CuestionarioEditor = {
  id: 1, curso: "2026/27", colectivo: "familias", etapa: null, codigo: "FAM", titulo: "Familias de ejemplo", titulo_en: null,
  estado: "borrador", tipo: "satisfaccion", abre_en: null, cierra_en: null, dispositivo_compartido: false, asignaturas_matriz: null, idiomas: ["es"],
  origen: null, paridad: { total: 4, en: 1 }, respuestas: 0,
  abiertas: [], abiertas_maximo: 5,
  bloques: [{
    id: 1, codigo: "servicios", nombre: "Servicios", nombre_en: "Services", orden: 1, entra_en_media: true,
    preguntas: [
      { id: 10, codigo: "serv_comedor", texto_es: "El comedor es variado", texto_en: null, tipo: "escala", escala_min: 1, escala_max: 6, etiquetas: null, orden: 1,
        por_asignatura: false, por_departamento: false, condicion: { tipo: "uso", texto_es: "¿Usas el comedor?" }, version: 1, version_actual: 1,
        publicada: false, anterior: null, cambio: null, opciones: [] },
      { id: 11, codigo: "rec", texto_es: "Recomendaría el Colegio", texto_en: "Would recommend", tipo: "recomendacion", escala_min: 0, escala_max: 10, etiquetas: null, orden: 2,
        por_asignatura: false, por_departamento: false, condicion: null, version: 1, version_actual: 1, publicada: false, anterior: "rec_familias", cambio: "escala", opciones: [] },
    ],
  }],
};

describe("vista previa del formulario", () => {
  const html = renderToStaticMarkup(<VistaPrevia c={c} alCerrar={() => {}} />);
  it("muestra el título, los bloques y la escala de 0 a 10", () => {
    expect(html).toContain("Familias de ejemplo");
    expect(html).toContain("Servicios");
    expect(html).toContain("Recomendaría el Colegio");
    expect((html.match(/en-form-op/g) ?? []).length).toBeGreaterThanOrEqual(11);
  });
  it("la pregunta condicionada empieza oculta tras su pregunta de uso", () => {
    expect(html).toContain("¿Usas el comedor?");
    expect(html).not.toContain("El comedor es variado");
  });
  it("no envía nada: el botón de enviar está desactivado y avisa de que no se guarda", () => {
    expect(html).toMatch(/<button type="submit" class="btn primary" disabled="">/);
    expect(html).toContain("No se guarda ni se envía nada");
  });
});
