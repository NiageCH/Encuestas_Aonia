// Hoja de códigos QR de los enlaces de una encuesta (Fase 2, §5.3): una tarjeta por grupo para imprimir y recortar,
// o un grupo cada vez a pantalla completa para proyectar en clase. El código se genera en el navegador, sin
// peticiones externas. Cada enlace es del grupo, nunca de una persona.

import qrcode from "qrcode-generator";
import { useEffect, useState } from "react";
import { direccionEnlace, type Enlace } from "../data/encuestas";
import { t } from "../i18n";

/** Código QR como SVG (cuadrados oscuros), sin HTML incrustado. */
export function CodigoQR({ texto, tam = 220 }: { texto: string; tam?: number }) {
  const qr = qrcode(0, "M");
  qr.addData(texto);
  qr.make();
  const n = qr.getModuleCount();
  let d = "";
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (qr.isDark(y, x)) d += `M${x + 2},${y + 2}h1v1h-1z`;
  return (
    <svg className="en-qr" width={tam} height={tam} viewBox={`0 0 ${n + 4} ${n + 4}`} role="img" aria-label={t.qr_codigo} shapeRendering="crispEdges">
      <rect width={n + 4} height={n + 4} fill="#fff" />
      <path d={d} fill="#000" />
    </svg>
  );
}

export function HojaQR({ titulo, enlaces, alCerrar }: { titulo: string; enlaces: Enlace[]; alCerrar: () => void }) {
  const activos = enlaces.filter((e) => e.activo);
  const [modo, setModo] = useState<"imprimir" | "proyectar">("imprimir");
  const [i, setI] = useState(0);

  useEffect(() => {
    document.body.classList.add("en-imprimiendo-qr");
    const tecla = (e: KeyboardEvent) => {
      if (e.key === "Escape") alCerrar();
      if (e.key === "ArrowRight") setI((x) => Math.min(x + 1, activos.length - 1));
      if (e.key === "ArrowLeft") setI((x) => Math.max(x - 1, 0));
    };
    window.addEventListener("keydown", tecla);
    return () => { document.body.classList.remove("en-imprimiendo-qr"); window.removeEventListener("keydown", tecla); };
  }, [alCerrar, activos.length]);

  const actual = activos[i];
  return (
    <div className="en-qr-fondo" role="dialog" aria-modal="true" aria-label={t.qr_titulo}>
      <div className="en-previa-barra en-noprint">
        <strong>{t.qr_titulo}</strong>
        <span className="chips tight">
          <button type="button" className={`chip${modo === "imprimir" ? " on" : ""}`} onClick={() => setModo("imprimir")}>{t.qr_imprimir}</button>
          <button type="button" className={`chip${modo === "proyectar" ? " on" : ""}`} onClick={() => setModo("proyectar")}>{t.qr_proyectar}</button>
        </span>
        {modo === "imprimir" && <button type="button" className="btn primary" onClick={() => window.print()}>🖨️ {t.qr_imprimir_boton}</button>}
        <button type="button" className="btn" onClick={alCerrar}>{t.enc_cerrar_previa}</button>
      </div>
      {activos.length === 0 && <p className="en-previa-aviso">{t.qr_sin_enlaces}</p>}
      {modo === "imprimir" ? (
        <div className="en-qr-hoja">
          {activos.map((e) => (
            <div key={e.id} className="en-qr-tarjeta">
              <p className="en-qr-titulo">{titulo}</p>
              <p className="en-qr-grupo">{e.grupo ?? t.enc_enlace_unico}</p>
              <CodigoQR texto={direccionEnlace(e.token)} />
              <p className="en-qr-instr">{t.qr_instrucciones}</p>
              <p className="en-qr-dir">{direccionEnlace(e.token)}</p>
            </div>
          ))}
        </div>
      ) : actual && (
        <div className="en-qr-proyectar">
          <p className="en-qr-titulo">{titulo}</p>
          <p className="en-qr-grupo grande">{actual.grupo ?? t.enc_enlace_unico}</p>
          <CodigoQR texto={direccionEnlace(actual.token)} tam={420} />
          <p className="en-qr-instr">{t.qr_instrucciones}</p>
          <div className="en-botonera en-noprint">
            <button type="button" className="btn" disabled={i === 0} onClick={() => setI(i - 1)}>← {t.qr_anterior}</button>
            <span>{i + 1} / {activos.length}</span>
            <button type="button" className="btn" disabled={i === activos.length - 1} onClick={() => setI(i + 1)}>{t.qr_siguiente} →</button>
          </div>
        </div>
      )}
    </div>
  );
}
