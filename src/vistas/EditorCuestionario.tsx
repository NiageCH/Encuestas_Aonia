// Editor de un cuestionario (Fase 2, §3 y §4): datos generales, bloques y preguntas en orden, textos en
// español e inglés con control de paridad, preguntas condicionadas, banco de preguntas con versiones y
// vista previa. Solo se edita un borrador; una encuesta publicada o cerrada se duplica.

import { useEffect, useState, type FormEvent } from "react";
import { HojaQR } from "../componentes/HojaQR";
import { Migas } from "../componentes/Marco";
import { VistaPrevia } from "../componentes/VistaPrevia";
import {
  activarAbierta, ampliarPlazo, banco, borrarAbierta, borrarBloque, guardarAbierta, borrarCuestionario, cerrarCuestionario, coberturaGrupos, condicionPregunta, confirmarGrupos, crearPregunta, cuestionario as cargar,
  direccionEnlace, duplicarCuestionario, duracionMinutos, enlaces as cargarEnlaces, generarEnlaces, guardarBloque, guardarCuestionario,
  guardarEnlace, mover, niveles as cargarNiveles, ordenarBloques, ordenarPreguntas, ponerPregunta, problemasPublicar, publicar, etiquetasPregunta, etiquetasBloque, leerEtiquetas, escribirEtiquetas,
  quitarPregunta, seguimiento as cargarSeguimiento, textosPregunta, type Enlace, type GrupoCobertura, type NivelesGrupos, type Seguimiento,
  type AbiertaEditor, type BloqueEditor, type Cambio, type Condicion, type CuestionarioEditor, type PreguntaBanco, type PreguntaEditor, type TipoPregunta,
} from "../data/encuestas";
import { guardarTextosEncuesta, MAXIMO, textoDifusion, textosEncuesta, type TextosEncuesta } from "../data/textos";
import { ParTextos } from "../componentes/ParTextos";
import { t } from "../i18n";
import { aHash, PESTANAS, type Pestana } from "../navegacion";
import { avisosDeEncuesta, ordenGrupos, type AvisosGrupos } from "../coberturaGrupos";
import { clasificarProblema, type Destino } from "../problemasPublicar";
import { EstadoChip } from "./Encuestas";

type Accion = (fn: () => Promise<unknown>, ok?: string) => Promise<boolean>;
// Encuestas de alumnos: niveles y grupos elegidos, y en qué encuestas de satisfacción entra cada grupo del curso.
interface Grupos { info: NivelesGrupos; cobertura: GrupoCobertura[] }

export function EditorCuestionario({ id, pestana }: { id: number; pestana: Pestana }) {
  const [c, setC] = useState<CuestionarioEditor | null>(null);
  const [problemas, setProblemas] = useState<string[]>([]);
  const [grupos, setGrupos] = useState<Grupos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [previa, setPrevia] = useState(false);
  const [textos, setTextos] = useState<TextosEncuesta | null>(null);
  const [ancla, setAncla] = useState<string | null>(null);
  // Ir a una pestaña (y, si se indica, al apartado que hay que completar).
  const ir = (d: Destino | Pestana) => {
    const destino = typeof d === "string" ? { pestana: d, ancla: "en-pestanas" } : d;
    window.location.hash = aHash({ seccion: "/encuestas", id, pestana: destino.pestana });
    setAncla(destino.ancla);
  };
  useEffect(() => {
    if (!ancla || !c) return;
    const el = document.getElementById(ancla);
    if (el) { el.scrollIntoView({ behavior: "smooth", block: "start" }); setAncla(null); }
  }, [ancla, pestana, c]);

  async function recargar() {
    try {
      const datos = await cargar(id);
      setTextos(await textosEncuesta(id));
      setProblemas(datos.estado === "borrador" ? await problemasPublicar(id) : []);
      if (datos.colectivo === "alumnos") {
        const [info, cobertura] = await Promise.all([cargarNiveles(id), coberturaGrupos(datos.curso)]);
        setGrupos({ info, cobertura });
      }
      setC(datos);
    } catch (e) {
      setError((e as Error).message || t.error_datos);
    }
  }
  useEffect(() => { setC(null); recargar(); }, [id]);

  const accion: Accion = async (fn, ok) => {
    setError(null); setAviso(null);
    try {
      await fn();
      if (ok) setAviso(ok);
      await recargar();
      return true;
    } catch (e) {
      setError((e as Error).message || t.error_datos);
      return false;
    }
  };

  if (!c) {
    return <div className="page"><Migas actual={t.nav_encuestas} />{error ? <p className="notice en-alerta en-alerta-neg">{error}</p> : <p className="en-cargando">{t.cargando}</p>}</div>;
  }
  const editable = c.estado === "borrador";
  const avisos = editable && c.tipo === "satisfaccion" && grupos ? avisosDeEncuesta(grupos.cobertura, c.codigo, c.etapa, grupos.info.niveles) : null;
  const hayAvisos = !!avisos && avisos.dos.length + avisos.ninguna.length > 0;

  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow"><a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a> · {t.enc_curso(c.curso)}</p>
      <h1>{c.titulo} <EstadoChip estado={c.estado} /></h1>
      <p className="lead">
        {t.panel_colectivo[c.colectivo]}{c.etapa ? ` · ${t.etapas[c.etapa as keyof typeof t.etapas] ?? c.etapa}` : ""} · {c.codigo}
        {c.origen ? ` · ${t.enc_desde(c.origen)}` : ""}
      </p>

      <div className="en-kpis en-noprint">
        <div className="card en-kpi"><div className="l">{t.enc_k_preguntas}</div><div className="v">{c.bloques.reduce((n, b) => n + b.preguntas.length, 0)}</div><div className="d">{t.enc_k_bloques(c.bloques.length)}</div></div>
        <div className="card en-kpi"><div className="l">{t.enc_k_ingles}</div><div className="v">{c.paridad.en} <small>/ {c.paridad.total}</small></div><div className="d">{c.paridad.en === c.paridad.total ? t.enc_k_ingles_ok : t.enc_k_ingles_faltan(c.paridad.total - c.paridad.en)}</div></div>
        <div className="card en-kpi"><div className="l">{t.enc_k_duracion}</div><div className="v">{duracionMinutos(c)} <small>min</small></div><div className="d">{t.enc_k_duracion_d}</div></div>
        <div className="card en-kpi"><div className="l">{t.enc_col_respuestas}</div><div className="v">{c.respuestas}</div><div className="d">{t.enc_k_respuestas_d}</div></div>
      </div>

      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}

      <Acciones c={c} accion={accion} abrirPrevia={() => setPrevia(true)} />
      {c.estado === "borrador" && (problemas.length > 0 || hayAvisos) && <Faltan problemas={problemas} avisos={avisos} ir={ir} curso={c.curso} />}
      {!editable && <p className="notice en-alerta">{t.enc_solo_lectura}</p>}

      <nav className="en-pestanas en-noprint" id="en-pestanas" aria-label={t.enc_pestanas_aria}>
        {PESTANAS.map((x) => (
          <a key={x} href={aHash({ seccion: "/encuestas", id, pestana: x })} className={x === pestana ? "on" : undefined}
             aria-current={x === pestana ? "page" : undefined}>
            {t.enc_pestanas[x]}
            {x === "publicacion" && c.estado === "borrador" && problemas.length > 0 && <span className="en-pestana-marca">{problemas.length}</span>}
            {x === "seguimiento" && c.estado !== "borrador" && <span className="en-pestana-cifra">{c.respuestas}</span>}
          </a>
        ))}
      </nav>

      {pestana === "contenido" && (
        <>
          <DatosGenerales c={c} editable={editable} accion={accion} grupos={grupos} />
          <h2 className="section-title" id="en-bloques">{t.enc_bloques}</h2>
          <p className="sec-lead">{editable ? t.enc_bloques_lead : t.enc_bloques_lead_lectura}</p>
          {c.bloques.map((b, i) => (
            <Bloque key={b.id} c={c} b={b} i={i} editable={editable} accion={accion} />
          ))}
          {editable && <NuevoBloque c={c} accion={accion} />}
          {editable && <AnadirPreguntas c={c} accion={accion} />}
          <Abiertas c={c} editable={editable} accion={accion} />
          {textos && <TextosFormulario c={c} textos={textos} accion={accion} />}
        </>
      )}
      {pestana === "enlaces" && <Enlaces c={c} accion={accion} textos={textos} />}
      {pestana === "publicacion" && <Publicacion c={c} problemas={problemas} avisos={avisos} accion={accion} ir={ir} />}
      {pestana === "seguimiento" && (c.estado === "borrador"
        ? <p className="notice en-alerta">{t.enc_seguimiento_borrador}</p>
        : <SeguimientoPanel c={c} accion={accion} />)}

      {previa && <VistaPrevia c={c} textos={textos} alCerrar={() => setPrevia(false)} />}
    </div>
  );
}

