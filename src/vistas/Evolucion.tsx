// Evolución entre cursos (Fase 3): un indicador de un colectivo, curso a curso. Cada curso lo calcula el servidor con el
// mismo criterio de anonimato que su vista (coordinación: mínimo de 5 con supresión complementaria y solo su etapa;
// Dirección y administración: también lo de menos de 5, con la marca). Un curso con otra escala sale aparte, con aviso:
// la serie no se une por encima de un cambio de escala.

import { useEffect, useState, type ReactNode } from "react";
import { Barra } from "../componentes/Graficos";
import { Migas } from "../componentes/Marco";
import { MarcaMenos5, Oculto } from "../componentes/Oculto";
import { evolucion, type Evolucion as Datos, type MetricaEvolucion } from "../data/evolucion";
import { cursosConOtraEscala } from "../evolucionSerie";
import { bloques as cargarBloques, cuestionarios as cargarCuestionarios, type Bloque, type Colectivo } from "../data/resultados";
import type { Perfil } from "../data/sesion";
import * as f from "../formato";
import { t } from "../i18n";
import { leyendaAnonimato } from "../criterio";

const ETAPAS = ["infantil", "primaria", "pai", "bachillerato"] as const;
const textoEscala = (e?: [number, number]) => (e ? `${e[0]} a ${e[1]}` : null);

