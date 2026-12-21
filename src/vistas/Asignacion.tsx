// Asignación docente de un curso (Fase 2): plantilla, subida con vista previa, aplicar y alumnos por grupo.
// Solo administradores; el servidor lo comprueba todo (permisos, errores, bloqueo con encuestas publicadas o cerradas).

import { useEffect, useMemo, useState } from "react";
import { Migas } from "../componentes/Marco";
import { ErrorFormato, nombrePropuesto, type EntradaAsignacion } from "../asignacionExcel";
import { avisosGrupos } from "../coberturaGrupos";
import {
  aplicarAsignacion, borrarAsignatura, crearAsignatura, crearDepartamento, crearGrupo, descargarPlantilla, estadoAsignacion, guardarAlumnos, leerFichero,
  previaAsignacion, renombrarAsignatura, retirarDepartamento, retirarGrupo,
  type EstadoAsignacion, type Previa,
} from "../data/asignacion";
import { aHash } from "../navegacion";
import { t } from "../i18n";

const NO_SE_PREGUNTA = "__no__";
const NUEVA = "__nueva__";

// Alumnos que conviene revisar: 0, o menos de la mitad que antes (por ejemplo, un listado sacado a final de curso).
const sospechoso = (a: { antes: number | null; despues: number }) => a.despues === 0 || (a.antes !== null && a.despues < a.antes / 2);
const clave = (cuestionario: string, materia: string) => `${cuestionario}|${materia}`;

