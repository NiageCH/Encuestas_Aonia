// Encuestas abiertas y su participación (Fase 2, §7), en el panel de Inicio: sin resultados hasta el cierre.
// Administración y dirección ven todas; la coordinación, las de alumnos de su etapa (lo decide el servidor).

import { useEffect, useState } from "react";
import { seguimiento, seguimientoLista, type Seguimiento } from "../data/encuestas";
import { t } from "../i18n";
import { aHash } from "../navegacion";

export function Participacion() {
  const [lista, setLista] = useState<{ titulo: string; curso: string; s: Seguimiento }[]>([]);
  useEffect(() => {
    seguimientoLista()
      .then((xs) => Promise.all(xs.map(async (x) => ({ titulo: x.titulo, curso: x.curso, s: await seguimiento(x.id) }))))
      .then(setLista)
      .catch(() => setLista([]));
  }, []);
  if (lista.length === 0) return null;
  return (
    <section className="card en-participacion">
      <h3 style={{ marginTop: 0 }}>{t.enc_abiertas}</h3>
      <p className="en-hint">{t.enc_abiertas_lead}</p>
      <ul className="en-seg-lista">
        {lista.map((x) => (
          <li key={x.titulo}><span>{x.titulo}</span><b>{t.enc_total_recibidas(x.s.total)}</b></li>
        ))}
      </ul>
      {[...new Set(lista.map((x) => x.curso))].map((c) => (
        <p key={c} style={{ margin: ".6rem 0 0" }}><a href={aHash({ seccion: "/campana", curso: c })}>{t.cam_ver_participacion} {c} →</a></p>
      ))}
    </section>
  );
}
