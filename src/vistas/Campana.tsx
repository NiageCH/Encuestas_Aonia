// Página «Campaña» de un curso (Fase 2). Administración ve la preparación (lo copiado, los pasos del curso, avisos, una
// fila por encuesta con lo que le falta y acciones en bloque) y la participación. Dirección y coordinación ven solo la
// participación, en lectura; la coordinación, solo las encuestas de su etapa (lo decide el servidor).

import { useEffect, useState, type ReactNode } from "react";
import { Migas } from "../componentes/Marco";
import { avisosGrupos } from "../coberturaGrupos";
import {
  enlacesEnBloque, participacionCampana, periodoEnBloque, preparacionCampana, publicarEnBloque,
  type EncuestaCampana, type ParticipacionCampana, type PreparacionCampana, type ResultadoBloque,
} from "../data/campana";
import type { Perfil } from "../data/sesion";
import * as f from "../formato";
import { t } from "../i18n";
import { aHash, type Pestana } from "../navegacion";
import { periodosDistintos } from "../periodos";
import { clasificarProblema } from "../problemasPublicar";
import { EstadoChip } from "./Encuestas";

const fecha = (iso: string) => new Date(iso).toLocaleString("es-ES", { timeZone: "Europe/Madrid", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
const aEditor = (id: number, pestana: Pestana) => aHash({ seccion: "/encuestas", id, pestana });
const etapa = (e: string | null) => (e ? t.etapas[e as keyof typeof t.etapas] ?? e : "");

export function Campana({ curso, perfil }: { curso: string; perfil: Perfil }) {
  const admin = perfil.rol === "administrador";
  const [part, setPart] = useState<ParticipacionCampana | null>(null);
  const [prep, setPrep] = useState<PreparacionCampana | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function recargar() {
    try {
      const [p, q] = await Promise.all([participacionCampana(curso), admin ? preparacionCampana(curso) : Promise.resolve(null)]);
      setPart(p); setPrep(q); setError(null);
    } catch (e) { setError((e as Error).message || t.error_datos); }
  }
  useEffect(() => { recargar(); }, [curso, admin]);

  return (
    <div className="page">
      <Migas actual={t.cam_titulo} />
      <p className="eyebrow">{admin ? <a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a> : <a href={aHash({ seccion: "/", cursoVista: curso })}>← {t.cam_volver_inicio}</a>} · {t.enc_curso(curso)}</p>
      <h1>🗓️ {t.cam_titulo_curso(curso)}</h1>
      <p className="lead">{admin ? t.cam_lead : t.cam_lead_lectura}</p>
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {!part && !error && <p className="en-cargando">{t.cargando}</p>}
      {prep && (
        <>
          <Copiado prep={prep} />
          <Pasos prep={prep} />
          <Avisos prep={prep} />
          <TablaEncuestas prep={prep} alCambiar={recargar} />
        </>
      )}
      {part && <Participacion part={part} />}
    </div>
  );
}

/** Lo copiado del curso anterior y los siguientes pasos, mientras el curso se prepara (nada publicado todavía). */
function Copiado({ prep }: { prep: PreparacionCampana }) {
  if (!prep.duplicado || prep.encuestas.some((e) => e.estado !== "borrador")) return null;
  const c = prep.copiado;
  const sinConfirmar = prep.encuestas.filter((e) => e.colectivo === "alumnos" && !e.grupos_confirmados);
  return (
    <section className="card en-cam-copiado">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.cam_copiado(prep.duplicado.origen)}</h2>
      <p>{t.cam_copiado_lead} <strong>{t.cam_copiado_cifras(c.encuestas, c.asignaturas, c.departamentos, c.responsables)}</strong></p>
      {sinConfirmar.length > 0 && <p className="en-hint">{t.cam_sin_confirmar(sinConfirmar.map((e) => e.codigo).join(", "))}</p>}
      <h3>{t.cam_siguientes}</h3>
      <ol className="en-cam-siguientes">
        <li><a href={aHash({ seccion: "/asignacion", curso: prep.curso })}>{t.cam_paso_alexia}</a></li>
        <li><a href={aHash({ seccion: "/responsables", curso: prep.curso })}>{t.cam_paso_responsables}</a></li>
        <li><a href="#en-cam-encuestas" onClick={(e) => { e.preventDefault(); document.getElementById("en-cam-encuestas")?.scrollIntoView(); }}>{t.cam_paso_grupos}</a></li>
        <li>{t.cam_paso_lanzar}</li>
      </ol>
    </section>
  );
}

function Paso({ hecho, titulo, children, enlace }: { hecho: boolean; titulo: string; children: ReactNode; enlace?: string }) {
  return (
    <li className={hecho ? "ok" : "falta"}>
      <span className="en-cam-marca" aria-label={hecho ? t.cam_hecho : t.cam_falta}>{hecho ? "✓" : "!"}</span>
      <div><strong>{titulo}</strong> <span>{children}</span>{enlace && <> · <a href={enlace}>{t.cam_ir}</a></>}</div>
    </li>
  );
}

function Pasos({ prep }: { prep: PreparacionCampana }) {
  const { asignacion: a, responsables: r, encuestas } = prep;
  const vacantes = [...r.departamentos_sin, ...r.tramos_sin.map((x) => t.eq_tramos[x] ?? x)];
  const borradores = encuestas.filter((e) => e.estado === "borrador");
  const listas = borradores.filter((e) => e.problemas.length === 0).length;
  const asignacion = aHash({ seccion: "/asignacion", curso: prep.curso });
  return (
    <section className="card en-cam-seccion">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.cam_pasos}</h2>
      <ul className="en-cam-pasos">
        <Paso hecho={a.asignaciones > 0} titulo={t.cam_asignacion} enlace={asignacion}>
          {a.asignaciones > 0 ? t.cam_asignacion_ok(a.asignaciones, a.docentes, a.grupos) : t.cam_asignacion_falta}
        </Paso>
        <Paso hecho={vacantes.length === 0} titulo={t.cam_responsables} enlace={aHash({ seccion: "/responsables", curso: prep.curso })}>
          {vacantes.length === 0 ? t.cam_responsables_ok(r.departamentos, r.tramos) : t.cam_responsables_falta(vacantes.join(", "))}
        </Paso>
        <Paso hecho={a.grupos > 0 && a.grupos_sin_alumnado.length === 0} titulo={t.cam_alumnado} enlace={asignacion}>
          {a.grupos === 0 ? t.cam_alumnado_sin_grupos
            : a.grupos_sin_alumnado.length === 0 ? t.cam_alumnado_ok(a.grupos)
            : t.cam_alumnado_falta(a.grupos_sin_alumnado.length, a.grupos_sin_alumnado.join(", "))}
        </Paso>
        <Paso hecho={borradores.length === listas} titulo={t.cam_encuestas}>
          {t.cam_encuestas_estado(listas, borradores.length - listas, encuestas.filter((e) => e.estado === "publicada").length,
                                  encuestas.filter((e) => e.estado === "cerrada").length)}
        </Paso>
      </ul>
    </section>
  );
}