export function Asignacion({ curso }: { curso: string }) {
  const [estado, setEstado] = useState<EstadoAsignacion | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [entrada, setEntrada] = useState<EntradaAsignacion | null>(null);
  const [fichero, setFichero] = useState("");
  const [previa, setPrevia] = useState<Previa | null>(null);
  const [comprobando, setComprobando] = useState(false);
  const [aplicando, setAplicando] = useState(false);
  const [materias, setMaterias] = useState<Record<string, string>>({});
  const [deps, setDeps] = useState<Record<string, string>>({});
  const [nuevas, setNuevas] = useState<Record<string, string>>({});   // nombre de la asignatura nueva, por encuesta y materia
  // Materias sin decidir vistas en esta subida: siguen en la tabla aunque ya estén decididas, para poder cambiarlas.
  const [filasMaterias, setFilasMaterias] = useState<Previa["materias_sin_decidir"]>([]);

  const recargar = () => estadoAsignacion(curso).then(setEstado).catch((e) => setError((e as Error).message || t.error_datos));
  useEffect(() => { setEstado(null); recargar(); }, [curso]);

  // Entrada completa: lo leído del fichero más lo decidido en la vista previa.
  const completa = useMemo<EntradaAsignacion | null>(() => entrada && {
    ...entrada,
    departamentos: Object.fromEntries(Object.entries(deps).filter(([, d]) => d)),
    correspondencias: Object.entries(materias).filter(([k, a]) => a && (a !== NUEVA || (nuevas[k] ?? "").trim())).map(([k, a]) => {
      const [cuestionario, materia] = k.split("|");
      if (a === NUEVA) return { cuestionario, materia, asignatura: nuevas[k].trim(), nueva: true };
      return { cuestionario, materia, asignatura: a === NO_SE_PREGUNTA ? null : a };
    }),
  }, [entrada, materias, deps, nuevas]);

  useEffect(() => {
    if (!completa) { setPrevia(null); return; }
    let vigente = true;
    setComprobando(true);
    previaAsignacion(curso, completa)
      .then((p) => {
        if (!vigente) return;
        setPrevia(p);
        setFilasMaterias((antes) => [...antes, ...p.materias_sin_decidir.filter((m) => !antes.some((x) => x.cuestionario === m.cuestionario && x.materia === m.materia))]);
      })
      .catch((e) => vigente && setError((e as Error).message || t.error_datos))
      .finally(() => vigente && setComprobando(false));
    return () => { vigente = false; };
  }, [completa, curso]);

  async function subir(f: File | undefined) {
    setError(null); setAviso(null); setPrevia(null); setMaterias({}); setDeps({}); setNuevas({}); setFilasMaterias([]);
    if (!f) return;
    try {
      setFichero(f.name);
      setEntrada(await leerFichero(f));
    } catch (e) {
      setEntrada(null);
      setError(e instanceof ErrorFormato ? e.message : t.asg_no_se_lee);
    }
  }

  async function aplicar() {
    if (!completa) return;
    setAplicando(true); setError(null);
    try {
      const r = await aplicarAsignacion(curso, completa);
      setAviso(t.asg_aplicada(r.resumen.asignaciones, r.resumen.docentes));
      setEntrada(null); setPrevia(null); setFichero("");
      await recargar();
    } catch (e) {
      setError((e as Error).message || t.error_datos);
    } finally {
      setAplicando(false);
    }
  }

  if (!estado) {
    return <div className="page"><Migas actual={t.nav_encuestas} />{error ? <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p> : <p className="en-cargando">{t.cargando}</p>}</div>;
  }
  const sinAsignacion = estado.grupos.filter((g) => g.asignaciones === 0).length;
  // Avisos de grupos solo mientras se prepara el curso (con encuestas en borrador).
  const avisos = estado.borradores > 0 ? avisosGrupos(estado.cobertura) : null;
  const hayAvisos = !!avisos && avisos.dos.length + avisos.ninguna.length > 0;
  const operar = async (fn: () => Promise<string>) => {
    setError(null); setAviso(null);
    try { setAviso(await fn()); await recargar(); return true; }
    catch (e) { setError((e as Error).message || t.error_datos); return false; }
  };

  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow"><a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a> · {t.enc_curso(curso)} · <a href={aHash({ seccion: "/docentes", curso })}>{t.prf_titulo}</a> · <a href={aHash({ seccion: "/responsables", curso })}>{t.rsp_titulo}</a></p>
      <h1>🧑‍🏫 {t.asg_titulo}</h1>
      <p className="lead">{t.asg_lead}</p>

      <div className="en-kpis">
        <div className="card en-kpi"><div className="l">{t.asg_k_asignaciones}</div><div className="v">{estado.asignaciones}</div><div className="d">{t.asg_k_asignaciones_d}</div></div>
        <div className="card en-kpi"><div className="l">{t.asg_k_docentes}</div><div className="v">{estado.docentes}</div><div className="d">{t.asg_k_docentes_d}</div></div>
        <div className="card en-kpi"><div className="l">{t.asg_k_sin}</div><div className="v">{sinAsignacion} <small>/ {estado.grupos.length}</small></div><div className="d">{t.asg_k_sin_d}</div></div>
        <div className="card en-kpi"><div className="l">{t.asg_k_ultima}</div>
          <div className="v en-kpi-texto">{estado.ultima ? new Date(estado.ultima.fecha).toLocaleDateString("es-ES", { day: "numeric", month: "short" }) : "·"}</div>
          <div className="d">{estado.ultima ? t.asg_k_ultima_d(estado.ultima.usuario, String(estado.ultima.detalle.formato ?? "")) : t.asg_k_ultima_nunca}</div></div>
      </div>

      {estado.bloqueo && <p className="notice en-alerta en-alerta-neg">{estado.bloqueo}. {t.asg_bloqueo_niage}</p>}
      {hayAvisos && (
        <p className="notice en-alerta">{t.asg_avisos_grupos}{" "}
          <button type="button" className="en-enlace" onClick={() => document.getElementById("en-grupos-curso")?.scrollIntoView({ behavior: "smooth" })}>{t.asg_ver_grupos}</button></p>
      )}
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}

      <section className="card en-asg-paso">
        <h2 className="section-title" style={{ marginTop: 0 }}>{t.asg_paso1}</h2>
        <p className="en-hint">{t.asg_paso1_lead}</p>
        <div className="en-botonera">
          <button type="button" className="btn" onClick={() => descargarPlantilla(estado).catch(() => setError(t.asg_no_plantilla))}>⬇️ {t.asg_plantilla}</button>
        </div>
        <p className="en-hint" style={{ marginTop: ".6rem" }}>{t.asg_alexia_nota}</p>
      </section>

      <section className="card en-asg-paso">
        <h2 className="section-title" style={{ marginTop: 0 }}>{t.asg_paso2}</h2>
        <p className="en-hint">{t.asg_paso2_lead}</p>
        <label className="en-subir">
          <span className="btn primary">📄 {t.asg_elegir}</span>
          <input type="file" accept=".xlsx" onChange={(e) => { subir(e.target.files?.[0]); e.target.value = ""; }} />
          {fichero && <span className="en-hint" style={{ margin: 0 }}>{fichero}{entrada ? ` · ${entrada.formato === "alexia" ? t.asg_formato_alexia : t.asg_formato_plantilla}` : ""}</span>}
        </label>
      </section>

      {comprobando && !previa && <p className="en-cargando">{t.asg_comprobando}</p>}
      {previa && (
        <VistaPreviaAsignacion previa={previa} estado={estado} materias={materias} setMaterias={setMaterias} nuevas={nuevas} setNuevas={setNuevas} filasMaterias={filasMaterias}
                               deps={deps} setDeps={setDeps} comprobando={comprobando} aplicando={aplicando} aplicar={aplicar}
                               cancelar={() => { setEntrada(null); setFichero(""); }} />
      )}

      <GruposCurso estado={estado} conCobertura={estado.borradores > 0}
        crear={(g, a) => operar(async () => t.asg_grupo_creado((await crearGrupo(curso, g, a)).grupo))}
        retirar={(g) => operar(async () => { const r = await retirarGrupo(curso, g); return t.asg_grupo_retirado(r.grupo, r.encuestas); })} />

      <AsignaturasCurso estado={estado}
        crear={(n) => operar(async () => t.asg_asignatura_creada((await crearAsignatura(curso, n)).asignatura))}
        renombrar={(n, nuevo) => operar(async () => { const r = await renombrarAsignatura(curso, n, nuevo); return r.unida ? t.asg_asignatura_unida(n, r.asignatura) : t.asg_asignatura_renombrada(n, r.asignatura); })}
        borrar={(n) => operar(async () => { const r = await borrarAsignatura(curso, n); return t.asg_asignatura_borrada(r.asignatura, r.asignaciones); })} />

      <DepartamentosCurso estado={estado}
        crear={(n, oficial) => operar(async () => t.asg_departamento_creado((await crearDepartamento(curso, n, oficial)).departamento))}
        retirar={(n) => operar(async () => t.asg_departamento_retirado((await retirarDepartamento(curso, n)).departamento))} />

      <AlumnosPorGrupo estado={estado} alGuardar={async (lista) => {
        setError(null); setAviso(null);
        try { const n = await guardarAlumnos(curso, lista); setAviso(t.asg_alumnos_guardados(n)); await recargar(); }
        catch (e) { setError((e as Error).message || t.error_datos); }
      }} />
    </div>
  );
}