function Acciones({ c, accion, abrirPrevia }: { c: CuestionarioEditor; accion: Accion; abrirPrevia: () => void }) {
  const [duplicando, setDuplicando] = useState(false);
  const [curso, setCurso] = useState(c.curso);
  const [codigo, setCodigo] = useState(`${c.codigo}_2`);
  const [borrando, setBorrando] = useState(false);

  async function duplicar(e: FormEvent) {
    e.preventDefault();
    let nuevo = 0;
    const ok = await accion(async () => { nuevo = await duplicarCuestionario(c.id, curso.trim(), codigo.trim()); }, t.enc_duplicado);
    if (ok && nuevo) window.location.hash = aHash({ seccion: "/encuestas", id: nuevo });
  }

  return (
    <div className="card en-acciones-enc en-noprint">
      <div className="en-botonera">
        <button type="button" className="btn primary" onClick={abrirPrevia}>👁️ {t.enc_vista_previa}</button>
        <button type="button" className="btn" onClick={() => setDuplicando(!duplicando)}>{t.enc_duplicar}</button>
        {c.estado === "borrador" && c.respuestas === 0 && (borrando
          ? <span className="en-confirmar">{t.enc_borrar_seguro}
              <button type="button" className="btn" onClick={async () => { if (await accion(() => borrarCuestionario(c.id))) window.location.hash = aHash({ seccion: "/encuestas" }); }}>{t.enc_si_borrar}</button>
              <button type="button" className="btn" onClick={() => setBorrando(false)}>{t.enc_cancelar}</button></span>
          : <button type="button" className="btn" onClick={() => setBorrando(true)}>{t.enc_borrar}</button>)}
      </div>
      {duplicando && (
        <form className="en-form en-form-linea" onSubmit={duplicar}>
          <label>{t.enc_curso_destino}<input value={curso} onChange={(e) => setCurso(e.target.value)} required pattern="\d{4}/\d{2}" /></label>
          <label>{t.enc_codigo}<input value={codigo} onChange={(e) => setCodigo(e.target.value)} required /></label>
          <button className="btn primary" type="submit">{t.enc_duplicar}</button>
        </form>
      )}
    </div>
  );
}

/** Arriba de la encuesta: lo que falta para publicar, cada cosa con un enlace a donde se completa. */
function Faltan({ problemas, avisos, ir, compacto, curso }: {
  problemas: string[]; avisos: AvisosGrupos | null; ir: (d: Destino) => void; compacto?: boolean; curso: string;
}) {
  const aGrupos = <> · <button type="button" className="en-enlace" onClick={() => ir({ pestana: "contenido", ancla: "en-grupos" })}>{t.enc_ir_a(t.enc_pestanas.contenido)}</button></>;
  const lista = (g: GrupoCobertura[], otras: boolean) => g.map((x) => (otras ? `${x.grupo} (${x.encuestas.join(", ")})` : x.grupo)).join(", ");
  return (
    <div className={`en-problemas${problemas.length === 0 ? " solo-avisos" : ""}`} role="status">
      {problemas.length > 0 && <strong>{t.enc_para_publicar}</strong>}
      {problemas.length > 0 && <ul>
        {problemas.map(clasificarProblema).map((p) => (
          <li key={p.texto}>
            {p.texto}
            {p.destino && <> · <button type="button" className="en-enlace" onClick={() => ir(p.destino!)}>{t.enc_ir_a(t.enc_pestanas[p.destino.pestana])}</button></>}
            {p.nota === "asignacion" && <> · <a href={aHash({ seccion: "/asignacion", curso })}>{t.enc_ir_a(t.asg_titulo)}</a><small className="en-hint" style={{ display: "block", margin: 0 }}>{t.enc_nota_asignacion}</small></>}
          </li>
        ))}
      </ul>}
      {avisos && avisos.dos.length + avisos.ninguna.length > 0 && (
        <div className="en-avisos-grupos">
          <strong>{t.enc_avisos}</strong>
          <ul>
            {avisos.dos.length > 0 && <li>{t.enc_aviso_dos(lista(avisos.dos, true))}{aGrupos}</li>}
            {avisos.ninguna.length > 0 && <li>{t.enc_aviso_ninguna(lista(avisos.ninguna, false))}{aGrupos}</li>}
          </ul>
        </div>
      )}
      {!compacto && problemas.length > 0 && <small className="en-hint" style={{ display: "block", margin: ".3rem 0 0" }}>{t.enc_faltan_pie}</small>}
    </div>
  );
}

/** Pestaña Publicación: periodo de respuesta, lo que falta y el botón de publicar (o de cerrar). */
function Publicacion({ c, problemas, avisos, accion, ir }: {
  c: CuestionarioEditor; problemas: string[]; avisos: AvisosGrupos | null; accion: Accion; ir: (d: Destino) => void;
}) {
  const hayAvisos = !!avisos && avisos.dos.length + avisos.ninguna.length > 0;
  const editable = c.estado === "borrador";
  const [abre, setAbre] = useState(aLocal(c.abre_en));
  const [cierra, setCierra] = useState(aLocal(c.cierra_en));
  const [cerrando, setCerrando] = useState(false);
  const [nueva, setNueva] = useState("");
  const iso = (v: string) => (v ? new Date(v).toISOString() : null);   // escrita en hora de Madrid
  return (
    <>
      <form className="card en-form en-form-ancho" id="en-periodo"
            onSubmit={(e) => { e.preventDefault(); accion(() => guardarCuestionario(c.id, { abre_en: iso(abre), cierra_en: iso(cierra) }), t.enc_guardado); }}>
        <h3 style={{ margin: 0 }}>{t.enc_periodo}</h3>
        <p className="en-hint" style={{ margin: 0 }}>{t.enc_periodo_lead}</p>
        <div className="en-dos">
          <label>{t.enc_abre}<input type="datetime-local" value={abre} onChange={(e) => setAbre(e.target.value)} disabled={!editable} /></label>
          <label>{t.enc_cierra}<input type="datetime-local" value={cierra} onChange={(e) => setCierra(e.target.value)} disabled={!editable} /></label>
        </div>
        {editable && <button className="btn" type="submit">{t.enc_guardar_periodo}</button>}
      </form>
      <section className="card en-publicar">
        <h3 style={{ marginTop: 0 }}>{t.enc_pestanas.publicacion}</h3>
        {c.estado === "borrador" && (
          <>
            <p className="en-hint">{t.enc_publicacion_lead}</p>
            {problemas.length === 0 && <p className="notice en-alerta en-alerta-pos">{t.enc_publicar_listo}</p>}
            {(problemas.length > 0 || hayAvisos) && <Faltan problemas={problemas} avisos={avisos} ir={ir} compacto curso={c.curso} />}
            <button type="button" className="btn primary" disabled={problemas.length > 0}
                    onClick={() => accion(() => publicar(c.id), t.enc_publicada)}>{t.enc_publicar}</button>
          </>
        )}
        {c.estado === "publicada" && (
          <>
            <p className="en-hint">{t.enc_publicacion_publicada}</p>
            <div className="en-botonera">
              <a className="btn" href={aHash({ seccion: "/encuestas", id: c.id, pestana: "enlaces" })}>{t.enc_compartir}</a>
              <a className="btn" href={aHash({ seccion: "/encuestas", id: c.id, pestana: "seguimiento" })}>{t.enc_participacion}</a>
              {!cerrando && <button type="button" className="btn" onClick={() => setCerrando(true)}>{t.enc_cerrar}</button>}
            </div>
            {cerrando && (
              <div className="en-cerrar-confirmar" role="alertdialog" aria-label={t.enc_cerrar}>
                <p className="en-confirmar" style={{ margin: 0 }}>{t.enc_cerrar_seguro(c.respuestas)}</p>
                <div className="en-botonera">
                  <button type="button" className="btn" onClick={async () => { if (await accion(() => cerrarCuestionario(c.id), `${t.enc_cerrada} ${t.enc_resultados_en(c.curso, c.tipo === "satisfaccion")}`)) setCerrando(false); }}>{t.enc_si_cerrar}</button>
                  <button type="button" className="btn" onClick={() => setCerrando(false)}>{t.enc_cancelar}</button>
                </div>
                <form className="en-form en-form-linea" onSubmit={async (e) => { e.preventDefault(); if (nueva && await accion(() => ampliarPlazo(c.id, new Date(nueva).toISOString()), t.enc_plazo_ampliado)) setCerrando(false); }}>
                  <p className="en-hint" style={{ margin: 0, flexBasis: "100%" }}>{t.enc_cerrar_o_ampliar}{c.cierra_en ? ` ${t.enc_cierre_actual(new Date(c.cierra_en).toLocaleString("es-ES", { dateStyle: "long", timeStyle: "short" }))}` : ""}</p>
                  <label>{t.enc_ampliar}<input type="datetime-local" value={nueva} onChange={(e) => setNueva(e.target.value)} /></label>
                  <button type="submit" className="btn primary" disabled={!nueva}>{t.enc_ampliar_boton}</button>
                </form>
              </div>
            )}
          </>
        )}
        {c.estado === "cerrada" && <p className="en-hint">{t.enc_publicacion_cerrada} {t.enc_resultados_en(c.curso, c.tipo === "satisfaccion")}</p>}
      </section>
    </>
  );
}

