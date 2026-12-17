import { describe, expect, it } from "vitest";
import { avisosDeEncuesta, avisosGrupos, ordenGrupos } from "./coberturaGrupos";

const g = (grupo: string, encuestas: string[], etapa = "pai") => ({ grupo, etapa, nivel: grupo.split(" ")[0], existe: true, encuestas });
const cobertura = [
  g("Y6 A", ["ALU_Y6Y9"]), g("Y6 B", ["ALU_Y6Y10", "ALU_Y6Y9"]), g("Y6 D", []), g("Y10 C", ["ALU_Y6Y10"]), g("Y10 E", []),
];

describe("avisos de grupos", () => {
  it("cuenta los grupos en dos encuestas y en ninguna", () => {
    const a = avisosGrupos(cobertura);
    expect(a.dos.map((x) => x.grupo)).toEqual(["Y6 B"]);
    expect(a.ninguna.map((x) => x.grupo)).toEqual(["Y6 D", "Y10 E"]);
  });
  it("en una encuesta: sus grupos repetidos y los de sus niveles sin encuesta", () => {
    const a = avisosDeEncuesta(cobertura, "ALU_Y6Y9", "pai", ["Y6", "Y7", "Y8", "Y9"]);
    expect(a.dos.map((x) => x.grupo)).toEqual(["Y6 B"]);
    expect(a.ninguna.map((x) => x.grupo)).toEqual(["Y6 D"]);
    expect(avisosDeEncuesta(cobertura, "ALU_Y10", "pai", null).ninguna.map((x) => x.grupo)).toEqual(["Y6 D", "Y10 E"]);
  });
  it("ordena los grupos por nivel y letra", () => {
    expect(["Y10 C", "Y6 B", "Y9 A", "Y6 A"].sort(ordenGrupos)).toEqual(["Y6 A", "Y6 B", "Y9 A", "Y10 C"]);
  });
});
