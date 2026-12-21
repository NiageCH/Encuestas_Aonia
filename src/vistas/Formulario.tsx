// Formulario de respuesta (Fase 2, §6): se entra con el enlace del grupo o del colectivo, sin sesión.
// Móvil primero, dos idiomas, un bloque por pantalla. No se pide ni se guarda nada que identifique a la
// persona. En aparatos compartidos (alumnos) no queda ninguna marca ni borrador a la vista; en aparatos
// personales se guarda un borrador en ese navegador y se recuerda que ya se ha respondido.

import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { enviar, obtener, RechazoEnvio, resolverReto, type Envio, type Formulario as Datos, type PreguntaFormulario, type Reto } from "../data/formulario";
import { t } from "../i18n";
import { mayusculaInicial } from "../formato";

type Idioma = "es" | "en";
type Etapa = "infantil" | "primaria" | "pai" | "bachillerato";

interface Respuestas {
  clas: { etapas: string[]; docente?: boolean; antiguedad?: string; tramo?: string };
  valores: Record<string, string>;        // «código|asignatura|departamento» -> «1»…«10» o «ns»
  opciones: Record<string, string[]>;
  docentes: Record<string, string>;       // asignatura -> id del docente o «nose»
  usos: Record<string, boolean>;
  departamentos: Record<string, string>;  // bloque -> departamento elegido
  abiertas: Record<string, string>;       // pregunta de texto libre -> texto
}
const VACIO: Respuestas = { clas: { etapas: [] }, valores: {}, opciones: {}, docentes: {}, usos: {}, departamentos: {}, abiertas: {} };
const clave = (codigo: string, asignatura = "", departamento = "") => `${codigo}|${asignatura}|${departamento}`;

function almacen(compartido: boolean): Storage | null {
  try { return compartido ? window.sessionStorage : window.localStorage; } catch { return null; }
}

export function Formulario({ token }: { token: string }) {
  const [datos, setDatos] = useState<Datos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [vuelta, setVuelta] = useState(0);          // «Empezar de nuevo» pide un formulario nuevo (y un reto nuevo)
  useEffect(() => {
    let vigente = true;
    setDatos(null);
    obtener(token).then((d) => vigente && setDatos(d)).catch(() => vigente && setError(t.formulario.es.error_carga));
    return () => { vigente = false; };
  }, [token, vuelta]);

  if (error) return <Caja><p className="notice en-alerta en-alerta-neg">{error}</p></Caja>;
  if (!datos) return <Caja><p className="en-cargando">{t.cargando}</p></Caja>;
  if (datos.estado !== "abierta") return <Caja><Estado d={datos} /></Caja>;
  return <Caja><Abierto key={vuelta} token={token} d={datos} otraVez={() => setVuelta(vuelta + 1)} /></Caja>;
}

function Caja({ children }: { children: ReactNode }) {
  return <div className="page en-respuesta">{children}</div>;
}

function Estado({ d }: { d: Datos }) {
  const f = t.formulario.es;
  const titulo = d.titulo ? <h1>{d.titulo}</h1> : null;
  if (d.estado === "no_abierta") return <>{titulo}<p className="notice en-alerta">{f.no_abierta(new Date(d.abre_en!).toLocaleString("es-ES", { dateStyle: "long", timeStyle: "short" }))}</p></>;
  if (d.estado === "cerrada") return <>{titulo}<p className="notice en-alerta">{f.cerrada}</p></>;
  if (d.estado === "completo") return <>{titulo}<p className="notice en-alerta">{f.completo}</p></>;
  return <p className="notice en-alerta">{f.no_existe}</p>;
}

