// Usuarios y registro de actividad (§7.5, mockup 5; estilo de la intranet). Solo
// administradores: el servidor lo comprueba en cada RPC y en la Edge Function.

import { Fragment, useEffect, useState, type FormEvent } from "react";
import { Migas } from "../componentes/Marco";
import {
  actualizarUsuario, adminsActivos, eliminarUsuario, invitar, reenviarInvitacion, restablecerDobleFactor, registro as cargarRegistro, usuarios as cargarUsuarios,
  type EntradaRegistro, type Usuario,
} from "../data/admin";
import { accesoMicrosoft, type Perfil, type Rol } from "../data/sesion";
import * as f from "../formato";
import { t } from "../i18n";
import { aHash } from "../navegacion";
import { Avisos } from "./Avisos";
import { Descargas } from "./Descargas";

const ROLES: Rol[] = ["administrador", "direccion", "coordinacion"];
const ETAPAS = ["infantil", "primaria", "pai", "bachillerato"] as const;

export function Usuarios({ perfil, pestana }: { perfil: Perfil; pestana: "personas" | "descargas" | "avisos" }) {
  const descargas = pestana !== "personas";
  const [lista, setLista] = useState<Usuario[] | null>(null);
  const [nAdmins, setNAdmins] = useState<number | null>(null);
  const [actividad, setActividad] = useState<EntradaRegistro[] | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function recargar() {
    try {
      const [u, r, n] = await Promise.all([cargarUsuarios(), cargarRegistro(100), adminsActivos()]);
      setLista(u);
      setNAdmins(n);
      setActividad(r);
    } catch {
      setError(t.error_datos);
    }
  }
  useEffect(() => { recargar(); }, []);

  /** `fn` puede devolver otro mensaje de éxito (por ejemplo, con un aviso parcial). */
  async function accion(fn: () => Promise<void | string>, ok: string) {
    setAviso(null);
    setError(null);
    try {
      const otro = await fn();
      setAviso(typeof otro === "string" ? otro : ok);
      await recargar();
    } catch (e) {
      setError((e as Error).message || t.error_datos);
    }
  }

  const activos = lista?.filter((u) => u.estado === "activo").length ?? 0;
  const pendientes = lista?.filter((u) => u.estado === "pendiente").length ?? 0;
  const sinAcceso = lista?.filter((u) => u.aviso_90_dias).length ?? 0;
  const admins = lista?.filter((u) => u.rol === "administrador" && u.estado !== "desactivado") ?? [];

  return (
    <div className="page">
      <Migas actual={t.nav_usuarios} />
      <p className="eyebrow">{t.usr_eyebrow}</p>
      <h1>👥 {t.usr_titulo}</h1>
      <p className="lead">{t.usr_lead}</p>
      <nav className="en-acc-pestanas" aria-label={t.usr_pestanas}>
        <a href={aHash({ seccion: "/usuarios" })} aria-current={pestana === "personas" ? "page" : undefined}>{t.usr_pestana_personas}</a>
        <a href={aHash({ seccion: "/usuarios", descargas: true })} aria-current={pestana === "descargas" ? "page" : undefined}>{t.usr_pestana_descargas}</a>
        <a href={aHash({ seccion: "/usuarios", avisos: true })} aria-current={pestana === "avisos" ? "page" : undefined}>{t.usr_pestana_avisos}</a>
      </nav>
      {pestana === "descargas" && <Descargas />}
      {pestana === "avisos" && <Avisos />}
      {!descargas && aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {!descargas && error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {!descargas && !lista && !error && <p className="en-cargando">{t.cargando}</p>}
      {!descargas && lista && (
        <>
          {nAdmins !== null && nAdmins < 2 && <p className="notice en-alerta" role="status">{t.usr_dos_admins(nAdmins)}</p>}
          <div className="en-kpis">
            <div className="card en-kpi hl"><div className="l">{t.usr_k_activos}</div><div className="v">{activos}</div><div className="d">{t.usr_k_activos_d(lista.length)}</div></div>
            <div className="card en-kpi"><div className="l">{t.usr_k_pendientes}</div><div className="v">{pendientes}</div><div className="d">{t.usr_k_pendientes_d}</div></div>
            <div className="card en-kpi"><div className="l">{t.usr_k_90}</div><div className="v">{sinAcceso}</div><div className="d">{t.usr_k_90_d}</div></div>
            <div className="card en-kpi"><div className="l">{t.usr_k_mfa}</div><div className="v">{admins.filter((a) => a.doble_factor).length} <small>{t.usr_de(admins.length)}</small></div><div className="d">{t.usr_k_mfa_d}</div></div>
          </div>

          <div className="en-usr">
            <section>
              <h2 className="section-title">{t.usr_equipo}</h2>
              <p className="sec-lead">{t.usr_equipo_lead}</p>
              <div className="tbl-wrap">
                <table className="doc-table en-tabla-usr">
                  <thead><tr><th>{t.usr_persona}</th><th>{t.usr_rol}</th><th>{t.usr_estado}</th><th>{t.usr_ultimo}</th><th>{t.usr_mfa}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr></thead>
                  <tbody>
                    {lista.map((u) => <FilaUsuario key={u.id} u={u} yo={u.id === perfil.id} accion={accion} />)}
                  </tbody>
                </table>
              </div>
            </section>
            <aside>
              <Invitar accion={accion} />
            </aside>
          </div>

          <h2 className="section-title">{t.usr_registro}</h2>
          <p className="sec-lead">{t.usr_registro_lead}</p>
          <div className="card">
            {actividad && actividad.length === 0 && <p className="en-hint">{t.usr_registro_vacio}</p>}
            <ul className="en-registro">
              {actividad?.map((e, i) => (
                <li key={i}><time dateTime={e.fecha}>{fechaHora(e.fecha)}</time><span>{describir(e)}</span></li>
              ))}
            </ul>
          </div>
        </>
      )}
    </div>
  );
}

function FilaUsuario({ u, yo, accion }: { u: Usuario; yo: boolean; accion: (fn: () => Promise<void | string>, ok: string) => Promise<void> }) {
  const [editando, setEditando] = useState(false);
  const [rol, setRol] = useState<Rol>(u.rol);
  const [etapa, setEtapa] = useState<string | null>(u.etapa);
  const [confirmar, setConfirmar] = useState(false);
  const [eliminando, setEliminando] = useState(false);
  const [restableciendo, setRestableciendo] = useState(false);
  const [correoEscrito, setCorreoEscrito] = useState("");
  const coincide = correoEscrito.trim().toLowerCase() === u.correo.toLowerCase();

  return (
    <Fragment>
    <tr className={u.aviso_90_dias ? "en-aviso-fila" : undefined}>
      <td data-etiqueta={t.usr_persona}><strong>{u.nombre}</strong>{yo && <small> · {t.usr_tu}</small>}<br /><small className="en-hint">{u.correo}</small></td>
      <td data-etiqueta={t.usr_rol}>
        {editando ? (
          <span className="en-edicion">
            <span className="en-select"><select aria-label={t.usr_rol} value={rol} onChange={(e) => { const r = e.target.value as Rol; setRol(r); setEtapa(r === "coordinacion" ? etapa ?? "primaria" : null); }}>
              {ROLES.map((r) => <option key={r} value={r}>{t.roles[r]}</option>)}
            </select></span>
            {rol === "coordinacion" && (
              <span className="en-select"><select aria-label={t.etapa} value={etapa ?? "primaria"} onChange={(e) => setEtapa(e.target.value)}>
                {ETAPAS.map((x) => <option key={x} value={x}>{t.etapas[x]}</option>)}
              </select></span>
            )}
          </span>
        ) : (
          <><span className={`en-rol en-rol-${u.rol}`}>{t.roles[u.rol]}</span>{u.etapa && <small> · {t.etapas[u.etapa as keyof typeof t.etapas]}</small>}</>
        )}
      </td>
      <td data-etiqueta={t.usr_estado}><span className={`en-estado en-estado-${u.estado}`}>{u.aviso_90_dias ? t.usr_sin_acceso_90 : t.usr_estados[u.estado]}</span></td>
      <td data-etiqueta={t.usr_ultimo}>{u.ultimo_acceso ? fechaCorta(u.ultimo_acceso) : <small className="en-hint">{t.usr_invitado(fechaCorta(u.invitado))}</small>}</td>
      <td data-etiqueta={t.usr_mfa}>{u.rol === "administrador" || u.doble_factor ? (u.doble_factor ? t.usr_mfa_si : t.usr_mfa_no) : "·"}</td>
      <td className="en-acciones"><div className="en-acciones-fila">
        {editando ? (
          <>
            <button type="button" className="btn primary" onClick={async () => {
              await accion(() => actualizarUsuario(u.id, rol, rol === "coordinacion" ? etapa : null, u.estado !== "desactivado"), t.usr_ok_cambio);
              setEditando(false);
            }}>{t.usr_guardar}</button>
            <button type="button" className="btn" onClick={() => { setEditando(false); setRol(u.rol); setEtapa(u.etapa); }}>{t.usr_cancelar}</button>
          </>
        ) : confirmar ? (
          <>
            <button type="button" className="btn primary" onClick={async () => {
              await accion(() => actualizarUsuario(u.id, u.rol, u.etapa, u.estado === "desactivado"),
                u.estado === "desactivado" ? t.usr_ok_reactivado : t.usr_ok_desactivado);
              setConfirmar(false);
            }}>{u.estado === "desactivado" ? t.usr_confirmar_reactivar : t.usr_confirmar_desactivar}</button>
            <button type="button" className="btn" onClick={() => setConfirmar(false)}>{t.usr_cancelar}</button>
          </>
        ) : (
          <>
            {!yo && <button type="button" className="btn" onClick={() => setEditando(true)}>{t.usr_editar}</button>}
            {u.estado === "pendiente" && (
              <button type="button" className="btn" onClick={() => accion(() => reenviarInvitacion(u.id), t.usr_ok_reenviada)}>{t.usr_reenviar}</button>
            )}
            {!yo && <button type="button" className="btn" onClick={() => setConfirmar(true)}>{u.estado === "desactivado" ? t.usr_reactivar : t.usr_desactivar}</button>}
            {!yo && u.doble_factor && <button type="button" className="btn" onClick={() => setRestableciendo(true)}>{t.usr_mfa_restablecer}</button>}
            {!yo && <button type="button" className="btn en-btn-peligro" onClick={() => { setEliminando(true); setCorreoEscrito(""); }}>{t.usr_eliminar}</button>}
          </>
        )}
      </div></td>
    </tr>
    {restableciendo && (
      <tr className="en-eliminar-fila">
        <td colSpan={6}>
          <div className="en-eliminar">
            <strong>{t.usr_mfa_restablecer_titulo(u.nombre)}</strong>
            <p>{t.usr_mfa_restablecer_texto(u.rol === "administrador")}</p>
            <div className="en-acciones-fila">
              <button type="button" className="btn primary" onClick={async () => {
                await accion(async () => {
                  const r = await restablecerDobleFactor(u.id);
                  return r.aviso ? t.usr_ok_mfa(u.nombre) : t.usr_ok_mfa_sin_aviso(u.nombre);
                }, t.usr_ok_mfa(u.nombre));
                setRestableciendo(false);
              }}>{t.usr_mfa_restablecer_confirmar}</button>
              <button type="button" className="btn" onClick={() => setRestableciendo(false)}>{t.usr_cancelar}</button>
            </div>
          </div>
        </td>
      </tr>
    )}
    {eliminando && (
      <tr className="en-eliminar-fila">
        <td colSpan={6}>
          <form className="en-eliminar" onSubmit={async (e) => {
            e.preventDefault();
            if (!coincide) return;
            await accion(() => eliminarUsuario(u.id, correoEscrito), t.usr_ok_eliminado(u.nombre));
            setEliminando(false);
          }}>
            <strong>{t.usr_eliminar_titulo(u.nombre)}</strong>
            <p>{t.usr_eliminar_texto}</p>
            <label>{t.usr_eliminar_escribe(u.correo)}
              <input type="email" value={correoEscrito} onChange={(e) => setCorreoEscrito(e.target.value)} autoComplete="off" spellCheck={false} />
            </label>
            <div className="en-acciones-fila">
              <button type="submit" className="btn en-btn-peligro-lleno" disabled={!coincide}>{t.usr_eliminar_confirmar}</button>
              <button type="button" className="btn" onClick={() => setEliminando(false)}>{t.usr_cancelar}</button>
            </div>
          </form>
        </td>
      </tr>
    )}
    </Fragment>
  );
}

function Invitar({ accion }: { accion: (fn: () => Promise<void>, ok: string) => Promise<void> }) {
  const [nombre, setNombre] = useState("");
  const [correo, setCorreo] = useState("");
  const [rol, setRol] = useState<Rol>("direccion");
  const [etapa, setEtapa] = useState("primaria");
  const [enviando, setEnviando] = useState(false);
  // Con el acceso con Microsoft (§7.11), el Colegio no recibe invitación: se le da acceso y entra con Microsoft.
  const [microsoft, setMicrosoft] = useState(false);
  useEffect(() => { accesoMicrosoft().then(setMicrosoft); }, []);

  async function enviar(e: FormEvent) {
    e.preventDefault();
    setEnviando(true);
    await accion(() => invitar(nombre.trim(), correo.trim(), rol, rol === "coordinacion" ? etapa : null),
      microsoft ? t.usr_ok_acceso(correo.trim()) : t.usr_ok_invitado(correo.trim()));
    setEnviando(false);
    setNombre(""); setCorreo("");
  }

  return (
    <form className="card en-form en-invitar" onSubmit={enviar}>
      <p className="eyebrow">{t.usr_nuevo}</p>
      <h3 style={{ margin: 0 }}>{microsoft ? t.usr_dar_acceso : t.usr_invitar}</h3>
      <p className="en-hint" style={{ margin: 0 }}>{microsoft ? t.usr_dar_acceso_lead : t.usr_invitar_lead}</p>
      <label>{t.usr_nombre}<input required value={nombre} onChange={(e) => setNombre(e.target.value)} autoComplete="off" /></label>
      <label>{t.correo}<input type="email" required value={correo} onChange={(e) => setCorreo(e.target.value)} autoComplete="off" /></label>
      <fieldset className="en-roles">
        <legend>{t.usr_rol}</legend>
        {ROLES.map((r) => (
          <label key={r} className={`en-opcion${rol === r ? " on" : ""}`}>
            <input type="radio" name="rol" value={r} checked={rol === r} onChange={() => setRol(r)} />
            <span><strong>{t.roles[r]}</strong><small>{t.roles_d[r]}</small></span>
          </label>
        ))}
      </fieldset>
      {rol === "coordinacion" && (
        <label>{t.etapa}
          <span className="en-select"><select value={etapa} onChange={(e) => setEtapa(e.target.value)}>
            {ETAPAS.map((x) => <option key={x} value={x}>{t.etapas[x]}</option>)}
          </select></span>
        </label>
      )}
      <button className="btn primary" type="submit" disabled={enviando}>{t.usr_enviar}</button>
      <p className="notice en-alerta" style={{ margin: 0 }}>{t.usr_caducidad}</p>
    </form>
  );
}

function fechaCorta(iso: string) {
  return new Date(iso).toLocaleDateString("es-ES", { day: "numeric", month: "short", year: "numeric" });
}
function fechaHora(iso: string) {
  return new Date(iso).toLocaleString("es-ES", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}

function describir(e: EntradaRegistro): string {
  const d = e.detalle as Record<string, string | boolean | null | Record<string, string>>;
  const quien = String(d.nombre ?? "");
  const autor = e.usuario_eliminado ? `${e.usuario} (${t.usr_eliminado_marca})` : e.usuario;
  e = { ...e, usuario: autor };
  switch (e.accion) {
    case "verificacion_tecnica": return d.fase === "alta"
      ? t.reg_verificacion_alta(String(d.script ?? ""), String(d.base ?? ""))
      : t.reg_verificacion_baja(String(d.resultado ?? ""), d.cifras != null ? f.recuento(Number(d.cifras)) : null);
    case "invitacion": return t.reg_invitacion(e.usuario, quien, t.roles[d.rol as Rol] ?? String(d.rol));
    case "alta_directa": return t.reg_alta_directa(e.usuario, quien, t.roles[d.rol as Rol] ?? String(d.rol));
    case "reenvio_invitacion": return t.reg_reenvio(e.usuario, quien);
    case "desactivacion": return t.reg_desactivacion(e.usuario, quien);
    case "reactivacion": return t.reg_reactivacion(e.usuario, quien);
    case "asignacion_docente": return t.reg_asignacion(e.usuario, String(d.curso ?? ""), String(d.asignaciones ?? ""))
      + (Array.isArray(d.grupos_nuevos) ? t.reg_grupos_nuevos((d.grupos_nuevos as unknown as string[]).join(", ")) : "")
      + (Array.isArray(d.asignaturas_nuevas) ? t.reg_asignaturas_nuevas((d.asignaturas_nuevas as unknown as string[]).join(", ")) : "") + (d.motivo ? ` · ${String(d.motivo)}` : "");
    case "grupo_creado": return t.reg_grupo_creado(e.usuario, String(d.curso ?? ""), String(d.grupo ?? ""));
    case "grupo_retirado": return t.reg_grupo_retirado(e.usuario, String(d.curso ?? ""), String(d.grupo ?? ""));
    case "grupos_confirmados": return t.reg_grupos_confirmados(e.usuario, String(d.codigo ?? ""));
    case "asignatura_creada": return t.reg_asignatura(e.usuario, "creado", `${String(d.asignatura ?? "")} en ${String(d.curso ?? "")}`);
    case "asignatura_renombrada": return t.reg_asignatura(e.usuario, d.unida ? "unido" : "renombrado", `${String(d.antes ?? "")} → ${String(d.despues ?? "")} (${String(d.curso ?? "")})`);
    case "asignatura_borrada": return t.reg_asignatura(e.usuario, "borrado", `${String(d.asignatura ?? "")} de ${String(d.curso ?? "")}`);
    case "departamento_creado": return t.reg_departamento(e.usuario, "creado", String(d.departamento ?? ""), String(d.curso ?? ""));
    case "departamento_retirado": return t.reg_departamento(e.usuario, "retirado", String(d.departamento ?? ""), String(d.curso ?? ""));
    case "responsables": return t.reg_responsables(e.usuario, String(d.curso ?? ""), String(d.cambios ?? ""));
    case "profesorado_alta": return t.reg_prf_alta(e.usuario, String(d.nombre ?? ""), String(d.curso ?? ""));
    case "profesorado_edicion": return t.reg_prf_edicion(e.usuario, String(d.nombre ?? ""), String(d.curso ?? ""),
      Object.keys((d.cambios ?? {}) as Record<string, unknown>).map((k) => t.reg_prf_campos[k as keyof typeof t.reg_prf_campos] ?? k));
    case "profesorado_quitado": return t.reg_prf_quitado(e.usuario, String(d.nombre ?? ""), String(d.curso ?? ""), d.persona_borrada === true);
    case "alumnos_por_grupo": return t.reg_alumnos(e.usuario, String(d.curso ?? ""), String(d.grupos ?? ""));
    case "eliminacion": return t.reg_eliminacion(e.usuario, quien, String(d.correo ?? ""));
    case "restablecer_doble_factor": return t.reg_mfa_restablecido(e.usuario, quien, Number(d.sesiones_cerradas ?? 0));
    case "aviso_doble_factor": return t.reg_mfa_aviso(quien, d.enviado === true);
    case "cambio_rol": {
      const despues = d.despues as Record<string, string>;
      return t.reg_cambio_rol(e.usuario, quien, t.roles[despues.rol as Rol] ?? despues.rol);
    }
    case "informe_profesor": return (d.lote ? t.reg_informe_lote(e.usuario) : t.reg_informe_profesor(e.usuario))
      + (d.version === "completa" ? ` · ${t.version_completa_corta}` : d.version === "docente" ? ` · ${t.version_docente_corta}` : "");
    case "envio_informes": return t.reg_envio(e.usuario, Number(d.enlaces ?? 0), d.prueba ? String(d.correo_prueba ?? "") : null);
    case "apertura_enlace": return t.reg_apertura(String(d.nombre ?? ""), !!d.prueba);
    case "anular_enlace": return t.reg_anular(e.usuario);
    case "alerta_enlaces": return t.reg_alerta_enlaces(Number(d.intentos ?? 0));
    case "abiertas_consulta": {
      const f = (d.filtro ?? {}) as Record<string, unknown>;
      return t.reg_abiertas(e.usuario, t.panel_colectivo[f.colectivo as "alumnos"] ?? String(f.colectivo ?? ""),
        t.abi_preguntas[f.pregunta as keyof typeof t.abi_preguntas] ?? String(f.pregunta ?? ""), Number(d.n ?? 0),
        Object.entries(f).filter(([k]) => !["colectivo", "pregunta"].includes(k)).map(([k, v]) =>
          k === "docente" ? (v ? t.per_docentes : t.per_no_docentes)
          : k === "antiguedad" ? (v === "primer_ano" ? t.per_primer_ano : t.per_mas_de_un_ano)
          : k === "etapa" ? t.etapas[v as keyof typeof t.etapas] ?? String(v)
          : `${k}: ${v}`).join(", "));
    }
    case "informe_responsable": {
      const version = d.version === "completa" ? ` · ${t.version_completa_corta}` : d.version === "jefatura" ? ` · ${t.version_jefatura_corta}`
        : d.version === "tutor" ? ` · ${t.version_tutor_corta}` : d.version === "responsable" ? ` · ${t.version_responsable_corta}` : "";
      if (d.tipo === "tutoria") return t.reg_informe_tutoria(e.usuario, String(d.ambito ?? "")) + version;
      if (d.tipo === "servicio") return t.reg_informe_servicio(e.usuario, String(d.ambito ?? "")) + version;
      return t.reg_informe_responsable(e.usuario, String(d.ambito ?? d.tipo ?? "")) + version;
    }
    case "responsable_servicio": return t.reg_responsable_servicio(e.usuario, String(d.nombre ?? ""), String(d.servicio ?? ""));
    case "responsable_servicio_quitar": return t.reg_responsable_servicio_quitar(e.usuario, String(d.nombre ?? ""), String(d.servicio ?? ""));
    case "exportacion": {
      const filtros = Object.entries((d.filtros ?? {}) as Record<string, string>).map(([k, v]) => `${k}: ${v}`).join(" · ");
      return t.reg_exportacion(e.usuario, t.exp_vistas[String(d.vista)] ?? String(d.vista), String(d.formato).toUpperCase(), filtros);
    }
    case "abierta_creada": case "abierta_editada": case "abierta_borrada": case "abierta_activada": case "abierta_desactivada":
      return t.reg_abierta(e.usuario, t.reg_abierta_que[e.accion], String(d.pregunta ?? ""));
    case "clave_caducidad": return t.reg_clave(e.usuario, String(d.nombre ?? ""), String(d.caduca ?? ""));
    case "clave_caducidad_borrada": return t.reg_clave_borrada(e.usuario, String(d.nombre ?? ""));
    case "textos_encuesta": return t.reg_textos_encuesta(e.usuario, String(d.codigo ?? ""));
    case "textos_comunes": return t.reg_textos_comunes(e.usuario, t.reg_textos_comunes_que[String(d.clave)] ?? String(d.clave));
    case "plazos_conservacion": {
      const despues = d.despues as unknown as { respuestas_cursos: number; descargas_anos: number };
      return t.reg_plazos(e.usuario, despues.respuestas_cursos, despues.descargas_anos);
    }
    case "borrado_plazo": return d.curso ? t.reg_borrado_curso(String(d.curso), Number(d.respuestas), Number(d.abiertas)) : t.reg_borrado_descargas(Number(d.descargas));
    case "avisos_administracion": return d.enviado ? t.reg_avisos_ok(Number(d.avisos)) : t.reg_avisos_fallo(Number(d.avisos), String(d.error ?? ""));
    default: return `${e.usuario}: ${e.accion}`;
  }
}