const aLocal = (iso: string | null) => (iso ? new Date(iso).toLocaleString("sv-SE", { timeZone: "Europe/Madrid" }).slice(0, 16).replace(" ", "T") : "");

function DatosGenerales({ c, editable, accion, grupos }: { c: CuestionarioEditor; editable: boolean; accion: Accion; grupos: Grupos | null }) {
  const [titulo, setTitulo] = useState(c.titulo);
  const [tituloEn, setTituloEn] = useState(c.titulo_en ?? "");
  const [compartido, setCompartido] = useState(c.dispositivo_compartido);
  const [asignaturas, setAsignaturas] = useState((c.asignaturas_matriz ?? []).join("\n"));
  const [ingles, setIngles] = useState(c.idiomas.includes("en"));
  const [tipo, setTipo] = useState(c.tipo);
  const [niveles, setNiveles] = useState<string[] | null>(null);
  const [elegidos, setElegidos] = useState<string[] | null>(null);   // null: todos los grupos de los niveles
  const info = grupos?.info;
  useEffect(() => {
    if (!info) return;
    setNiveles([...(info.niveles ?? [])].sort(ordenGrupos));
    setElegidos(info.grupos ? [...info.grupos].sort(ordenGrupos) : null);
  }, [info]);
  const disponibles = info ? [...new Set([...info.disponibles, ...(info.niveles ?? [])])].sort(ordenGrupos) : [];
  // Grupos del curso de los niveles elegidos (sin niveles: toda la etapa).
  const delNivel = (n: string) => (info?.grupos_disponibles ?? []).filter((g) => g.nivel === n).map((g) => g.grupo);
  const nivelesVistos = niveles?.length ? niveles : disponibles;
  const gruposNiveles = nivelesVistos.flatMap(delNivel);
  const noExisten = (elegidos ?? []).filter((g) => !(info?.grupos_disponibles ?? []).some((x) => x.grupo === g));
  const cambiaGrupos = JSON.stringify(elegidos) !== JSON.stringify(info?.grupos ? [...info.grupos].sort(ordenGrupos) : null);
  const otras = (g: string) => (grupos?.cobertura.find((x) => x.grupo === g)?.encuestas ?? []).filter((e) => e !== c.codigo);
  function cambiarNivel(n: string, marcado: boolean) {
    if (!niveles) return;
    setNiveles(marcado ? [...niveles, n].sort(ordenGrupos) : niveles.filter((x) => x !== n));
    // Con «Solo algunos grupos», los del nivel que se añade entran marcados y los del que se quita salen.
    if (elegidos) setElegidos(marcado ? [...new Set([...elegidos, ...delNivel(n)])].sort(ordenGrupos) : elegidos.filter((g) => !delNivel(n).includes(g)));
  }
  const hayMatriz = c.bloques.some((b) => b.preguntas.some((p) => p.por_asignatura));

  function guardar(e: FormEvent) {
    e.preventDefault();
    const lista = asignaturas.split("\n").map((x) => x.trim()).filter(Boolean);
    accion(() => guardarCuestionario(c.id, {
      titulo: titulo.trim(), titulo_en: tituloEn.trim() || null,
      dispositivo_compartido: compartido, asignaturas_matriz: lista.length ? lista : null,
      idiomas: ingles ? ["en", "es"] : ["es"], tipo,
      ...(c.colectivo === "alumnos" && niveles ? { niveles: niveles.length ? niveles : null } : {}),
      ...(c.colectivo === "alumnos" && cambiaGrupos ? { grupos: elegidos } : {}),
    }), t.enc_guardado);
  }

  return (
    <form className="card en-form en-form-ancho" id="en-datos" onSubmit={guardar}>
      <h3 style={{ margin: 0 }}>{t.enc_datos}</h3>
      <div className="en-dos">
        <label>{t.enc_titulo_es}<input value={titulo} onChange={(e) => setTitulo(e.target.value)} required disabled={!editable} /></label>
        <label>{t.enc_titulo_en}<input value={tituloEn} onChange={(e) => setTituloEn(e.target.value)} disabled={!editable} placeholder={t.enc_falta_ingles} /></label>
      </div>
      <label className="en-check">
        <input type="checkbox" checked={compartido} onChange={(e) => setCompartido(e.target.checked)} disabled={!editable} />
        <span><strong>{t.enc_compartido}</strong><small>{compartido ? t.enc_compartido_si : t.enc_compartido_no}</small></span>
      </label>
      <fieldset className="en-checks"><legend>{t.enc_tipo_encuesta}</legend>
        {(["satisfaccion", "otra"] as const).map((x) => (
          <label key={x} className="en-check"><input type="radio" name="tipo" checked={tipo === x} disabled={!editable} onChange={() => setTipo(x)} />
            <span><strong>{t.enc_tipos_encuesta[x]}</strong><small>{t.enc_tipos_encuesta_d[x]}</small></span></label>
        ))}
      </fieldset>
      <label className="en-check">
        <input type="checkbox" checked={ingles} onChange={(e) => setIngles(e.target.checked)} disabled={!editable} />
        <span><strong>{t.enc_ofrecer_ingles}</strong><small>{t.enc_ofrecer_ingles_d}</small></span>
      </label>
      {c.colectivo === "alumnos" && niveles && (
        <fieldset className="en-checks"><legend>{t.enc_niveles}</legend>
          {disponibles.length === 0 && <small className="en-hint">{t.enc_niveles_sin_grupos}</small>}
          {disponibles.map((n) => (
            <label key={n} className="en-check"><input type="checkbox" checked={niveles.includes(n)} disabled={!editable}
              onChange={(e) => cambiarNivel(n, e.target.checked)} /><span>{n}</span></label>
          ))}
          <small className="en-hint">{t.enc_niveles_d}</small>
        </fieldset>
      )}
      {c.colectivo === "alumnos" && niveles && info && (
        <fieldset className="en-grupos-enc" id="en-grupos"><legend>{t.enc_grupos}</legend>
          {editable && !info.grupos_confirmados && (
            <div className="notice en-alerta en-grupos-confirmar">
              <span>{t.enc_grupos_sin_confirmar(c.origen)}</span>
              {!cambiaGrupos && <button type="button" className="btn primary" onClick={() => accion(() => confirmarGrupos(c.id), t.enc_grupos_confirmados)}>{t.enc_confirmar_grupos}</button>}
            </div>
          )}
          <label className="en-check"><input type="radio" name="modo-grupos" checked={elegidos === null} disabled={!editable} onChange={() => setElegidos(null)} />
            <span><strong>{t.enc_grupos_todos(gruposNiveles.length)}</strong><small>{t.enc_grupos_todos_d}</small></span></label>
          <label className="en-check"><input type="radio" name="modo-grupos" checked={elegidos !== null} disabled={!editable} onChange={() => setElegidos([...gruposNiveles])} />
            <span><strong>{t.enc_grupos_algunos}</strong><small>{t.enc_grupos_algunos_d}</small></span></label>
          {elegidos !== null && (
            <div className="en-grupos-lista">
              {nivelesVistos.map((n) => delNivel(n).length > 0 && (
                <div key={n} className="en-grupos-nivel">
                  <span className="en-grupos-n">{n}</span>
                  <div className="en-grupos-fila">
                  {delNivel(n).map((g) => (
                    <label key={g} className="en-check en-grupo-check">
                      <input type="checkbox" checked={elegidos.includes(g)} disabled={!editable}
                             onChange={(e) => setElegidos(e.target.checked ? [...elegidos, g].sort(ordenGrupos) : elegidos.filter((x) => x !== g))} />
                      <span>{g}{c.tipo === "satisfaccion" && otras(g).length > 0 && <small>{t.enc_grupo_tambien(otras(g).join(", "))}</small>}</span>
                    </label>
                  ))}
                  </div>
                </div>
              ))}
              {noExisten.length > 0 && (
                <div className="en-grupos-fila">
                  {noExisten.map((g) => (
                    <label key={g} className="en-check en-grupo-check en-grupo-falta">
                      <input type="checkbox" checked disabled={!editable} onChange={() => setElegidos(elegidos.filter((x) => x !== g))} />
                      <span>{g}<small>{t.enc_grupo_no_existe}</small></span>
                    </label>
                  ))}
                </div>
              )}
            </div>
          )}
          <small className="en-hint">{t.enc_grupos_d}</small>
        </fieldset>
      )}
      {hayMatriz && (
        <label>{t.enc_matriz}
          <textarea rows={4} value={asignaturas} onChange={(e) => setAsignaturas(e.target.value)} disabled={!editable} placeholder={t.enc_matriz_todas} />
          <small className="en-hint">{t.enc_matriz_lead}</small>
        </label>
      )}
      {editable && <button className="btn primary" type="submit">{t.enc_guardar}</button>}
    </form>
  );
}

