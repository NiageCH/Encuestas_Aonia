// Gestión de encuestas (Fase 2, docs/FASE2_ESPECIFICACION.md): banco de preguntas con versiones,
// editor de cuestionarios, estados y duplicado de cursos. Solo administradores con doble factor:
// lo comprueban las RPC, no solo la interfaz.

import { supabase } from "./cliente";

export type Estado = "borrador" | "publicada" | "cerrada";
export type TipoPregunta = "escala" | "recomendacion" | "seleccion_multiple" | "opcion_unica";
export type Cambio = "escala" | "sentido" | "fusion";
export type TipoEncuesta = "satisfaccion" | "otra";
export interface Etiquetas { es: string[]; en?: string[] }

export interface Paridad { total: number; en: number }

export interface ResumenCuestionario {
  id: number;
  curso: string;
  colectivo: "alumnos" | "familias" | "personal";
  etapa: string | null;
  codigo: string;
  titulo: string;
  estado: Estado;
  tipo: TipoEncuesta;
  abre_en: string | null;
  cierra_en: string | null;
  origen: string | null;
  preguntas: number;
  respuestas: number;
  paridad: Paridad;
}

export type Condicion =
  | { tipo: "uso"; texto_es: string; texto_en?: string }
  | { tipo: "etapa"; valores: string[] }
  | { tipo: "docente"; valor: boolean }
  | { tipo: "antiguedad"; valor: "primer_ano" | "mas_de_un_ano" };

export interface Opcion { id: number; codigo: string; texto_es: string; texto_en: string | null }

export interface PreguntaEditor {
  id: number;
  codigo: string;
  texto_es: string;
  texto_en: string | null;
  tipo: TipoPregunta;
  escala_min: number | null;
  escala_max: number | null;
  etiquetas: Etiquetas | null;
  orden: number;
  por_asignatura: boolean;
  por_departamento: boolean;
  condicion: Condicion | null;
  version: number;
  version_actual: number;
  publicada: boolean;
  anterior: string | null;
  cambio: Cambio | null;
  opciones: Opcion[];
}

export interface BloqueEditor {
  id: number;
  codigo: string;
  nombre: string;
  nombre_en: string | null;
  orden: number;
  entra_en_media: boolean;
  preguntas: PreguntaEditor[];
}

export interface CuestionarioEditor {
  id: number;
  curso: string;
  colectivo: ResumenCuestionario["colectivo"];
  etapa: string | null;
  codigo: string;
  titulo: string;
  titulo_en: string | null;
  estado: Estado;
  tipo: TipoEncuesta;
  abre_en: string | null;
  cierra_en: string | null;
  dispositivo_compartido: boolean;
  asignaturas_matriz: string[] | null;
  idiomas: string[];
  origen: string | null;
  paridad: Paridad;
  respuestas: number;
  bloques: BloqueEditor[];
  /** Preguntas de texto libre (Fase 2): solo las leen Dirección y administración, con la encuesta cerrada. */
  abiertas: AbiertaEditor[];
  abiertas_maximo: number;
}

export interface AbiertaEditor { id: number; codigo: string; texto: string; texto_en: string | null; activa: boolean; respuestas: number }

export interface PreguntaBanco {
  id: number;
  codigo: string;
  texto_es: string;
  texto_en: string | null;
  tipo: TipoPregunta;
  escala_min: number | null;
  escala_max: number | null;
  version_actual: number;
  publicada: boolean;
  cuestionarios: number;
}

export interface PreguntaNueva {
  codigo: string;
  texto_es: string;
  texto_en?: string;
  tipo: TipoPregunta;
  escala_min?: number;
  escala_max?: number;
  opciones?: { codigo: string; texto_es: string; texto_en?: string }[];
  etiquetas?: Etiquetas;
  anterior?: string;
  cambio?: Cambio;
}