function Abierto({ token, d, otraVez }: { token: string; d: Datos; otraVez: () => void }) {
  const compartido = !!d.dispositivo_compartido;
  const guardado = almacen(compartido);
  const [idioma, setIdioma] = useState<Idioma>(() => (d.idiomas?.includes("en") && navigator.language.startsWith("en") ? "en" : "es"));
  const f = t.formulario[idioma];
  const [r, setR] = useState<Respuestas>(() => {
    if (compartido) return VACIO;          // en un aparato compartido siempre se empieza vacío
    try { return { ...VACIO, ...JSON.parse(guardado?.getItem(`encuesta:${token}`) ?? "null") }; } catch { return VACIO; }
  });
  const [respondida, setRespondida] = useState(() => !compartido && !!guardado?.getItem(`encuesta-respondida:${token}`));
  const [paso, setPaso] = useState(0);
  const [enviando, setEnviando] = useState(false);
  const [enviada, setEnviada] = useState(false);
  const [aviso, setAviso] = useState<{ texto: string; reintentar: boolean } | null>(null);
  const trampa = useRef<HTMLInputElement>(null);
  const reto = useRef<Promise<Reto> | null>(null);
  const cancelado = useRef(false);

  // La prueba de trabajo se resuelve en segundo plano mientras la persona contesta.
  const empezarReto = (nuevo: Reto) => {
    cancelado.current = false;
    reto.current = resolverReto(nuevo, () => cancelado.current);
    reto.current.catch(() => {});
  };
  useEffect(() => {
    empezarReto(d.reto!);
    return () => { cancelado.current = true; };
  }, [d]);

  // Borrador: en un aparato personal, para seguir otro día; en uno compartido, solo mientras la pestaña está abierta.
  useEffect(() => {
    if (enviada) return;
    try { guardado?.setItem(`encuesta:${token}`, JSON.stringify(r)); } catch { /* sin almacenamiento: no pasa nada */ }
  }, [r, enviada]);
  useEffect(() => {
    if (!compartido) return;
    const borrar = () => { try { guardado?.removeItem(`encuesta:${token}`); } catch { /* nada */ } };
    window.addEventListener("pagehide", borrar);
    return () => window.removeEventListener("pagehide", borrar);
  }, [compartido]);

  const clasificacion = d.colectivo === "familias" || d.colectivo === "personal";
  const tieneEquipo = !!d.bloques?.some((b) => b.codigo === "equipo_individualizacion");
  const hayAbiertas = (d.abiertas?.length ?? 0) > 0;
  const pasos = (clasificacion ? 1 : 0) + d.bloques!.length + (hayAbiertas ? 1 : 0);
  // Primera letra en mayúscula, como en los resultados (el texto guardado no cambia).
  const txt = (es: string, en: string | null | undefined) => mayusculaInicial(idioma === "en" && en ? en : es);

  function visible(p: PreguntaFormulario): boolean {
    const c = p.condicion;
    if (!c) return true;
    if (c.tipo === "uso") return !!r.usos[p.codigo];
    if (c.tipo === "etapa") return c.valores.some((v) => r.clas.etapas.includes(v));
    if (c.tipo === "docente") return r.clas.docente === c.valor;
    return r.clas.antiguedad === c.valor;
  }

  function cuerpo(solucion: Reto): Envio {
    const valoraciones: Envio["valoraciones"] = [];
    const preguntas = new Map(d.bloques!.flatMap((b) => b.preguntas.map((p) => [p.codigo, p] as const)));
    for (const [k, v] of Object.entries(r.valores)) {
      const [codigo, asignatura, departamento] = k.split("|");
      const p = preguntas.get(codigo);
      if (!p || !visible(p) || !v) continue;
      valoraciones.push({ pregunta: codigo, ...(v === "ns" ? { nsnc: true } : { valor: Number(v) }),
                          ...(asignatura ? { asignatura } : {}), ...(departamento ? { departamento } : {}) });
    }
    return {
      token, idioma, reto: solucion, trampa: trampa.current?.value ?? "",
      clasificacion: d.colectivo === "familias" ? { etapas: r.clas.etapas }
        : d.colectivo === "personal" ? { docente: r.clas.docente, antiguedad: r.clas.antiguedad, tramo: r.clas.tramo } : {},
      valoraciones,
      opciones: Object.entries(r.opciones).filter(([c, ops]) => ops.length && preguntas.get(c) && visible(preguntas.get(c)!))
        .map(([pregunta, opciones]) => ({ pregunta, opciones })),
      docentes: Object.entries(r.docentes).filter(([, v]) => v && v !== "nose").map(([asignatura, v]) => ({ asignatura, docente: Number(v) })),
      abiertas: (d.abiertas ?? []).map((a) => ({ pregunta: a.codigo, texto: (r.abiertas[a.codigo] ?? "").trim() })).filter((a) => a.texto),
    };
  }

  async function mandar() {
    if (d.colectivo === "personal" && (r.clas.docente === undefined || !r.clas.antiguedad)) {
      setPaso(0); setAviso({ texto: f.falta_segmento, reintentar: true }); return;
    }
    setEnviando(true); setAviso(null);
    try {
      await enviar(cuerpo(await reto.current!));
      setEnviada(true);
      try {
        guardado?.removeItem(`encuesta:${token}`);
        if (!compartido) guardado?.setItem(`encuesta-respondida:${token}`, "1");
      } catch { /* nada */ }
    } catch (e) {
      // Las respuestas siguen en pantalla en cualquier caso. Si el rechazo no es definitivo, se puede volver a enviar.
      const x = e instanceof RechazoEnvio ? e : new RechazoEnvio("", true);
      if (x.retoCaducado) {
        // El formulario llevaba muchas horas abierto: se pide un reto nuevo para el próximo intento.
        try { const nuevo = await obtener(token); if (nuevo.reto) empezarReto(nuevo.reto); } catch { /* se reintentará */ }
      }
      setAviso(x.reintentar ? { texto: f.reintentar, reintentar: true } : { texto: x.message || f.error_envio, reintentar: false });
    } finally {
      setEnviando(false);
    }
  }

  if (enviada) {
    return (
      <section className="card en-gracias">
        <h1>{f.gracias}</h1>
        <p>{f.gracias_texto}</p>
        {compartido && <button type="button" className="btn primary" onClick={otraVez}>{f.empezar_de_nuevo}</button>}
        {compartido && <p className="en-hint">{f.empezar_nota}</p>}
      </section>
    );
  }
  if (respondida) {
    return (
      <section className="card">
        <h1>{txt(d.titulo!, d.titulo_en)}</h1>
        <p className="notice en-alerta">{f.ya_respondida}</p>
        <button type="button" className="btn" onClick={() => setRespondida(false)}>{f.responder_igual}</button>
      </section>
    );
  }

  const bloqueActual = clasificacion ? paso - 1 : paso;
  const enAbiertas = hayAbiertas && bloqueActual === d.bloques!.length;
  const ultimo = paso === pasos - 1;

  return (
    <form className="en-formulario en-formulario-real" lang={idioma} onSubmit={(e: FormEvent) => { e.preventDefault(); ultimo ? mandar() : setPaso(paso + 1); }}>
      <div className="en-form-cabecera">
        <h1>{txt(d.titulo!, d.titulo_en)}</h1>
        {d.idiomas?.includes("en") && (
          <span className="chips tight" role="group" aria-label="Idioma / Language">
            <button type="button" className={`chip${idioma === "es" ? " on" : ""}`} onClick={() => setIdioma("es")}>Español</button>
            <button type="button" className={`chip${idioma === "en" ? " on" : ""}`} onClick={() => setIdioma("en")}>English</button>
          </span>
        )}
      </div>
      <p className="en-hint">{f.intro}{d.grupo ? ` · ${f.grupo(d.grupo)}` : ""}</p>
      {paso === 0 && d.bienvenida && <p className="en-form-bienvenida">{txt(d.bienvenida, d.bienvenida_en)}</p>}
      {d.privacidad && (
        <details className="en-form-privacidad"><summary>{f.privacidad}</summary><p>{txt(d.privacidad, d.privacidad_en)}</p></details>
      )}
      <div className="en-progreso" aria-label={f.progreso(paso + 1, pasos)}><span style={{ width: `${((paso + 1) / pasos) * 100}%` }} /></div>
      <p className="en-hint">{f.progreso(paso + 1, pasos)}</p>
      {/* Campo trampa: una persona no lo ve ni lo rellena. */}
      <input ref={trampa} name="web" tabIndex={-1} autoComplete="off" aria-hidden="true" className="en-trampa" defaultValue="" />

      {clasificacion && paso === 0 && <Clasificacion d={d} r={r} setR={setR} f={f} tieneEquipo={tieneEquipo} />}
      {enAbiertas && <AbiertasFormulario d={d} r={r} setR={setR} f={f} txt={txt} />}
      {bloqueActual >= 0 && !enAbiertas && (
        <BloqueFormulario b={d.bloques![bloqueActual]} d={d} r={r} setR={setR} f={f} txt={txt} visible={visible} />
      )}

      {aviso && <p className={`notice en-alerta${aviso.reintentar ? "" : " en-alerta-neg"}`} role="alert">{aviso.texto}</p>}
      <div className="en-botonera en-form-navegacion">
        {paso > 0 && <button type="button" className="btn" onClick={() => setPaso(paso - 1)}>← {f.anterior}</button>}
        <button type="submit" className="btn primary" disabled={enviando}>{ultimo ? (enviando ? f.enviando : f.enviar) : `${f.siguiente} →`}</button>
        {!ultimo && <button type="button" className="btn" onClick={mandar} disabled={enviando}>{f.enviar_ya}</button>}
      </div>
    </form>
  );
}