function VistaPreviaAsignacion({ previa: p, estado, materias, setMaterias, nuevas, setNuevas, filasMaterias, deps, setDeps, comprobando, aplicando, aplicar, cancelar }: {
  previa: Previa; estado: EstadoAsignacion; materias: Record<string, string>; setMaterias: (m: Record<string, string>) => void;
  nuevas: Record<string, string>; setNuevas: (m: Record<string, string>) => void; filasMaterias: Previa["materias_sin_decidir"];
  deps: Record<string, string>; setDeps: (d: Record<string, string>) => void; comprobando: boolean; aplicando: boolean;
  aplicar: () => void; cancelar: () => void;
}) {
  const bloquean = p.errores.length + p.materias_sin_decidir.length + p.sin_departamento.length;
  const noDecididas = filasMaterias.filter((m) => !materias[clave(m.cuestionario, m.materia)]);
  return (
    <section className="card en-asg-previa" aria-busy={comprobando}>
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.asg_previa}</h2>
      <p className="en-hint">{t.asg_previa_lead}</p>
      <div className="en-asg-resumen">
        <span><b>{p.resumen.filas}</b> {t.asg_r_filas}</span>
        <span><b>{p.resumen.asignaciones}</b> {t.asg_r_asignaciones(p.resumen.antes)}</span>
        <span><b>{p.resumen.docentes}</b> {t.asg_r_docentes}</span>
        <span><b>{p.resumen.grupos}</b> {t.asg_r_grupos}</span>
        {p.formato === "alexia" && p.resumen.filas_sin_encuesta > 0 && <span><b>{p.resumen.filas_sin_encuesta}</b> {t.asg_r_sin_encuesta}</span>}
      </div>

      {bloquean > 0
        ? <p className="notice en-alerta en-alerta-neg">{t.asg_bloquean(p.errores.length, p.materias_sin_decidir.length, p.sin_departamento.length)}</p>
        : <p className="notice en-alerta en-alerta-pos">{t.asg_sin_errores}</p>}

      {p.errores.length > 0 && (
        <Apartado titulo={t.asg_errores(p.errores.length)} tipo="neg" abierto>
          <div className="tbl-wrap"><table className="doc-table">
            <thead><tr><th>{t.asg_col_fila}</th><th>{t.asg_col_motivo}</th></tr></thead>
            <tbody>{p.errores.map((e, i) => <tr key={i}><td className="n">{e.fila ?? "·"}</td><td>{e.motivo}</td></tr>)}</tbody>
          </table></div>
        </Apartado>
      )}

      {filasMaterias.length > 0 && (
        <Apartado titulo={t.asg_materias(p.materias_sin_decidir.length, filasMaterias.length)} tipo={p.materias_sin_decidir.length ? "neg" : undefined} abierto>
          <p className="en-hint">{t.asg_materias_lead}</p>
          <div className="tbl-wrap"><table className="doc-table">
            <thead><tr><th>{t.asg_col_encuesta}</th><th>{t.asg_col_materia}</th><th>{t.asg_col_filas}</th><th>{t.asg_col_va_a}</th></tr></thead>
            <tbody>{filasMaterias.map((m) => {
              const k = clave(m.cuestionario, m.materia);
              return (
                <tr key={k}><td>{m.cuestionario}</td><td>{m.materia}</td><td className="n">{m.filas}</td>
                  <td><span className="en-select"><select aria-label={t.asg_col_va_a} value={materias[k] ?? ""} onChange={(e) => {
                      if (e.target.value === NUEVA && !nuevas[k]) setNuevas({ ...nuevas, [k]: nombrePropuesto(m.materia) });
                      setMaterias({ ...materias, [k]: e.target.value });
                    }}>
                    <option value="">{t.asg_elegir_opcion}</option>
                    <option value={NO_SE_PREGUNTA}>{t.asg_no_se_pregunta}</option>
                    <option value={NUEVA}>＋ {t.asg_asignatura_nueva}</option>
                    {estado.asignaturas.map((a) => <option key={a} value={a}>{a}</option>)}
                  </select></span>
                  {materias[k] === NUEVA && <NombreNueva valor={nuevas[k] ?? ""} alCambiar={(v) => setNuevas({ ...nuevas, [k]: v })} />}</td></tr>
              );
            })}</tbody>
          </table></div>
          {noDecididas.length > 0 && (
            <button type="button" className="btn" onClick={() => setMaterias({ ...materias, ...Object.fromEntries(noDecididas.map((m) => [clave(m.cuestionario, m.materia), NO_SE_PREGUNTA])) })}>
              {t.asg_resto_no_se_pregunta(noDecididas.length)}
            </button>
          )}
        </Apartado>
      )}

      {p.sin_departamento.length > 0 && (
        <Apartado titulo={t.asg_sin_dep(p.sin_departamento.length)} tipo="neg" abierto>
          <div className="tbl-wrap"><table className="doc-table">
            <thead><tr><th>{t.asg_col_docente}</th><th>{t.asg_col_departamento}</th></tr></thead>
            <tbody>{p.sin_departamento.map((d) => (
              <tr key={d.correo}><td><strong>{d.apellidos}, {d.nombre}</strong><br /><small className="en-hint">{d.correo}</small></td>
                <td><span className="en-select"><select aria-label={t.asg_col_departamento} value={deps[d.correo] ?? ""} onChange={(e) => setDeps({ ...deps, [d.correo]: e.target.value })}>
                  <option value="">{t.asg_elegir_opcion}</option>
                  {estado.departamentos.map((x) => <option key={x} value={x}>{x}</option>)}
                </select></span></td></tr>
            ))}</tbody>
          </table></div>
        </Apartado>
      )}

      {p.asignaturas_nuevas.length > 0 && (
        <Apartado titulo={t.asg_asignaturas_nuevas(p.asignaturas_nuevas.length)} abierto>
          <p className="en-hint">{t.asg_asignaturas_nuevas_lead}</p>
          <ul className="en-asg-lista">{p.asignaturas_nuevas.map((a) => (
            <li key={a.asignatura}><b>{a.asignatura}</b> · {t.asg_en_encuestas(a.encuestas)} · {t.asg_n_asignaciones(a.asignaciones)}</li>
          ))}</ul>
        </Apartado>
      )}

      {p.grupos_nuevos.length > 0 && (
        <Apartado titulo={t.asg_grupos_nuevos(p.grupos_nuevos.length)} abierto={p.grupos_nuevos.length <= 8}>
          <p className="en-hint">{t.asg_grupos_nuevos_lead}</p>
          <ul className="en-asg-lista">{p.grupos_nuevos.map((g) => (
            <li key={g.grupo}><b>{g.grupo}</b> · {t.etapas[g.etapa as keyof typeof t.etapas] ?? g.etapa} · {t.asg_grupo_nuevo_d(g.alumnos, g.asignaciones)} · {t.asg_en_encuestas(g.encuestas)}{g.encuestas.length === 0 ? " ⚠" : ""}</li>
          ))}</ul>
        </Apartado>
      )}

      <Apartado titulo={t.asg_nuevos(p.docentes_nuevos.length)} vacio={p.docentes_nuevos.length === 0}>
        <ListaDocentes lista={p.docentes_nuevos.map((d) => ({ ...d, extra: d.departamento ?? t.asg_sin_departamento_corto }))} />
      </Apartado>
      <Apartado titulo={t.asg_cambian(p.docentes_cambian.length)} vacio={p.docentes_cambian.length === 0}>
        <ListaDocentes lista={p.docentes_cambian.map((d) => ({ ...d, extra: [
          d.nombre_antes && t.asg_cambio_nombre(d.nombre_antes),
          d.departamento_antes && t.asg_cambio_dep(d.departamento_antes, d.departamento ?? ""),
          d.situacion_antes && t.asg_cambio_situacion(d.situacion_antes, d.situacion ?? ""),
        ].filter(Boolean).join(" · ") }))} />
      </Apartado>
      <Apartado titulo={t.asg_sin_clases(p.docentes_sin_clases.length)} vacio={p.docentes_sin_clases.length === 0}>
        <ListaDocentes lista={p.docentes_sin_clases.map((d) => ({ ...d, extra: t.asg_sin_clases_d }))} />
      </Apartado>
      <Apartado titulo={t.asg_sin_docente(p.sin_docente.length)} vacio={p.sin_docente.length === 0}>
        <ul className="en-asg-lista">{p.sin_docente.map((s, i) => <li key={i}><b>{s.grupo}</b> · {s.asignatura ?? t.asg_ninguna_asignatura}</li>)}</ul>
      </Apartado>
      <Apartado titulo={t.asg_codocencias(p.codocencias.length)} vacio={p.codocencias.length === 0} info>
        <ul className="en-asg-lista">{p.codocencias.map((c, i) => <li key={i}><b>{c.grupo}</b> · {c.asignatura} · {t.asg_n_docentes(c.docentes)}</li>)}</ul>
      </Apartado>
      {p.formato === "alexia" && (
        <Apartado titulo={t.asg_no_se_preguntan(p.materias_no_se_pregunta.length)} vacio={p.materias_no_se_pregunta.length === 0} info>
          <ul className="en-asg-lista">{p.materias_no_se_pregunta.map((m, i) => <li key={i}>{m.cuestionario} · {m.materia} <small className="en-hint">({t.asg_n_filas(m.filas)})</small></li>)}</ul>
        </Apartado>
      )}
      {p.alumnos.some(sospechoso) && (
        <p className="notice en-alerta">{t.asg_alumnos_raros(p.alumnos.filter(sospechoso).map((a) => `${a.grupo} (${a.despues})`).join(", "))}</p>
      )}
      <Apartado titulo={t.asg_alumnos_cambian(p.alumnos.length)} vacio={p.alumnos.length === 0}>
        <ul className="en-asg-lista">{p.alumnos.map((a) => <li key={a.grupo}><b>{a.grupo}</b> · {a.antes ?? "·"} → {a.despues} {t.asg_alumnos} · {t.asg_tope(a.tope)}{sospechoso(a) ? " ⚠" : ""}</li>)}</ul>
      </Apartado>

      <div className="en-botonera en-asg-aplicar">
        <button type="button" className="btn primary" disabled={!p.puede_aplicar || !!p.bloqueo || comprobando || aplicando} onClick={aplicar}>
          {aplicando ? t.asg_aplicando : t.asg_aplicar}
        </button>
        <button type="button" className="btn" onClick={cancelar}>{t.enc_cancelar}</button>
        <small className="en-hint" style={{ margin: 0 }}>{p.bloqueo ? t.asg_bloqueada_corta : p.puede_aplicar ? t.asg_aplicar_d : t.asg_aplicar_no}</small>
      </div>
    </section>
  );
}