async function rpc<T>(nombre: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.rpc(nombre, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const encuestas = (curso?: string) =>
  rpc<{ cursos: string[]; cuestionarios: ResumenCuestionario[] }>("admin_encuestas", { p_curso: curso ?? null });
export const cuestionario = (id: number) => rpc<CuestionarioEditor>("admin_cuestionario", { p_id: id });
export const banco = (busqueda: string) => rpc<PreguntaBanco[]>("admin_banco", { p_busqueda: busqueda, p_limite: 30 });
export const versiones = (id: number) =>
  rpc<{ version: number; texto_es: string; texto_en: string | null; motivo: string | null; creada_en: string }[]>("admin_pregunta_versiones", { p_id: id });

export const duplicarCurso = (origen: string, destino: string) => rpc<number>("admin_duplicar_curso", { p_origen: origen, p_destino: destino });
export const duplicarCuestionario = (id: number, curso: string, codigo: string) =>
  rpc<number>("admin_cuestionario_duplicar", { p_id: id, p_curso: curso, p_codigo: codigo });
export const guardarCuestionario = (id: number, datos: Partial<Pick<CuestionarioEditor,
  "titulo" | "titulo_en" | "abre_en" | "cierra_en" | "dispositivo_compartido" | "asignaturas_matriz" | "tipo">> & { niveles?: string[] | null; grupos?: string[] | null; idiomas?: string[] }) =>
  rpc<void>("admin_cuestionario_guardar", { p_id: id, p_datos: datos });
export const borrarCuestionario = (id: number) => rpc<void>("admin_cuestionario_borrar", { p_id: id });
export interface EncuestaNueva { curso: string; colectivo: "alumnos" | "familias" | "personal"; etapa?: string; niveles?: string[]; codigo: string; titulo: string; idiomas: string[]; tipo: TipoEncuesta }
export const nuevoCuestionario = (datos: EncuestaNueva) => rpc<number>("admin_cuestionario_nuevo", { p_datos: datos });
export const copiarCuestionario = (id: number, curso: string, codigo: string, titulo: string, modo: "duplicado" | "plantilla", tipo?: TipoEncuesta) =>
  rpc<number>("admin_cuestionario_copiar", { p_id: id, p_curso: curso, p_codigo: codigo, p_titulo: titulo, p_modo: modo, p_tipo: tipo ?? null });
export const etiquetasPregunta = (id: number, etiquetas: Etiquetas | null) => rpc<void>("admin_pregunta_etiquetas", { p_id: id, p_etiquetas: etiquetas });
/** Las mismas etiquetas a todas las preguntas del bloque con una escala de ese número de valores distinta de 1 a 6. */
export const etiquetasBloque = (cuestionarioId: number, bloque: number, etiquetas: Etiquetas) =>
  rpc<number>("admin_bloque_etiquetas", { p_cuestionario: cuestionarioId, p_bloque: bloque, p_etiquetas: etiquetas });

/** Etiquetas escritas una por línea, con el inglés opcional tras «|»: «Poco | Little». */
export function leerEtiquetas(texto: string): Etiquetas | null {
  const lineas = texto.split("\n").map((x) => x.trim()).filter(Boolean);
  if (lineas.length === 0) return null;
  const es = lineas.map((l) => l.split("|")[0].trim());
  const en = lineas.map((l) => (l.split("|")[1] ?? "").trim());
  return en.every(Boolean) ? { es, en } : { es };
}
export const escribirEtiquetas = (e: Etiquetas | null) => (e ? e.es.map((x, i) => (e.en?.[i] ? `${x} | ${e.en[i]}` : x)).join("\n") : "");

/** Código a partir del nombre: «Autoevaluación IB» -> «AUTOEVALUACION_IB». */
export function codigoDesde(nombre: string): string {
  return nombre.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase().replace(/[^A-Z0-9]+/g, "_").replace(/^_|_$/g, "").slice(0, 30);
}

/** Niveles de cada etapa con encuesta de alumnos. */
export const NIVELES_ETAPA: Record<string, string[]> = {
  primaria: ["Y1", "Y2", "Y3", "Y4", "Y5"], pai: ["Y6", "Y7", "Y8", "Y9", "Y10"], bachillerato: ["Y11", "Y12"],
};

export const guardarBloque = (cuestionarioId: number, bloque: { id?: number; codigo?: string; nombre: string; nombre_en?: string | null; entra_en_media?: boolean }) =>
  rpc<number>("admin_bloque_guardar", { p_cuestionario: cuestionarioId, p_bloque: bloque });
export const borrarBloque = (cuestionarioId: number, bloque: number) => rpc<void>("admin_bloque_borrar", { p_cuestionario: cuestionarioId, p_bloque: bloque });
export const ordenarBloques = (cuestionarioId: number, ids: number[]) => rpc<void>("admin_bloques_ordenar", { p_cuestionario: cuestionarioId, p_bloques: ids });

export const ponerPregunta = (cuestionarioId: number, bloque: number, pregunta: number, porAsignatura = false) =>
  rpc<void>("admin_pregunta_poner", { p_cuestionario: cuestionarioId, p_bloque: bloque, p_pregunta: pregunta, p_por_asignatura: porAsignatura });
export const quitarPregunta = (cuestionarioId: number, pregunta: number) => rpc<void>("admin_pregunta_quitar", { p_cuestionario: cuestionarioId, p_pregunta: pregunta });
export const ordenarPreguntas = (cuestionarioId: number, bloque: number, ids: number[]) =>
  rpc<void>("admin_preguntas_ordenar", { p_cuestionario: cuestionarioId, p_bloque: bloque, p_preguntas: ids });
export const condicionPregunta = (cuestionarioId: number, pregunta: number, condicion: Condicion | null) =>
  rpc<void>("admin_pregunta_condicion", { p_cuestionario: cuestionarioId, p_pregunta: pregunta, p_condicion: condicion });

export const crearPregunta = (datos: PreguntaNueva) => rpc<number>("admin_pregunta_crear", { p_datos: datos });
export const textosPregunta = (id: number, textoEs: string, textoEn: string | null, motivo?: string) =>
  rpc<number>("admin_pregunta_textos", { p_id: id, p_texto_es: textoEs, p_texto_en: textoEn, p_motivo: motivo ?? null });
export const textoEnOpcion = (opcion: number, textoEn: string) => rpc<void>("admin_opcion_texto_en", { p_opcion: opcion, p_texto_en: textoEn });

export const guardarAbierta = (cuestionarioId: number, datos: { id?: number; texto: string; texto_en: string | null }) =>
  rpc<number>("admin_abierta_guardar", { p_cuestionario: cuestionarioId, p_datos: datos });
export const activarAbierta = (cuestionarioId: number, id: number, activa: boolean) =>
  rpc<void>("admin_abierta_activar", { p_cuestionario: cuestionarioId, p_id: id, p_activa: activa });
export const borrarAbierta = (cuestionarioId: number, id: number) => rpc<void>("admin_abierta_borrar", { p_cuestionario: cuestionarioId, p_id: id });
export const problemasPublicar = (id: number) => rpc<string[]>("admin_problemas_publicar", { p_id: id });
export const publicar = (id: number) => rpc<void>("admin_cuestionario_publicar", { p_id: id });
export const ampliarPlazo = (id: number, cierraEn: string) => rpc<void>("admin_cuestionario_ampliar", { p_id: id, p_cierra_en: cierraEn });

export interface Enlace { id: number; token: string; grupo: string | null; etapa: string | null; tope: number | null; recibidas: number; activo: boolean }
export const enlaces = (id: number) => rpc<Enlace[]>("admin_enlaces", { p_cuestionario: id });
export const generarEnlaces = (id: number) => rpc<number>("admin_enlaces_generar", { p_cuestionario: id });
export const guardarEnlace = (enlace: number, tope: number | null, activo: boolean) =>
  rpc<void>("admin_enlace_guardar", { p_enlace: enlace, p_tope: tope, p_activo: activo });
/** Niveles y grupos de una encuesta de alumnos: lo elegido (grupos null: todos los de los niveles) y lo que hay en el curso. */
export interface NivelesGrupos {
  niveles: string[] | null; disponibles: string[];
  grupos: string[] | null; grupos_confirmados: boolean; grupos_disponibles: { grupo: string; nivel: string }[];
}
export const niveles = (id: number) => rpc<NivelesGrupos>("admin_niveles", { p_cuestionario: id });
export const confirmarGrupos = (id: number) => rpc<void>("admin_grupos_confirmar", { p_id: id });
/** Grupos del curso y las encuestas de satisfacción de alumnos en las que entran (src/coberturaGrupos.ts). */
export const coberturaGrupos = (curso: string) => rpc<GrupoCobertura[]>("admin_cobertura_grupos", { p_curso: curso });
export interface GrupoCobertura { grupo: string; etapa: string; nivel: string; existe: boolean; encuestas: string[] }

export interface Seguimiento {
  estado: Estado;
  cierra_en: string | null;
  total: number;
  enlaces: { grupo: string | null; recibidas: number; tope: number | null; activo: boolean }[];
  por_dia: { dia: string; n: number }[];
}
export const seguimiento = (id: number) => rpc<Seguimiento>("seguimiento", { p_cuestionario: id });
/** Encuestas abiertas que puede seguir cada rol (administración y dirección, todas; coordinación, las de su etapa). */
export const seguimientoLista = () =>
  rpc<{ id: number; curso: string; codigo: string; titulo: string; estado: Estado; cierra_en: string | null }[]>("seguimiento_lista");

/** Dirección pública de un enlace de respuesta. */
export const direccionEnlace = (token: string) => `${window.location.origin}${window.location.pathname}#/r/${token}`;
export const cerrarCuestionario = (id: number) => rpc<void>("admin_cuestionario_cerrar", { p_id: id });

/** El curso siguiente a uno dado: 2025/26 -> 2026/27. */
export function cursoSiguiente(curso: string): string {
  const a = Number(curso.slice(0, 4)) + 1;
  return `${a}/${String((a + 1) % 100).padStart(2, "0")}`;
}

/** Mueve un elemento de una lista una posición arriba (-1) o abajo (+1). */
export function mover<T>(lista: T[], i: number, paso: -1 | 1): T[] {
  const j = i + paso;
  if (j < 0 || j >= lista.length) return lista;
  const copia = [...lista];
  [copia[i], copia[j]] = [copia[j], copia[i]];
  return copia;
}

/** Duración estimada de un cuestionario en minutos (mismos supuestos que la propuesta de 2026/27). */
export function duracionMinutos(c: Pick<CuestionarioEditor, "bloques" | "colectivo" | "etapa" | "asignaturas_matriz">, asignaturasPorAlumno = 10): number {
  const primaria = c.etapa === "primaria";
  let s = 30;
  for (const b of c.bloques) {
    for (const p of b.preguntas) {
      if (p.por_asignatura) s += (c.asignaturas_matriz?.length || asignaturasPorAlumno) * (primaria ? 6 : 4);
      else if (p.tipo === "seleccion_multiple") s += 20;
      else if (p.tipo === "recomendacion") s += 8;
      else s += primaria ? 8 : 6;
    }
  }
  return Math.max(1, Math.round(s / 60));
}
