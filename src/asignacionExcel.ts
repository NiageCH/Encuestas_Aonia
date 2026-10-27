// Lectura de la asignación docente desde Excel (plantilla o listado de Alexia), ya convertida en filas de celdas.
// Aquí solo se leen y ordenan los datos; toda la comprobación la hace el servidor (privado.asignacion_previa).
// El fichero no sale del navegador: se envían solo estas filas.

export type Celda = string | number | boolean | null | undefined;
export type Hoja = Celda[][];   // primera fila: cabecera

export interface FilaAsignacion {
  fila: number; grupo: string; apellidos: string; nombre: string; correo: string;
  curso?: string; asignatura?: string; departamento?: string; materia?: string;
}
export interface EntradaAsignacion {
  formato: "plantilla" | "alexia";
  filas: FilaAsignacion[];
  alumnos: { fila: number; grupo: string; alumnos: string }[];
  situaciones: Record<string, "alta" | "baja">;
  departamentos?: Record<string, string>;
  correspondencias?: { cuestionario: string; materia: string; asignatura: string | null; nueva?: boolean }[];
}

export const COLUMNAS_PLANTILLA = ["Curso", "Grupo", "Asignatura", "Apellidos", "Nombre", "Correo", "Departamento"];
const COLUMNAS_ALEXIA = ["Grupo", "Asignatura", "Docente", "Correo"];

const texto = (c: Celda) => (c === null || c === undefined ? "" : String(c).trim());
const vacia = (f: Celda[]) => f.every((c) => texto(c) === "");

export class ErrorFormato extends Error {}

/** Qué formato es por las hojas que tiene. */
export function detectarFormato(hojas: string[]): "plantilla" | "alexia" {
  if (hojas.includes("Detalle docente")) return "alexia";
  if (hojas.includes("Asignación")) return "plantilla";
  throw new ErrorFormato("No es la plantilla de asignación (hoja «Asignación») ni el listado de Alexia (hoja «Detalle docente»)");
}

function indices(cab: Celda[], columnas: string[], hoja: string): Record<string, number> {
  const nombres = cab.map(texto);
  const r: Record<string, number> = {};
  for (const c of columnas) {
    const i = nombres.indexOf(c);
    if (i < 0) throw new ErrorFormato(`A la hoja «${hoja}» le falta la columna «${c}»`);
    r[c] = i;
  }
  return r;
}

function situacion(v: Celda): "alta" | "baja" | null {
  const s = texto(v).toLowerCase();
  return s === "alta" || s === "baja" ? s : null;
}

/** Plantilla: hoja «Asignación» y, si están, «Departamentos» (manda en departamento, nombre y situación de cada
 *  correo, como en etl/cargar_asignaciones.py) y «Alumnos» (grupo y número de alumnos). */
export function leerPlantilla(hojas: Record<string, Hoja>): EntradaAsignacion {
  const asig = hojas["Asignación"];
  if (!asig?.length) throw new ErrorFormato("La hoja «Asignación» está vacía");
  const cab = asig[0].map(texto);
  if (COLUMNAS_PLANTILLA.some((c, i) => cab[i] !== c)) {
    throw new ErrorFormato(`Las columnas de «Asignación» deben ser: ${COLUMNAS_PLANTILLA.join(", ")}`);
  }
  const porCorreo: Record<string, { Apellidos?: string; Nombre?: string; Departamento?: string; Situación?: string }> = {};
  const situaciones: Record<string, "alta" | "baja"> = {};
  const deps = hojas["Departamentos"];
  if (deps?.length) {
    const cd = deps[0].map(texto);
    for (const f of deps.slice(1)) {
      const r = Object.fromEntries(cd.map((c, i) => [c, texto(f[i])]));
      const correo = (r["Correo"] ?? "").toLowerCase();
      if (!correo) continue;
      porCorreo[correo] = r;
      const s = situacion(r["Situación"]);
      if (s) situaciones[correo] = s;
    }
  }
  const filas: FilaAsignacion[] = [];
  asig.slice(1).forEach((f, i) => {
    if (vacia(f)) return;
    const correo = texto(f[5]).toLowerCase();
    const d = porCorreo[correo] ?? {};
    filas.push({
      fila: i + 2, curso: texto(f[0]), grupo: texto(f[1]), asignatura: texto(f[2]),
      apellidos: d.Apellidos || texto(f[3]), nombre: d.Nombre || texto(f[4]), correo,
      departamento: d.Departamento || texto(f[6]),
    });
  });
  // Hoja «Alumnado» (desde la revisión de lenguaje); las plantillas descargadas antes la llaman «Alumnos».
  return { formato: "plantilla", filas, alumnos: leerAlumnos(hojas["Alumnado"] ?? hojas["Alumnos"], "Grupo", ["Alumnado", "Alumnos"]), situaciones };
}