type Textos = typeof t.formulario.es;

// Texto libre (Fase 2): opcional, al final. Se avisa de quién lo lee y de que no se escriban nombres.
function AbiertasFormulario({ d, r, setR, f, txt }: {
  d: Datos; r: Respuestas; setR: (x: Respuestas) => void; f: Textos; txt: (es: string, en: string | null | undefined) => string;
}) {
  const max = d.abierta_caracteres ?? 2000;
  return (
    <fieldset className="en-form-bloque">
      <legend>{f.abiertas_titulo}</legend>
      <p className="en-hint">{f.abiertas_nota}</p>
      {d.abiertas!.map((a) => {
        const v = r.abiertas[a.codigo] ?? "";
        return (
          <div key={a.codigo} className="en-form-pregunta">
            <label>
              <p>{txt(a.texto, a.texto_en)}</p>
              <textarea rows={4} maxLength={max} value={v} onChange={(e) => setR({ ...r, abiertas: { ...r.abiertas, [a.codigo]: e.target.value } })} />
            </label>
            {v.length > max * 0.8 && <small className="en-hint">{f.abiertas_quedan(max - v.length)}</small>}
          </div>
        );
      })}
    </fieldset>
  );
}

function Clasificacion({ d, r, setR, f, tieneEquipo }: { d: Datos; r: Respuestas; setR: (x: Respuestas) => void; f: Textos; tieneEquipo: boolean }) {
  const clas = (x: Partial<Respuestas["clas"]>) => setR({ ...r, clas: { ...r.clas, ...x } });
  if (d.colectivo === "familias") {
    return (
      <fieldset className="en-form-bloque">
        <legend>{f.sobre_ti}</legend>
        <div className="en-form-pregunta">
          <p>{f.etapas_hijos}</p>
          <div className="en-form-opciones">
            {(d.etapas ?? []).map((e) => (
              <label key={e} className="en-check"><input type="checkbox" checked={r.clas.etapas.includes(e)}
                onChange={(x) => clas({ etapas: x.target.checked ? [...r.clas.etapas, e] : r.clas.etapas.filter((y) => y !== e) })} />
                <span>{f.etapas[e as Etapa] ?? e}</span></label>
            ))}
          </div>
          <small className="en-hint">{f.etapas_nota}</small>
        </div>
      </fieldset>
    );
  }
  return (
    <fieldset className="en-form-bloque">
      <legend>{f.sobre_ti}</legend>
      <div className="en-form-pregunta">
        <p>{f.eres_docente} *</p>
        <div className="en-form-escala">
          {[true, false].map((v) => <button key={String(v)} type="button" className={`en-form-op${r.clas.docente === v ? " on" : ""}`} onClick={() => clas({ docente: v })}>{v ? f.si : f.no}</button>)}
        </div>
      </div>
      <div className="en-form-pregunta">
        <p>{f.primer_ano} *</p>
        <div className="en-form-escala">
          {(["primer_ano", "mas_de_un_ano"] as const).map((v) => (
            <button key={v} type="button" className={`en-form-op${r.clas.antiguedad === v ? " on" : ""}`} onClick={() => clas({ antiguedad: v })}>{v === "primer_ano" ? f.si : f.no}</button>
          ))}
        </div>
      </div>
      {tieneEquipo && r.clas.docente && (
        <div className="en-form-pregunta">
          <p>{f.tramo}</p>
          <div className="en-form-opciones">
            {(["infantil", "y1_y5", "y6_y9", "y10_y12", ""] as const).map((v) => (
              <label key={v || "ninguno"} className="en-check"><input type="radio" name="tramo" checked={(r.clas.tramo ?? "") === v} onChange={() => clas({ tramo: v || undefined })} />
                <span>{f.tramos[v || "ninguno"]}</span></label>
            ))}
          </div>
        </div>
      )}
      <small className="en-hint">{f.segmento_nota}</small>
    </fieldset>
  );
}