function Avisos({ prep }: { prep: PreparacionCampana }) {
  const cob = avisosGrupos(prep.cobertura);
  const periodos = periodosDistintos(prep.encuestas);
  const asignacion = aHash({ seccion: "/asignacion", curso: prep.curso });
  const hay = prep.grupos_pocos.length + cob.dos.length + cob.ninguna.length + prep.sin_enlace.length + periodos.length > 0;
  if (prep.encuestas.every((e) => e.estado === "cerrada")) return null;
  return (
    <section className="card en-cam-seccion">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.cam_avisos}</h2>
      {!hay && <p className="en-grupos-curso ok">✓ {t.cam_sin_avisos}</p>}
      {hay && (
        <ul className="en-cam-avisos">
          {prep.grupos_pocos.length > 0 && (
            <li>{t.cam_aviso_pocos(prep.grupos_pocos.map((g) => `${g.grupo} (${g.alumnos})`).join(", "))} <a href={asignacion}>{t.cam_ir}</a></li>
          )}
          {cob.dos.length + cob.ninguna.length > 0 && (
            <li>{t.grp_resumen(cob.dos.length, cob.ninguna.length)} ({[...cob.dos, ...cob.ninguna].map((g) => g.grupo).join(", ")}). <a href={asignacion}>{t.grp_ver}</a></li>
          )}
          {prep.sin_enlace.length > 0 && (
            <li>{t.cam_aviso_sin_enlace(prep.sin_enlace.map((x) => `${x.grupo} (${x.encuesta})`).join(", "))}{" "}
              {[...new Map(prep.sin_enlace.map((x) => [x.id, x.encuesta])).entries()].map(([id, codigo]) => (
                <a key={id} href={aEditor(id, "enlaces")} style={{ marginRight: ".5rem" }}>{codigo}</a>
              ))}
            </li>
          )}
          {periodos.length > 0 && (
            <li>{t.cam_aviso_periodos(periodos.length)}
              <ul>{periodos.map((p) => {
                const [a, c] = p.periodo.split("|");
                return <li key={p.periodo}>{t.cam_periodo_texto(fecha(a), fecha(c))}: {p.codigos.join(", ")}</li>;
              })}</ul>
            </li>
          )}
        </ul>
      )}
    </section>
  );
}

