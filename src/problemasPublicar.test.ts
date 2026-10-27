import { describe, expect, it } from "vitest";
import { clasificarProblema } from "./problemasPublicar";

describe("lo que falta para publicar lleva a donde se arregla", () => {
  it("fechas a Publicación, enlaces a Enlaces y QR, contenido a Contenido", () => {
    expect(clasificarProblema("Falta el periodo de apertura y cierre").destino).toEqual({ pestana: "publicacion", ancla: "en-periodo" });
    expect(clasificarProblema("La fecha de cierre ya ha pasado").destino?.pestana).toBe("publicacion");
    expect(clasificarProblema("No tiene enlaces: genéralos antes de publicar").destino).toEqual({ pestana: "enlaces", ancla: "en-enlaces" });
    expect(clasificarProblema("Faltan textos en inglés (3 de 97)").destino).toEqual({ pestana: "contenido", ancla: "en-bloques" });
    expect(clasificarProblema("Hay bloques sin preguntas").destino?.pestana).toBe("contenido");
    expect(clasificarProblema("Hay escalas distintas de 1 a 6 sin sus etiquetas").destino?.ancla).toBe("en-bloques");
    expect(clasificarProblema("Ya hay una encuesta de satisfacción de familias publicada en este curso (FAM): …").destino).toEqual({ pestana: "contenido", ancla: "en-datos" });
  });
  it("la asignación docente no tiene pantalla: nota con qué hacer, sin enlace", () => {
    expect(clasificarProblema("Hay grupos sin asignación docente: las preguntas por asignatura no tendrían asignaturas")).toEqual({
      texto: "Hay grupos sin asignación docente: las preguntas por asignatura no tendrían asignaturas", destino: null, nota: "asignacion" });
  });
  it("un aviso desconocido se muestra igual, sin enlace", () => {
    expect(clasificarProblema("Otra cosa").destino).toBeNull();
  });
});