function Bloque({ c, b, i, editable, accion }: { c: CuestionarioEditor; b: BloqueEditor; i: number; editable: boolean; accion: Accion }) {
  const [nombre, setNombre] = useState(b.nombre);
  const [nombreEn, setNombreEn] = useState(b.nombre_en ?? "");
  const [media, setMedia] = useState(b.entra_en_media);
  const [borrando, setBorrando] = useState(false);
  const ids = c.bloques.map((x) => x.id);
  const cambiado = nombre !== b.nombre || nombreEn !== (b.nombre_en ?? "") || media !== b.entra_en_media;

  return (
    <section className="card en-bloque">
      <div className="en-bloque-cab">
        {editable && (
          <span className="en-flechas">
            <button type="button" className="btn" aria-label={t.enc_subir} disabled={i === 0} onClick={() => accion(() => ordenarBloques(c.id, mover(ids, i, -1)))}>↑</button>
            <button type="button" className="btn" aria-label={t.enc_bajar} disabled={i === ids.length - 1} onClick={() => accion(() => ordenarBloques(c.id, mover(ids, i, 1)))}>↓</button>
          </span>
        )}
        {editable ? (
          <div className="en-dos en-bloque-campos">
            <label>{t.enc_nombre_es}<input value={nombre} onChange={(e) => setNombre(e.target.value)} /></label>
            <label>{t.enc_nombre_en}<input value={nombreEn} onChange={(e) => setNombreEn(e.target.value)} placeholder={t.enc_falta_ingles} /></label>
            <label className="en-check"><input type="checkbox" checked={media} onChange={(e) => setMedia(e.target.checked)} /><span>{t.enc_entra_media}</span></label>
            <span className="en-botonera">
              <button type="button" className="btn" disabled={!cambiado} onClick={() => accion(() => guardarBloque(c.id, { id: b.id, nombre, nombre_en: nombreEn, entra_en_media: media }), t.enc_guardado)}>{t.enc_guardar}</button>
              {borrando
                ? <><button type="button" className="btn" onClick={() => accion(() => borrarBloque(c.id, b.id))}>{t.enc_si_borrar_bloque(b.preguntas.length)}</button>
                    <button type="button" className="btn" onClick={() => setBorrando(false)}>{t.enc_cancelar}</button></>
                : <button type="button" className="btn" onClick={() => setBorrando(true)}>{t.enc_borrar}</button>}
            </span>
          </div>
        ) : (
          <h3>{b.nombre}{b.nombre_en ? <small className="en-hint"> · {b.nombre_en}</small> : null}</h3>
        )}
      </div>
      <p className="en-hint">{b.codigo} · {b.entra_en_media ? t.enc_entra_media : t.enc_no_entra_media} · {t.enc_k_preguntas.toLowerCase()}: {b.preguntas.length}</p>
      <ol className="en-preguntas-editor">
        {b.preguntas.map((p, j) => <Pregunta key={p.id} c={c} b={b} p={p} j={j} editable={editable} accion={accion} />)}
      </ol>
      {b.preguntas.length === 0 && <p className="en-hint">{t.enc_bloque_vacio}</p>}
      {editable && escalasDelBloque(b).map(([min, max, preguntas]) => (
        <EtiquetasBloque key={`${min}-${max}`} c={c} b={b} min={min} max={max} preguntas={preguntas} accion={accion} />
      ))}
    </section>
  );
}

/** Escalas distintas de 1 a 6 de las preguntas del bloque: [mínimo, máximo, preguntas]. */
function escalasDelBloque(b: BloqueEditor): [number, number, PreguntaEditor[]][] {
  const grupos = new Map<string, PreguntaEditor[]>();
  for (const p of b.preguntas) {
    if (p.tipo !== "escala" || (p.escala_min === 1 && p.escala_max === 6)) continue;
    const k = `${p.escala_min}|${p.escala_max}`;
    grupos.set(k, [...(grupos.get(k) ?? []), p]);
  }
  return [...grupos].map(([k, ps]) => { const [a, z] = k.split("|").map(Number); return [a, z, ps]; });
}

/** Mismas etiquetas para todas las preguntas del bloque con una escala distinta de 1 a 6 (por ejemplo, la autoevaluación
 *  del IB, de 1 a 3). Parte de las de la primera pregunta que ya las tenga. */
function EtiquetasBloque({ c, b, min, max, preguntas, accion }: {
  c: CuestionarioEditor; b: BloqueEditor; min: number; max: number; preguntas: PreguntaEditor[]; accion: Accion;
}) {
  const [texto, setTexto] = useState(escribirEtiquetas(preguntas.find((p) => p.etiquetas)?.etiquetas ?? null));
  const valores = max - min + 1;
  const leidas = leerEtiquetas(texto);
  const sin = preguntas.filter((p) => (p.etiquetas?.es.length ?? 0) !== valores).length;
  return (
    <details className="en-etiquetas-bloque" open={sin > 0}>
      <summary>{t.enc_etiquetas_bloque(preguntas.length, min, max)}</summary>
      <form className="en-form en-form-ancho" onSubmit={(e) => {
        e.preventDefault();
        if (leidas) accion(() => etiquetasBloque(c.id, b.id, leidas), t.enc_etiquetas_bloque_hecho(preguntas.length));
      }}>
        <p className="en-hint" style={{ margin: 0 }}>{t.enc_etiquetas_bloque_d(sin)}</p>
        <label>{t.enc_etiquetas(min, max)}
          <textarea rows={valores + 1} value={texto} onChange={(e) => setTexto(e.target.value)} placeholder={t.enc_etiquetas_ej} />
        </label>
        <small className="en-hint">{t.enc_etiquetas_obligatorias} {t.enc_etiquetas_bloque_cuenta(leidas?.es.length ?? 0, valores)}</small>
        <span><button type="submit" className="btn primary" disabled={leidas?.es.length !== valores}>{t.enc_etiquetas_bloque_poner(preguntas.length)}</button></span>
      </form>
    </details>
  );
}