type Accion = "periodo" | "enlaces" | "publicar";

function TablaEncuestas({ prep, alCambiar }: { prep: PreparacionCampana; alCambiar: () => Promise<void> }) {
  const [marcadas, setMarcadas] = useState<number[]>([]);
  const [accion, setAccion] = useState<Accion | null>(null);
  const [resultado, setResultado] = useState<{ ok: boolean; texto: ReactNode } | null>(null);
  const todas = prep.encuestas.map((e) => e.id);
  const sel = prep.encuestas.filter((e) => marcadas.includes(e.id));
  const marcar = (id: number, si: boolean) => setMarcadas((m) => (si ? [...m, id] : m.filter((x) => x !== id)));

  async function hecho(fn: () => Promise<ReactNode>) {
    setResultado(null);
    try { setResultado({ ok: true, texto: await fn() }); setAccion(null); }
    catch (e) { setResultado({ ok: false, texto: (e as Error).message || t.error_datos }); }
    await alCambiar();
  }

  return (
    <section className="card en-cam-seccion" id="en-cam-encuestas">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.cam_tabla}</h2>
      <p className="en-hint">{t.cam_tabla_lead}</p>
      <div className="tbl-wrap">
        <table className="doc-table en-tabla-cam en-tabla-apilada">
          <thead>
            <tr>
              <th><input type="checkbox" aria-label={t.cam_marcar_todas} checked={marcadas.length === todas.length && todas.length > 0}
                         onChange={(e) => setMarcadas(e.target.checked ? todas : [])} /></th>
              <th>{t.cam_col_encuesta}</th><th>{t.cam_col_grupos}</th><th>{t.cam_col_periodo}</th><th>{t.cam_col_enlaces}</th>
              <th>{t.cam_col_lista}</th><th>{t.cam_col_estado}</th><th>{t.cam_col_respuestas}</th>
            </tr>
          </thead>
          <tbody>
            {prep.encuestas.map((e) => <FilaEncuesta key={e.id} e={e} marcada={marcadas.includes(e.id)} marcar={marcar} />)}
          </tbody>
        </table>
      </div>

      <div className="en-cam-bloque">
        <h3 style={{ margin: 0 }}>{t.cam_acciones}</h3>
        <p className="en-hint" style={{ margin: 0 }}>{t.cam_marcadas(sel.length)}</p>
        <div className="en-botonera">
          {(["periodo", "enlaces", "publicar"] as Accion[]).map((a) => (
            <button key={a} type="button" className={`btn${accion === a ? " primary" : ""}`} disabled={sel.length === 0}
                    onClick={() => { setAccion(a); setResultado(null); }}>
              {a === "periodo" ? t.cam_accion_periodo : a === "enlaces" ? t.cam_accion_enlaces : t.cam_accion_publicar}
            </button>
          ))}
        </div>
        <p className="en-hint" style={{ margin: 0 }}>{t.cam_accion_nota}</p>
        {accion && sel.length > 0 && <Confirmar accion={accion} sel={sel} curso={prep.curso} hecho={hecho} cancelar={() => setAccion(null)} />}
        {resultado && <div className={`notice en-alerta ${resultado.ok ? "en-alerta-pos" : "en-alerta-neg"}`} role="status">{resultado.texto}</div>}
      </div>
    </section>
  );
}

