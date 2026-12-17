// «Otras encuestas» (Fase 2, docs/FASE2_ESPECIFICACION.md §12): resultados de cualquier encuesta cerrada que no es de
// satisfacción. Por bloque y pregunta, con su distribución y media, con el mismo motor que la Fase 1 (mínimo de 5,
// supresión complementaria y permisos), filtros de uno en uno y exportación CSV y PDF. Las preguntas por asignatura
// solo se ven agregadas: nunca por asignatura ni por docente.

import { useEffect, useMemo, useState } from "react";
import { useAyuda } from "../componentes/Ayuda";
import { Exportar } from "../componentes/Exportar";
import { IndicadorRecomendacion, Indicador, lineasOculto, Ranking } from "../componentes/Graficos";
import { Migas } from "../componentes/Marco";
import { Oculto } from "../componentes/Oculto";
import { detalleDe, opciones as cargarOpciones, otrasEncuestas, resultadosDe, type Fila, type Filtro, type OtraEncuesta, type PreguntaOtra } from "../data/resultados";
import type { Perfil } from "../data/sesion";
import { textoParteOculta } from "../etiquetas";
import { celdas, notasComunes, num, tablaDistribucion, tablaRecomendacion, tablaValorado, textoOculto, txt, type Exportacion, type Tabla, type Valor } from "../exportacion/modelo";
import * as f from "../formato";
import { t } from "../i18n";
import { textoSobre, tonosEscala } from "../paleta";

const ETAPAS = ["infantil", "primaria", "pai", "bachillerato"] as const;
const SEGMENTOS: { clave: string; filtro: Partial<Filtro>; texto: string }[] = [
  { clave: "", filtro: {}, texto: t.per_todos },
  { clave: "docentes", filtro: { docente: true }, texto: t.per_docentes },
  { clave: "no_docentes", filtro: { docente: false }, texto: t.per_no_docentes },
  { clave: "primer_ano", filtro: { antiguedad: "primer_ano" }, texto: t.per_primer_ano },
  { clave: "mas_de_un_ano", filtro: { antiguedad: "mas_de_un_ano" }, texto: t.per_mas_de_un_ano },
];

/** Etiquetas de una escala: las de la pregunta o, en las de 1 a 6, las genéricas de acuerdo. */
export function etiquetasEscala(p: Pick<PreguntaOtra, "min" | "max" | "etiquetas">): string[] {
  if (p.etiquetas?.es?.length) return p.etiquetas.es;
  if (p.min === 1 && p.max === 6) return t.escala_acuerdo_fam;
  return Array.from({ length: (p.max ?? 0) - (p.min ?? 0) + 1 }, (_, i) => String((p.min ?? 0) + i));
}

interface Datos {
  personas: Fila;
  grupos: Fila[];
  bloques: { codigo: string; nombre: string; media: Fila | null; preguntas: { p: PreguntaOtra; fila: Fila }[] }[];
  recomendacion: Fila | null;
  selecciones: { p: PreguntaOtra; fila: Fila; textos: Record<string, string> }[];
}