function Apartado({ titulo, children, tipo, abierto, vacio, info }: {
  titulo: string; children: React.ReactNode; tipo?: "neg"; abierto?: boolean; vacio?: boolean; info?: boolean;
}) {
  if (vacio) return <p className="en-asg-vacio">✓ {titulo}</p>;
  return (
    <details className={`en-asg-apartado${tipo === "neg" ? " neg" : ""}${info ? " info" : ""}`} open={abierto}>
      <summary>{titulo}</summary>
      <div>{children}</div>
    </details>
  );
}

function ListaDocentes({ lista }: { lista: { correo: string; nombre: string; apellidos: string; extra?: string }[] }) {
  return (
    <ul className="en-asg-lista">
      {lista.map((d) => <li key={d.correo}><b>{d.apellidos}{d.apellidos && d.nombre ? ", " : ""}{d.nombre}</b> <small className="en-hint">{d.correo}</small>{d.extra ? <> · {d.extra}</> : null}</li>)}
    </ul>
  );
}

/** Grupos del curso: en qué encuestas de satisfacción entra cada uno (mientras se prepara el curso), crear y retirar. */
function GruposCurso({ estado, conCobertura, crear, retirar }: {
  estado: EstadoAsignacion; conCobertura: boolean; crear: (grupo: string, alumnos: number | null) => Promise<boolean>; retirar: (grupo: string) => Promise<boolean>;
}) {
  const [nombre, setNombre] = useState("");
  const [alumnos, setAlumnos] = useState("");
  const [retirando, setRetirando] = useState<string | null>(null);
  const bloqueado = !!estado.bloqueo;
  const encuestas = (g: string) => estado.cobertura.find((x) => x.grupo === g)?.encuestas ?? null;
  const faltan = conCobertura ? estado.cobertura.filter((x) => !x.existe) : [];
  const alumnosValido = alumnos === "" || /^\d{1,3}$/.test(alumnos);
  return (
    <section className="card en-asg-paso" id="en-grupos-curso">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.asg_grupos_titulo}</h2>
      <p className="en-hint">{t.asg_grupos_lead}</p>
      {bloqueado && <p className="notice en-alerta">{t.asg_grupos_bloqueo}</p>}
      <div className="tbl-wrap"><table className="doc-table en-asg-tabla-grupos">
        <thead><tr><th>{t.asg_col_grupo}</th><th>{t.asg_col_etapa}</th>{conCobertura && <th>{t.asg_col_encuestas}</th>}
          <th>{t.asg_col_asignaciones}</th><th>{t.asg_col_enlaces}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr></thead>
        <tbody>
          {estado.grupos.map((g) => {
            const e = encuestas(g.grupo);
            return (
              <tr key={g.grupo}>
                <td><strong>{g.grupo}</strong></td>
                <td>{t.etapas[g.etapa as keyof typeof t.etapas] ?? g.etapa}</td>
                {conCobertura && <td>{e === null ? <span className="en-hint">·</span> : <>{e.join(", ")}
                  {e.length > 1 && <span className="en-asg-marca">{t.asg_en_dos}</span>}
                  {e.length === 0 && <span className="en-asg-marca">{t.asg_en_ninguna}</span>}</>}</td>}
                <td className="n">{g.asignaciones}</td>
                <td className="n">{g.enlaces}</td>
                <td className="en-acciones">{retirando === g.grupo
                  ? <span className="en-confirmar">{t.asg_retirar_seguro(g.grupo, g.asignaciones, g.enlaces)}
                      <button type="button" className="btn" onClick={async () => { if (await retirar(g.grupo)) setRetirando(null); }}>{t.asg_si_retirar}</button>
                      <button type="button" className="btn" onClick={() => setRetirando(null)}>{t.enc_cancelar}</button></span>
                  : g.con_respuestas ? <small className="en-hint">{t.asg_con_respuestas}</small>
                  : <button type="button" className="btn" disabled={bloqueado} onClick={() => setRetirando(g.grupo)}>{t.asg_retirar}</button>}</td>
              </tr>
            );
          })}
          {faltan.map((g) => (
            <tr key={g.grupo}>
              <td><strong>{g.grupo}</strong> <span className="en-asg-marca">{t.asg_no_existe}</span></td>
              <td>{t.etapas[g.etapa as keyof typeof t.etapas] ?? g.etapa}</td>
              <td>{g.encuestas.join(", ")}</td><td className="n">·</td><td className="n">·</td>
              <td className="en-acciones"><button type="button" className="btn" disabled={bloqueado} onClick={() => crear(g.grupo, null)}>{t.asg_crear}</button></td>
            </tr>
          ))}
        </tbody>
      </table></div>
      <form className="en-asg-crear" onSubmit={async (ev) => {
        ev.preventDefault();
        if (await crear(nombre.trim(), alumnos ? Number(alumnos) : null)) { setNombre(""); setAlumnos(""); }
      }}>
        <label>{t.asg_nombre_grupo}<input value={nombre} onChange={(e) => setNombre(e.target.value)} placeholder="Y7 E" required disabled={bloqueado} /></label>
        <label>{t.asg_alumnos_opcional}<input inputMode="numeric" value={alumnos} onChange={(e) => setAlumnos(e.target.value.trim())} disabled={bloqueado} /></label>
        <button className="btn primary" type="submit" disabled={bloqueado || !nombre.trim() || !alumnosValido}>{t.asg_crear_grupo}</button>
      </form>
    </section>
  );
}

