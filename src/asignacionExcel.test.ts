import { describe, expect, it } from "vitest";
import { COLUMNAS_PLANTILLA, detectarFormato, ErrorFormato, leerAlexia, leerPlantilla, nombrePropuesto, partirNombre } from "./asignacionExcel";

describe("asignación docente desde Excel", () => {
  it("reconoce el formato por sus hojas", () => {
    expect(detectarFormato(["Instrucciones", "Asignación", "Listas"])).toBe("plantilla");
    expect(detectarFormato(["Resumen", "Detalle docente", "Docentes"])).toBe("alexia");
    expect(() => detectarFormato(["Hoja1"])).toThrow(ErrorFormato);
  });
  it("plantilla: filas con su número, «Departamentos» manda y «Alumnos» da el número de cada grupo", () => {
    const e = leerPlantilla({
      "Asignación": [
        ["Curso", "Grupo", "Asignatura", "Apellidos", "Nombre", "Correo", "Departamento"],
        ["2026/27", "Y7 A", "Matemáticas", "Pérez", "Ana", "Ana.Perez@Colegio.es", "Ciencias"],
        [null, null, null, null, null, null, null],
        ["2026/27", "Y7 B", "Lengua", "López", "Luis", "luis.lopez@colegio.es", ""],
      ],
      "Departamentos": [["Correo", "Apellidos", "Nombre", "Departamento", "Situación"], ["luis.lopez@colegio.es", "López García", "Luis", "Letras", "Baja"]],
      "Alumnos": [["Grupo", "Alumnos"], ["Y7 A", 22], ["Y7 B", null], ["Crèche", 10]],
    });
    expect(e.filas).toEqual([
      { fila: 2, curso: "2026/27", grupo: "Y7 A", asignatura: "Matemáticas", apellidos: "Pérez", nombre: "Ana", correo: "ana.perez@colegio.es", departamento: "Ciencias" },
      { fila: 4, curso: "2026/27", grupo: "Y7 B", asignatura: "Lengua", apellidos: "López García", nombre: "Luis", correo: "luis.lopez@colegio.es", departamento: "Letras" },
    ]);
    expect(e.situaciones).toEqual({ "luis.lopez@colegio.es": "baja" });
    expect(e.alumnos).toEqual([{ fila: 2, grupo: "Y7 A", alumnos: "22" }]);
  });
  it("plantilla con otras columnas: error claro", () => {
    expect(() => leerPlantilla({ "Asignación": [["Grupo", "Profesor"]] })).toThrow(/Las columnas de «Asignación» deben ser/);
  });
  it("Alexia: materias tal cual, nombre partido por el correo, situación y alumnos de «Tutores»", () => {
    const e = leerAlexia({
      "Detalle docente": [
        ["Etapa", "Curso", "Grupo", "Asignatura", "Código", "Docente", "Correo", "Profesor/a principal"],
        ["Secundaria (PAI)", "Y7", "Y7-B.Comp", "Matemáticas-Y7", "MAT7", "María José García Núñez", "mariajose.garcianunnez@colegio.es", "Sí"],
        ["Secundaria (PAI)", "Y7", "Y7-A", "Tutoría", "TUT", "", "", "No"],
      ],
      "Docentes": [["Docente", "Correo", "Situación hoy en Alexia"], ["María José García Núñez", "mariajose.garcianunnez@colegio.es", "Alta"]],
      "Tutores": [["Etapa", "Curso", "Grupo", "Alumnos"], ["Secundaria (PAI)", "Y7", "Y7-B.Comp", 21], ["Escuela Infantil", "PK", "PK-A", 18]],
    });
    expect(e.filas).toEqual([{ fila: 2, grupo: "Y7-B.Comp", materia: "Matemáticas-Y7", nombre: "María José", apellidos: "García Núñez", correo: "mariajose.garcianunnez@colegio.es" }]);
    expect(e.situaciones).toEqual({ "mariajose.garcianunnez@colegio.es": "alta" });
    expect(e.alumnos).toEqual([{ fila: 2, grupo: "Y7-B.Comp", alumnos: "21" }]);
  });
  it("Alexia sin las columnas necesarias: error claro", () => {
    expect(() => leerAlexia({ "Detalle docente": [["Grupo", "Docente"]] })).toThrow(/le falta la columna «Asignatura»/);
  });
  it("nombre y apellidos como en el conversor de 2025/26", () => {
    expect(partirNombre("Ana Pérez Gómez", "ana.perez@colegio.es")).toEqual(["Ana", "Pérez Gómez"]);
    expect(partirNombre("José Antonio Ruiz de la Peña", "joseantonio.ruizdelapenna@colegio.es")).toEqual(["José Antonio", "Ruiz de la Peña"]);
    expect(partirNombre("Laura Martín Sanz", "lmartin@colegio.es")).toEqual(["Laura", "Martín Sanz"]);
  });
});

describe("nombre propuesto para una asignatura nueva", () => {
  it("sin el sufijo de nivel y con mayúscula inicial", () => {
    expect(nombrePropuesto("Programación-Y7")).toBe("Programación");
    expect(nombrePropuesto("aprendizaje  interdisciplinario - Y10")).toBe("Aprendizaje interdisciplinario");
  });
});

describe("hoja de alumnado de la plantilla", () => {
  it("lee la hoja «Alumnado» y también la antigua «Alumnos»", () => {
    const base = { "Asignación": [COLUMNAS_PLANTILLA, ["2025/26", "Y7 A", "Matemáticas", "García", "Ana", "ana@x.com", "Matemáticas"]] };
    expect(leerPlantilla({ ...base, "Alumnado": [["Grupo", "Alumnado"], ["Y7 A", 22]] }).alumnos).toEqual([{ fila: 2, grupo: "Y7 A", alumnos: "22" }]);
    expect(leerPlantilla({ ...base, "Alumnos": [["Grupo", "Alumnos"], ["Y7 A", 21]] }).alumnos).toEqual([{ fila: 2, grupo: "Y7 A", alumnos: "21" }]);
  });
});
