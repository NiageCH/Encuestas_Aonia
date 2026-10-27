// Asignación docente por curso (Fase 2): estado, vista previa, aplicar, alumnos por grupo y plantilla.
// Solo administradores con doble factor: lo comprueba el servidor en cada llamada.
// El Excel se lee aquí, en el navegador (exceljs, cargada solo en esta pantalla); el fichero no se sube.

import { supabase } from "./cliente";
import { COLUMNAS_PLANTILLA, detectarFormato, leerAlexia, leerPlantilla, type EntradaAsignacion, type Hoja } from "../asignacionExcel";
import type { GrupoCobertura } from "./encuestas";

export interface GrupoAlumnos {
  grupo: string; etapa: string; nivel: string; alumnos: number | null; tope: number | null; asignaciones: number;
  enlaces: number; con_respuestas: boolean;
}
export interface EstadoAsignacion {
  curso: string; bloqueo: string | null; asignaciones: number; docentes: number;
  grupos: GrupoAlumnos[]; asignaturas: string[]; departamentos: string[]; cuestionarios: string[];
  borradores: number; cobertura: GrupoCobertura[];
  lista_asignaturas: { asignatura: string; asignaciones: number; con_respuestas: boolean; encuestas: string[]; origen: string[] }[];
  lista_departamentos: { departamento: string; oficial: boolean; docentes: number; con_respuestas: boolean; jefe: string | null }[];
  ultima: { fecha: string; usuario: string; detalle: Record<string, unknown> } | null;
}
export interface Docente { correo: string; nombre: string; apellidos: string; departamento?: string | null }
export interface Previa {
  curso: string; formato: "plantilla" | "alexia"; bloqueo: string | null; puede_aplicar: boolean;
  resumen: { filas: number; asignaciones: number; docentes: number; grupos: number; antes: number; filas_sin_encuesta: number };
  errores: { fila: number | null; motivo: string }[];
  asignaturas_nuevas: { asignatura: string; encuestas: string[]; asignaciones: number }[];
  grupos_nuevos: { grupo: string; etapa: string; nivel: string; alumnos: number | null; asignaciones: number; encuestas: string[] }[];
  docentes_nuevos: Docente[];
  sin_departamento: Docente[];
  docentes_cambian: (Docente & { nombre_antes?: string; departamento_antes?: string; situacion_antes?: string; situacion?: string })[];
  docentes_sin_clases: Docente[];
  sin_docente: { grupo: string; asignatura: string | null }[];
  codocencias: { grupo: string; asignatura: string; docentes: number }[];
  materias_no_se_pregunta: { cuestionario: string; materia: string; filas: number }[];
  materias_sin_decidir: { cuestionario: string; materia: string; filas: number }[];
  alumnos: { grupo: string; antes: number | null; despues: number; tope: number }[];
}

