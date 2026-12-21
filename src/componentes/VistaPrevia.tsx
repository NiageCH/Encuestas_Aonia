// Vista previa del formulario de respuesta (Fase 2, §3.7): como lo verá quien responde, en móvil o en
// escritorio y en los dos idiomas. No guarda nada ni envía nada al servidor.

import type { TextosEncuesta } from "../data/textos";
import { useEffect, useState } from "react";
import type { CuestionarioEditor, PreguntaEditor } from "../data/encuestas";
import { t } from "../i18n";
import { mayusculaInicial } from "../formato";

type Idioma = "es" | "en";

export function VistaPrevia({ c, textos, alCerrar }: { c: CuestionarioEditor; textos?: TextosEncuesta | null; alCerrar: () => void }) {
  const [idioma, setIdioma] = useState<Idioma>("es");
  const [movil, setMovil] = useState(true);
  const [usos, setUsos] = useState<Record<number, boolean>>({});
  const f = t.formulario[idioma];
  // Primera letra en mayúscula, como en los resultados (el texto guardado no cambia).
  const txt = (es: string, en: string | null | undefined) => idioma === "en" ? (en ? mayusculaInicial(en) : `⚠️ ${mayusculaInicial(es)}`) : mayusculaInicial(es);
  const asignaturas = c.asignaturas_matriz?.length ? c.asignaturas_matriz : [f.asignatura_ejemplo(1), f.asignatura_ejemplo(2), f.asignatura_ejemplo(3)];

  useEffect(() => {
    const alPulsar = (e: KeyboardEvent) => { if (e.key === "Escape") alCerrar(); };
    window.addEventListener("keydown", alPulsar);
    return () => window.removeEventListener("keydown", alPulsar);
  }, [alCerrar]);

  return (
    <div className="en-previa-fondo" role="dialog" aria-modal="true" aria-label={t.enc_vista_previa}>
      <div className="en-previa-barra">
        <strong>{t.enc_vista_previa}</strong>
        <span className="chips tight">
          <button type="button" className={`chip${idioma === "es" ? " on" : ""}`} onClick={() => setIdioma("es")}>Español</button>
          <button type="button" className={`chip${idioma === "en" ? " on" : ""}`} onClick={() => setIdioma("en")}>English</button>
          <button type="button" className={`chip${movil ? " on" : ""}`} onClick={() => setMovil(true)}>{t.enc_movil}</button>
          <button type="button" className={`chip${!movil ? " on" : ""}`} onClick={() => setMovil(false)}>{t.enc_escritorio}</button>
        </span>
        <button type="button" className="btn" onClick={alCerrar}>{t.enc_cerrar_previa}</button>
      </div>
      <p className="en-previa-aviso">{t.enc_previa_aviso}{idioma === "en" && c.paridad.en < c.paridad.total ? ` ${t.enc_previa_faltan}` : ""}</p>
      <div className={`en-previa-marco${movil ? " movil" : ""}`}>
        <form className="en-formulario" onSubmit={(e) => e.preventDefault()} lang={idioma}>
          <h2>{txt(c.titulo, c.titulo_en)}</h2>
          <p className="en-hint">{f.intro}</p>
          {textos?.bienvenida && <p className="en-form-bienvenida">{txt(textos.bienvenida, textos.bienvenida_en)}</p>}
          {textos && (
            <details className="en-form-privacidad"><summary>{f.privacidad}</summary>
              <p>{txt(textos.privacidad || textos.privacidad_comun, textos.privacidad_en || (textos.privacidad ? null : textos.privacidad_comun_en))}</p></details>
          )}
          {c.bloques.map((b) => (
            <fieldset key={b.id} className="en-form-bloque">
              <legend>{txt(b.nombre, b.nombre_en)}</legend>
              {b.preguntas.map((p) => {
                const cond = p.condicion;
                if (cond?.tipo === "uso") {
                  return (
                    <div key={p.id}>
                      <div className="en-form-pregunta">
                        <p>{txt(cond.texto_es, cond.texto_en)}</p>
                        <div className="en-form-escala">
                          {[true, false].map((v) => (
                            <button key={String(v)} type="button" className={`en-form-op${usos[p.id] === v ? " on" : ""}`}
                                    onClick={() => setUsos({ ...usos, [p.id]: v })}>{v ? f.si : f.no}</button>
                          ))}
                        </div>
                        <small className="en-hint">{t.enc_previa_uso}</small>
                      </div>
                      {usos[p.id] && <PreguntaPrevia p={p} txt={txt} f={f} asignaturas={asignaturas} />}
                    </div>
                  );
                }
                return (
                  <div key={p.id}>
                    {cond && <small className="en-condicion">↳ {t.enc_previa_solo(cond.tipo === "etapa"
                      ? cond.valores.map((v) => t.etapas[v as keyof typeof t.etapas] ?? v).join(", ")
                      : cond.tipo === "docente" ? (cond.valor ? t.enc_cond_docentes : t.enc_cond_no_docentes)
                      : cond.valor === "primer_ano" ? t.per_primer_ano : t.per_mas_de_un_ano)}</small>}
                    <PreguntaPrevia p={p} txt={txt} f={f} asignaturas={asignaturas} />
                  </div>
                );
              })}
            </fieldset>
          ))}
          {c.abiertas.some((a) => a.activa) && (
            <fieldset className="en-form-bloque">
              <legend>{f.abiertas_titulo}</legend>
              <p className="en-hint">{f.abiertas_nota}</p>
              {c.abiertas.filter((a) => a.activa).map((a) => (
                <div key={a.id} className="en-form-pregunta"><label><p>{txt(a.texto, a.texto_en)}</p><textarea rows={3} /></label></div>
              ))}
            </fieldset>
          )}
          <div className="en-botonera">
            <button type="submit" className="btn primary" disabled>{f.enviar}</button>
            {c.dispositivo_compartido && <button type="button" className="btn" disabled>{f.empezar_de_nuevo}</button>}
          </div>
          <small className="en-hint">{c.dispositivo_compartido ? t.enc_previa_compartido : t.enc_previa_personal}</small>
        </form>
      </div>
    </div>
  );
}