function leerAlumnos(hoja: Hoja | undefined, colGrupo: string, colAlumnos: string[]) {
  if (!hoja?.length) return [];
  const cab = hoja[0].map(texto);
  const ig = cab.indexOf(colGrupo), ia = cab.findIndex((c) => colAlumnos.includes(c));
  if (ig < 0 || ia < 0) return [];
  return hoja.slice(1).map((f, i) => ({ fila: i + 2, grupo: texto(f[ig]), alumnos: texto(f[ia]) }))
    .filter((x) => x.grupo !== "" && x.alumnos !== "" && /^Y\d{1,2}/i.test(x.grupo));
}

/** Listado de Alexia: «Detalle docente» (una fila por docente, grupo y materia), «Docentes» (situación) y
 *  «Tutores» (alumnos de cada grupo). Las materias se pasan tal cual: el servidor las lleva a cada pregunta. */
export function leerAlexia(hojas: Record<string, Hoja>): EntradaAsignacion {
  const det = hojas["Detalle docente"];
  if (!det?.length) throw new ErrorFormato("La hoja «Detalle docente» está vacía");
  const ix = indices(det[0], COLUMNAS_ALEXIA, "Detalle docente");
  const filas: FilaAsignacion[] = [];
  det.slice(1).forEach((f, i) => {
    if (vacia(f)) return;
    const correo = texto(f[ix.Correo]).toLowerCase();
    if (!correo && !texto(f[ix.Docente])) return;   // clase sin docente en Alexia: no es una asignación
    const [nombre, apellidos] = partirNombre(texto(f[ix.Docente]), correo);
    filas.push({ fila: i + 2, grupo: texto(f[ix.Grupo]), materia: texto(f[ix.Asignatura]), apellidos, nombre, correo });
  });
  const situaciones: Record<string, "alta" | "baja"> = {};
  const doc = hojas["Docentes"];
  if (doc?.length) {
    const cab = doc[0].map(texto);
    const ic = cab.indexOf("Correo"), is = cab.findIndex((c) => c.startsWith("Situación"));
    if (ic >= 0 && is >= 0) {
      for (const f of doc.slice(1)) {
        const s = situacion(f[is]);
        if (texto(f[ic]) && s) situaciones[texto(f[ic]).toLowerCase()] = s;
      }
    }
  }
  return { formato: "alexia", filas, alumnos: leerAlumnos(hojas["Tutores"], "Grupo", ["Alumnos"]), situaciones };
}

function sinAcentos(s: string): string {
  return s.normalize("NFD").replace(/\p{M}/gu, "");
}

/** Nombre y apellidos a partir del nombre completo y el correo (nombre.apellidos, pegados, «ñ» como «nn»):
 *  los apellidos empiezan en la primera palabra desde la que el nombre completo, pegado, empieza por esa parte del
 *  correo. Misma regla que etl/convertir_alexia_2526.py (partir_nombre). */
export function partirNombre(completo: string, correo: string): [string, string] {
  const norm = (x: string) => sinAcentos(x.replace(/ñ/gi, "nn")).toLowerCase().replace(/[^a-z]/g, "");
  const partes = completo.split(/\s+/).filter(Boolean);
  const local = correo.split("@")[0] ?? "";
  const apellido = local.includes(".") ? norm(local.split(".").pop()!) : "";
  const claves = partes.map(norm);
  if (apellido) {
    for (let i = 1; i < partes.length; i++) {
      const pegado = claves.slice(i).join("");
      if (pegado.startsWith(apellido) || (claves[i].length >= 3 && apellido.startsWith(claves[i]))) {
        return [partes.slice(0, i).join(" "), partes.slice(i).join(" ")];
      }
    }
  }
  const corte = partes.length <= 3 ? 1 : 2;
  return [partes.slice(0, corte).join(" "), partes.slice(corte).join(" ")];
}

/** Nombre propuesto para una asignatura nueva: la materia de Alexia sin el sufijo de nivel («Programación-Y7»). */
export function nombrePropuesto(materia: string): string {
  const n = materia.replace(/-\s*Y\d{1,2}\s*$/i, "").replace(/\s+/g, " ").trim();
  return n.charAt(0).toLocaleUpperCase("es") + n.slice(1);
}