function BloqueFormulario({ b, d, r, setR, f, txt, visible }: {
  b: NonNullable<Datos["bloques"]>[number]; d: Datos; r: Respuestas; setR: (x: Respuestas) => void; f: Textos;
  txt: (es: string, en: string | null | undefined) => string; visible: (p: PreguntaFormulario) => boolean;
}) {
  const sueltas = b.preguntas.filter((p) => !p.por_asignatura);
  const matriz = b.preguntas.filter((p) => p.por_asignatura);
  const porDep = b.preguntas.some((p) => p.por_departamento);
  const dep = r.departamentos[b.codigo] ?? "";
  const valor = (k: string, v: string) => setR({ ...r, valores: { ...r.valores, [k]: r.valores[k] === v ? "" : v } });

  return (
    <fieldset className="en-form-bloque">
      <legend>{txt(b.nombre, b.nombre_en)}</legend>
      {porDep && (
        <label className="en-form-pregunta">
          <p>{f.tu_departamento}</p>
          <span className="en-select"><select value={dep} onChange={(e) => setR({ ...r, departamentos: { ...r.departamentos, [b.codigo]: e.target.value } })}>
            <option value="">{f.elige}</option>
            {(d.departamentos ?? []).map((x) => <option key={x} value={x}>{x}</option>)}
          </select></span>
        </label>
      )}
      {(!porDep || dep) && sueltas.map((p) => (
        <div key={p.codigo}>
          {p.condicion?.tipo === "uso" && (
            <div className="en-form-pregunta">
              <p>{txt(p.condicion.texto_es, p.condicion.texto_en)}</p>
              <div className="en-form-escala">
                {[true, false].map((v) => <button key={String(v)} type="button" className={`en-form-op${r.usos[p.codigo] === v ? " on" : ""}`}
                  onClick={() => setR({ ...r, usos: { ...r.usos, [p.codigo]: v } })}>{v ? f.si : f.no}</button>)}
              </div>
            </div>
          )}
          {visible(p) && <Pregunta p={p} k={clave(p.codigo, "", p.por_departamento ? dep : "")} r={r} setR={setR} valor={valor} f={f} txt={txt} />}
        </div>
      ))}
      {matriz.length > 0 && (d.asignaturas ?? []).map((a) => (
        <div key={a.nombre} className="en-form-asignatura">
          <h3>{a.nombre}</h3>
          {a.docentes && (
            <label className="en-form-pregunta">
              <p>{f.quien_te_da(a.nombre)}</p>
              <span className="en-select"><select value={r.docentes[a.nombre] ?? ""} onChange={(e) => setR({ ...r, docentes: { ...r.docentes, [a.nombre]: e.target.value } })}>
                <option value="">{f.elige}</option>
                {a.docentes.map((x) => <option key={x.id} value={x.id}>{x.nombre}</option>)}
                <option value="nose">{f.no_lo_se}</option>
              </select></span>
            </label>
          )}
          {matriz.filter(visible).map((p) => <Pregunta key={p.codigo} p={p} k={clave(p.codigo, a.nombre)} r={r} setR={setR} valor={valor} f={f} txt={txt} />)}
        </div>
      ))}
    </fieldset>
  );
}

