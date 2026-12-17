import { describe, expect, it, vi } from "vitest";

vi.mock("../data/cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import { escribirEtiquetas, leerEtiquetas } from "../data/encuestas";
import { etiquetasEscala } from "./OtrasEncuestas";

describe("etiquetas de escala (otras encuestas)", () => {
  it("usa las de la pregunta cuando las tiene", () => {
    expect(etiquetasEscala({ min: 1, max: 3, etiquetas: { es: ["Poco", "Bastante", "Mucho"] } })).toEqual(["Poco", "Bastante", "Mucho"]);
  });
  it("en una escala de 1 a 6 sin etiquetas, las de acuerdo habituales", () => {
    expect(etiquetasEscala({ min: 1, max: 6, etiquetas: null })).toHaveLength(6);
  });
  it("si no hay etiquetas en otra escala, al menos los números", () => {
    expect(etiquetasEscala({ min: 1, max: 4, etiquetas: null })).toEqual(["1", "2", "3", "4"]);
  });
  it("se escriben una por línea, con el inglés tras «|»", () => {
    expect(leerEtiquetas("Poco | Little\nBastante | Quite\nMucho | A lot")).toEqual({ es: ["Poco", "Bastante", "Mucho"], en: ["Little", "Quite", "A lot"] });
    expect(leerEtiquetas("Poco\nMucho")).toEqual({ es: ["Poco", "Mucho"] });
    expect(leerEtiquetas("  \n ")).toBeNull();
    expect(escribirEtiquetas({ es: ["Poco", "Mucho"], en: ["Little", "A lot"] })).toBe("Poco | Little\nMucho | A lot");
  });
});