function descripcionTipo(p: Pick<PreguntaEditor, "tipo" | "escala_min" | "escala_max">): string {
  if (p.tipo === "escala") return t.enc_tipo_escala(p.escala_min!, p.escala_max!);
  if (p.tipo === "recomendacion") return t.enc_tipo_recomendacion(p.escala_min!, p.escala_max!);
  return t.enc_tipos[p.tipo];
}

function textoCondicion(x: Condicion): string {
  if (x.tipo === "uso") return t.enc_cond_uso_txt(x.texto_es);
  if (x.tipo === "etapa") return t.enc_cond_etapa_txt(x.valores.map((v) => t.etapas[v as keyof typeof t.etapas] ?? v).join(", "));
  if (x.tipo === "docente") return x.valor ? t.enc_cond_docentes : t.enc_cond_no_docentes;
  return x.valor === "primer_ano" ? t.per_primer_ano : t.per_mas_de_un_ano;
}

function Pregunta({ c, b, p, j, editable, accion }: { c: CuestionarioEditor; b: BloqueEditor; p: PreguntaEditor; j: number; editable: boolean; accion: Accion }) {
  const [editando, setEditando] = useState<"" | "textos" | "condicion">("");
  const ids = b.preguntas.map((x) => x.id);
  return (
    <li className="en-pregunta-editor">
      <div className="en-pregunta-fila">
        {editable && (
          <span className="en-flechas">
            <button type="button" className="btn" aria-label={t.enc_subir} disabled={j === 0} onClick={() => accion(() => ordenarPreguntas(c.id, b.id, mover(ids, j, -1)))}>↑</button>
            <button type="button" className="btn" aria-label={t.enc_bajar} disabled={j === ids.length - 1} onClick={() => accion(() => ordenarPreguntas(c.id, b.id, mover(ids, j, 1)))}>↓</button>
          </span>
        )}
        <div className="en-pregunta-textos">
          <span>{p.texto_es}</span>
          <small className={p.texto_en ? "en-hint" : "en-falta"}>{p.texto_en || t.enc_falta_ingles}</small>
          <small className="en-hint">
            {p.codigo} · {descripcionTipo(p)}{p.por_asignatura ? ` · ${t.enc_por_asignatura}` : ""} · {t.enc_version(p.version, p.version_actual)}
            {p.anterior && p.cambio ? ` · ${t.enc_sustituye(p.anterior, t.enc_cambios[p.cambio])}` : ""}
          </small>
          {p.condicion && <small className="en-condicion">↳ {textoCondicion(p.condicion)}</small>}
        </div>
        {editable && (
          <span className="en-botonera">
            <button type="button" className="btn" onClick={() => setEditando(editando === "textos" ? "" : "textos")}>{t.enc_textos}</button>
            <button type="button" className="btn" onClick={() => setEditando(editando === "condicion" ? "" : "condicion")}>{t.enc_condicion}</button>
            <button type="button" className="btn" onClick={() => accion(() => quitarPregunta(c.id, p.id))}>{t.enc_quitar}</button>
          </span>
        )}
      </div>
      {editando === "textos" && <EditarTextos p={p} accion={accion} alTerminar={() => setEditando("")} />}
      {editando === "condicion" && <EditarCondicion c={c} p={p} accion={accion} alTerminar={() => setEditando("")} />}
    </li>
  );
}

function EditarTextos({ p, accion, alTerminar }: { p: PreguntaEditor; accion: Accion; alTerminar: () => void }) {
  const [etiquetas, setEtiquetas] = useState(escribirEtiquetas(p.etiquetas));
  const [es, setEs] = useState(p.texto_es);
  const [en, setEn] = useState(p.texto_en ?? "");
  const [motivo, setMotivo] = useState("");
  async function guardar(e: FormEvent) {
    e.preventDefault();
    const ok = await accion(async () => {
      if (es.trim() !== p.texto_es || (en.trim() || null) !== p.texto_en) await textosPregunta(p.id, es.trim(), en.trim() || null, motivo.trim() || undefined);
      if (p.tipo === "escala" && etiquetas !== escribirEtiquetas(p.etiquetas)) await etiquetasPregunta(p.id, leerEtiquetas(etiquetas));
    }, p.publicada ? t.enc_version_nueva : t.enc_guardado);
    if (ok) alTerminar();
  }
  return (
    <form className="en-form en-form-ancho en-subform" onSubmit={guardar}>
      {p.publicada && <p className="notice en-alerta" style={{ margin: 0 }}>{t.enc_aviso_version}</p>}
      <label>{t.enc_texto_es}<textarea rows={2} value={es} onChange={(e) => setEs(e.target.value)} required /></label>
      <label>{t.enc_texto_en}<textarea rows={2} value={en} onChange={(e) => setEn(e.target.value)} /></label>
      {p.publicada && <label>{t.enc_motivo}<input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder={t.enc_motivo_ej} /></label>}
      {p.tipo === "escala" && (
        <label>{t.enc_etiquetas(p.escala_min!, p.escala_max!)}<textarea rows={Math.min(6, p.escala_max! - p.escala_min! + 1)} value={etiquetas}
          onChange={(e) => setEtiquetas(e.target.value)} placeholder={t.enc_etiquetas_ej} />
          <small className="en-hint">{p.escala_max === 6 && p.escala_min === 1 ? t.enc_etiquetas_opcionales : t.enc_etiquetas_obligatorias}</small></label>
      )}
      <span className="en-botonera"><button className="btn primary" type="submit">{t.enc_guardar}</button><button type="button" className="btn" onClick={alTerminar}>{t.enc_cancelar}</button></span>
    </form>
  );
}

