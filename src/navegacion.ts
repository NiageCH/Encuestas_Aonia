// Navegación (§7.0): rutas, direcciones antiguas y permisos por rol. Módulo puro (sin React)
// para poder probarlo. Los permisos de verdad los aplica el servidor; esto evita ofrecer en
// pantalla lo que un rol no puede ver.
//
//   #/                                  Inicio (panel general)
//   #/alumnos · #/familias
//   #/personal                          Encuesta de personal (no para la coordinación)
//   #/informes/<nivel>                  Informes por persona: direccion · equipos · departamentos · profesores · tutoria ·
//                                       servicios · envio (envío de los informes, solo administración)
//   #/abiertas                          Respuestas abiertas: solo Dirección y administración
//   #/evolucion                         Evolución entre cursos (Fase 3): todos los roles, con su criterio de anonimato
//   #/otras                             Otras encuestas (las que no son de satisfacción), si hay alguna
//   #/encuestas[/<id>]                  Gestión de encuestas (Fase 2): solo administradores
//   #/campana/<curso>                   Campaña de un curso: participación para todos; preparación, solo administradores
//   #/usuarios[/descargas|/avisos]      Solo administradores: personas y actividad, el registro de descargas o los avisos
//
// Detrás de «?», primero el curso elegido en el selector de las vistas de resultados e informes (curso=2026-27) y
// después los filtros de cada pantalla (navegar al detalle, 30/10/2026): solo las claves de PARAMETROS. «volver» guarda
// la dirección de la que se llegó al pulsar un elemento (banda «Detalle», con «Volver»).

export type Rol = "administrador" | "direccion" | "coordinacion";
export type Seccion = "/" | "/alumnos" | "/familias" | "/personal" | "/abiertas" | "/evolucion" | "/informes" | "/otras" | "/encuestas" | "/asignacion" | "/responsables" | "/docentes" | "/campana" | "/usuarios" | "/textos";
export type Nivel = "direccion" | "equipos" | "departamentos" | "profesores" | "tutoria" | "servicios" | "envio";
/** Pestañas del editor de una encuesta. */
export type Pestana = "contenido" | "enlaces" | "publicacion" | "seguimiento";
export const PESTANAS: Pestana[] = ["contenido", "enlaces", "publicacion", "seguimiento"];

/** De arriba abajo en la jerarquía del colegio, la tutoría y los servicios y, al final, el envío de los informes. */
export const NIVELES: Nivel[] = ["direccion", "equipos", "departamentos", "profesores", "tutoria", "servicios", "envio"];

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
  /** En Accesos: la pestaña de avisos a administración y caducidad de claves. */
  avisos?: boolean;
  /** Filtros y detalle en la dirección («?clave=valor»), en el orden de PARAMETROS. */
  filtro?: Record<string, string>;
}

/** Secciones con resultados de un curso: las que llevan el selector de curso. */
export const CON_CURSO: Seccion[] = ["/", "/alumnos", "/familias", "/personal", "/abiertas", "/informes"];

/** Claves que acepta cada pantalla en la dirección. «ver»: apartado al que bajar; «volver»: de dónde se llegó. */
const COMUNES = ["ver", "volver"];
export const PARAMETROS: Record<string, string[]> = {
  "/alumnos": ["etapa", "cuestionario", "grupo", "bloque", "pregunta", ...COMUNES],
  "/familias": ["etapa", "bloque", "pregunta", ...COMUNES],
  "/personal": ["segmento", "bloque", "pregunta", ...COMUNES],
  "/informes/equipos": COMUNES,
  "/informes/departamentos": ["jefe", "departamento", ...COMUNES],
  "/informes/profesores": ["cuestionario", "grupo", "asignatura", "departamento", "profesor", "clase", ...COMUNES],
  "/informes/tutoria": ["grupo", ...COMUNES],
  "/informes/servicios": ["servicio", ...COMUNES],
};

const clavePantalla = (r: Ruta) => (r.seccion === "/informes" ? `/informes/${r.nivel}` : r.seccion);

/** Dirección sin curso ni filtros. */
function base(r: Ruta): string {
  if (r.seccion === "/usuarios" && r.descargas) return "#/usuarios/descargas";
  if (r.seccion === "/usuarios" && r.avisos) return "#/usuarios/avisos";
  if (r.seccion === "/informes") return `#/informes/${r.nivel}`;
  if (r.seccion === "/asignacion" || r.seccion === "/responsables" || r.seccion === "/docentes" || r.seccion === "/campana") return `#${r.seccion}/${(r.curso ?? "").replace("/", "-")}`;
  if (r.seccion === "/encuestas" && r.id) return `#/encuestas/${r.id}${r.pestana && r.pestana !== "contenido" ? `/${r.pestana}` : ""}`;
  return `#${r.seccion}`;
}