export function OtrasEncuestas({ perfil }: { perfil: Perfil }) {
  const [lista, setLista] = useState<OtraEncuesta[] | null>(null);
  const [elegida, setElegida] = useState("");
  const [filtroExtra, setFiltroExtra] = useState<{ clave: string; filtro: Partial<Filtro>; texto: string }>({ clave: "", filtro: {}, texto: "" });
  const [datos, setDatos] = useState<Datos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fija = perfil.rol === "coordinacion" ? perfil.etapa : null;

  useEffect(() => {
    otrasEncuestas().then((l) => { setLista(l); setElegida((x) => x || (l[0] ? `${l[0].curso}|${l[0].codigo}` : "")); }).catch(() => setError(t.error_datos));
  }, []);
  const enc = useMemo(() => lista?.find((x) => `${x.curso}|${x.codigo}` === elegida) ?? null, [lista, elegida]);
  useEffect(() => { setFiltroExtra({ clave: "", filtro: {}, texto: "" }); }, [elegida]);

  const filtro: Filtro | null = enc ? { colectivo: enc.colectivo, cuestionario: enc.codigo, ...filtroExtra.filtro } : null;

  useEffect(() => {
    if (!enc || !filtro) return;
    let vigente = true;
    setDatos(null); setError(null);
    const base: Filtro = { colectivo: enc.colectivo, cuestionario: enc.codigo };
    (async () => {
      const preguntas = enc.bloques.flatMap((b) => b.preguntas);
      const rec = preguntas.find((p) => p.tipo === "recomendacion");
      const sels = preguntas.filter((p) => p.tipo === "seleccion_multiple" || p.tipo === "opcion_unica");
      const [personas, grupos, bloques, recomendacion, selecciones] = await Promise.all([
        resultadosDe(enc.curso, filtro, { tipo: "personas" }),
        enc.colectivo === "alumnos" ? resultadosDe(enc.curso, base, { tipo: "personas" }, ["grupo"]) : null,
        Promise.all(enc.bloques.map(async (b) => {
          const escalas = b.preguntas.filter((p) => p.tipo === "escala");
          if (escalas.length === 0) return { codigo: b.codigo, nombre: b.nombre, media: null, preguntas: [] };
          const [media, detalle] = await Promise.all([
            b.entra_en_media ? resultadosDe(enc.curso, filtro, { tipo: "bloque", codigo: b.codigo }).then((r) => r.total) : Promise.resolve(null),
            detalleDe(enc.curso, filtro, b.codigo),
          ]);
          const porCodigo = new Map(detalle.map((d) => [d.codigo, d.resultado.total]));
          return { codigo: b.codigo, nombre: b.nombre, media,
                   preguntas: escalas.filter((p) => porCodigo.has(p.codigo)).map((p) => ({ p, fila: porCodigo.get(p.codigo)! })) };
        })),
        rec ? resultadosDe(enc.curso, filtro, { tipo: "recomendacion" }).then((r) => r.total) : null,
        Promise.all(sels.map(async (p) => ({ p, fila: (await resultadosDe(enc.curso, filtro, { tipo: "seleccion", codigo: p.codigo })).total,
                                              textos: await cargarOpciones(p.codigo) }))),
      ]);
      if (!vigente) return;
      setDatos({ personas: personas.total, grupos: grupos?.partes.filter((g) => g.clave.grupo !== "(sin dato)") ?? [], bloques, recomendacion, selecciones });
    })().catch(() => vigente && setError(t.error_datos));
    return () => { vigente = false; };
  }, [elegida, filtroExtra.clave]);

  async function preparar(): Promise<Exportacion> {
    const d = datos!; const e = enc!;
    const tablas: Tabla[] = [{
      titulo: t.indicadores, columnas: [t.exp_col_indicador, t.exp_col_valor, t.exp_col_personas],
      filas: [[txt(t.k_respuestas), ...celdas(d.personas, ["n", "n"])],
              ...d.bloques.filter((b) => b.media).map((b) => [txt(`${b.nombre} (media)`), ...celdas(b.media!, ["media", "personas"])] as Valor[])],
    }];
    for (const b of d.bloques) {
      if (b.preguntas.length === 0) continue;
      const max = Math.max(...b.preguntas.map((x) => x.p.max ?? 0)); const min = Math.min(...b.preguntas.map((x) => x.p.min ?? 1));
      const valores = Array.from({ length: max - min + 1 }, (_, i) => min + i);
      tablas.push({
        titulo: `${t.detalle}: ${b.nombre}`,
        columnas: [t.exp_col_pregunta, t.exp_col_valoraciones, t.exp_col_media, ...valores.map(String), t.exp_col_nsnc],
        filas: b.preguntas.map(({ p, fila }) => fila.suprimido
          ? [txt(p.texto), ...Array.from({ length: valores.length + 3 }, (): Valor => ({ oculto: textoOculto(fila) }))]
          : [txt(p.texto), num(fila.n ?? 0), num(fila.media ?? 0, 2), ...valores.map((v) => num(fila.distribucion?.[String(v)] ?? 0)), num(fila.ns_nc ?? 0)]),
        notas: [t.exp_nota_detalle(etiquetasEscala(b.preguntas[0].p).map((x, i) => `${min + i} ${x}`).join(" · "))],
      });
    }
    const rec = e.bloques.flatMap((b) => b.preguntas).find((x) => x.tipo === "recomendacion");
    if (d.recomendacion && rec) {
      tablas.push(tablaRecomendacion(t.recomendacion, t.panel_colectivo[e.colectivo], `${rec.min} a ${rec.max}`, d.recomendacion));
      tablas.push(tablaDistribucion(d.recomendacion, rec.min ?? 0));
    }
    for (const s of d.selecciones) tablas.push(tablaValorado(s.p.texto, s.fila, s.textos));
    return {
      vista: "otras", titulo: e.titulo,
      filtros: [[t.otras_encuesta, `${e.titulo} (${e.curso})`], ...(filtroExtra.clave ? [[t.otras_filtro, filtroExtra.texto] as [string, string]] : [])],
      archivo: [t.nav_otras, e.titulo, ...(filtroExtra.clave ? [filtroExtra.texto] : [])],
      tablas, notas: [t.otras_nota_asignatura, ...notasComunes()],
    };
  }

  return (
    <div className="page">
      <Migas actual={t.nav_otras} />
      <p className="eyebrow">{t.alu_eyebrow}</p>
      <h1>🧾 {t.nav_otras}</h1>
      <p className="lead">{t.otras_lead}</p>
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {lista && lista.length === 0 && <p className="notice en-alerta">{t.otras_ninguna}</p>}
      {lista && lista.length > 0 && (
        <div className="card en-filters en-noprint">
          <label><span>{t.otras_encuesta}</span>
            <span className="en-select"><select value={elegida} onChange={(e) => setElegida(e.target.value)}>
              {lista.map((x) => <option key={`${x.curso}|${x.codigo}`} value={`${x.curso}|${x.codigo}`}>{x.curso} · {x.titulo}</option>)}
            </select></span>
          </label>
          {enc?.colectivo === "alumnos" && (
            <label><span>{t.grupo}</span>
              <span className="en-select"><select value={filtroExtra.clave} disabled={!datos}
                onChange={(e) => setFiltroExtra(e.target.value ? { clave: e.target.value, filtro: { grupo: e.target.value }, texto: `${t.grupo} ${e.target.value}` } : { clave: "", filtro: {}, texto: "" })}>
                <option value="">{t.todos_grupos}</option>
                {datos?.grupos.map((g) => <option key={g.clave.grupo} value={g.clave.grupo}>{g.clave.grupo}{g.suprimido ? ` (${g.motivo === "menos_de_5" ? t.oculto_menos5 : t.oculto_compl})` : ""}</option>)}
              </select></span>
            </label>
          )}
        </div>
      )}
      {enc?.colectivo === "familias" && (
        <div className="chips en-noprint" role="group" aria-label={t.etapa}>
          {!fija && <button className={`chip${filtroExtra.clave === "" ? " on" : ""}`} onClick={() => setFiltroExtra({ clave: "", filtro: {}, texto: "" })}>{t.todas_etapas}</button>}
          {ETAPAS.filter((e) => !fija || e === fija).map((e) => (
            <button key={e} className={`chip${filtroExtra.clave === e ? " on" : ""}`}
                    onClick={() => setFiltroExtra({ clave: e, filtro: { etapa: e }, texto: t.etapas[e] })}>{t.etapas[e]}</button>
          ))}
        </div>
      )}
      {enc?.colectivo === "personal" && (
        <div className="chips en-noprint" role="group" aria-label={t.per_filtro}>
          {SEGMENTOS.map((s) => <button key={s.clave} className={`chip${filtroExtra.clave === s.clave ? " on" : ""}`} onClick={() => setFiltroExtra(s)}>{s.texto}</button>)}
        </div>
      )}
      {enc && <Exportar preparar={preparar} disabled={!datos} />}
      {enc && !datos && !error && <p className="en-cargando">{t.cargando}</p>}

      {enc && datos && (
        <>
          {datos.personas.suprimido && filtroExtra.clave && (enc.colectivo === "familias" || enc.colectivo === "alumnos") && (
            <p className="notice en-alerta">{textoParteOculta(datos.personas.motivo, enc.curso, enc.colectivo, filtroExtra.texto.replace(`${t.grupo} `, ""))}</p>
          )}
          <div className="en-kpis">
            <Indicador destacado etiqueta={t.k_respuestas} fila={datos.personas} explicacion={t.tip_k_respuestas}
              valor={(x) => f.recuento(x.n!)} detalle={() => t.k_respuestas_d} />
            {datos.recomendacion && <IndicadorRecomendacion etiqueta={t.k_recomendacion} fila={datos.recomendacion} />}
          </div>
          {datos.bloques.filter((b) => b.preguntas.length > 0).map((b) => (
            <section key={b.codigo} className="card en-otras-bloque">
              <h2 className="section-title" style={{ marginTop: 0 }}>{b.nombre}</h2>
              {b.media && <p className="en-hint">{t.otras_media_bloque}: {b.media.suprimido ? <Oculto fila={b.media} /> : <strong>{f.media(b.media.media!)}</strong>}
                {!b.media.suprimido && ` · ${t.tip_personas(f.recuento(b.media.n_personas ?? b.media.n!))}`}</p>}
              {b.preguntas.some((x) => x.p.por_asignatura) && <p className="en-hint">{t.otras_nota_asignatura}</p>}
              {b.preguntas.map(({ p, fila }) => <FilaEscala key={p.codigo} p={p} fila={fila} />)}
            </section>
          ))}
          {datos.selecciones.map((s) => (
            <section key={s.p.codigo} className="card en-otras-bloque">
              <h3>{s.p.texto}</h3>
              <Ranking fila={s.fila} textos={s.textos} />
            </section>
          ))}
          <p className="notice en-alerta" style={{ marginTop: "1.4rem" }}>{t.leyenda_oculto} {t.aviso_cierre}</p>
        </>
      )}
    </div>
  );
}

