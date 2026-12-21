// Textos comunes (Fase 2): el aviso de privacidad que usan las encuestas sin uno propio y las partes editables del correo
// de informes. Solo administración. El resto del correo (enlace personal, caducidad, no reenviar) es fijo.

import { useEffect, useState } from "react";
import { Migas } from "../componentes/Marco";
import { ParTextos } from "../componentes/ParTextos";
import { guardarTextoComun, MAXIMO, textosComunes, type ClaveComun, type TextosComunes as Datos } from "../data/textos";
import { t } from "../i18n";
import { aHash } from "../navegacion";

export function TextosComunes() {
  const [datos, setDatos] = useState<Datos | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const recargar = () => textosComunes().then(setDatos).catch((e) => setError((e as Error).message || t.error_datos));
  useEffect(() => { recargar(); }, []);
  async function guardar(clave: ClaveComun, es: string, en: string) {
    setError(null); setAviso(null);
    try { await guardarTextoComun(clave, es, en); setAviso(t.txt_ok); await recargar(); } catch (e) { setError((e as Error).message || t.error_datos); }
  }
  return (
    <div className="page">
      <Migas actual={t.nav_encuestas} />
      <p className="eyebrow"><a href={aHash({ seccion: "/encuestas" })}>← {t.nav_encuestas}</a></p>
      <h1>📝 {t.txt_titulo}</h1>
      <p className="lead">{t.txt_lead}</p>
      {aviso && <p className="notice en-alerta en-alerta-pos" role="status">{aviso}</p>}
      {error && <p className="notice en-alerta en-alerta-neg" role="alert">{error}</p>}
      {!datos && !error && <p className="en-cargando">{t.cargando}</p>}
      {datos && (
        <>
          <section className="card">
            <ParTextos titulo={t.txt_privacidad} ayuda={t.txt_privacidad_comun_ayuda} es={datos.privacidad.es} en={datos.privacidad.en}
                       maximo={MAXIMO.privacidad} filas={8} editable alGuardar={(es, en) => guardar("privacidad", es, en)} />
          </section>
          <section className="card">
            <h3 style={{ marginTop: 0 }}>{t.txt_correo}</h3>
            <p className="en-hint">{t.txt_correo_ayuda}</p>
            <ParTextos titulo={t.txt_correo_parrafo} ayuda={t.txt_correo_parrafo_ayuda} es={datos.correo_informes_parrafo.es} en={null} sinIngles
                       maximo={MAXIMO.correo_informes_parrafo} editable ejemplo={t.txt_correo_parrafo_ej} alGuardar={(es) => guardar("correo_informes_parrafo", es, "")} />
            <ParTextos titulo={t.txt_correo_firma} es={datos.correo_informes_firma.es} en={null} sinIngles filas={2}
                       maximo={MAXIMO.correo_informes_firma} editable alGuardar={(es) => guardar("correo_informes_firma", es, "")} />
            <details className="en-dsc-zip"><summary>{t.txt_correo_muestra}</summary>
              <pre className="en-correo-muestra">{t.txt_correo_ejemplo(datos.correo_informes_parrafo.es, datos.correo_informes_firma.es)}</pre>
            </details>
          </section>
        </>
      )}
    </div>
  );
}
