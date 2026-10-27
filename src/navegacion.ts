// Navegación (§7.0): rutas, direcciones antiguas y permisos por rol. Módulo puro (sin React)
// para poder probarlo. Los permisos de verdad los aplica el servidor; esto evita ofrecer en
// pantalla lo que un rol no puede ver.
//
//   #/                                  Inicio (panel general)
//   #/alumnos · #/familias
//   #/personal                          Encuesta de personal (no para la coordinación)
//   #/informes/<nivel>                  Informes por persona: direccion · equipos · departamentos · profesores
//   #/otras                             Otras encuestas (las que no son de satisfacción), si hay alguna
//   #/encuestas[/<id>]                  Gestión de encuestas (Fase 2): solo administradores
//   #/campana/<curso>                   Campaña de un curso: participación para todos; preparación, solo administradores
//   #/usuarios[/descargas]              Solo administradores: personas y actividad, o el registro de descargas
//
// Las vistas de resultados e informes llevan el curso elegido en el selector: #/alumnos?curso=2026-27.

export type Rol = "administrador" | "direccion" | "coordinacion";
export type Seccion = "/" | "/alumnos" | "/familias" | "/personal" | "/informes" | "/otras" | "/encuestas" | "/asignacion" | "/responsables" | "/campana" | "/usuarios";
export type Nivel = "direccion" | "equipos" | "departamentos" | "profesores";
/** Pestañas del editor de una encuesta. */
export type Pestana = "contenido" | "enlaces" | "publicacion" | "seguimiento";
export const PESTANAS: Pestana[] = ["contenido", "enlaces", "publicacion", "seguimiento"];

/** De arriba abajo en la jerarquía del colegio. */
export const NIVELES: Nivel[] = ["direccion", "equipos", "departamentos", "profesores"];

export interface Ruta {
  seccion: Seccion;
  nivel?: Nivel;
  /** Cuestionario abierto en el editor de encuestas, y su pestaña (por defecto, Contenido). */
  id?: number;
  pestana?: Pestana;
  /** Curso de la asignación docente («2026/27»). */
  curso?: string;
  /** Curso elegido en el selector de las vistas de resultados («2026/27»). */
  cursoVista?: string;
  /** En Accesos: la pestaña del registro de descargas. */
  descargas?: boolean;
}

/** Secciones con resultados de un curso: las que llevan el selector de curso. */
export const CON_CURSO: Seccion[] = ["/", "/alumnos", "/familias", "/personal", "/informes"];

const conCurso = (r: Ruta, hash: string) => hash +
  (r.cursoVista && CON_CURSO.includes(r.seccion) ? `?curso=${r.cursoVista.replace("/", "-")}` : "");

export function aHash(r: Ruta): string {
  if (r.seccion === "/usuarios" && r.descargas) return "#/usuarios/descargas";
  if (r.seccion === "/informes") return conCurso(r, `#/informes/${r.nivel}`);
  if (r.seccion === "/asignacion" || r.seccion === "/responsables" || r.seccion === "/campana") return `#${r.seccion}/${(r.curso ?? "").replace("/", "-")}`;
  if (r.seccion === "/encuestas" && r.id) return `#/encuestas/${r.id}${r.pestana && r.pestana !== "contenido" ? `/${r.pestana}` : ""}`;
  return conCurso(r, `#${r.seccion}`);
}

/** Niveles de «Informes por persona» que ve cada rol. */
export function nivelesPermitidos(rol: Rol): Nivel[] {
  return rol === "coordinacion" ? ["profesores"] : NIVELES;
}

export function permitida(r: Ruta, rol: Rol): boolean {
  if (r.seccion === "/usuarios" || r.seccion === "/encuestas" || r.seccion === "/asignacion" || r.seccion === "/responsables") return rol === "administrador";
  if (r.seccion === "/personal") return rol !== "coordinacion";
  if (r.seccion === "/informes") return !!r.nivel && nivelesPermitidos(rol).includes(r.nivel);
  return true;
}