/** Una pregunta de escala con cualquier número de valores: reparto en una barra, media, valoraciones y NS/NC. */
function FilaEscala({ p, fila }: { p: PreguntaOtra; fila: Fila }) {
  const ayuda = useAyuda();
  const etiquetas = etiquetasEscala(p);
  if (fila.suprimido) {
    return <div className="en-item en-con-ayuda" {...ayuda([p.texto, lineasOculto(fila)])}><span>{p.texto}</span><span /><span className="n"><Oculto fila={fila} /></span><span /><span /></div>;
  }
  const n = fila.n ?? 0;
  const valores = Array.from({ length: (p.max ?? 0) - (p.min ?? 0) + 1 }, (_, i) => (p.min ?? 0) + i);
  const tonos = tonosEscala(p.min ?? 0, p.max ?? 0);   // paleta: bajos en negativo, altos en positivo, en proporción
  const lineas = [p.texto, t.tip_media(f.media(fila.media!)),
    ...valores.map((v, i) => `${v} · ${etiquetas[i] ?? ""}: ${f.recuento(fila.distribucion?.[String(v)] ?? 0)} (${f.porcentaje(n ? (100 * (fila.distribucion?.[String(v)] ?? 0)) / n : 0)})`),
    ...(fila.ns_nc ? [t.tip_nsnc(f.recuento(fila.ns_nc))] : [])];
  return (
    <div className="en-item en-con-ayuda" {...ayuda(lineas)}>
      <span>{p.texto}</span>
      <span className="en-reparto-escala" aria-hidden="true">
        {valores.map((v, i) => {
          const c = fila.distribucion?.[String(v)] ?? 0;
          const pct = (100 * c) / n;
          return c ? (
            <span key={v} className="en-cifra" style={{ width: `${pct}%`, background: tonos[i], color: textoSobre(tonos[i]) }}>
              {pct >= 9 ? Math.round(pct) : null}
            </span>
          ) : null;
        })}
      </span>
      <span className="n"><strong>{f.media(fila.media!)}</strong><small> / {p.max}</small></span>
      <span className="n">{f.recuento(n)}</span>
      <span className="n">{fila.ns_nc ? f.recuento(fila.ns_nc) : ""}</span>
    </div>
  );
}