async function rpc<T>(nombre: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const estadoAsignacion = (curso: string) => rpc<EstadoAsignacion>("admin_asignacion_estado", { p_curso: curso });
export const previaAsignacion = (curso: string, entrada: EntradaAsignacion) => rpc<Previa>("admin_asignacion_previa", { p_curso: curso, p_entrada: entrada });
export const aplicarAsignacion = (curso: string, entrada: EntradaAsignacion) => rpc<Previa>("admin_asignacion_aplicar", { p_curso: curso, p_entrada: entrada });
export const crearGrupo = (curso: string, grupo: string, alumnos: number | null) =>
  rpc<{ grupo: string; etapa: string; nivel: string }>("admin_grupo_crear", { p_curso: curso, p_grupo: grupo, p_alumnos: alumnos });
export const retirarGrupo = (curso: string, grupo: string) =>
  rpc<{ grupo: string; asignaciones: number; enlaces: number; encuestas: string[] }>("admin_grupo_retirar", { p_curso: curso, p_grupo: grupo });
export const crearAsignatura = (curso: string, nombre: string) => rpc<{ asignatura: string }>("admin_asignatura_crear", { p_curso: curso, p_nombre: nombre });
export const renombrarAsignatura = (curso: string, nombre: string, nuevo: string) =>
  rpc<{ asignatura: string; unida: boolean }>("admin_asignatura_renombrar", { p_curso: curso, p_nombre: nombre, p_nuevo: nuevo });
export const borrarAsignatura = (curso: string, nombre: string) =>
  rpc<{ asignatura: string; asignaciones: number; correspondencias: number }>("admin_asignatura_borrar", { p_curso: curso, p_nombre: nombre });
export const crearDepartamento = (curso: string, nombre: string, oficial: boolean) =>
  rpc<{ departamento: string }>("admin_departamento_crear", { p_curso: curso, p_nombre: nombre, p_oficial: oficial });
export const retirarDepartamento = (curso: string, nombre: string) => rpc<{ departamento: string }>("admin_departamento_retirar", { p_curso: curso, p_nombre: nombre });
export const guardarAlumnos = (curso: string, alumnos: { grupo: string; alumnos: number | null }[]) =>
  rpc<number>("admin_alumnos_guardar", { p_curso: curso, p_alumnos: alumnos });

type ExcelJS = typeof import("exceljs");
const exceljs = async (): Promise<ExcelJS> => {
  const m = await import("exceljs");
  return ((m as unknown as { default?: ExcelJS }).default ?? m) as ExcelJS;
};

/** Lee el Excel (plantilla o Alexia) y lo convierte en la entrada para el servidor. */
export async function leerFichero(fichero: File): Promise<EntradaAsignacion> {
  const ExcelJS = await exceljs();
  const libro = new ExcelJS.Workbook();
  await libro.xlsx.load(await fichero.arrayBuffer());
  const hojas: Record<string, Hoja> = {};
  libro.eachSheet((h) => {
    const filas: Hoja = [];
    h.eachRow({ includeEmpty: true }, (fila, n) => {
      const valores = (fila.values as unknown[]).slice(1).map((v) => {
        if (v && typeof v === "object") {
          const o = v as { result?: unknown; text?: string; richText?: { text: string }[]; hyperlink?: string };
          if ("result" in o) return o.result as string;
          if (o.richText) return o.richText.map((r) => r.text).join("");
          if (o.text) return o.text;
        }
        return v as string;
      });
      filas[n - 1] = valores;
    });
    hojas[h.name] = Array.from(filas, (f) => f ?? []);
  });
  return detectarFormato(Object.keys(hojas)) === "alexia" ? leerAlexia(hojas) : leerPlantilla(hojas);
}

/** Plantilla del curso, rellena con la asignación y los alumnos guardados, para corregir y volver a subir. */
export async function descargarPlantilla(estado: EstadoAsignacion): Promise<void> {
  const datos = await rpc<{ filas: (string | null)[][]; alumnos: (string | number | null)[][] }>("admin_asignacion_plantilla", { p_curso: estado.curso });
  const ExcelJS = await exceljs();
  const libro = new ExcelJS.Workbook();
  const cabecera = (h: import("exceljs").Worksheet, anchos: number[]) => {
    h.getRow(1).font = { bold: true, color: { argb: "FFFFFFFF" } };
    h.getRow(1).fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF1A2C4A" } };
    anchos.forEach((a, i) => { h.getColumn(i + 1).width = a; });
    h.views = [{ state: "frozen", ySplit: 1 }];
  };
  const ins = libro.addWorksheet("Instrucciones");
  [
    [`Asignación de profesores por grupo y asignatura · curso ${estado.curso}`],
    [],
    ["1. En «Asignación», una fila por profesor, grupo y asignatura de la encuesta. Si dos profesores comparten una asignatura en un grupo, una fila para cada uno."],
    ["2. El profesor se identifica por su correo. El departamento, de la lista de la hoja «Listas»."],
    ["3. En «Alumnos», el número de alumnos de cada grupo: fija el tope de respuestas de su enlace (un 10 % más, mínimo 2)."],
    ["4. Súbela en Encuestas > Asignación docente. Antes de aplicar nada verás qué cambia y los errores fila a fila."],
  ].forEach((f) => ins.addRow(f));
  ins.getColumn(1).width = 120;
  ins.getRow(1).font = { bold: true, size: 13 };

  const asig = libro.addWorksheet("Asignación");
  asig.addRow(COLUMNAS_PLANTILLA);
  datos.filas.forEach((f) => asig.addRow(f));
  cabecera(asig, [10, 10, 50, 26, 22, 34, 30]);

  const alu = libro.addWorksheet("Alumnos");
  alu.addRow(["Grupo", "Alumnos"]);
  datos.alumnos.forEach((f) => alu.addRow(f));
  cabecera(alu, [12, 10]);

  const listas = libro.addWorksheet("Listas");
  listas.addRow([`Grupos ${estado.curso}`, `Asignaturas ${estado.curso} (nombres de las encuestas)`, `Departamentos ${estado.curso}`]);
  const largo = Math.max(estado.grupos.length, estado.asignaturas.length, estado.departamentos.length);
  for (let i = 0; i < largo; i++) listas.addRow([estado.grupos[i]?.grupo ?? null, estado.asignaturas[i] ?? null, estado.departamentos[i] ?? null]);
  cabecera(listas, [16, 60, 34]);

  // Listas desplegables en Grupo, Asignatura y Departamento
  const filasMax = Math.max(datos.filas.length + 200, 600);
  const lista = (col: string, rango: string) => {
    for (let r = 2; r <= filasMax; r++) {
      asig.getCell(`${col}${r}`).dataValidation = { type: "list", allowBlank: true, formulae: [rango], showErrorMessage: false };
    }
  };
  lista("B", `Listas!$A$2:$A$${estado.grupos.length + 1}`);
  lista("C", `Listas!$B$2:$B$${estado.asignaturas.length + 1}`);
  lista("G", `Listas!$C$2:$C$${estado.departamentos.length + 1}`);

  const buffer = await libro.xlsx.writeBuffer();
  const url = URL.createObjectURL(new Blob([buffer], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = `Asignacion_docente_${estado.curso.replace("/", "")}.xlsx`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
