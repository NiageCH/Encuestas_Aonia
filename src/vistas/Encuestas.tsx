// Gestión de encuestas (Fase 2, docs/FASE2_ESPECIFICACION.md §3 y §4): cuestionarios por curso, duplicado
// del curso anterior y editor. Solo administradores; el servidor lo comprueba en cada RPC.

import { useEffect, useState } from "react";
import { Migas } from "../componentes/Marco";
import { NuevaEncuesta } from "../componentes/NuevaEncuesta";
import { avisosGrupos } from "../coberturaGrupos";
import { coberturaGrupos, cursoSiguiente, duplicarCurso, encuestas, type GrupoCobertura, type ResumenCuestionario } from "../data/encuestas";
import { t } from "../i18n";
import { aHash, type Pestana } from "../navegacion";
import { EditorCuestionario } from "./EditorCuestionario";

export function Encuestas({ id, pestana }: { id?: number; pestana?: Pestana }) {
  if (id) return <EditorCuestionario id={id} pestana={pestana ?? "contenido"} />;
  return <ListaEncuestas />;
}

function ListaEncuestas() {
  const [lista, setLista] = useState<ResumenCuestionario[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [ocupado, setOcupado] = useState(false);
  const [nueva, setNueva] = useState(false);
  const [cobertura, setCobertura] = useState<Record<string, GrupoCobertura[]>>({});

  async function recargar() {
    try {
      const l = (await encuestas()).cuestionarios;
      setLista(l);
      // Avisos de grupos solo en los cursos que se están preparando (con alguna encuesta de alumnos en borrador).
      const preparando = [...new Set(l.filter((c) => c.estado === "borrador" && c.colectivo === "alumnos").map((c) => c.curso))];
      setCobertura(Object.fromEntries(await Promise.all(preparando.map(async (cu) => [cu, await coberturaGrupos(cu)] as const))));
    } catch (e) { setError((e as Error).message || t.error_datos); }
  }
  useEffect(() => { recargar(); }, []);

  const cursos = [...new Set((lista ?? []).map((c) => c.curso))].sort().reverse();
  // Último curso con cuestionarios cerrados: de ahí se parte para preparar el siguiente.
  const ultimoCerrado = cursos.find((cu) => lista!.some((c) => c.curso === cu && c.estado === "cerrada"));
  const siguiente = ultimoCerrado ? cursoSiguiente(ultimoCerrado) : null;
  const siguienteVacio = siguiente && !(lista ?? []).some((c) => c.curso === siguiente);

  async function preparar() {
    if (!ultimoCerrado || !siguiente) return;
    setOcupado(true); setError(null); setAviso(null);
    try {
      await duplicarCurso(ultimoCerrado, siguiente);
      // Lo copiado y los siguientes pasos están en la página de la campaña del curso nuevo.
      window.location.hash = aHash({ seccion: "/campana", curso: siguiente });
    } catch (e) {
      setError((e as Error).message || t.error_datos);
    } finally {
      setOcupado(false);
    }
  }

  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow">{t.enc_eyebrow}</p>
      <h1>📝 {t.nav_encuestas}</h1>
      <p className="lead">{t.enc_lead}</p>
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {!lista && !error && <p className="en-cargando">{t.cargando}</p>}
      {lista && !nueva && (
        <p className="en-botonera"><button type="button" className="btn primary" onClick={() => setNueva(true)}>＋ {t.nueva_titulo}</button>
          <a className="btn" href={aHash({ seccion: "/textos" })}>📝 {t.txt_titulo}</a></p>
      )}
      {lista && nueva && <NuevaEncuesta lista={lista} cursoPorDefecto={siguiente ?? cursos[0] ?? "2026/27"} alCerrar={() => setNueva(false)} />}

      {siguienteVacio && ultimoCerrado && (
        <div className="card en-preparar">
          <h3>{t.enc_preparar(siguiente!)}</h3>
          <p className="en-hint">{t.enc_preparar_lead(ultimoCerrado, siguiente!)}</p>
          <button type="button" className="btn primary" onClick={preparar} disabled={ocupado}>
            {ocupado ? t.enc_preparando : t.enc_preparar_boton(ultimoCerrado, siguiente!)}
          </button>
        </div>
      )}

      {cursos.map((curso) => (
        <section key={curso}>
          <div className="en-curso-cab">
            <h2 className="section-title">{t.enc_curso(curso)}</h2>
            <span className="en-botonera">
              <a className="btn primary" href={aHash({ seccion: "/campana", curso })}>🗓️ {t.cam_boton(curso)}</a>
              <a className="btn" href={aHash({ seccion: "/asignacion", curso })}>🧑‍🏫 {t.asg_boton(curso)}</a>
              <a className="btn" href={aHash({ seccion: "/docentes", curso })}>🧑‍🏫 {t.prf_boton(curso)}</a>
              <a className="btn" href={aHash({ seccion: "/responsables", curso })}>🧭 {t.rsp_boton(curso)}</a>
            </span>
          </div>
          {cobertura[curso] && <ResumenGrupos curso={curso} cobertura={cobertura[curso]} />}
          <div className="tbl-wrap">
            <table className="doc-table en-tabla-enc">
              <thead>
                <tr><th>{t.enc_col_cuestionario}</th><th>{t.enc_col_colectivo}</th><th>{t.enc_col_estado}</th>
                  <th>{t.enc_col_preguntas}</th><th>{t.enc_col_ingles}</th><th>{t.enc_col_respuestas}</th><th><span className="en-sr">{t.usr_acciones}</span></th></tr>
              </thead>
              <tbody>
                {lista!.filter((c) => c.curso === curso).map((c) => (
                  <tr key={c.id}>
                    <td><strong>{c.titulo}</strong><br /><small className="en-hint">{c.codigo}{c.origen ? ` · ${t.enc_desde(c.origen)}` : ""}</small></td>
                    <td>{t.panel_colectivo[c.colectivo]}{c.etapa ? ` · ${t.etapas[c.etapa as keyof typeof t.etapas] ?? c.etapa}` : ""}</td>
                    <td><EstadoChip estado={c.estado} /> <span className={`en-tipo en-tipo-${c.tipo}`}>{t.enc_tipos_encuesta[c.tipo]}</span></td>
                    <td className="n">{c.preguntas}</td>
                    <td className="n">{c.paridad.en} / {c.paridad.total}</td>
                    <td className="n">{c.respuestas}</td>
                    <td className="en-acciones"><div className="en-acciones-fila">
                      <a className="btn" href={aHash({ seccion: "/encuestas", id: c.id })}>{c.estado === "borrador" ? t.enc_editar : t.enc_ver}</a>
                      {c.estado === "borrador" && <a className="btn primary" href={aHash({ seccion: "/encuestas", id: c.id, pestana: "publicacion" })}>{t.enc_publicar}</a>}
                      {c.estado === "publicada" && <a className="btn primary" href={aHash({ seccion: "/encuestas", id: c.id, pestana: "enlaces" })}>{t.enc_compartir}</a>}
                      {c.estado !== "borrador" && <a className="btn" href={aHash({ seccion: "/encuestas", id: c.id, pestana: "seguimiento" })}>{t.enc_participacion}</a>}
                    </div></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      ))}
    </div>
  );
}

/** Una línea por curso: grupos en dos encuestas de satisfacción o en ninguna, con enlace a la tabla grupo por grupo. */
function ResumenGrupos({ curso, cobertura }: { curso: string; cobertura: GrupoCobertura[] }) {
  const a = avisosGrupos(cobertura);
  const faltan = cobertura.filter((g) => !g.existe);
  if (cobertura.length === 0) return null;
  if (a.dos.length + a.ninguna.length + faltan.length === 0) return <p className="en-grupos-curso ok">✓ {t.grp_bien}</p>;
  return (
    <p className="notice en-alerta en-grupos-curso">
      {a.dos.length + a.ninguna.length > 0 && <>{t.grp_resumen(a.dos.length, a.ninguna.length)} ({[...a.dos, ...a.ninguna].map((g) => g.grupo).join(", ")}). </>}
      {faltan.length > 0 && <>{t.grp_faltan(faltan.length)} </>}
      <a href={aHash({ seccion: "/asignacion", curso })}>{t.grp_ver}</a>
    </p>
  );
}

export function EstadoChip({ estado }: { estado: ResumenCuestionario["estado"] }) {
  return <span className={`en-estado-enc en-estado-enc-${estado}`}>{t.enc_estados[estado]}</span>;
}