type Textos = typeof t.formulario.es;

function PreguntaPrevia({ p, txt, f, asignaturas }: {
  p: PreguntaEditor; txt: (es: string, en: string | null | undefined) => string; f: Textos; asignaturas: string[];
}) {
  const [valores, setValores] = useState<Record<string, string>>({});
  const elegir = (clave: string, v: string) => setValores({ ...valores, [clave]: v });
  const escala = (clave: string) => {
    if (p.tipo === "escala" || p.tipo === "recomendacion") {
      const n = Array.from({ length: p.escala_max! - p.escala_min! + 1 }, (_, i) => String(p.escala_min! + i));
      return (
        <div className="en-form-escala">
          {n.map((v, i) => <button key={v} type="button" className={`en-form-op${valores[clave] === v ? " on" : ""}`} onClick={() => elegir(clave, v)}>
            {p.tipo === "escala" && p.etiquetas && n.length <= 5 ? `${v} · ${(f === t.formulario.en && p.etiquetas.en?.[i]) || p.etiquetas.es[i]}` : v}</button>)}
          {p.tipo === "escala" && <button type="button" className={`en-form-op nsnc${valores[clave] === "ns" ? " on" : ""}`} onClick={() => elegir(clave, "ns")}>{f.nsnc}</button>}
        </div>
      );
    }
    return null;
  };

  if (p.por_asignatura) {
    return (
      <div className="en-form-pregunta">
        <p>{txt(p.texto_es, p.texto_en)}</p>
        {asignaturas.map((a) => <div key={a} className="en-form-matriz"><span>{a}</span>{escala(a)}</div>)}
      </div>
    );
  }
  if (p.tipo === "seleccion_multiple" || p.tipo === "opcion_unica") {
    const multiple = p.tipo === "seleccion_multiple";
    return (
      <div className="en-form-pregunta">
        <p>{txt(p.texto_es, p.texto_en)}{multiple && <small className="en-hint"> {f.hasta_3}</small>}</p>
        <div className="en-form-opciones">
          {p.opciones.map((o) => (
            <label key={o.id} className="en-check">
              <input type={multiple ? "checkbox" : "radio"} name={`p${p.id}`} />
              <span>{txt(o.texto_es, o.texto_en)}</span>
            </label>
          ))}
        </div>
      </div>
    );
  }
  return (
    <div className="en-form-pregunta">
      <p>{txt(p.texto_es, p.texto_en)}</p>
      {escala("x")}
      {p.tipo === "recomendacion" && <div className="en-form-extremos"><small>{f.nada_probable}</small><small>{f.muy_probable}</small></div>}
    </div>
  );
}
