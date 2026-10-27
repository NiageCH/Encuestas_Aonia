import { describe, expect, it, vi } from "vitest";

vi.mock("./cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import { clasificarRechazo } from "./formulario";

describe("rechazos del envío del formulario", () => {
  it("demasiado rápido o muchos envíos a la vez: se puede reintentar", () => {
    const x = clasificarRechazo(429, { error: "Espera unos segundos y vuelve a pulsar Enviar", reintentar: true, motivo: "rapido" });
    expect(x.reintentar).toBe(true);
    expect(x.retoCaducado).toBe(false);
  });
  it("reto caducado: se reintenta con un reto nuevo", () => {
    expect(clasificarRechazo(429, { reintentar: true, motivo: "reto_caducado" }).retoCaducado).toBe(true);
  });
  it("sin conexión o error del servidor: se puede reintentar", () => {
    expect(clasificarRechazo(null, null).reintentar).toBe(true);
    expect(clasificarRechazo(500, { error: "No se ha podido guardar la respuesta", reintentar: true }).reintentar).toBe(true);
  });
  it("enlace no válido, encuesta cerrada o tope: definitivo, con su mensaje", () => {
    const x = clasificarRechazo(422, { error: "La encuesta no está abierta" });
    expect(x.reintentar).toBe(false);
    expect(x.message).toBe("La encuesta no está abierta");
  });
});
