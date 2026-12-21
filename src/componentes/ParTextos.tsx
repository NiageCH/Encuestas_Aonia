// Un texto en español y en inglés con su botón de guardar (textos editables de la Fase 2).

import { useEffect, useState, type FormEvent } from "react";
import { t } from "../i18n";

export function ParTextos({ titulo, ayuda, es, en, maximo, filas = 4, editable, sinIngles, ejemplo, ejemploEn, alGuardar }: {
  titulo: string; ayuda?: string; es: string | null; en: string | null; maximo: number; filas?: number; editable: boolean;
  sinIngles?: boolean; ejemplo?: string; ejemploEn?: string | null; alGuardar: (es: string, en: string) => Promise<unknown>;
}) {
  const [vEs, setEs] = useState(es ?? "");
  const [vEn, setEn] = useState(en ?? "");
  useEffect(() => { setEs(es ?? ""); setEn(en ?? ""); }, [es, en]);
  const cambiado = vEs !== (es ?? "") || vEn !== (en ?? "");
  const enviar = (e: FormEvent) => { e.preventDefault(); alGuardar(vEs, vEn); };
  return (
    <form className="en-par-textos" onSubmit={enviar}>
      <h4>{titulo}</h4>
      {ayuda && <p className="en-hint">{ayuda}</p>}
      <div className={sinIngles ? undefined : "en-par-columnas"}>
        <label>{sinIngles ? <span className="en-sr">{t.txt_es}</span> : t.txt_es}
          <textarea rows={filas} maxLength={maximo} value={vEs} placeholder={ejemplo} disabled={!editable} onChange={(e) => setEs(e.target.value)} />
        </label>
        {!sinIngles && (
          <label>{t.txt_en}
            <textarea rows={filas} maxLength={maximo} value={vEn} placeholder={ejemploEn ?? undefined} disabled={!editable} lang="en" onChange={(e) => setEn(e.target.value)} />
          </label>
        )}
      </div>
      {editable && <div className="en-botonera"><button type="submit" className="btn primary" disabled={!cambiado}>{t.txt_guardar}</button></div>}
    </form>
  );
}