export function Evolucion({ perfil }: { perfil: Perfil }) {
  const coord = perfil.rol === "coordinacion";
  const colectivos: Colectivo[] = coord ? ["alumnos", "familias"] : ["alumnos", "familias", "personal"];
  const [colectivo, setColectivo] = useState<Colectivo>("familias");
  const [etapa, setEtapa] = useState("");
  const [indicador, setIndicador] = useState("general");
  const [bloques, setBloques] = useState<Bloque[]>([]);
  const [datos, setDatos] = useState<Datos | null>(null);
  const [error, setError] = useState<string | null>(null);

  // Bloques que entran en la media, de los cuestionarios del colectivo en el curso elegido.
  useEffect(() => {
    setBloques([]);
    cargarCuestionarios(colectivo)
      .then((cs) => Promise.all(cs.map((c) => cargarBloques(c.codigo))))
      .then((ls) => {
        const vistos = new Map<string, Bloque>();
        ls.flat().filter((b) => b.entra_en_media).forEach((b) => { if (!vistos.has(b.codigo)) vistos.set(b.codigo, b); });
        setBloques([...vistos.values()].filter((b) => b.codigo !== "general"));
      })
      .catch(() => {});
  }, [colectivo]);
  useEffect(() => { setIndicador("general"); setEtapa(""); }, [colectivo]);

  const metrica: MetricaEvolucion = indicador === "personas" ? { tipo: "personas" }
    : indicador === "recomendacion" ? { tipo: "recomendacion" }
    : { tipo: "bloque", codigo: indicador };
  const conEtapa = !coord && colectivo !== "personal";

  useEffect(() => {
    let vigente = true;
    setDatos(null); setError(null);
    evolucion({ colectivo, ...(conEtapa && etapa ? { etapa } : {}) }, metrica)
      .then((d) => { if (vigente) setDatos(d); })
      .catch(() => { if (vigente) setError(t.error_datos); });
    return () => { vigente = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [colectivo, etapa, indicador]);

  const otraEscala = datos ? cursosConOtraEscala(datos.serie) : new Set<string>();
  const conDatos = datos?.serie.filter((p) => !p.sin_datos) ?? [];

  return (
    <div className="page">
      <Migas actual={t.nav_evolucion} />
      <p className="eyebrow">{t.evo_eyebrow}</p>
      <h1>{t.evo_titulo}</h1>
      <p className="lead">{t.evo_lead}</p>

      <div className="card en-filters en-noprint">
        <label>{t.evo_colectivo}{" "}
          <select value={colectivo} onChange={(e) => setColectivo(e.target.value as Colectivo)}>
            {colectivos.map((c) => <option key={c} value={c}>{t.evo_colectivos[c]}</option>)}
          </select>
        </label>
        {conEtapa && (
          <label>{t.evo_etapa}{" "}
            <select value={etapa} onChange={(e) => setEtapa(e.target.value)}>
              <option value="">{t.evo_todas}</option>
              {ETAPAS.filter((e) => colectivo === "familias" || e !== "infantil").map((e) => <option key={e} value={e}>{t.etapas[e]}</option>)}
            </select>
          </label>
        )}
        <label>{t.evo_indicador}{" "}
          <select value={indicador} onChange={(e) => setIndicador(e.target.value)}>
            <option value="general">{t.evo_general}</option>
            <option value="recomendacion">{t.evo_recomendacion}</option>
            <option value="personas">{t.evo_personas}</option>
            {bloques.map((b) => <option key={b.codigo} value={b.codigo}>{b.nombre}</option>)}
          </select>
        </label>
      </div>

      {error && <p className="en-error">{error}</p>}
      {!datos && !error && <p className="en-cargando">{t.cargando}</p>}
      {datos && conDatos.length < 2 && <p className="notice en-alerta">{t.evo_un_curso}</p>}
      {datos && metrica.tipo === "bloque" && (
        <section className="block">
          {datos.serie.map((p) => {
            const aviso = otraEscala.has(p.curso);
            if (p.sin_datos || !p.total) {
              return <div key={p.curso} className="en-bar"><span>{p.curso}</span><span className="en-track" /><span className="en-val">{t.sin_datos}</span></div>;
            }
            return (
              <div key={p.curso} className={aviso ? "en-evo-aparte" : undefined}>
                <Barra etiqueta={p.curso} fila={p.total} />
                {aviso && <p className="notice en-alerta">{t.evo_aviso_escala(p.curso, textoEscala(p.escala))}</p>}
              </div>
            );
          })}
          <p className="en-notas-tabla">{leyendaAnonimato(perfil.rol)}</p>
        </section>
      )}
      {datos && metrica.tipo !== "bloque" && (
        <section className="block">
          <table className="doc-table">
            <thead>
              <tr>
                <th>{t.evo_curso}</th>
                {metrica.tipo === "recomendacion" && <><th>{t.evo_nps}</th><th>{t.evo_media_col}</th><th>{t.evo_escala}</th></>}
                <th>{t.evo_personas}</th>
              </tr>
            </thead>
            <tbody>
              {datos.serie.map((p) => {
                const fila = p.total;
                const escala = p.escala ?? (p.escalas?.length === 1 ? p.escalas[0] : undefined);
                const oculto = !fila || p.sin_datos || fila.suprimido;
                const celda = (x: ReactNode) => oculto ? (fila && !p.sin_datos ? <Oculto fila={fila} /> : t.sin_datos) : x;
                return (
                  <tr key={p.curso} className={otraEscala.has(p.curso) ? "en-evo-fila-aparte" : undefined}>
                    <td>{p.curso}</td>
                    {metrica.tipo === "recomendacion" && <>
                      <td>{celda(f.nps(fila?.nps ?? 0))}</td>
                      <td>{celda(f.recomendacion(fila?.media ?? 0))}</td>
                      <td>{textoEscala(escala) ?? ""}{otraEscala.has(p.curso) && <> · <strong>{t.evo_escala_cambio}</strong></>}</td>
                    </>}
                    <td>{celda(<>{f.recuento(fila?.n ?? 0)}{fila && <MarcaMenos5 fila={fila} />}</>)}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {datos.serie.filter((p) => otraEscala.has(p.curso)).map((p) => (
            <p key={p.curso} className="notice en-alerta">{t.evo_aviso_escala(p.curso, textoEscala(p.escala ?? (p.escalas?.length === 1 ? p.escalas[0] : undefined)))}</p>
          ))}
          <p className="en-notas-tabla">{leyendaAnonimato(perfil.rol)}</p>
        </section>
      )}
    </div>
  );
}
