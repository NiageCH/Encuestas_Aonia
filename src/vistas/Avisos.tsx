// Pestaña «Avisos» de Accesos (Fase 2): los avisos que la plataforma manda cada día por correo a administración y la lista
// de claves y certificados con su caducidad, para que avise antes de que caduquen. Solo administración.

import { useEffect, useState, type FormEvent } from "react";
import { avisos as cargar, borrarClave, guardarClave, type Aviso, type DatosAvisos } from "../data/avisos";
import { fechaExportacion } from "../exportacion/csv";
import { t } from "../i18n";

const fechaCorta = (s: string) => new Date(s.length === 10 ? `${s}T12:00:00` : s).toLocaleDateString("es-ES", { day: "numeric", month: "long", year: "numeric" });

function describir(a: Aviso): string {
  const d = a.detalle;
  switch (a.tipo) {
    case "sin_uso_90": return t.avi_sin_uso(String(d.nombre), fechaCorta(String(d.ultimo_acceso)));
    case "fallo_envio": return t.avi_fallo_envio(Number(d.fallos), String(d.curso), !!d.prueba, String(d.error ?? ""));
    case "limite_intentos": return t.avi_limite(Number(d.intentos ?? 0), fechaExportacion(new Date(String(d.fecha))));
    case "clave_caduca": return t.avi_clave(String(d.nombre), fechaCorta(String(d.caduca)), d.tramo === "caducada");
  }
}

export function Avisos() {
  const [datos, setDatos] = useState<DatosAvisos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [form, setForm] = useState({ nombre: "", para_que: "", caduca: "" });

  async function recargar() {
    try { setDatos(await cargar()); } catch (e) { setError((e as Error).message || t.error_datos); }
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
            <form className="en-filters" onSubmit={enviar}>
              <label>{t.avi_nombre}<input required value={form.nombre} placeholder={t.avi_nombre_ph} onChange={(e) => setForm({ ...form, nombre: e.target.value })} /></label>
              <label>{t.avi_para_que}<input value={form.para_que} placeholder={t.avi_para_que_ph} onChange={(e) => setForm({ ...form, para_que: e.target.value })} /></label>
              <label>{t.avi_fecha}<input required type="date" value={form.caduca} onChange={(e) => setForm({ ...form, caduca: e.target.value })} /></label>
              <div className="en-botonera"><button type="submit" className="btn primary">{t.avi_guardar}</button></div>
            </form>
          </div>
        </>
      )}
    </>
  );
}
