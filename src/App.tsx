import { Fragment, useEffect, useRef, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { ProveedorAyuda } from "./componentes/Ayuda";
import { ProveedorNavegacion } from "./componentes/Detalle";
import { Migas } from "./componentes/Marco";
import { ProveedorCargados, SinResultados } from "./componentes/SinResultados";
import { estadoDeError, hayResultados, nivelAcceso, puedeVerResultados, type EstadoCarga } from "./acceso";
import { Marco, type Enlace } from "./componentes/Marco";
import { fijarCurso, tipoEnlace } from "./data/cliente";
import { ProveedorCurso } from "./componentes/SelectorCurso";
import { alCambiarSesion, mfaAdminObligatorio, miPerfil, salir, sesionActual, tomarInformePendiente, type Perfil } from "./data/sesion";
import { colectivosCargados, cursosConResultados, otrasEncuestas, type Colectivo, type CursoConResultados } from "./data/resultados";
import { t } from "./i18n";
import { aHash, CON_CURSO, elegirCurso, leerRuta, menu, type Seccion } from "./navegacion";
import { Acceso } from "./vistas/Acceso";
import { InformeEnlacePagina } from "./vistas/InformeEnlace";
import { Abiertas } from "./vistas/Abiertas";
import { Alumnos } from "./vistas/Alumnos";
import { DobleFactor } from "./vistas/DobleFactor";
import { Encuestas } from "./vistas/Encuestas";
import { Evolucion } from "./vistas/Evolucion";
import { Familias } from "./vistas/Familias";
import { Formulario } from "./vistas/Formulario";
import { OtrasEncuestas } from "./vistas/OtrasEncuestas";
import { InformesPorPersona } from "./vistas/InformesPorPersona";
import { NuevaContrasena } from "./vistas/NuevaContrasena";
import { Panel } from "./vistas/Panel";
import { Personal } from "./vistas/Personal";
import { Usuarios } from "./vistas/Usuarios";
import { Asignacion } from "./vistas/Asignacion";
import { Profesorado } from "./vistas/Profesorado";
import { TextosComunes } from "./vistas/TextosComunes";
import { Responsables } from "./vistas/Responsables";
import { Campana } from "./vistas/Campana";

/** Último curso elegido en el selector: solo una comodidad de este navegador (puede no estar disponible). */
const CLAVE_CURSO = "encuestas.curso";
const cursoRecordado = () => { try { return localStorage.getItem(CLAVE_CURSO); } catch { return null; } };
const recordarCurso = (c: string) => { try { localStorage.setItem(CLAVE_CURSO, c); } catch { /* sin almacenamiento */ } };
/** Sin ningún curso con encuestas cerradas, las vistas muestran el estado vacío de este. */
const CURSO_INICIAL = "2025/26";

const TEXTO_MENU: Record<Seccion, string> = {
  "/": t.nav_inicio, "/alumnos": t.nav_alumnos, "/familias": t.nav_familias, "/personal": t.nav_personal,
  "/informes": t.nav_informes, "/abiertas": t.nav_abiertas, "/evolucion": t.nav_evolucion, "/asignacion": t.nav_encuestas, "/responsables": t.nav_encuestas, "/docentes": t.nav_encuestas, "/textos": t.nav_encuestas, "/campana": t.nav_encuestas, "/otras": t.nav_otras, "/encuestas": t.nav_encuestas, "/usuarios": t.nav_usuarios,
};

export function App() {
  const [hash, setHash] = useState(window.location.hash);
  const [sesion, setSesion] = useState<Session | null | undefined>(undefined);
  const [perfil, setPerfil] = useState<Perfil | null | undefined>(undefined);
  // Llegada desde el enlace de invitación o de recuperación: primero, la contraseña nueva.
  const [pidiendoClave, setPidiendoClave] = useState(tipoEnlace);
  const [mfaObligatorio, setMfaObligatorio] = useState<boolean | undefined>(undefined);
  const [cargados, setCargados] = useState<EstadoCarga>({ estado: "cargando" });
  const [hayOtras, setHayOtras] = useState(false);
  const [cursos, setCursos] = useState<CursoConResultados[] | undefined>(undefined);

  // El foco vuelve arriba al cambiar de pantalla; no al cambiar solo un filtro de la misma pantalla.
  const pantalla = useRef(window.location.hash.split("?")[0]);
  useEffect(() => {
    const alCambiar = () => {
      setHash(window.location.hash);
      const nueva = window.location.hash.split("?")[0];
      if (nueva !== pantalla.current) document.getElementById("app")?.focus();
      pantalla.current = nueva;
    };
    window.addEventListener("hashchange", alCambiar);
    return () => window.removeEventListener("hashchange", alCambiar);
  }, []);

  useEffect(() => {
    sesionActual().then(setSesion);
    return alCambiarSesion(setSesion);
  }, []);

  // Vuelta de Microsoft desde el enlace personal de un docente (§7.11): se retoma el informe que se estaba abriendo.
  const [informePendiente] = useState(tomarInformePendiente);
  useEffect(() => {
    if (informePendiente && sesion !== undefined) window.location.hash = `#/informe/${informePendiente}`;
  }, [informePendiente, sesion]);

  useEffect(() => {
    if (!sesion) { setPerfil(sesion === null ? null : undefined); return; }
    miPerfil(sesion.user.id).then(setPerfil).catch(() => setPerfil(null));
    mfaAdminObligatorio().then(setMfaObligatorio);
  }, [sesion]);

  // Colectivos con resultados cargados en el curso (estado vacío de las pantallas). Solo cuando la sesión puede ver
  // resultados: un administrador, después del doble factor. Se vuelve a preguntar cuando eso cambia (al pasar el código);
  // antes se preguntaba con la sesión todavía sin verificar y la respuesta vacía se quedaba como «no hay resultados».
  const listo = puedeVerResultados(perfil?.rol, perfil?.activo, mfaObligatorio, nivelAcceso(sesion?.access_token));
  const rol = perfil?.rol ?? "coordinacion";
  const rutaLeida = leerRuta(hash, rol);
  const enResultados = CON_CURSO.includes(rutaLeida.seccion);
  useEffect(() => {
    if (!listo) { setHayOtras(false); return; }
    let vigente = true;
    // «Otras encuestas» solo aparece en el menú si el usuario puede ver alguna.
    otrasEncuestas().then((l) => vigente && setHayOtras(l.length > 0)).catch(() => vigente && setHayOtras(false));
    return () => { vigente = false; };
  }, [listo, sesion?.user.id]);
  // Cursos del selector: los que tienen alguna encuesta de satisfacción cerrada que ve el perfil. Se vuelven a pedir al
  // entrar en las vistas de resultados desde otra sección: una encuesta cerrada en Encuestas añade su curso.
  useEffect(() => {
    if (!listo) { setCursos(undefined); return; }
    if (!enResultados) return;
    let vigente = true;
    setCursos(undefined);
    cursosConResultados()
      .then((c) => vigente && setCursos(c))
      .catch((e) => { if (vigente) { setCursos([]); setCargados(estadoDeError(e)); } });
    return () => { vigente = false; };
  }, [listo, sesion?.user.id, enResultados]);

  // Curso de las vistas: el de la dirección, el último elegido o el último con alguna encuesta cerrada.
  const curso = elegirCurso(rutaLeida.cursoVista, cursoRecordado(), (cursos ?? []).map((c) => c.curso)) ?? CURSO_INICIAL;
  fijarCurso(curso);
  const cursoListo = cursos !== undefined;
  useEffect(() => {
    if (!listo || !cursoListo) { setCargados({ estado: "cargando" }); return; }
    let vigente = true;
    colectivosCargados()
      .then((c) => vigente && setCargados({ estado: "listo", colectivos: c }))
      .catch((e) => vigente && setCargados(estadoDeError(e)));
    return () => { vigente = false; };
  }, [listo, cursoListo, curso, sesion?.user.id]);

  // Formulario de respuesta (Fase 2): se entra con el enlace del grupo, sin sesión.
  const formulario = /^#\/r\/([A-Za-z0-9_-]{16,})$/.exec(hash);
  if (formulario) {
    return <Marco ruta="" enlaces={[]} publico><Formulario token={formulario[1]} /></Marco>;
  }

  // Enlace personal de un docente (§7.10): sin cuenta, antes de cualquier comprobación de sesión.
  const enlace = /^#\/informe\/([A-Za-z0-9_-]{40,})$/.exec(hash);
  if (informePendiente && !enlace) {
    return <Marco ruta="" enlaces={[]}><div className="page"><p className="en-cargando">{t.cargando}</p></div></Marco>;
  }
  if (enlace) {
    return <Marco ruta="" enlaces={[]}><ProveedorAyuda><InformeEnlacePagina token={enlace[1]} /></ProveedorAyuda></Marco>;
  }

  if (sesion === undefined || (sesion && (perfil === undefined || mfaObligatorio === undefined))) {
    return <Marco ruta="" enlaces={[]}><div className="page"><p className="en-cargando">{t.cargando}</p></div></Marco>;
  }

  if (!sesion) {
    return <Marco ruta="" enlaces={[]}><Acceso /></Marco>;
  }
  const usuario = { nombre: perfil?.nombre ?? sesion.user.email ?? "", onSalir: salir };

  if (pidiendoClave) {
    return (
      <Marco ruta="" enlaces={[]} usuario={usuario}>
        <NuevaContrasena invitacion={pidiendoClave === "invite"}
                         alTerminar={() => { setPidiendoClave(null); window.location.hash = "#/"; }} />
      </Marco>
    );
  }
  if (!perfil || !perfil.activo) {
    return <Marco ruta="" enlaces={[]} usuario={usuario}><Acceso mensaje={t.sin_perfil} /></Marco>;
  }
  // Administradores: doble factor obligatorio (aal2) antes de entrar (§3).
  // Solo en el entorno local de desarrollo puede estar desactivado (docs/DESPLIEGUE.md).
  if (perfil.rol === "administrador" && mfaObligatorio !== false && nivelAcceso(sesion.access_token) !== "aal2") {
    return <Marco ruta="" enlaces={[]} usuario={usuario}><DobleFactor alSalir={salir} /></Marco>;
  }

  // Ruta y permisos (src/navegacion.ts): direcciones antiguas y lo que ve cada rol.
  // Con más de un curso, el elegido va en la dirección de las vistas de resultados (y en los enlaces del menú).
  const varios = (cursos ?? []).length > 1;
  const conCurso = (r: typeof rutaLeida) => ({ ...r, cursoVista: varios && CON_CURSO.includes(r.seccion) ? curso : undefined });
  const ruta = conCurso(rutaLeida);
  if (aHash(ruta) !== window.location.hash) window.history.replaceState(null, "", aHash(ruta));
  const enlaces: Enlace[] = menu(perfil.rol).filter((s) => s !== "/otras" || hayOtras)
    .map((s) => ({ ruta: s, texto: TEXTO_MENU[s], href: `#${s}${varios && CON_CURSO.includes(s) ? `?curso=${curso.replace("/", "-")}` : ""}` }));
  const cambiarCurso = (c: string) => { recordarCurso(c); window.location.hash = aHash({ ...ruta, cursoVista: c }); };
  if (CON_CURSO.includes(ruta.seccion) && !cursoListo) {
    return <Marco ruta={ruta.seccion} enlaces={enlaces} usuario={usuario}><div className="page"><p className="en-cargando">{t.cargando}</p></div></Marco>;
  }

  const visibles: Colectivo[] = perfil.rol === "coordinacion" ? ["alumnos", "familias"] : ["alumnos", "familias", "personal"];
  const hay = (...c: Colectivo[]) => hayResultados(cargados, c);
  const vacia = (titulo: string, colectivo?: Colectivo) => (
    <div className="page"><Migas actual={titulo} /><h1>{titulo}</h1><SinResultados colectivo={colectivo} /></div>
  );
  const vista = ruta.seccion === "/" ? (cargados.estado === "cargando" ? <div className="page"><p className="en-cargando">{t.cargando}</p></div>
                                       : hay(...visibles) ? <Panel perfil={perfil} /> : vacia(t.nav_inicio))
    : ruta.seccion === "/alumnos" ? (hay("alumnos") ? <Alumnos perfil={perfil} /> : vacia(t.nav_alumnos, "alumnos"))
    : ruta.seccion === "/familias" ? (hay("familias") ? <Familias perfil={perfil} /> : vacia(t.nav_familias, "familias"))
    : ruta.seccion === "/personal" ? <Personal />
    : ruta.seccion === "/abiertas" ? <Abiertas />
    : ruta.seccion === "/evolucion" ? <Evolucion perfil={perfil} />
    : ruta.seccion === "/informes" ? <InformesPorPersona perfil={perfil} nivel={ruta.nivel ?? "profesores"} />
    : ruta.seccion === "/encuestas" ? <Encuestas id={ruta.id} pestana={ruta.pestana} />
    : ruta.seccion === "/asignacion" ? <Asignacion curso={ruta.curso!} />
    : ruta.seccion === "/responsables" ? <Responsables curso={ruta.curso!} />
    : ruta.seccion === "/docentes" ? <Profesorado curso={ruta.curso!} />
    : ruta.seccion === "/textos" ? <TextosComunes />
    : ruta.seccion === "/campana" ? <Campana curso={ruta.curso!} perfil={perfil} />
    : ruta.seccion === "/otras" ? <OtrasEncuestas perfil={perfil} />
    : <Usuarios perfil={perfil} pestana={ruta.descargas ? "descargas" : ruta.avisos ? "avisos" : "personas"} />;
  return (
    <Marco ruta={ruta.seccion === "/asignacion" || ruta.seccion === "/responsables" || ruta.seccion === "/docentes" || ruta.seccion === "/textos" ? "/encuestas"
                 : ruta.seccion === "/campana" ? (perfil.rol === "administrador" ? "/encuestas" : "/") : ruta.seccion} enlaces={enlaces} usuario={{ nombre: perfil.nombre, onSalir: salir }}
           curso={CON_CURSO.includes(ruta.seccion) ? curso : undefined}>
      {perfil.rol === "administrador" && mfaObligatorio === false && <p className="en-aviso-entorno" role="note">{t.mfa_desactivado_local}</p>}
      <ProveedorCurso valor={{ curso, cursos: cursos ?? [], cambiar: cambiarCurso }}>
        <ProveedorCargados cargados={cargados}><ProveedorNavegacion ruta={ruta} rol={perfil.rol}><ProveedorAyuda><Fragment key={curso}>{vista}</Fragment></ProveedorAyuda></ProveedorNavegacion></ProveedorCargados>
      </ProveedorCurso>
    </Marco>
  );
}
