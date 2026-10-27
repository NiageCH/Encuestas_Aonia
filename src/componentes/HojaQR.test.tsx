import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";

vi.mock("../data/cliente", () => ({ supabase: {}, curso: () => "2025/26" }));
import { CodigoQR } from "./HojaQR";

describe("hoja de códigos QR", () => {
  it("dibuja el código como SVG, sin HTML incrustado ni peticiones externas", () => {
    const html = renderToStaticMarkup(<CodigoQR texto="https://encuestas.ejemplo/#/r/abcdefghijklmnopqrstuv" />);
    expect(html).toMatch(/^<svg/);
    expect(html).toContain('<path d="M');
    expect(html).not.toMatch(/https?:\/\/(?!www\.w3\.org)/);
  });
  it("cambia con la dirección", () => {
    const a = renderToStaticMarkup(<CodigoQR texto="https://x/#/r/aaaaaaaaaaaaaaaaaaaaaa" />);
    const b = renderToStaticMarkup(<CodigoQR texto="https://x/#/r/bbbbbbbbbbbbbbbbbbbbbb" />);
    expect(a).not.toBe(b);
  });
});
