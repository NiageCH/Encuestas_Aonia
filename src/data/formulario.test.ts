import { createHash } from "node:crypto";
import { describe, expect, it, vi } from "vitest";

vi.mock("./cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import { cerosIniciales, resolverReto } from "./formulario";

const ceros = (hex: string) => cerosIniciales(Uint8Array.from(Buffer.from(hex, "hex")));

describe("prueba de trabajo del formulario", () => {
  it("cuenta los bits a cero del principio como el servidor", () => {
    expect(ceros("ff")).toBe(0);
    expect(ceros("7f")).toBe(1);
    expect(ceros("0f")).toBe(4);
    expect(ceros("01")).toBe(7);
    expect(ceros("0001")).toBe(15);
    expect(ceros("000080")).toBe(16);
  });
  it("encuentra un número que cumple la dificultad (comprobado con otro sha256)", async () => {
    const reto = { t: 1, a: "abc123", f: "x", d: 10 };
    const r = await resolverReto(reto);
    const h = createHash("sha256").update(`${reto.a}:${r.n}`).digest();
    expect(cerosIniciales(new Uint8Array(h))).toBeGreaterThanOrEqual(10);
  });
  it("se puede cancelar", async () => {
    await expect(resolverReto({ t: 1, a: "z", f: "x", d: 60 }, () => true)).rejects.toThrow("cancelado");
  });
});
