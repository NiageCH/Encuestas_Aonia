// Pestaña «Avisos» de Accesos (Fase 2): los avisos que la plataforma manda cada día por correo a administración y la lista
// de claves y certificados con su caducidad, para que avise antes de que caduquen. Solo administración.

import { useEffect, useState, type FormEvent } from "react";
import { avisos as cargar, borrarClave, guardarClave, guardarPlazos, plazos as cargarPlazos, type Aviso, type DatosAvisos, type Plazos } from "../data/avisos";
import { fechaExportacion } from "../exportacion/csv";
import { t } from "../i18n";

const fechaCorta = (s: string) => new Date(s.length === 10 ? `${s}T12:00:00` : s).toLocaleDateString("es-ES", { day: "numeric", month: "long", year: "numeric" });

function describir(a: Aviso): string {
  const d = a.detalle;
  switch (a.tipo) {
    case "sin_uso_90": return t.avi_sin_uso(String(d.nombre), fechaCorta(String(d.ultimo_acceso)));
    case "fallo_envio": return t.avi_fallo_envio(Number(d.fallos), String(d.curso), !!d.prueba, String(d.error ?? ""));
    case "limite_intentos": return t.avi_limite(Number(d.intentos ?? 0), fechaExportacion(new Date(String(d.fecha))));
    case "borrado_proximo": return t.avi_borrado_proximo(String(d.curso), Number(d.respuestas), Number(d.abiertas), fechaCorta(String(d.fecha_borrado)));
    case "borrado_hecho": return t.avi_borrado_hecho(String(d.curso), Number(d.respuestas), Number(d.abiertas));
    case "clave_caduca": return t.avi_clave(String(d.nombre), fechaCorta(String(d.caduca)), d.tramo === "caducada");
  }
}

export function Avisos() {
  const [datos, setDatos] = useState<DatosAvisos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [form, setForm] = useState({ nombre: "", para_que: "", caduca: "" });
  const [pl, setPl] = useState<Plazos | null>(null);

  async function recargar() {
    try { const [a, p] = await Promise.all([cargar(), cargarPlazos()]); setDatos(a); setPl(p); } catch (e) { setError((e as Error).message || t.error_datos); }
  }
  useEffect(() => { recargar(); }, []);

  async function accion(fn: () => Promise<void>, ok: string) {
    setError(null); setAviso(null);
    try { await fn(); setAviso(ok); await recargar(); } catch (e) { setError((e as Error).message || t.error_datos); }
  }
  const enviar = (e: FormEvent) => {
    e.preventDefault();
    accion(async () => { await guardarClave(form.nombre, form.para_que, form.caduca); setForm({ nombre: "", para_que: "", caduca: "" }); }, t.avi_ok_clave);
  };

  return (
    <>
      <h2 className="section-title">{t.avi_titulo}</h2>
      <p className="sec-lead">{t.avi_lead}</p>
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {!datos && !error && <p className="en-cargando">{t.cargando}</p>}
      {datos && (
        <>
          {!datos.programado && <p className="notice en-alerta" role="status">{t.avi_sin_programar}</p>}
          <div className="card">
            <h3>{t.avi_recientes}</h3>
            {datos.avisos.length === 0 ? <p className="en-hint">{t.avi_ninguno}</p> : (
              <div className="tbl-wrap">
                <table className="doc-table en-tabla-usr">
                  <thead><tr><th>{t.avi_col_fecha}</th><th>{t.avi_col_aviso}</th><th>{t.avi_col_correo}</th></tr></thead>
                  <tbody>{datos.avisos.map((a) => (
                    <tr key={a.id}>
                      <td data-etiqueta={t.avi_col_fecha} className="en-sin-partir">{fechaExportacion(new Date(a.creado))}</td>
                      <td data-etiqueta={t.avi_col_aviso}><strong>{t.avi_tipos[a.tipo]}</strong><br />{describir(a)}</td>
                      <td data-etiqueta={t.avi_col_correo}>{a.enviado ? t.avi_enviado(fechaExportacion(new Date(a.enviado)))
                        : a.error ? <span className="en-texto-alerta">{t.avi_fallido(a.intentos, a.error)}</span> : t.avi_pendiente}</td>
                    </tr>
                  ))}</tbody>
                </table>
              </div>
            )}
          </div>
          <div className="card">
            <h3>{t.avi_claves}</h3>
            <p className="en-hint">{t.avi_claves_lead}</p>
            {datos.claves.length === 0 ? <p className="en-hint">{t.avi_sin_claves}</p> : (
              <ul className="en-abiertas-lista">
                {datos.claves.map((k) => (
                  <li key={k.nombre}>
                    <div><strong>{k.nombre}</strong>{k.para_que && <> · {k.para_que}</>}</div>
                    <div className={k.dias <= 30 ? "en-texto-alerta" : "en-hint"}>{t.avi_caduca(fechaCorta(k.caduca), k.dias)}</div>
                    <div className="en-botonera">
                      <button type="button" className="btn" onClick={() => setForm({ nombre: k.nombre, para_que: k.para_que ?? "", caduca: k.caduca })}>{t.avi_renovar}</button>
                      <button type="button" className="btn en-btn-peligro" onClick={() => window.confirm(t.avi_quitar_confirmar(k.nombre)) && accion(() => borrarClave(k.nombre), t.avi_ok_quitada)}>{t.avi_quitar}</button>
                    </div>
                  </li>
                ))}
              </ul>
            )}
            <form className="en-filters en-claves-form" onSubmit={enviar}>
              <label>{t.avi_nombre}<input required value={form.nombre} placeholder={t.avi_nombre_ph} onChange={(e) => setForm({ ...form, nombre: e.target.value })} /></label>
              <label>{t.avi_para_que}<input value={form.para_que} placeholder={t.avi_para_que_ph} onChange={(e) => setForm({ ...form, para_que: e.target.value })} /></label>
              <label>{t.avi_fecha}<input required type="date" value={form.caduca} onChange={(e) => setForm({ ...form, caduca: e.target.value })} /></label>
              <div className="en-botonera"><button type="submit" className="btn primary">{t.avi_guardar}</button></div>
            </form>
          </div>
          {pl && <PlazosConservacion pl={pl} accion={accion} />}
        </>
      )}
    </>
  );
}

