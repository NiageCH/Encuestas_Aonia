import { describe, expect, it } from "vitest";
import { aHash, elegirCurso, leerRuta, menu, nivelesPermitidos, permitida } from "./navegacion";

const ir = (hash: string, rol: "administrador" | "direccion" | "coordinacion") => aHash(leerRuta(hash, rol));

describe("menú de arriba", () => {
  it("Informes por persona va después de Personal y antes de Usuarios", () => {
    expect(menu("administrador")).toEqual(["/", "/alumnos", "/familias", "/personal", "/abiertas", "/evolucion", "/informes", "/otras", "/encuestas", "/usuarios"]);
    expect(menu("direccion")).toEqual(["/", "/alumnos", "/familias", "/personal", "/abiertas", "/evolucion", "/informes", "/otras"]);
  });
  it("la coordinación no ve Personal ni Usuarios, sí Informes por persona", () => {
    expect(menu("coordinacion")).toEqual(["/", "/alumnos", "/familias", "/evolucion", "/informes", "/otras"]);
  });
});

describe("gestión de encuestas (Fase 2)", () => {
  it("solo para administradores, con el cuestionario abierto en la dirección", () => {
    expect(ir("#/encuestas", "administrador")).toBe("#/encuestas");
    expect(ir("#/encuestas/12", "administrador")).toBe("#/encuestas/12");
    expect(ir("#/encuestas/no", "administrador")).toBe("#/encuestas");
    expect(ir("#/encuestas/12", "direccion")).toBe("#/");
    expect(ir("#/encuestas", "coordinacion")).toBe("#/");
  });
  it("asignación docente por curso, solo administración", () => {
    expect(ir("#/asignacion/2026-27", "administrador")).toBe("#/asignacion/2026-27");
    expect(ir("#/asignacion/otra", "administrador")).toBe("#/encuestas");
    expect(ir("#/asignacion/2026-27", "direccion")).toBe("#/");
    expect(ir("#/asignacion/2026-27", "coordinacion")).toBe("#/");
  });
  it("responsables del curso, solo administración", () => {
    expect(ir("#/responsables/2026-27", "administrador")).toBe("#/responsables/2026-27");
    expect(ir("#/responsables", "administrador")).toBe("#/informes/direccion");   // dirección antigua
    expect(ir("#/responsables/2026-27", "direccion")).toBe("#/");
  });
  it("con la pestaña del editor en la dirección", () => {
    expect(ir("#/encuestas/12/publicacion", "administrador")).toBe("#/encuestas/12/publicacion");
    expect(ir("#/encuestas/12/enlaces", "administrador")).toBe("#/encuestas/12/enlaces");
    expect(ir("#/encuestas/12/contenido", "administrador")).toBe("#/encuestas/12");
    expect(ir("#/encuestas/12/otra", "administrador")).toBe("#/encuestas/12");
  });
});

describe("navegación de la coordinación de etapa", () => {
  it("Informes por persona la lleva directamente a Profesores", () => {
    expect(ir("#/informes", "coordinacion")).toBe("#/informes/profesores");
    expect(ir("#/informes/profesores", "coordinacion")).toBe("#/informes/profesores");
  });
  it("no llega a Dirección, Equipos, Departamentos, Tutoría, Servicios ni al envío", () => {
    for (const nivel of ["direccion", "equipos", "departamentos", "tutoria", "servicios", "envio"]) {
      expect(ir(`#/informes/${nivel}`, "coordinacion")).toBe("#/informes/profesores");
    }
    expect(nivelesPermitidos("coordinacion")).toEqual(["profesores"]);
  });
  it("Personal (y sus direcciones antiguas) la llevan a Profesores", () => {
    expect(ir("#/personal", "coordinacion")).toBe("#/informes/profesores");
    expect(ir("#/personal/encuesta", "coordinacion")).toBe("#/informes/profesores");
    expect(ir("#/personal/informes/direccion", "coordinacion")).toBe("#/informes/profesores");
    expect(ir("#/profesorado", "coordinacion")).toBe("#/informes/profesores");
    expect(ir("#/responsables", "coordinacion")).toBe("#/informes/profesores");
  });
  it("no ve Usuarios", () => {
    expect(ir("#/usuarios", "coordinacion")).toBe("#/");
  });
  it("sí ve inicio, alumnos y familias", () => {
    expect(ir("#/alumnos", "coordinacion")).toBe("#/alumnos");
    expect(ir("#/familias", "coordinacion")).toBe("#/familias");
    expect(ir("#/", "coordinacion")).toBe("#/");
  });
});

describe("navegación de dirección y administración", () => {
  it("Personal es la encuesta de personal", () => {
    expect(ir("#/personal", "direccion")).toBe("#/personal");
    expect(ir("#/personal/encuesta", "direccion")).toBe("#/personal");
  });
  it("Informes por persona: todos los niveles, en orden jerárquico, empezando por Dirección", () => {
    expect(nivelesPermitidos("direccion")).toEqual(["direccion", "equipos", "departamentos", "profesores", "tutoria", "servicios"]);
    expect(nivelesPermitidos("administrador")).toEqual(["direccion", "equipos", "departamentos", "profesores", "tutoria", "servicios", "envio"]);
    expect(ir("#/informes", "direccion")).toBe("#/informes/direccion");
    expect(ir("#/informes/departamentos", "direccion")).toBe("#/informes/departamentos");
    expect(ir("#/informes/no-existe", "direccion")).toBe("#/informes/direccion");
  });
  it("las direcciones antiguas llevan a su nuevo sitio", () => {
    expect(ir("#/personal/informes/equipos", "direccion")).toBe("#/informes/equipos");
    expect(ir("#/personal/informes", "direccion")).toBe("#/informes/direccion");
    expect(ir("#/profesorado", "direccion")).toBe("#/informes/profesores");
    expect(ir("#/responsables", "direccion")).toBe("#/informes/direccion");
  });
  it("Usuarios es solo para administradores", () => {
    expect(ir("#/usuarios", "direccion")).toBe("#/");
    expect(ir("#/usuarios", "administrador")).toBe("#/usuarios");
    expect(permitida({ seccion: "/usuarios" }, "administrador")).toBe(true);
  });
  it("una dirección desconocida lleva a inicio", () => {
    expect(ir("#/no-existe", "direccion")).toBe("#/");
    expect(ir("#access_token=x&type=invite", "direccion")).toBe("#/");
  });
});