function FilaEncuesta({ e, marcada, marcar }: { e: EncuestaCampana; marcada: boolean; marcar: (id: number, si: boolean) => void }) {
  const borrador = e.estado === "borrador";
  return (
    <tr>
      <td><input type="checkbox" aria-label={`${t.cam_col_marcar} ${e.titulo}`} checked={marcada} onChange={(x) => marcar(e.id, x.target.checked)} /></td>
      <td data-etiqueta={t.cam_col_encuesta}><a href={aEditor(e.id, "contenido")}><strong>{e.titulo}</strong></a><br />
        <small className="en-hint">{e.codigo} · {t.panel_colectivo[e.colectivo]}{e.etapa ? ` · ${etapa(e.etapa)}` : ""}</small></td>
      <td data-etiqueta={t.cam_col_grupos}>
        {e.colectivo !== "alumnos" ? <span className="en-hint">{t.cam_no_aplica}</span>
          : e.grupos_confirmados ? <span className="en-cam-ok">✓ {t.cam_confirmados}</span>
          : <a className="en-cam-falta" href={aEditor(e.id, "contenido")}>{t.cam_sin_confirmar_corto}</a>}
      </td>
      <td data-etiqueta={t.cam_col_periodo}>
        {e.abre_en && e.cierra_en ? <span className="en-sin-partir">{t.cam_periodo_texto(fecha(e.abre_en), fecha(e.cierra_en))}</span>
          : borrador ? <a className="en-cam-falta" href={aEditor(e.id, "publicacion")}>{t.cam_falta_periodo}</a> : "—"}
      </td>
      <td data-etiqueta={t.cam_col_enlaces} className="n">
        {e.enlaces > 0 ? <a href={aEditor(e.id, "enlaces")}>{e.enlaces}</a>
          : e.estado !== "cerrada" ? <a className="en-cam-falta" href={aEditor(e.id, "enlaces")}>{t.cam_faltan_enlaces}</a> : "—"}
      </td>
      <td data-etiqueta={t.cam_col_lista}>
        {!borrador ? "—" : e.problemas.length === 0 ? <span className="en-cam-ok">✓ {t.cam_lista}</span> : (
          <details className="en-cam-problemas">
            <summary className="en-cam-falta">{t.cam_pendientes(e.problemas.length)}</summary>
            <ul>{e.problemas.map(clasificarProblema).map((p) => (
              <li key={p.texto}>{p.texto}
                {p.destino && <> · <a href={aEditor(e.id, p.destino.pestana)}>{t.enc_ir_a(t.enc_pestanas[p.destino.pestana])}</a></>}
              </li>
            ))}</ul>
          </details>
        )}
      </td>
      <td data-etiqueta={t.cam_col_estado}><EstadoChip estado={e.estado} /></td>
      <td data-etiqueta={t.cam_col_respuestas} className="n">{f.recuento(e.respuestas)}</td>
    </tr>
  );
}