/** Secciones del menú de arriba que ve cada rol, en orden. */
export function menu(rol: Rol): Seccion[] {
  const todas: Seccion[] = ["/", "/alumnos", "/familias", "/personal", "/informes", "/otras", "/encuestas", "/usuarios"];
  return todas.filter((s) => s === "/informes" || permitida({ seccion: s }, rol));
}

const informes = (nivel: Nivel | undefined, rol: Rol): Ruta => {
  const permitidos = nivelesPermitidos(rol);
  return { seccion: "/informes", nivel: nivel && permitidos.includes(nivel) ? nivel : permitidos[0] };
};

/** Lee la dirección, aplica las antiguas y lleva a cada rol a la ruta permitida más cercana. */
export function leerRuta(hash: string, rol: Rol): Ruta {
  const r = leerSeccion(hash, rol);
  const c = /[?&]curso=(\d{4}-\d{2})(&|$)/.exec(hash);
  return c && CON_CURSO.includes(r.seccion) ? { ...r, cursoVista: c[1].replace("-", "/") } : r;
}

/** Curso que muestran las vistas: el de la dirección, si no el último elegido y si no el último con alguna encuesta
 *  cerrada (la lista viene ordenada). Siempre uno de la lista; sin cursos, null. */
export function elegirCurso(enDireccion: string | undefined, recordado: string | null, cursos: string[]): string | null {
  for (const c of [enDireccion, recordado]) if (c && cursos.includes(c)) return c;
  return cursos.length ? cursos[cursos.length - 1] : null;
}

function leerSeccion(hash: string, rol: Rol): Ruta {
  const partes = hash.replace(/^#/, "").split("?")[0].split("/").filter(Boolean);
  const nivel = (x: string | undefined) => (NIVELES.includes(x as Nivel) ? (x as Nivel) : undefined);
  // Direcciones antiguas
  if (partes[0] === "profesorado") return informes("profesores", rol);
  if (partes[0] === "responsables" && !/^\d{4}-\d{2}$/.test(partes[1] ?? "")) return informes("direccion", rol);
  if (partes[0] === "personal" && partes[1] === "informes") return informes(nivel(partes[2]), rol);
  // Actuales
  if (partes[0] === "informes") return informes(nivel(partes[1]), rol);
  if (partes[0] === "personal") {
    // La coordinación solo tiene los informes de sus profesores.
    return rol === "coordinacion" ? informes("profesores", rol) : { seccion: "/personal" };
  }
  if (partes[0] === "campana") {
    // La ven todos los perfiles: el servidor decide qué encuestas (la coordinación, las de su etapa) y la preparación.
    const curso = /^\d{4}-\d{2}$/.test(partes[1] ?? "") ? partes[1].replace("-", "/") : undefined;
    return curso ? { seccion: "/campana", curso } : { seccion: "/" };
  }
  if (partes[0] === "asignacion" || partes[0] === "responsables") {
    const curso = /^\d{4}-\d{2}$/.test(partes[1] ?? "") ? partes[1].replace("-", "/") : undefined;
    const r: Ruta = curso ? { seccion: `/${partes[0]}` as Seccion, curso } : { seccion: "/encuestas" };
    return permitida(r, rol) ? r : { seccion: "/" };
  }
  if (partes[0] === "encuestas") {
    const id = Number(partes[1]);
    const pestana = PESTANAS.includes(partes[2] as Pestana) ? (partes[2] as Pestana) : undefined;
    const r: Ruta = Number.isInteger(id) && id > 0 ? { seccion: "/encuestas", id, ...(pestana ? { pestana } : {}) } : { seccion: "/encuestas" };
    return permitida(r, rol) ? r : { seccion: "/" };
  }
  const r: Ruta = partes[0] === "usuarios" && partes[1] === "descargas" ? { seccion: "/usuarios", descargas: true }
    : ["alumnos", "familias", "usuarios", "otras"].includes(partes[0]) ? { seccion: `/${partes[0]}` as Seccion } : { seccion: "/" };
  return permitida(r, rol) ? r : { seccion: "/" };
}
