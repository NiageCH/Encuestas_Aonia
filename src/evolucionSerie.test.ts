import { describe, expect, it } from "vitest";
import { cursosConOtraEscala, type PuntoEvolucion } from "./evolucionSerie";

describe("cursos con otra escala", () => {
  it("marca el curso con la pregunta de otra escala", () => {
    const serie: PuntoEvolucion[] = [
      { curso: "2024/25", escala: [0, 10], cambio_escala: true },
      { curso: "2025/26", escala: [1, 10] },
    ];
    expect([...cursosConOtraEscala(serie)]).toEqual(["2024/25"]);
  });
  it("en la recomendación, compara las escalas con las del último curso con datos", () => {
    const serie: PuntoEvolucion[] = [
      { curso: "2023/24", escalas: [[0, 10]] },
      { curso: "2024/25", escalas: [[1, 10]] },
      { curso: "2025/26", sin_datos: true },
    ];
    expect([...cursosConOtraEscala(serie)]).toEqual(["2023/24"]);
  });
  it("sin cambios, ninguno", () => {
    expect(cursosConOtraEscala([{ curso: "2024/25", escala: [1, 6] }, { curso: "2025/26", escala: [1, 6] }]).size).toBe(0);
  });
});