/** Nombre de una asignatura nueva: se manda al servidor al salir del campo (no en cada tecla, la vista previa tarda). */
function NombreNueva({ valor, alCambiar }: { valor: string; alCambiar: (v: string) => void }) {
  const [texto, setTexto] = useState(valor);
  useEffect(() => setTexto(valor), [valor]);
  return (
    <input className="en-asg-nueva" value={texto} aria-label={t.asg_nombre_nueva} placeholder={t.asg_nombre_nueva}
           onChange={(e) => setTexto(e.target.value)} onBlur={() => texto.trim() !== valor && alCambiar(texto.trim())}
           onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); (e.target as HTMLInputElement).blur(); } }} />
  );
}

/** Asignaturas del curso: copiadas al duplicar, nuevas desde Alexia o a mano. Con respuestas no se renombran ni se borran. */
function AsignaturasCurso({ estado, crear, renombrar, borrar }: {
  estado: EstadoAsignacion; crear: (n: string) => Promise<boolean>; renombrar: (n: string, nuevo: string) => Promise<boolean>; borrar: (n: string) => Promise<boolean>;
}) {
  const [nombre, setNombre] = useState("");
  const [editando, setEditando] = useState<{ asignatura: string; nuevo: string } | null>(null);
  const [borrando, setBorrando] = useState<string | null>(null);
  const bloqueado = !!estado.bloqueo;
  return (
    <section className="card en-asg-paso" id="en-asignaturas-curso">
      <details>
        <summary><h2 className="section-title en-sum-titulo">{t.asg_asignaturas_titulo(estado.lista_asignaturas.length)}</h2></summary>
        <p className="en-hint">{t.asg_asignaturas_lead}</p>
        {bloqueado && <p className="notice en-alerta">{t.asg_asignaturas_bloqueo}</p>}
        <div className="tbl-wrap"><table className="doc-table en-asg-tabla-grupos">
          <thead><tr><th>{t.asg_col_asignatura}</th><th>{t.asg_col_encuestas_alexia}</th><th>{t.asg_col_asignaciones}</th><th>{t.asg_col_origen}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr></thead>
          <tbody>{estado.lista_asignaturas.map((a) => (
            <tr key={a.asignatura}>
              <td>{editando?.asignatura === a.asignatura
                ? <form className="en-asg-renombrar" onSubmit={async (e) => { e.preventDefault(); if (await renombrar(a.asignatura, editando.nuevo)) setEditando(null); }}>
                    <input value={editando.nuevo} onChange={(e) => setEditando({ ...editando, nuevo: e.target.value })} aria-label={t.asg_nombre_nuevo} autoFocus />
                    <button className="btn primary" type="submit" disabled={!editando.nuevo.trim()}>{t.enc_guardar}</button>
                    <button className="btn" type="button" onClick={() => setEditando(null)}>{t.enc_cancelar}</button>
                    <small className="en-hint">{t.asg_unir_d}</small>
                  </form>
                : <strong>{a.asignatura}</strong>}</td>
              <td>{a.encuestas.join(", ") || <span className="en-hint">·</span>}</td>
              <td className="n">{a.asignaciones}</td>
              <td><small className="en-hint">{a.origen.join("; ") || "·"}</small></td>
              <td className="en-acciones">{borrando === a.asignatura
                ? <span className="en-confirmar">{t.asg_borrar_asignatura_seguro(a.asignatura, a.asignaciones)}
                    <button type="button" className="btn" onClick={async () => { if (await borrar(a.asignatura)) setBorrando(null); }}>{t.enc_si_borrar}</button>
                    <button type="button" className="btn" onClick={() => setBorrando(null)}>{t.enc_cancelar}</button></span>
                : a.con_respuestas ? <small className="en-hint">{t.asg_con_respuestas}</small>
                : <div className="en-acciones-fila">
                    <button type="button" className="btn" disabled={bloqueado} onClick={() => setEditando({ asignatura: a.asignatura, nuevo: a.asignatura })}>{t.asg_renombrar}</button>
                    <button type="button" className="btn" disabled={bloqueado} onClick={() => setBorrando(a.asignatura)}>{t.enc_borrar}</button>
                  </div>}</td>
            </tr>
          ))}</tbody>
        </table></div>
        <form className="en-asg-crear" onSubmit={async (e) => { e.preventDefault(); if (await crear(nombre.trim())) setNombre(""); }}>
          <label>{t.asg_col_asignatura}<input value={nombre} onChange={(e) => setNombre(e.target.value)} required disabled={bloqueado} style={{ width: "16rem" }} /></label>
          <button className="btn primary" type="submit" disabled={bloqueado || !nombre.trim()}>{t.asg_crear_asignatura}</button>
        </form>
      </details>
    </section>
  );
}