/** Qué hará la acción con cada encuesta marcada, antes de hacerlo, y el botón de confirmar. */
function Confirmar({ accion, sel, curso, hecho, cancelar }: {
  accion: Accion; sel: EncuestaCampana[]; curso: string; hecho: (fn: () => Promise<ReactNode>) => Promise<void>; cancelar: () => void;
}) {
  const [abre, setAbre] = useState("");
  const [cierra, setCierra] = useState("");
  const borradores = sel.filter((e) => e.estado === "borrador");
  const otras = sel.filter((e) => e.estado !== "borrador");
  const listas = borradores.filter((e) => e.problemas.length === 0);
  const si = accion === "publicar" ? listas : borradores;
  const no: { e: EncuestaCampana; motivo: string }[] = accion === "publicar"
    ? [...otras.map((e) => ({ e, motivo: t.cam_motivo_no_borrador })), ...borradores.filter((e) => e.problemas.length > 0).map((e) => ({ e, motivo: e.problemas.join("; ") }))]
    : otras.map((e) => ({ e, motivo: accion === "enlaces" ? t.cam_enlaces_publicada : t.cam_motivo_no_borrador }));
  const bloqueado = accion === "periodo" ? otras.length > 0 || !abre || !cierra : si.length === 0;
  const iso = (v: string) => new Date(v).toISOString();   // escrita en hora de Madrid

  const lista = (xs: ResultadoBloque[]) => (
    <ul style={{ margin: ".3rem 0 0" }}>{xs.map((r) => (
      <li key={r.codigo}><strong>{r.codigo}</strong>: {r.hecho ? (r.nuevos !== undefined ? t.cam_res_nuevos(r.nuevos) : t.cam_res_publicada)
        : t.cam_res_no((r.motivos ?? [r.motivo ?? ""]).join("; "))}</li>
    ))}</ul>
  );
  async function confirmar() {
    const ids = (accion === "periodo" ? sel : si).map((e) => e.id);
    if (accion === "periodo") await hecho(async () => t.cam_hecho_periodo(await periodoEnBloque(curso, ids, iso(abre), iso(cierra))));
    if (accion === "enlaces") await hecho(async () => <>{t.cam_hecho_enlaces}{lista(await enlacesEnBloque(curso, sel.map((e) => e.id)))}</>);
    if (accion === "publicar") await hecho(async () => <>{t.cam_hecho_publicar}{lista(await publicarEnBloque(curso, sel.map((e) => e.id)))}</>);
  }

  return (
    <div className="en-cerrar-confirmar en-cam-confirmar" role="alertdialog" aria-label={t.cam_acciones}>
      {accion === "periodo" && (
        <div className="en-dos">
          <label>{t.enc_abre}<input type="datetime-local" value={abre} onChange={(e) => setAbre(e.target.value)} /></label>
          <label>{t.enc_cierra}<input type="datetime-local" value={cierra} onChange={(e) => setCierra(e.target.value)} /></label>
        </div>
      )}
      {accion === "publicar" && <p className="en-hint" style={{ margin: 0 }}>{t.cam_publicar_d}</p>}
      {si.length > 0 && <p style={{ margin: 0 }}><strong>{t.cam_afecta}</strong> {si.map((e) => e.codigo).join(", ")}</p>}
      {no.length > 0 && (
        <div><strong>{t.cam_no_afecta}</strong>
          <ul style={{ margin: ".2rem 0 0" }}>{no.map(({ e, motivo }) => <li key={e.id}>{e.codigo}: {motivo}</li>)}</ul>
        </div>
      )}
      {accion === "periodo" && otras.length > 0 && <p className="en-confirmar" style={{ margin: 0 }}>{t.cam_periodo_todo}</p>}
      <div className="en-botonera">
        <button type="button" className="btn primary" disabled={bloqueado} onClick={confirmar}>{t.cam_confirmar}</button>
        <button type="button" className="btn" onClick={cancelar}>{t.enc_cancelar}</button>
      </div>
    </div>
  );
}