function EditarCondicion({ c, p, accion, alTerminar }: { c: CuestionarioEditor; p: PreguntaEditor; accion: Accion; alTerminar: () => void }) {
  const opciones: Condicion["tipo"][] = ["uso", ...(c.colectivo === "familias" ? ["etapa" as const] : []),
    ...(c.colectivo === "personal" ? ["docente" as const, "antiguedad" as const] : [])];
  const [tipo, setTipo] = useState<"" | Condicion["tipo"]>(p.condicion?.tipo ?? "");
  const [usoEs, setUsoEs] = useState(p.condicion?.tipo === "uso" ? p.condicion.texto_es : "");
  const [usoEn, setUsoEn] = useState(p.condicion?.tipo === "uso" ? p.condicion.texto_en ?? "" : "");
  const [etapas, setEtapas] = useState<string[]>(p.condicion?.tipo === "etapa" ? p.condicion.valores : []);
  const [docente, setDocente] = useState(p.condicion?.tipo === "docente" ? p.condicion.valor : true);
  const [antiguedad, setAntiguedad] = useState<"primer_ano" | "mas_de_un_ano">(p.condicion?.tipo === "antiguedad" ? p.condicion.valor : "primer_ano");

  async function guardar(e: FormEvent) {
    e.preventDefault();
    const cond: Condicion | null = tipo === "" ? null
      : tipo === "uso" ? { tipo, texto_es: usoEs.trim(), ...(usoEn.trim() ? { texto_en: usoEn.trim() } : {}) }
      : tipo === "etapa" ? { tipo, valores: etapas }
      : tipo === "docente" ? { tipo, valor: docente }
      : { tipo, valor: antiguedad };
    if (await accion(() => condicionPregunta(c.id, p.id, cond), t.enc_guardado)) alTerminar();
  }
  return (
    <form className="en-form en-form-ancho en-subform" onSubmit={guardar}>
      <p className="en-hint" style={{ margin: 0 }}>{t.enc_condicion_lead}</p>
      <label>{t.enc_condicion}
        <span className="en-select"><select value={tipo} onChange={(e) => setTipo(e.target.value as typeof tipo)}>
          <option value="">{t.enc_cond_ninguna}</option>
          {opciones.map((o) => <option key={o} value={o}>{t.enc_cond_tipos[o]}</option>)}
        </select></span>
      </label>
      {tipo === "uso" && (<>
        <label>{t.enc_cond_uso_es}<input value={usoEs} onChange={(e) => setUsoEs(e.target.value)} required placeholder={t.enc_cond_uso_ej} /></label>
        <label>{t.enc_cond_uso_en}<input value={usoEn} onChange={(e) => setUsoEn(e.target.value)} /></label>
        <small className="en-hint">{t.enc_cond_uso_nota}</small>
      </>)}
      {tipo === "etapa" && (
        <fieldset className="en-checks"><legend>{t.etapa}</legend>
          {(["infantil", "primaria", "pai", "bachillerato"] as const).map((e) => (
            <label key={e} className="en-check"><input type="checkbox" checked={etapas.includes(e)}
              onChange={(x) => setEtapas(x.target.checked ? [...etapas, e] : etapas.filter((y) => y !== e))} /><span>{t.etapas[e]}</span></label>
          ))}
        </fieldset>
      )}
      {tipo === "docente" && (
        <span className="en-select"><select value={docente ? "si" : "no"} onChange={(e) => setDocente(e.target.value === "si")}>
          <option value="si">{t.enc_cond_docentes}</option><option value="no">{t.enc_cond_no_docentes}</option>
        </select></span>
      )}
      {tipo === "antiguedad" && (
        <span className="en-select"><select value={antiguedad} onChange={(e) => setAntiguedad(e.target.value as typeof antiguedad)}>
          <option value="primer_ano">{t.per_primer_ano}</option><option value="mas_de_un_ano">{t.per_mas_de_un_ano}</option>
        </select></span>
      )}
      <span className="en-botonera"><button className="btn primary" type="submit">{t.enc_guardar}</button><button type="button" className="btn" onClick={alTerminar}>{t.enc_cancelar}</button></span>
    </form>
  );
}

// Preguntas de texto libre (Fase 2, decisión del 17/12/2026): las mismas reglas que las respuestas abiertas de la Fase 1.
// En borrador se añaden, corrigen y borran; publicada, solo se activan o desactivan; cerrada, nada.
function Abiertas({ c, editable, accion }: { c: CuestionarioEditor; editable: boolean; accion: Accion }) {
  const [editando, setEditando] = useState<number | "nueva" | null>(null);
  const cambiable = c.estado !== "cerrada";
  return (
    <section className="card en-bloque" id="en-abiertas">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.ab_titulo}</h2>
      <p className="en-hint">{t.ab_reglas}</p>
      {c.abiertas.length === 0 && <p className="en-hint">{t.ab_ninguna}</p>}
      <ol className="en-abiertas-lista">
        {c.abiertas.map((a) => (
          <li key={a.id} className={a.activa ? undefined : "en-abierta-off"}>
            {editando === a.id ? (
              <FormAbierta c={c} a={a} accion={accion} alTerminar={() => setEditando(null)} />
            ) : (
              <>
                <div>
                  <strong>{a.texto}</strong>{!a.activa && <span className="chip"> {t.ab_desactivada}</span>}
                  {a.texto_en ? <small className="en-hint"> · {a.texto_en}</small> : c.idiomas.includes("en") && <small className="en-hint"> · {t.ab_sin_en}</small>}
                  {a.respuestas > 0 && <small className="en-hint"> · {t.ab_respuestas(a.respuestas)}</small>}
                </div>
                <span className="en-botonera">
                  {editable && <button type="button" className="btn" onClick={() => setEditando(a.id)}>{t.enc_editar}</button>}
                  {cambiable && <button type="button" className="btn" onClick={() => accion(() => activarAbierta(c.id, a.id, !a.activa), a.activa ? t.ab_ok_desactivada : t.ab_ok_activada)}>
                    {a.activa ? t.ab_desactivar : t.ab_activar}</button>}
                  {editable && <button type="button" className="btn en-btn-peligro" onClick={() => accion(() => borrarAbierta(c.id, a.id), t.ab_ok_borrada)}>{t.enc_quitar}</button>}
                </span>
              </>
            )}
          </li>
        ))}
      </ol>
      {editable && editando === "nueva" && <FormAbierta c={c} accion={accion} alTerminar={() => setEditando(null)} />}
      {editable && editando !== "nueva" && c.abiertas.length < c.abiertas_maximo && (
        <button type="button" className="btn" onClick={() => setEditando("nueva")}>{t.ab_anadir}</button>
      )}
      {c.estado === "publicada" && <p className="en-hint">{t.ab_publicada}</p>}
    </section>
  );
}

function FormAbierta({ c, a, accion, alTerminar }: { c: CuestionarioEditor; a?: AbiertaEditor; accion: Accion; alTerminar: () => void }) {
  const [es, setEs] = useState(a?.texto ?? "");
  const [en, setEn] = useState(a?.texto_en ?? "");
  async function guardar(e: FormEvent) {
    e.preventDefault();
    if (await accion(() => guardarAbierta(c.id, { id: a?.id, texto: es.trim(), texto_en: en.trim() || null }), t.enc_guardado)) alTerminar();
  }
  return (
    <form className="en-form en-form-ancho en-subform" onSubmit={guardar}>
      <label>{t.enc_texto_es}<textarea rows={2} value={es} onChange={(e) => setEs(e.target.value)} required minLength={3} placeholder={t.ab_ejemplo} /></label>
      <label>{t.enc_texto_en}<textarea rows={2} value={en} onChange={(e) => setEn(e.target.value)} /></label>
      <span className="en-botonera"><button className="btn primary" type="submit">{t.enc_guardar}</button><button type="button" className="btn" onClick={alTerminar}>{t.enc_cancelar}</button></span>
    </form>
  );
}

function NuevoBloque({ c, accion }: { c: CuestionarioEditor; accion: Accion }) {
  const [codigo, setCodigo] = useState("");
  const [nombre, setNombre] = useState("");
  const [nombreEn, setNombreEn] = useState("");
  async function crear(e: FormEvent) {
    e.preventDefault();
    if (await accion(() => guardarBloque(c.id, { codigo: codigo.trim(), nombre: nombre.trim(), nombre_en: nombreEn.trim() || null }), t.enc_guardado)) {
      setCodigo(""); setNombre(""); setNombreEn("");
    }
  }
  return (
    <form className="card en-form en-form-linea" onSubmit={crear}>
      <strong>{t.enc_nuevo_bloque}</strong>
      <label>{t.enc_codigo}<input value={codigo} onChange={(e) => setCodigo(e.target.value)} required pattern="[a-z0-9_]+" placeholder="servicios" /></label>
      <label>{t.enc_nombre_es}<input value={nombre} onChange={(e) => setNombre(e.target.value)} required /></label>
      <label>{t.enc_nombre_en}<input value={nombreEn} onChange={(e) => setNombreEn(e.target.value)} /></label>
      <button className="btn primary" type="submit">{t.enc_anadir}</button>
    </form>
  );
}

