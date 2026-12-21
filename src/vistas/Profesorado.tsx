// Profesorado del curso (Fase 2): quién da clase en el curso, con su correo, departamento y situación. Alta, edición, baja y
// quitar del curso sin subir ficheros (la asignación sigue siendo la forma de cargarlo todo de una vez).
// Solo administración; el servidor lo comprueba todo y lo anota en el registro.

import { useEffect, useMemo, useState } from "react";
import { Migas } from "../componentes/Marco";
import { estadoProfesorado, guardarDocente, quitarDocente, type DatosDocente, type Docente, type EstadoProfesorado } from "../data/profesorado";
import { aHash } from "../navegacion";
import { t } from "../i18n";

const VACIO: DatosDocente = { nombre: "", apellidos: "", correo: "", departamento: "", situacion: "alta" };
const normal = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

export function Profesorado({ curso }: { curso: string }) {
  const [estado, setEstado] = useState<EstadoProfesorado | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [busca, setBusca] = useState("");
  const [soloSinCorreo, setSoloSinCorreo] = useState(false);
  const [ficha, setFicha] = useState<DatosDocente | null>(null);
  const [quitando, setQuitando] = useState<Docente | null>(null);
  const [ocupado, setOcupado] = useState(false);

  const cargar = () => estadoProfesorado(curso).then(setEstado).catch((e) => setError((e as Error).message || t.error_datos));
  useEffect(() => { setEstado(null); setFicha(null); cargar(); }, [curso]);

  const lista = useMemo(() => (estado?.docentes ?? []).filter((d) =>
    (!soloSinCorreo || !d.correo) && (!busca || normal(`${d.nombre} ${d.apellidos} ${d.correo ?? ""} ${d.departamento ?? ""}`).includes(normal(busca)))),
  [estado, busca, soloSinCorreo]);

  async function hacer(fn: () => Promise<string>) {
    setOcupado(true); setError(null); setAviso(null);
    try {
      setAviso(await fn());
      await cargar();
    } catch (e) {
      setError((e as Error).message || t.error_datos);
    } finally {
      setOcupado(false);
    }
  }

  if (!estado) return <div className="page"><Migas actual={t.nav_encuestas} />{error ? <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p> : <p>{t.cargando}</p>}</div>;
  const sinCorreo = estado.docentes.filter((d) => !d.correo).length;
  const deBaja = estado.docentes.filter((d) => d.situacion === "baja").length;
  const editando = ficha?.id !== undefined;
  const original = editando ? estado.docentes.find((d) => d.id === ficha!.id) : undefined;
  const depBloqueado = estado.bloqueo !== null;

  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow"><a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a> · {t.enc_curso(curso)} · <a href={aHash({ seccion: "/asignacion", curso })}>{t.asg_titulo}</a></p>
      <h1>🧑‍🏫 {t.prf_titulo}</h1>
      <p className="lead">{t.prf_lead(estado.dominio)}</p>
      {depBloqueado && <p className="notice en-alerta">{t.prf_bloqueo(estado.bloqueo!)}</p>}
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}

      <div className="en-kpis">
        <div className="card en-kpi hl"><div className="l">{t.prf_kpi_total}</div><div className="v">{estado.docentes.length - deBaja}</div><div className="d">{t.prf_kpi_total_d(deBaja)}</div></div>
        <div className="card en-kpi"><div className="l">{t.prf_kpi_sin_correo}</div><div className="v">{sinCorreo}</div><div className="d">{t.prf_kpi_sin_correo_d}</div></div>
      </div>

      <div className="en-usr">
        <section className="card">
          <div className="en-botonera">
            <input type="search" className="en-input" style={{ flex: "1 1 16rem" }} placeholder={t.prf_buscar} aria-label={t.prf_buscar} value={busca} onChange={(e) => setBusca(e.target.value)} />
            <label className="en-check"><input type="checkbox" checked={soloSinCorreo} onChange={(e) => setSoloSinCorreo(e.target.checked)} /> {t.prf_solo_sin_correo}</label>
            <button type="button" className="btn primary" onClick={() => { setFicha({ ...VACIO }); setQuitando(null); }}>{t.prf_nuevo}</button>
          </div>
          {lista.length === 0
            ? <p className="en-hint">{estado.docentes.length ? t.prf_sin_resultados : t.prf_vacio}</p>
            : <div className="tbl-wrap"><table className="doc-table en-tabla-usr">
                <thead><tr><th>{t.prf_col_persona}</th><th>{t.asg_col_departamento}</th><th>{t.prf_col_situacion}</th><th>{t.prf_col_clases}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr></thead>
                <tbody>{lista.map((d) => (
                  <tr key={d.id} className={d.situacion === "baja" ? "en-fila-baja" : undefined}>
                    <td data-etiqueta={t.prf_col_persona}>
                      <strong>{d.apellidos}, {d.nombre}</strong><br />
                      {d.correo ? <small>{d.correo}</small> : <small className="en-texto-alerta">⚠ {t.prf_sin_correo}</small>}
                      {d.otros_cursos > 0 && <small className="en-hint"> · {t.prf_otros_cursos(d.otros_cursos)}</small>}
                    </td>
                    <td data-etiqueta={t.asg_col_departamento}>{d.departamento ?? "·"}</td>
                    <td data-etiqueta={t.prf_col_situacion}>{d.situacion === "alta" ? t.prf_alta : t.prf_baja}</td>
                    <td data-etiqueta={t.prf_col_clases}>{d.clases}</td>
                    <td>
                      <div className="en-acciones-fila">
                        <button type="button" className="btn" onClick={() => {
                          setFicha({ id: d.id, nombre: d.nombre, apellidos: d.apellidos, correo: d.correo ?? "", departamento: d.departamento ?? "", situacion: d.situacion });
                          setQuitando(null);
                        }}>{t.prf_editar}</button>
                        {!d.no_quitable && !depBloqueado && <button type="button" className="btn en-btn-peligro" onClick={() => { setQuitando(d); setFicha(null); }}>{t.prf_quitar}</button>}
                      </div>
                    </td>
                  </tr>
                ))}</tbody>
              </table></div>}
        </section>

        <aside>
          {quitando && (
            <section className="card en-eliminar">
              <strong>{t.prf_quitar_titulo(`${quitando.nombre} ${quitando.apellidos}`, curso)}</strong>
              <p>{t.prf_quitar_texto(quitando.clases, quitando.otros_cursos > 0)}</p>
              <div className="en-acciones-fila">
                <button type="button" className="btn en-btn-peligro" disabled={ocupado} onClick={() => hacer(async () => {
                  const r = await quitarDocente(curso, quitando.id);
                  setQuitando(null);
                  return r.persona_borrada ? t.prf_ok_borrada(quitando.nombre) : t.prf_ok_quitada(quitando.nombre, curso);
                })}>{t.prf_quitar_confirmar}</button>
                <button type="button" className="btn" onClick={() => setQuitando(null)}>{t.usr_cancelar}</button>
              </div>
            </section>
          )}
          {ficha && (
            <section>
              <form className="card en-form en-invitar" onSubmit={(e) => {
                e.preventDefault();
                hacer(async () => {
                  await guardarDocente(curso, ficha);
                  setFicha(null);
                  return editando ? t.prf_ok_guardado(ficha.nombre) : t.prf_ok_alta(ficha.nombre, curso);
                });
              }}>
                <p className="eyebrow">{editando ? t.prf_editar : t.prf_nuevo}</p>
                <label>{t.rsp_nombre}<input required value={ficha.nombre} onChange={(e) => setFicha({ ...ficha, nombre: e.target.value })} /></label>
                <label>{t.rsp_apellidos}<input required value={ficha.apellidos} onChange={(e) => setFicha({ ...ficha, apellidos: e.target.value })} /></label>
                <label>{t.rsp_correo}<input type="email" placeholder={`nombre@${estado.dominio}`} value={ficha.correo} onChange={(e) => setFicha({ ...ficha, correo: e.target.value })} /></label>
                {!ficha.correo.trim() && <small className="en-hint">{t.prf_correo_vacio}</small>}
                {editando && original?.otros_cursos ? <small className="en-hint">{t.prf_cambio_global}</small> : null}
                <label>{t.asg_col_departamento}
                  <span className="en-select"><select value={ficha.departamento} disabled={depBloqueado && editando} onChange={(e) => setFicha({ ...ficha, departamento: e.target.value })}>
                    <option value="">{t.prf_sin_departamento}</option>
                    {estado.departamentos.map((n) => <option key={n} value={n}>{n}</option>)}
                  </select></span>
                </label>
                {depBloqueado && editando && <small className="en-hint">{t.prf_dep_bloqueado}</small>}
                <fieldset className="en-roles">
                  <legend>{t.prf_col_situacion}</legend>
                  {(["alta", "baja"] as const).map((s) => (
                    <label key={s} className={`en-opcion${ficha.situacion === s ? " on" : ""}`}>
                      <input type="radio" name="situacion" checked={ficha.situacion === s} onChange={() => setFicha({ ...ficha, situacion: s })} />
                      <span><strong>{s === "alta" ? t.prf_alta : t.prf_baja}</strong><small>{s === "alta" ? t.prf_alta_d : t.prf_baja_d}</small></span>
                    </label>
                  ))}
                </fieldset>
                <div className="en-acciones-fila">
                  <button type="submit" className="btn primary" disabled={ocupado}>{editando ? t.prf_guardar : t.prf_dar_alta}</button>
                  <button type="button" className="btn" onClick={() => setFicha(null)}>{t.usr_cancelar}</button>
                </div>
              </form>
            </section>
          )}
          {!ficha && !quitando && <section className="card"><p className="en-hint" style={{ margin: 0 }}>{t.prf_ayuda}</p></section>}
        </aside>
      </div>
    </div>
  );
}
