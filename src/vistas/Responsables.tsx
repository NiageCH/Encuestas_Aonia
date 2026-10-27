// Responsables del curso (Fase 2): jefes de departamento y Equipo de Individuación, de los que salen los informes de
// responsables. Al duplicar a un curso nuevo se copian los del anterior; aquí se cambian con vista previa y registro.
// Solo administración; el servidor lo comprueba todo y lo bloquea con encuestas del curso publicadas o cerradas.

import { useEffect, useState } from "react";
import { Migas } from "../componentes/Marco";
import {
  aplicarResponsables, estadoResponsables, previaResponsables,
  type EntradaResponsable, type EstadoResponsables, type FilaResponsable, type PreviaResponsables,
} from "../data/responsables";
import { aHash } from "../navegacion";
import { t } from "../i18n";

const OTRA = "__otra__";
interface Eleccion { correo: string; nombre: string; apellidos: string; otra: boolean }
const clave = (f: { tipo: string; ambito: string }) => `${f.tipo}|${f.ambito}`;

export function Responsables({ curso }: { curso: string }) {
  const [estado, setEstado] = useState<EstadoResponsables | null>(null);
  const [elegido, setElegido] = useState<Record<string, Eleccion>>({});
  const [previa, setPrevia] = useState<PreviaResponsables | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [ocupado, setOcupado] = useState(false);

  const cargar = () => estadoResponsables(curso).then((e) => {
    setEstado(e);
    setElegido(Object.fromEntries(e.filas.map((f) => {
      const p = f.personas[0];
      return [clave(f), { correo: p?.correo ?? "", nombre: p?.nombre ?? "", apellidos: p?.apellidos ?? "", otra: false }];
    })));
    setPrevia(null);
  }).catch((e) => setError((e as Error).message || t.error_datos));
  useEffect(() => { setEstado(null); cargar(); }, [curso]);

  const entrada = (): EntradaResponsable[] => (estado?.filas ?? []).map((f) => {
    const e = elegido[clave(f)];
    return { tipo: f.tipo, ambito: f.ambito, correo: e?.correo.trim().toLowerCase() ?? "", ...(e?.otra ? { nombre: e.nombre.trim(), apellidos: e.apellidos.trim() } : {}) };
  });
  const cambiar = (f: FilaResponsable, e: Partial<Eleccion>) => { setElegido({ ...elegido, [clave(f)]: { ...elegido[clave(f)], ...e } }); setPrevia(null); };

  async function revisar() {
    setError(null); setAviso(null); setOcupado(true);
    try { setPrevia(await previaResponsables(curso, entrada())); } catch (e) { setError((e as Error).message || t.error_datos); } finally { setOcupado(false); }
  }
  async function aplicar() {
    setError(null); setOcupado(true);
    try {
      const r = await aplicarResponsables(curso, entrada());
      setAviso(t.rsp_aplicado(r.cambios.length)); await cargar();
    } catch (e) { setError((e as Error).message || t.error_datos); } finally { setOcupado(false); }
  }

  if (!estado) {
    return <div className="page"><Migas actual={t.nav_encuestas} />{error ? <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p> : <p className="en-cargando">{t.cargando}</p>}</div>;
  }
  const bloqueado = !!estado.bloqueo;
  const nombreAmbito = (f: { tipo: string; ambito: string }) => (f.tipo === "jefe_equipo" ? t.eq_tramos[f.ambito] ?? f.ambito : f.ambito);

  const tabla = (tipo: FilaResponsable["tipo"], titulo: string, col: string) => (
    <section className="card en-asg-paso">
      <h2 className="section-title" style={{ marginTop: 0 }}>{titulo}</h2>
      <div className="tbl-wrap"><table className="doc-table en-rsp-tabla">
        <thead><tr><th>{col}</th><th>{t.rsp_col_persona}</th></tr></thead>
        <tbody>{estado.filas.filter((f) => f.tipo === tipo).map((f) => {
          const e = elegido[clave(f)] ?? { correo: "", nombre: "", apellidos: "", otra: false };
          const conocida = estado.personas.some((p) => p.correo === e.correo);
          return (
            <tr key={clave(f)}>
              <td><strong>{nombreAmbito(f)}</strong></td>
              <td>
                <span className="en-select"><select aria-label={t.rsp_persona_de(nombreAmbito(f))} disabled={bloqueado}
                  value={e.otra || (e.correo && !conocida) ? OTRA : e.correo}
                  onChange={(ev) => cambiar(f, ev.target.value === OTRA ? { otra: true, correo: "", nombre: "", apellidos: "" } : { otra: false, correo: ev.target.value })}>
                  <option value="">{t.rsp_sin}</option>
                  {estado.personas.map((p) => <option key={p.correo} value={p.correo}>{p.apellidos}, {p.nombre}</option>)}
                  <option value={OTRA}>{t.rsp_otra}</option>
                </select></span>
                {e.otra && (
                  <div className="en-rsp-otra">
                    <input placeholder={t.rsp_nombre} value={e.nombre} onChange={(ev) => cambiar(f, { nombre: ev.target.value })} aria-label={t.rsp_nombre} />
                    <input placeholder={t.rsp_apellidos} value={e.apellidos} onChange={(ev) => cambiar(f, { apellidos: ev.target.value })} aria-label={t.rsp_apellidos} />
                    <input placeholder={t.rsp_correo} type="email" value={e.correo} onChange={(ev) => cambiar(f, { correo: ev.target.value })} aria-label={t.rsp_correo} />
                  </div>
                )}
              </td>
            </tr>
          );
        })}</tbody>
      </table></div>
    </section>
  );

  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow"><a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a> · {t.enc_curso(curso)} · <a href={aHash({ seccion: "/asignacion", curso })}>{t.asg_titulo}</a></p>
      <h1>🧭 {t.rsp_titulo}</h1>
      <p className="lead">{t.rsp_lead}</p>
      {estado.ultima && <p className="en-hint">{t.rsp_ultima(new Date(estado.ultima.fecha).toLocaleDateString("es-ES", { day: "numeric", month: "short" }), estado.ultima.usuario)}</p>}
      {bloqueado && <p className="notice en-alerta en-alerta-neg">{estado.bloqueo!.replace("la asignación ya no se cambia", "los responsables ya no se cambian")}.</p>}
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}

      {tabla("jefe_departamento", t.rsp_jefes, t.asg_col_departamento)}
      {tabla("jefe_equipo", t.rsp_equipo, t.rsp_col_tramo)}

      {!bloqueado && (
        <div className="en-botonera" style={{ marginTop: "1rem" }}>
          <button type="button" className="btn primary" onClick={revisar} disabled={ocupado}>{t.rsp_revisar}</button>
          <small className="en-hint" style={{ margin: 0 }}>{t.rsp_revisar_d}</small>
        </div>
      )}

      {previa && (
        <section className="card en-asg-previa">
          <h2 className="section-title" style={{ marginTop: 0 }}>{t.rsp_previa}</h2>
          {previa.errores.length > 0
            ? <div className="en-problemas"><strong>{t.rsp_errores}</strong><ul>{previa.errores.map((e) => <li key={e}>{e}</li>)}</ul></div>
            : previa.cambios.length === 0
              ? <p className="notice en-alerta">{t.rsp_sin_cambios}</p>
              : <ul className="en-asg-lista">{previa.cambios.map((c) => (
                  <li key={clave(c)}><b>{nombreAmbito(c)}</b>: {c.antes ?? t.rsp_nadie} → {c.despues ?? t.rsp_nadie}</li>
                ))}</ul>}
          {previa.personas_nuevas.length > 0 && <p className="en-hint">{t.rsp_nuevas(previa.personas_nuevas.map((p) => `${p.nombre} ${p.apellidos} (${p.correo})`).join(", "))}</p>}
          {previa.sin_responsable.length > 0 && <p className="notice en-alerta">{t.rsp_vacantes(previa.sin_responsable.map(nombreAmbito).join(", "))}</p>}
          <div className="en-botonera en-asg-aplicar">
            <button type="button" className="btn primary" disabled={!previa.puede_aplicar || previa.cambios.length === 0 || ocupado} onClick={aplicar}>{t.asg_aplicar}</button>
            <button type="button" className="btn" onClick={() => setPrevia(null)}>{t.enc_cancelar}</button>
            <small className="en-hint" style={{ margin: 0 }}>{t.rsp_aplicar_d}</small>
          </div>
        </section>
      )}
    </div>
  );
}