// Plazos de conservación: cuántos cursos se guardan las respuestas y cuántos años el registro de descargas.
function PlazosConservacion({ pl, accion }: { pl: Plazos; accion: (fn: () => Promise<void>, ok: string) => Promise<void> }) {
  const [r, setR] = useState(String(pl.respuestas_cursos));
  const [d, setD] = useState(String(pl.descargas_anos));
  useEffect(() => { setR(String(pl.respuestas_cursos)); setD(String(pl.descargas_anos)); }, [pl.respuestas_cursos, pl.descargas_anos]);
  const cambiado = r !== String(pl.respuestas_cursos) || d !== String(pl.descargas_anos);
  const enviar = (e: FormEvent) => { e.preventDefault(); accion(() => guardarPlazos(Number(r), Number(d)), t.pla_ok); };
  return (
    <div className="card" id="en-plazos">
      <h3>{t.pla_titulo}</h3>
      <p className="en-hint">{t.pla_lead}</p>
      {!pl.programado && <p className="notice en-alerta" role="status">{t.pla_sin_programar}</p>}
      <form className="en-filters en-plazos-form" onSubmit={enviar}>
        <label>{t.pla_respuestas}<input type="number" min={1} max={10} required value={r} onChange={(e) => setR(e.target.value)} /></label>
        <label>{t.pla_descargas}<input type="number" min={1} max={10} required value={d} onChange={(e) => setD(e.target.value)} /></label>
        <div className="en-botonera"><button type="submit" className="btn primary" disabled={!cambiado}>{t.avi_guardar}</button></div>
      </form>
      {cambiado && <p className="en-hint">{t.pla_revisar_aviso}</p>}
      <div className="tbl-wrap">
        <table className="doc-table en-tabla-usr">
          <thead><tr><th>{t.pla_col_curso}</th><th>{t.pla_col_guardado}</th><th>{t.pla_col_borrado}</th></tr></thead>
          <tbody>
            {pl.cursos.map((c) => (
              <tr key={c.curso}>
                <td data-etiqueta={t.pla_col_curso}><strong>{c.curso}</strong></td>
                <td data-etiqueta={t.pla_col_guardado}>{t.pla_guardado(c.respuestas, c.abiertas)}</td>
                <td data-etiqueta={t.pla_col_borrado}>{c.aviso ? <span className="en-texto-alerta">{t.pla_avisado(fechaCorta(c.aviso))}</span>
                  : c.vencido ? <span className="en-texto-alerta">{t.pla_vencido}</span> : t.pla_desde(fechaCorta(c.se_borra))}</td>
              </tr>
            ))}
            <tr>
              <td data-etiqueta={t.pla_col_curso}><strong>{t.pla_registro_descargas}</strong></td>
              <td data-etiqueta={t.pla_col_guardado}>{t.pla_entradas(pl.descargas)}</td>
              <td data-etiqueta={t.pla_col_borrado}>{t.pla_descargas_borrado(pl.descargas_anos, pl.descargas_vencidas)}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  );
}