/** Departamentos del curso: copiados al duplicar o a mano. No se retira uno con respuestas, profesores o jefe. */
function DepartamentosCurso({ estado, crear, retirar }: {
  estado: EstadoAsignacion; crear: (n: string, oficial: boolean) => Promise<boolean>; retirar: (n: string) => Promise<boolean>;
}) {
  const [nombre, setNombre] = useState("");
  const [oficial, setOficial] = useState(true);
  const [retirando, setRetirando] = useState<string | null>(null);
  const bloqueado = !!estado.bloqueo;
  return (
    <section className="card en-asg-paso" id="en-departamentos-curso">
      <details>
        <summary><h2 className="section-title en-sum-titulo">{t.asg_departamentos_titulo(estado.lista_departamentos.length)}</h2></summary>
        <p className="en-hint">{t.asg_departamentos_lead}</p>
        <div className="tbl-wrap"><table className="doc-table en-asg-tabla-grupos">
          <thead><tr><th>{t.asg_col_departamento}</th><th>{t.asg_col_oficial}</th><th>{t.asg_col_profesores}</th><th>{t.asg_col_jefe}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr></thead>
          <tbody>{estado.lista_departamentos.map((d) => (
            <tr key={d.departamento}>
              <td><strong>{d.departamento}</strong></td>
              <td>{d.oficial ? t.asg_si : t.asg_no}</td>
              <td className="n">{d.docentes}</td>
              <td>{d.jefe ?? <span className="en-hint">·</span>}</td>
              <td className="en-acciones">{retirando === d.departamento
                ? <span className="en-confirmar">{t.asg_retirar_departamento_seguro(d.departamento)}
                    <button type="button" className="btn" onClick={async () => { if (await retirar(d.departamento)) setRetirando(null); }}>{t.asg_si_retirar}</button>
                    <button type="button" className="btn" onClick={() => setRetirando(null)}>{t.enc_cancelar}</button></span>
                : d.con_respuestas ? <small className="en-hint">{t.asg_con_respuestas}</small>
                : <button type="button" className="btn" disabled={bloqueado} onClick={() => setRetirando(d.departamento)}>{t.asg_retirar}</button>}</td>
            </tr>
          ))}</tbody>
        </table></div>
        <form className="en-asg-crear" onSubmit={async (e) => { e.preventDefault(); if (await crear(nombre.trim(), oficial)) { setNombre(""); setOficial(true); } }}>
          <label>{t.asg_col_departamento}<input value={nombre} onChange={(e) => setNombre(e.target.value)} required disabled={bloqueado} style={{ width: "16rem" }} /></label>
          <label className="en-check" style={{ alignSelf: "center" }}><input type="checkbox" checked={oficial} onChange={(e) => setOficial(e.target.checked)} disabled={bloqueado} /><span>{t.asg_col_oficial}</span></label>
          <button className="btn primary" type="submit" disabled={bloqueado || !nombre.trim()}>{t.asg_crear_departamento}</button>
        </form>
      </details>
    </section>
  );
}

