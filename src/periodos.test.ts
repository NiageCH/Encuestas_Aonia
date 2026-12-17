import { describe, expect, it } from "vitest";
import { periodosDistintos } from "./periodos";

const e = (codigo: string, abre: string | null, cierra: string | null, estado: "borrador" | "publicada" | "cerrada" = "borrador") =>
  ({ codigo, estado, abre_en: abre, cierra_en: cierra });

describe("periodos distintos en la campaña", () => {
  it("todas con el mismo periodo: sin aviso", () => {
    expect(periodosDistintos([e("A", "2026-11-02T08:00:00Z", "2026-11-20T15:00:00Z"), e("B", "2026-11-02T08:00:00+00:00", "2026-11-20T15:00:00Z")])).toEqual([]);
  });
  it("dos periodos: cada uno con sus encuestas", () => {
    const r = periodosDistintos([e("A", "2026-11-02T08:00:00Z", "2026-11-20T15:00:00Z"), e("B", "2026-11-02T08:00:00Z", "2026-11-27T15:00:00Z"),
                                 e("C", "2026-11-02T08:00:00Z", "2026-11-20T15:00:00Z")]);
    expect(r.map((x) => x.codigos)).toEqual([["A", "C"], ["B"]]);
  });
  it("no cuentan las cerradas ni las que aún no tienen periodo", () => {
    expect(periodosDistintos([e("A", "2026-11-02T08:00:00Z", "2026-11-20T15:00:00Z"), e("B", null, null),
                              e("C", "2025-11-02T08:00:00Z", "2025-11-20T15:00:00Z", "cerrada")])).toEqual([]);
  });
});