/** Participación de toda la campaña: solo recuentos. Los grupos con menos de 5 respuestas, marcados. */
function Participacion({ part }: { part: ParticipacionCampana }) {
  const enc = part.encuestas;
  const titulo = new Map(enc.map((e) => [e.codigo, e]));
  const suma = (c: string) => enc.filter((e) => e.colectivo === c).reduce((s, e) => s + e.total, 0);
  const pct = (g: ParticipacionCampana["grupos"][number]) => (g.alumnos ? g.recibidas / g.alumnos : null);
  const grupos = [...part.grupos].sort((a, b) => (pct(a) ?? Infinity) - (pct(b) ?? Infinity));
  const abierta = (codigo: string) => titulo.get(codigo)?.estado === "publicada";
  const menos5 = grupos.filter((g) => g.recibidas < 5);
  const max = Math.max(1, ...part.por_dia.map((d) => d.n));
  const hay = (c: string) => enc.some((e) => e.colectivo === c);
  return (
    <section className="en-cam-participacion">
      <h2 className="section-title">{t.cam_participacion}</h2>
      <p className="en-hint">{t.cam_participacion_lead}</p>
      {enc.length === 0 && <p className="notice en-alerta">{t.cam_sin_publicadas}</p>}
      {enc.length > 0 && (
        <>
          <div className="en-kpis">
            <div className="card en-kpi hl"><div className="l">{t.cam_k_total}</div><div className="v">{f.recuento(enc.reduce((s, e) => s + e.total, 0))}</div></div>
            {hay("alumnos") && <div className="card en-kpi"><div className="l">{t.cam_k_alumnado}</div><div className="v">{f.recuento(suma("alumnos"))}</div></div>}
            {hay("familias") && <div className="card en-kpi"><div className="l">{t.cam_k_familias}</div><div className="v">{f.recuento(suma("familias"))}</div></div>}
            {hay("personal") && <div className="card en-kpi"><div className="l">{t.cam_k_personal}</div><div className="v">{f.recuento(suma("personal"))}</div></div>}
          </div>

          <section className="card" style={{ marginTop: "1rem" }}>
            <h3 style={{ marginTop: 0 }}>{t.cam_por_encuesta}</h3>
            <div className="tbl-wrap">
              <table className="doc-table en-tabla-apilada">
                <thead><tr><th>{t.cam_col_encuesta}</th><th>{t.cam_col_estado}</th><th>{t.cam_col_cierre}</th><th>{t.cam_col_respuestas}</th></tr></thead>
                <tbody>{enc.map((e) => (
                  <tr key={e.id}>
                    <td data-etiqueta={t.cam_col_encuesta}>{e.titulo}</td>
                    <td data-etiqueta={t.cam_col_estado}><EstadoChip estado={e.estado} /></td>
                    <td data-etiqueta={t.cam_col_cierre}>{e.cierra_en ? fecha(e.cierra_en) : "—"}</td>
                    <td data-etiqueta={t.cam_col_respuestas} className="n">{f.recuento(e.total)}</td>
                  </tr>
                ))}</tbody>
              </table>
            </div>
          </section>

          {grupos.length > 0 && (
            <section className="card" style={{ marginTop: "1rem" }}>
              <h3 style={{ marginTop: 0 }}>{t.cam_por_grupo}</h3>
              <p className="en-hint">{t.cam_por_grupo_lead}</p>
              {menos5.some((g) => abierta(g.encuesta)) && <p className="notice en-alerta">{t.cam_menos5_abierta}</p>}
              {menos5.some((g) => !abierta(g.encuesta)) && <p className="notice en-alerta">{t.cam_menos5_cerrada}</p>}
              <div className="tbl-wrap">
                <table className="doc-table en-tabla-apilada en-tabla-part">
                  <thead><tr><th>{t.cam_col_grupo}</th><th>{t.cam_col_encuesta}</th><th>{t.cam_col_respuestas}</th><th>{t.cam_col_alumnado}</th><th>{t.cam_col_participacion}</th></tr></thead>
                  <tbody>{grupos.map((g) => {
                    const p = pct(g);
                    return (
                      <tr key={`${g.encuesta}-${g.grupo}`} className={g.recibidas < 5 ? "en-menos5" : undefined}>
                        <td data-etiqueta={t.cam_col_grupo}><strong>{g.grupo}</strong>{g.recibidas < 5 && <span className="en-chip-menos5">{t.cam_menos5}</span>}</td>
                        <td data-etiqueta={t.cam_col_encuesta}>{titulo.get(g.encuesta)?.titulo ?? g.encuesta}</td>
                        <td data-etiqueta={t.cam_col_respuestas} className="n">{f.recuento(g.recibidas)}</td>
                        <td data-etiqueta={t.cam_col_alumnado} className="n">{g.alumnos ?? t.cam_sin_dato}</td>
                        <td data-etiqueta={t.cam_col_participacion} className="n">{p === null ? "—" : f.porcentaje(p * 100)}</td>
                      </tr>
                    );
                  })}</tbody>
                </table>
              </div>
            </section>
          )}

          {part.por_dia.length > 0 && (
            <section className="card" style={{ marginTop: "1rem" }}>
              <h3 style={{ marginTop: 0 }}>{t.cam_por_dia}</h3>
              <div className="en-seg-dias" aria-label={t.cam_por_dia}>
                {part.por_dia.map((d) => (
                  <div key={d.dia} className="en-seg-dia" title={`${d.dia}: ${d.n}`}>
                    <span className="c">{d.n}</span><span className="b" style={{ height: `${(d.n / max) * 100}%` }} /><small>{d.dia.slice(5)}</small>
                  </div>
                ))}
              </div>
            </section>
          )}
        </>
      )}
    </section>
  );
}