function AnadirPreguntas({ c, accion }: { c: CuestionarioEditor; accion: Accion }) {
  const [busqueda, setBusqueda] = useState("");
  const [resultados, setResultados] = useState<PreguntaBanco[] | null>(null);
  const [bloque, setBloque] = useState<number>(c.bloques[0]?.id ?? 0);
  const [porAsignatura, setPorAsignatura] = useState(false);
  const [nueva, setNueva] = useState(false);
  const enCuestionario = new Set(c.bloques.flatMap((b) => b.preguntas.map((p) => p.id)));

  async function buscar(e?: FormEvent) {
    e?.preventDefault();
    try { setResultados(await banco(busqueda.trim())); } catch { setResultados([]); }
  }
  if (c.bloques.length === 0) return null;

  return (
    <section className="card en-anadir">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.enc_banco}</h2>
      <p className="sec-lead">{t.enc_banco_lead}</p>
      <div className="en-form-linea en-form">
        <label>{t.enc_bloque_destino}
          <span className="en-select"><select value={bloque} onChange={(e) => setBloque(Number(e.target.value))}>
            {c.bloques.map((b) => <option key={b.id} value={b.id}>{b.nombre}</option>)}
          </select></span>
        </label>
        {c.colectivo === "alumnos" && (
          <label className="en-check"><input type="checkbox" checked={porAsignatura} onChange={(e) => setPorAsignatura(e.target.checked)} /><span>{t.enc_por_asignatura}</span></label>
        )}
      </div>
      <form className="en-form en-form-linea" onSubmit={buscar}>
        <label>{t.enc_buscar}<input type="search" value={busqueda} onChange={(e) => setBusqueda(e.target.value)} placeholder={t.enc_buscar_ej} /></label>
        <button className="btn" type="submit">{t.enc_buscar_boton}</button>
        <button className="btn" type="button" onClick={() => setNueva(!nueva)}>{t.enc_pregunta_nueva}</button>
      </form>
      {resultados && resultados.length === 0 && <p className="en-hint">{t.enc_sin_resultados}</p>}
      {resultados && resultados.length > 0 && (
        <ul className="en-banco-lista">
          {resultados.map((p) => (
            <li key={p.id}>
              <div className="en-pregunta-textos">
                <span>{p.texto_es}</span>
                <small className="en-hint">{p.codigo} · {descripcionTipo(p)} · {t.enc_en_cuestionarios(p.cuestionarios)}{p.texto_en ? "" : ` · ${t.enc_falta_ingles}`}</small>
              </div>
              {enCuestionario.has(p.id)
                ? <span className="en-hint">{t.enc_ya_esta}</span>
                : <button type="button" className="btn" onClick={() => accion(() => ponerPregunta(c.id, bloque, p.id, porAsignatura), t.enc_anadida)}>{t.enc_anadir}</button>}
            </li>
          ))}
        </ul>
      )}
      {nueva && <PreguntaNuevaForm alCrear={async (idNueva) => { setNueva(false); await accion(() => ponerPregunta(c.id, bloque, idNueva, porAsignatura), t.enc_creada); }} />}
    </section>
  );
}

function PreguntaNuevaForm({ alCrear }: { alCrear: (id: number) => Promise<void> }) {
  const [codigo, setCodigo] = useState("");
  const [tipo, setTipo] = useState<TipoPregunta>("escala");
  const [es, setEs] = useState("");
  const [en, setEn] = useState("");
  const [opciones, setOpciones] = useState("");
  const [maximo, setMaximo] = useState(6);
  const [etiquetas, setEtiquetas] = useState("");
  const [anterior, setAnterior] = useState("");
  const [cambio, setCambio] = useState<Cambio>("escala");
  const [error, setError] = useState<string | null>(null);

  async function crear(e: FormEvent) {
    e.preventDefault();
    setError(null);
    const ops = opciones.split("\n").map((x) => x.trim()).filter(Boolean).map((linea, i) => {
      const [txtEs, txtEn] = linea.split("|").map((x) => x.trim());
      return { codigo: `op${i + 1}`, texto_es: txtEs, ...(txtEn ? { texto_en: txtEn } : {}) };
    });
    try {
      const idNueva = await crearPregunta({
        codigo: codigo.trim(), tipo, texto_es: es.trim(), ...(en.trim() ? { texto_en: en.trim() } : {}),
        ...(tipo === "escala" ? { escala_min: 1, escala_max: maximo, ...(leerEtiquetas(etiquetas) ? { etiquetas: leerEtiquetas(etiquetas)! } : {}) }
          : tipo === "recomendacion" ? { escala_min: 0, escala_max: 10 } : { opciones: ops }),
        ...(anterior.trim() ? { anterior: anterior.trim(), cambio } : {}),
      });
      await alCrear(idNueva);
    } catch (x) {
      setError((x as Error).message);
    }
  }
  return (
    <form className="en-form en-form-ancho en-subform" onSubmit={crear}>
      <h3 style={{ margin: 0 }}>{t.enc_pregunta_nueva}</h3>
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      <div className="en-dos">
        <label>{t.enc_codigo}<input value={codigo} onChange={(e) => setCodigo(e.target.value)} required pattern="[a-z0-9_.]+" placeholder="serv_comedor_variedad" /></label>
        <label>{t.enc_tipo}
          <span className="en-select"><select value={tipo} onChange={(e) => setTipo(e.target.value as TipoPregunta)}>
            {(["escala", "recomendacion", "opcion_unica", "seleccion_multiple"] as const).map((x) => <option key={x} value={x}>{t.enc_tipos[x]}</option>)}
          </select></span>
        </label>
      </div>
      <label>{t.enc_texto_es}<textarea rows={2} value={es} onChange={(e) => setEs(e.target.value)} required /></label>
      <label>{t.enc_texto_en}<textarea rows={2} value={en} onChange={(e) => setEn(e.target.value)} /></label>
      {tipo === "escala" && (
        <div className="en-dos">
          <label>{t.enc_escala_hasta}
            <span className="en-select"><select value={maximo} onChange={(e) => setMaximo(Number(e.target.value))}>
              {[2, 3, 4, 5, 6, 7, 10].map((x) => <option key={x} value={x}>{t.enc_de_1_a(x)}</option>)}
            </select></span>
          </label>
          <label>{t.enc_etiquetas(1, maximo)}<textarea rows={Math.min(6, maximo)} value={etiquetas} onChange={(e) => setEtiquetas(e.target.value)}
            required={maximo !== 6} placeholder={t.enc_etiquetas_ej} /></label>
        </div>
      )}
      {(tipo === "opcion_unica" || tipo === "seleccion_multiple") && (
        <label>{t.enc_opciones}<textarea rows={4} value={opciones} onChange={(e) => setOpciones(e.target.value)} required placeholder={t.enc_opciones_ej} /></label>
      )}
      <div className="en-dos">
        <label>{t.enc_sustituye_a}<input value={anterior} onChange={(e) => setAnterior(e.target.value)} placeholder={t.enc_sustituye_ej} /></label>
        {anterior.trim() && (
          <label>{t.enc_tipo_cambio}
            <span className="en-select"><select value={cambio} onChange={(e) => setCambio(e.target.value as Cambio)}>
              {(["escala", "sentido", "fusion"] as const).map((x) => <option key={x} value={x}>{t.enc_cambios[x]}</option>)}
            </select></span>
          </label>
        )}
      </div>
      <small className="en-hint">{t.enc_nueva_nota}</small>
      <button className="btn primary" type="submit">{t.enc_crear_anadir}</button>
    </form>
  );
}