describe("selector de curso de las vistas de resultados", () => {
  it("el curso va en la dirección de las vistas de resultados e informes", () => {
    expect(ir("#/alumnos?curso=2026-27", "direccion")).toBe("#/alumnos?curso=2026-27");
    expect(ir("#/?curso=2026-27", "direccion")).toBe("#/?curso=2026-27");
    expect(ir("#/informes/equipos?curso=2026-27", "direccion")).toBe("#/informes/equipos?curso=2026-27");
    expect(leerRuta("#/familias?curso=2026-27", "coordinacion").cursoVista).toBe("2026/27");
  });
  it("y se mantiene al llevar a la coordinación a la ruta permitida", () => {
    expect(ir("#/personal?curso=2026-27", "coordinacion")).toBe("#/informes/profesores?curso=2026-27");
  });
  it("no en la gestión de encuestas ni con un curso mal escrito", () => {
    expect(ir("#/encuestas?curso=2026-27", "administrador")).toBe("#/encuestas");
    expect(ir("#/usuarios?curso=2026-27", "administrador")).toBe("#/usuarios");
    expect(ir("#/alumnos?curso=2026", "direccion")).toBe("#/alumnos");
  });
  it("por defecto, el último curso con alguna encuesta cerrada", () => {
    expect(elegirCurso(undefined, null, ["2025/26", "2026/27"])).toBe("2026/27");
  });
  it("el de la dirección manda sobre el último elegido, y los dos solo si están en la lista", () => {
    expect(elegirCurso("2025/26", "2026/27", ["2025/26", "2026/27"])).toBe("2025/26");
    expect(elegirCurso(undefined, "2025/26", ["2025/26", "2026/27"])).toBe("2025/26");
    expect(elegirCurso("2030/31", "2029/30", ["2025/26", "2026/27"])).toBe("2026/27");
  });
  it("sin cursos con encuestas cerradas, ninguno", () => {
    expect(elegirCurso("2025/26", null, [])).toBeNull();
  });
});

describe("registro de descargas", () => {
  it("pestaña de Accesos, solo para administración", () => {
    expect(ir("#/usuarios/descargas", "administrador")).toBe("#/usuarios/descargas");
    expect(ir("#/usuarios/otra", "administrador")).toBe("#/usuarios");
    expect(ir("#/usuarios/descargas", "direccion")).toBe("#/");
    expect(ir("#/usuarios/descargas", "coordinacion")).toBe("#/");
  });
  it("textos comunes, solo para administración", () => {
    expect(ir("#/textos", "administrador")).toBe("#/textos");
    expect(ir("#/textos", "direccion")).toBe("#/");
  });
  it("pestaña de avisos, solo para administración", () => {
    expect(ir("#/usuarios/avisos", "administrador")).toBe("#/usuarios/avisos");
    expect(ir("#/usuarios/avisos", "direccion")).toBe("#/");
  });
});

describe("respuestas abiertas y envío de informes (§7.9 y §7.10)", () => {
  it("las respuestas abiertas, solo Dirección y administración", () => {
    expect(ir("#/abiertas", "direccion")).toBe("#/abiertas");
    expect(ir("#/abiertas", "administrador")).toBe("#/abiertas");
    expect(ir("#/abiertas", "coordinacion")).toBe("#/");
  });
  it("el envío al profesorado, solo administración", () => {
    expect(ir("#/informes/envio", "administrador")).toBe("#/informes/envio");
    expect(ir("#/informes/envio", "direccion")).toBe("#/informes/direccion");
    expect(ir("#/informes/envio", "coordinacion")).toBe("#/informes/profesores");
  });
});

describe("curso y filtros en la misma dirección (integración de fase2)", () => {
  it("el curso va primero y los filtros detrás, y se leen los dos", () => {
    const r = { seccion: "/alumnos" as const, cursoVista: "2026/27", filtro: { grupo: "Y7 A", volver: "#/" } };
    const h = aHash(r);
    expect(h).toBe("#/alumnos?curso=2026-27&grupo=Y7%20A&volver=%23%2F");
    expect(leerRuta(h, "direccion")).toEqual(r);
  });
  it("una dirección antigua conserva el curso pero no los filtros", () => {
    expect(leerRuta("#/profesorado?curso=2026-27&grupo=Y7%20A", "direccion")).toEqual({ seccion: "/informes", nivel: "profesores", cursoVista: "2026/27" });
  });
  it("las respuestas abiertas llevan el curso; la gestión de encuestas, no", () => {
    expect(leerRuta("#/abiertas?curso=2026-27", "direccion")).toEqual({ seccion: "/abiertas", cursoVista: "2026/27" });
    expect(leerRuta("#/encuestas/5?curso=2026-27", "administrador")).toEqual({ seccion: "/encuestas", id: 5 });
  });
});