function AlumnosPorGrupo({ estado, alGuardar }: { estado: EstadoAsignacion; alGuardar: (l: { grupo: string; alumnos: number | null }[]) => Promise<void> }) {
  const [valores, setValores] = useState<Record<string, string>>({});
  useEffect(() => { setValores(Object.fromEntries(estado.grupos.map((g) => [g.grupo, g.alumnos?.toString() ?? ""]))); }, [estado]);
  const cambiados = estado.grupos.filter((g) => (valores[g.grupo] ?? "") !== (g.alumnos?.toString() ?? ""));
  const valido = (v: string) => v === "" || /^\d{1,3}$/.test(v);
  const tope = (v: string) => (v && valido(v) ? Number(v) + Math.max(2, Math.ceil(Number(v) * 0.1)) : null);
  const etapas = [...new Set(estado.grupos.map((g) => g.etapa))];
  return (
    <section className="card en-asg-paso" id="en-alumnos">
      <h2 className="section-title" style={{ marginTop: 0 }}>{t.asg_alumnos_titulo}</h2>
      <p className="en-hint">{t.asg_alumnos_lead}</p>
      {etapas.map((e) => (
        <div key={e} className="en-asg-etapa">
          <h3>{t.etapas[e as keyof typeof t.etapas] ?? e}</h3>
          <div className="en-asg-grupos">
            {estado.grupos.filter((g) => g.etapa === e).map((g) => (
              <label key={g.grupo} className={`en-asg-grupo${valido(valores[g.grupo] ?? "") ? "" : " mal"}`}>
                <span>{g.grupo}</span>
                <input inputMode="numeric" value={valores[g.grupo] ?? ""} onChange={(ev) => setValores({ ...valores, [g.grupo]: ev.target.value.trim() })} aria-label={t.asg_alumnos_de(g.grupo)} />
                <small>{tope(valores[g.grupo] ?? "") !== null ? t.asg_tope(tope(valores[g.grupo] ?? "")!) : t.asg_sin_tope}</small>
              </label>
            ))}
          </div>
        </div>
      ))}
      <button type="button" className="btn primary" disabled={cambiados.length === 0 || cambiados.some((g) => !valido(valores[g.grupo] ?? ""))}
              onClick={() => alGuardar(cambiados.map((g) => ({ grupo: g.grupo, alumnos: valores[g.grupo] ? Number(valores[g.grupo]) : null })))}>
        {t.asg_guardar_alumnos(cambiados.length)}
      </button>
    </section>
  );
}