function Enlaces({ c, accion, textos }: { c: CuestionarioEditor; accion: Accion; textos: TextosEncuesta | null }) {
  const [lista, setLista] = useState<Enlace[] | null>(null);
  const [copiado, setCopiado] = useState<number | null>(null);
  const [qr, setQr] = useState(false);
  const recargar = () => cargarEnlaces(c.id).then(setLista).catch(() => setLista([]));
  useEffect(() => { recargar(); }, [c.id, c.estado]);
  const hacer = async (fn: () => Promise<unknown>, ok?: string) => { if (await accion(fn, ok)) await recargar(); };
  const [copiadoTexto, setCopiadoTexto] = useState<number | null>(null);
  async function copiar(e: Enlace) {
    try { await navigator.clipboard.writeText(direccionEnlace(e.token)); setCopiado(e.id); } catch { setCopiado(null); }
  }
  const difusion = textos?.difusion || t.dif_defecto[c.colectivo];
  async function copiarTexto(e: Enlace) {
    try { await navigator.clipboard.writeText(textoDifusion(difusion, direccionEnlace(e.token))); setCopiadoTexto(e.id); } catch { setCopiadoTexto(null); }
  }
  return (
    <section className="card en-enlaces" id="en-enlaces">
      <h3 style={{ marginTop: 0 }}>{t.enc_enlaces}</h3>
      <p className="en-hint">{c.colectivo === "alumnos" ? t.enc_enlaces_lead_alumnos : t.enc_enlaces_lead_unico}</p>
      {c.estado !== "cerrada" && (
        <button type="button" className="btn" onClick={() => hacer(() => generarEnlaces(c.id), t.enc_enlaces_generados)}>{t.enc_generar_enlaces}</button>
      )}
      {lista && lista.some((e) => e.activo) && (
        <button type="button" className="btn" style={{ marginLeft: ".4rem" }} onClick={() => setQr(true)}>▦ {t.qr_boton}</button>
      )}
      {qr && lista && <HojaQR titulo={c.titulo} enlaces={lista} alCerrar={() => setQr(false)} />}
      {lista && lista.length > 0 && (
        <div className="tbl-wrap" style={{ marginTop: ".7rem" }}>
          <table className="doc-table">
            <thead><tr><th>{c.colectivo === "alumnos" ? t.enc_col_grupo : t.enc_col_enlace}</th><th>{t.enc_col_direccion}</th><th>{t.enc_col_tope}</th><th>{t.enc_col_respuestas}</th><th>{t.enc_col_activo}</th></tr></thead>
            <tbody>
              {lista.map((e) => (
                <tr key={e.id}>
                  <td>{e.grupo ?? t.enc_enlace_unico}</td>
                  <td><button type="button" className="btn" onClick={() => copiar(e)}>{copiado === e.id ? t.enc_copiado : t.enc_copiar}</button>
                      {c.colectivo !== "alumnos" && <button type="button" className="btn" style={{ marginLeft: ".3rem" }} onClick={() => copiarTexto(e)}>{copiadoTexto === e.id ? t.enc_copiado : t.dif_copiar}</button>}
                      <small className="en-hint en-direccion"> {direccionEnlace(e.token)}</small></td>
                  <td><Tope e={e} hacer={hacer} /></td>
                  <td className="n">{e.recibidas}</td>
                  <td><label className="en-check"><input type="checkbox" checked={e.activo} disabled={c.estado === "cerrada"}
                        onChange={(x) => hacer(() => guardarEnlace(e.id, e.tope, x.target.checked), x.target.checked ? t.enc_enlace_activado : t.enc_enlace_retirado)} /><span /></label></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <p className="en-hint">{t.enc_enlaces_nota}</p>
      {textos && c.colectivo !== "alumnos" && (
        <ParTextos titulo={t.dif_titulo} ayuda={t.dif_ayuda} es={textos.difusion} en={textos.difusion_en} maximo={MAXIMO.difusion} filas={5}
                   editable={c.estado !== "cerrada"} sinIngles={!c.idiomas.includes("en")} ejemplo={t.dif_defecto[c.colectivo]}
                   alGuardar={(es, en) => accion(() => guardarTextosEncuesta(c.id, { difusion: es, difusion_en: en }), t.txt_ok)} />
      )}
    </section>
  );
}

// Bienvenida y aviso de privacidad del formulario (Fase 2). Se cambian en borrador y con la encuesta publicada.
function TextosFormulario({ c, textos, accion }: { c: CuestionarioEditor; textos: TextosEncuesta; accion: Accion }) {
  const editable = c.estado !== "cerrada";
  const ingles = !!c.idiomas.includes("en");
  return (
    <section className="card" id="en-textos">
      <h3 style={{ marginTop: 0 }}>{t.txt_formulario}</h3>
      <p className="en-hint">{t.txt_formulario_ayuda}</p>
      <ParTextos titulo={t.txt_bienvenida} ayuda={t.txt_bienvenida_ayuda} es={textos.bienvenida} en={textos.bienvenida_en} maximo={MAXIMO.bienvenida}
                 editable={editable} sinIngles={!ingles} ejemplo={t.txt_bienvenida_ej}
                 alGuardar={(es, en) => accion(() => guardarTextosEncuesta(c.id, { bienvenida: es, ...(ingles ? { bienvenida_en: en } : {}) }), t.txt_ok)} />
      <ParTextos titulo={t.txt_privacidad} ayuda={t.txt_privacidad_ayuda} es={textos.privacidad} en={textos.privacidad_en} maximo={MAXIMO.privacidad} filas={6}
                 editable={editable} sinIngles={!ingles} ejemplo={textos.privacidad_comun} ejemploEn={textos.privacidad_comun_en}
                 alGuardar={(es, en) => accion(() => guardarTextosEncuesta(c.id, { privacidad: es, ...(ingles ? { privacidad_en: en } : {}) }), t.txt_ok)} />
      <p className="en-hint"><a href={aHash({ seccion: "/textos" })}>{t.txt_ir_comunes}</a></p>
    </section>
  );
}

function Tope({ e, hacer }: { e: Enlace; hacer: (fn: () => Promise<unknown>, ok?: string) => Promise<void> }) {
  const [v, setV] = useState(e.tope ? String(e.tope) : "");
  const cambiado = v !== (e.tope ? String(e.tope) : "");
  return (
    <span className="en-tope">
      <input type="number" min={1} value={v} onChange={(x) => setV(x.target.value)} placeholder={t.enc_sin_tope} aria-label={t.enc_col_tope} />
      {cambiado && <button type="button" className="btn" onClick={() => hacer(() => guardarEnlace(e.id, v ? Number(v) : null, e.activo), t.enc_guardado)}>{t.enc_guardar}</button>}
    </span>
  );
}

function SeguimientoPanel({ c, accion }: { c: CuestionarioEditor; accion: Accion }) {
  const [s, setS] = useState<Seguimiento | null>(null);
  const [nueva, setNueva] = useState("");
  useEffect(() => { cargarSeguimiento(c.id).then(setS).catch(() => setS(null)); }, [c.id, c.estado]);
  if (!s) return null;
  const max = Math.max(1, ...s.por_dia.map((d) => d.n));
  return (
    <section className="card en-seguimiento">
      <h3 style={{ marginTop: 0 }}>{t.enc_seguimiento}</h3>
      <p className="en-hint">{c.estado === "publicada" ? t.enc_seguimiento_lead : t.enc_seguimiento_cerrada}</p>
      <p><strong>{t.enc_total_recibidas(s.total)}</strong>{s.cierra_en ? ` · ${t.enc_cierra_el(new Date(s.cierra_en).toLocaleString("es-ES", { dateStyle: "long", timeStyle: "short" }))}` : ""}</p>
      <ul className="en-seg-lista">
        {s.enlaces.map((e, i) => (
          <li key={i}><span>{e.grupo ?? t.enc_enlace_unico}</span><b>{e.recibidas}{e.tope ? ` / ${e.tope}` : ""}</b>{!e.activo && <small className="en-hint"> ({t.enc_retirado})</small>}</li>
        ))}
      </ul>
      {s.por_dia.length > 0 && (
        <div className="en-seg-dias" aria-label={t.enc_por_dia}>
          {s.por_dia.map((d) => (
            <div key={d.dia} className="en-seg-dia" title={`${d.dia}: ${d.n}`}>
              <span className="c">{d.n}</span><span className="b" style={{ height: `${(d.n / max) * 100}%` }} /><small>{d.dia.slice(5)}</small>
            </div>
          ))}
        </div>
      )}
      {c.estado === "publicada" && (
        <form className="en-form en-form-linea" onSubmit={(e) => { e.preventDefault(); if (nueva) accion(() => ampliarPlazo(c.id, new Date(nueva).toISOString()), t.enc_plazo_ampliado); }}>
          <label>{t.enc_ampliar}<input type="datetime-local" value={nueva} onChange={(e) => setNueva(e.target.value)} /></label>
          <button type="submit" className="btn">{t.enc_ampliar_boton}</button>
        </form>
      )}
    </section>
  );
}