function Pregunta({ p, k, r, setR, valor, f, txt }: {
  p: PreguntaFormulario; k: string; r: Respuestas; setR: (x: Respuestas) => void; valor: (k: string, v: string) => void; f: Textos;
  txt: (es: string, en: string | null | undefined) => string;
}) {
  const id = useMemo(() => `p-${k.replace(/[^a-z0-9]/gi, "-")}`, [k]);
  if (p.tipo === "seleccion_multiple" || p.tipo === "opcion_unica") {
    const multiple = p.tipo === "seleccion_multiple";
    const elegidas = r.opciones[p.codigo] ?? [];
    const cambiar = (codigo: string, si: boolean) => {
      const nuevas = multiple ? (si ? [...elegidas, codigo].slice(0, 3) : elegidas.filter((x) => x !== codigo)) : (si ? [codigo] : []);
      setR({ ...r, opciones: { ...r.opciones, [p.codigo]: nuevas } });
    };
    return (
      <div className="en-form-pregunta" role="group" aria-labelledby={id}>
        <p id={id}>{txt(p.texto, p.texto_en)}{multiple && <small className="en-hint"> {f.hasta_3}</small>}</p>
        <div className="en-form-opciones">
          {(p.opciones ?? []).map((o) => (
            <label key={o.codigo} className="en-check">
              <input type={multiple ? "checkbox" : "radio"} name={id} checked={elegidas.includes(o.codigo)}
                     disabled={multiple && !elegidas.includes(o.codigo) && elegidas.length >= 3} onChange={(e) => cambiar(o.codigo, e.target.checked)} />
              <span>{txt(o.texto, o.texto_en)}</span>
            </label>
          ))}
        </div>
      </div>
    );
  }
  const n = Array.from({ length: p.max! - p.min! + 1 }, (_, i) => String(p.min! + i));
  // Etiquetas propias de la escala (en el idioma elegido si las hay): en escalas cortas, en cada botón.
  const etiquetas = p.etiquetas ? (f === t.formulario.en && p.etiquetas.en?.length ? p.etiquetas.en : p.etiquetas.es) : null;
  const enBoton = !!etiquetas && n.length <= 5;
  return (
    <div className="en-form-pregunta" role="group" aria-labelledby={id}>
      <p id={id}>{txt(p.texto, p.texto_en)}</p>
      <div className={`en-form-escala${enBoton ? " con-etiquetas" : ""}`}>
        {n.map((v, i) => <button key={v} type="button" aria-pressed={r.valores[k] === v} className={`en-form-op${r.valores[k] === v ? " on" : ""}`}
                                 onClick={() => valor(k, v)}>{enBoton ? `${v} · ${etiquetas![i]}` : v}</button>)}
        {p.tipo === "escala" && <button type="button" aria-pressed={r.valores[k] === "ns"} className={`en-form-op nsnc${r.valores[k] === "ns" ? " on" : ""}`} onClick={() => valor(k, "ns")}>{f.nsnc}</button>}
      </div>
      {p.tipo === "recomendacion" && <div className="en-form-extremos"><small>{f.nada_probable}</small><small>{f.muy_probable}</small></div>}
      {p.tipo === "escala" && !enBoton && etiquetas && <div className="en-form-extremos"><small>{p.min} · {etiquetas[0]}</small><small>{p.max} · {etiquetas[etiquetas.length - 1]}</small></div>}
      {p.tipo === "escala" && !etiquetas && p.max === 6 && <div className="en-form-extremos"><small>{f.escala_baja}</small><small>{f.escala_alta}</small></div>}
    </div>
  );
}