export function aHash(r: Ruta): string {
  const curso = r.cursoVista && CON_CURSO.includes(r.seccion) ? [`curso=${r.cursoVista.replace("/", "-")}`] : [];
  const claves = PARAMETROS[clavePantalla(r)] ?? [];
  const pares = [...curso, ...claves.filter((k) => r.filtro?.[k]).map((k) => `${k}=${encodeURIComponent(r.filtro![k])}`)];
  return pares.length ? `${base(r)}?${pares.join("&")}` : base(r);
}

/** Filtros de la dirección que acepta la pantalla de la ruta (las demás claves se descartan). */
function leerFiltro(r: Ruta, consulta: string): Ruta {
  const claves = PARAMETROS[clavePantalla(r)];
  if (!claves || !consulta) return r;
  const filtro: Record<string, string> = {};
  for (const par of consulta.split("&")) {
    const i = par.indexOf("=");
    if (i < 1) continue;
    const k = par.slice(0, i);
    let v: string;
    try { v = decodeURIComponent(par.slice(i + 1)); } catch { continue; }
    if (claves.includes(k) && v) filtro[k] = v;
  }
  return Object.keys(filtro).length ? { ...r, filtro } : r;
}

/** Niveles de «Informes por persona» que ve cada rol. */
export function nivelesPermitidos(rol: Rol): Nivel[] {
  if (rol === "coordinacion") return ["profesores"];
  return rol === "administrador" ? NIVELES : NIVELES.filter((n) => n !== "envio");
}

export function permitida(r: Ruta, rol: Rol): boolean {
  if (r.seccion === "/usuarios" || r.seccion === "/encuestas" || r.seccion === "/asignacion" || r.seccion === "/responsables" || r.seccion === "/docentes" || r.seccion === "/textos") return rol === "administrador";
  if (r.seccion === "/personal" || r.seccion === "/abiertas") return rol !== "coordinacion";
  if (r.seccion === "/informes") return !!r.nivel && nivelesPermitidos(rol).includes(r.nivel);
  return true;
}

/** Secciones del menú de arriba que ve cada rol, en orden. */
export function menu(rol: Rol): Seccion[] {
  const todas: Seccion[] = ["/", "/alumnos", "/familias", "/personal", "/abiertas", "/evolucion", "/informes", "/otras", "/encuestas", "/usuarios"];
  return todas.filter((s) => s === "/informes" || permitida({ seccion: s }, rol));
}

const informes = (nivel: Nivel | undefined, rol: Rol): Ruta => {
  const permitidos = nivelesPermitidos(rol);
  return { seccion: "/informes", nivel: nivel && permitidos.includes(nivel) ? nivel : permitidos[0] };
};

/** Lee la dirección, aplica las antiguas y lleva a cada rol a la ruta permitida más cercana. */
export function leerRuta(hash: string, rol: Rol): Ruta {
  const [camino, ...partesConsulta] = hash.replace(/^#/, "").split("?");
  const consulta = partesConsulta.join("?");
  let r = leerSeccion(camino.split("/").filter(Boolean), rol);
  // Una dirección antigua o no permitida lleva a otra pantalla: sus filtros no valen allí. El curso sí.
  if ("#" + camino.replace(/\/$/, "") === base(r)) r = leerFiltro(r, consulta);
  const c = /(?:^|&)curso=(\d{4}-\d{2})(&|$)/.exec(consulta);
  return c && CON_CURSO.includes(r.seccion) ? { ...r, cursoVista: c[1].replace("-", "/") } : r;
}

/** Curso que muestran las vistas: el de la dirección, si no el último elegido y si no el último con alguna encuesta
 *  cerrada (la lista viene ordenada). Siempre uno de la lista; sin cursos, null. */
export function elegirCurso(enDireccion: string | undefined, recordado: string | null, cursos: string[]): string | null {
  for (const c of [enDireccion, recordado]) if (c && cursos.includes(c)) return c;
  return cursos.length ? cursos[cursos.length - 1] : null;
}

function leerSeccion(partes: string[], rol: Rol): Ruta {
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
  if (partes[0] === "asignacion" || partes[0] === "responsables" || partes[0] === "docentes") {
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
    : partes[0] === "usuarios" && partes[1] === "avisos" ? { seccion: "/usuarios", avisos: true }
    : ["alumnos", "familias", "abiertas", "evolucion", "usuarios", "otras", "textos"].includes(partes[0]) ? { seccion: `/${partes[0]}` as Seccion } : { seccion: "/" };
  return permitida(r, rol) ? r : { seccion: "/" };
}
