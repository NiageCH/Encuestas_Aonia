// «Nueva encuesta» (Fase 2): desde cero, duplicando una existente de cualquier curso o desde una plantilla (las de
// 2025/26). Siempre nace en borrador y se abre en el editor.

import { useState, type FormEvent } from "react";
import {
  codigoDesde, copiarCuestionario, NIVELES_ETAPA, nuevoCuestionario, type ResumenCuestionario,
} from "../data/encuestas";
import { t } from "../i18n";
import { aHash } from "../navegacion";

type Modo = "cero" | "duplicar" | "plantilla";
const CURSO_PLANTILLAS = "2025/26";

export function NuevaEncuesta({ lista, cursoPorDefecto, alCerrar }: { lista: ResumenCuestionario[]; cursoPorDefecto: string; alCerrar: () => void }) {
  const [modo, setModo] = useState<Modo>("cero");
  const [error, setError] = useState<string | null>(null);
  const [enviando, setEnviando] = useState(false);
  // Comunes
  const [titulo, setTitulo] = useState("");
  const [codigo, setCodigo] = useState("");
  const [codigoTocado, setCodigoTocado] = useState(false);
  const [curso, setCurso] = useState(cursoPorDefecto);
  // Desde cero
  const [colectivo, setColectivo] = useState<"alumnos" | "familias" | "personal">("alumnos");
  const [etapa, setEtapa] = useState("bachillerato");
  const [niveles, setNiveles] = useState<string[]>([]);
  const [ingles, setIngles] = useState(true);
  // Duplicar o plantilla
  const [origen, setOrigen] = useState<number | null>(null);
  const [tipo, setTipo] = useState<"satisfaccion" | "otra" | "">("otra");
  const plantillas = lista.filter((c) => c.curso === CURSO_PLANTILLAS);
  const candidatas = modo === "plantilla" ? plantillas : lista;

  function elegirOrigen(id: number) {
    setOrigen(id);
    const c = lista.find((x) => x.id === id)!;
    setTipo(c.tipo === "satisfaccion" ? "" : "otra");   // de una de satisfacción, hay que decir qué es la copia
    if (!titulo || lista.some((x) => x.titulo === titulo)) setTitulo(c.titulo);
    if (!codigoTocado) setCodigo(modo === "plantilla" ? c.codigo : `${c.codigo}_COPIA`);
  }
  function cambiarModo(m: Modo) {
    setModo(m); setOrigen(null); setError(null); setTipo(m === "cero" ? "otra" : "");
    if (!codigoTocado) setCodigo(m === "cero" ? codigoDesde(titulo) : "");
  }

  async function crear(e: FormEvent) {
    e.preventDefault();
    setError(null); setEnviando(true);
    try {
      const id = modo === "cero"
        ? await nuevoCuestionario({ curso: curso.trim(), colectivo, ...(colectivo === "alumnos" ? { etapa, niveles } : {}),
                                    codigo: codigo.trim(), titulo: titulo.trim(), idiomas: ingles ? ["es", "en"] : ["es"], tipo: tipo || "otra" })
        : await copiarCuestionario(origen!, curso.trim(), codigo.trim(), titulo.trim(), modo === "plantilla" ? "plantilla" : "duplicado", tipo || undefined);
      window.location.hash = aHash({ seccion: "/encuestas", id });
    } catch (x) {
      setError((x as Error).message);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <form className="card en-form en-form-ancho en-nueva" onSubmit={crear}>
      <div className="en-bloque-cab" style={{ justifyContent: "space-between" }}>
        <h3 style={{ margin: 0 }}>{t.nueva_titulo}</h3>
        <button type="button" className="btn" onClick={alCerrar}>{t.enc_cancelar}</button>
      </div>
      <div className="chips tight" role="group" aria-label={t.nueva_como}>
        {(["cero", "duplicar", "plantilla"] as const).map((m) => (
          <button key={m} type="button" className={`chip${modo === m ? " on" : ""}`} aria-pressed={modo === m} onClick={() => cambiarModo(m)}>{t.nueva_modos[m]}</button>
        ))}
      </div>
      <p className="en-hint" style={{ margin: 0 }}>{t.nueva_modos_d[modo]}</p>
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}

      {modo !== "cero" && (
        <label>{modo === "plantilla" ? t.nueva_plantilla : t.nueva_origen}
          <span className="en-select"><select value={origen ?? ""} onChange={(e) => elegirOrigen(Number(e.target.value))} required>
            <option value="">{t.nueva_elige}</option>
            {candidatas.map((c) => <option key={c.id} value={c.id}>{modo === "plantilla" ? c.titulo : `${c.curso} · ${c.titulo} (${t.enc_estados[c.estado].toLowerCase()})`}</option>)}
          </select></span>
        </label>
      )}

      <div className="en-dos">
        <label>{t.nueva_nombre}<input value={titulo} required onChange={(e) => { setTitulo(e.target.value); if (!codigoTocado && modo === "cero") setCodigo(codigoDesde(e.target.value)); }}
                                       placeholder={t.nueva_nombre_ej} /></label>
        <label>{t.enc_codigo}<input value={codigo} required pattern="[A-Za-z0-9_]{2,30}" onChange={(e) => { setCodigo(e.target.value.toUpperCase()); setCodigoTocado(true); }} /></label>
        <label>{t.nueva_curso}<input value={curso} required pattern="\d{4}/\d{2}" onChange={(e) => setCurso(e.target.value)} /></label>
        {modo === "cero" && (
          <label>{t.enc_col_colectivo}
            <span className="en-select"><select value={colectivo} onChange={(e) => setColectivo(e.target.value as typeof colectivo)}>
              {(["alumnos", "familias", "personal"] as const).map((x) => <option key={x} value={x}>{t.panel_colectivo[x]}</option>)}
            </select></span>
          </label>
        )}
      </div>

      {modo === "cero" && colectivo === "alumnos" && (
        <>
          <label>{t.etapa}
            <span className="en-select"><select value={etapa} onChange={(e) => { setEtapa(e.target.value); setNiveles([]); }}>
              {Object.keys(NIVELES_ETAPA).map((x) => <option key={x} value={x}>{t.etapas[x as keyof typeof t.etapas]}</option>)}
            </select></span>
          </label>
          <fieldset className="en-checks"><legend>{t.enc_niveles}</legend>
            {NIVELES_ETAPA[etapa].map((n) => (
              <label key={n} className="en-check"><input type="checkbox" checked={niveles.includes(n)}
                onChange={(e) => setNiveles(e.target.checked ? [...niveles, n] : niveles.filter((x) => x !== n))} /><span>{n}</span></label>
            ))}
            <small className="en-hint">{t.nueva_niveles_d}</small>
          </fieldset>
        </>
      )}
      {modo === "cero" && (
        <label className="en-check"><input type="checkbox" checked={ingles} onChange={(e) => setIngles(e.target.checked)} />
          <span><strong>{t.enc_ofrecer_ingles}</strong><small>{t.enc_ofrecer_ingles_d}</small></span></label>
      )}

      {(modo === "cero" || (origen && lista.find((x) => x.id === origen)?.tipo === "satisfaccion")) && (
        <fieldset className="en-checks"><legend>{modo === "cero" ? t.enc_tipo_encuesta : t.nueva_tipo_copia}</legend>
          {(["satisfaccion", "otra"] as const).map((x) => (
            <label key={x} className="en-check"><input type="radio" name="tipo-nueva" checked={tipo === x} onChange={() => setTipo(x)} required />
              <span><strong>{t.enc_tipos_encuesta[x]}</strong><small>{t.enc_tipos_encuesta_d[x]}</small></span></label>
          ))}
        </fieldset>
      )}
      <button className="btn primary" type="submit" disabled={enviando || (modo !== "cero" && !origen) || !tipo}>{t.nueva_crear}</button>
    </form>
  );
}

