// Acceso con correo y contraseña (alta solo por invitación) y petición de enlace para
// recuperar la contraseña (§7.5). Con el acceso con Microsoft encendido (§7.11), el Colegio entra con Microsoft y el
// formulario queda para las cuentas de Niage y la de emergencia.

import { useEffect, useState, type FormEvent } from "react";
import { errorVuelta } from "../data/cliente";
import { accesoMicrosoft, entrar, entrarConMicrosoft, pedirRecuperacion } from "../data/sesion";
import { t } from "../i18n";

/** Mensaje para un error de la vuelta de Microsoft: los rechazos del servidor ya vienen en español. */
export function textoErrorMicrosoft(error: string | null): string | null {
  if (!error) return null;
  return t.ms_rechazos.find((m) => error.includes(m)) ?? t.ms_error;
}

export function Acceso({ mensaje }: { mensaje?: string | null }) {
  const [correo, setCorreo] = useState("");
  const [contrasena, setContrasena] = useState("");
  const [enviando, setEnviando] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [recuperar, setRecuperar] = useState(false);
  const [enviado, setEnviado] = useState(false);
  const [microsoft, setMicrosoft] = useState(false);
  const [yendo, setYendo] = useState(false);
  const [errorMs, setErrorMs] = useState(textoErrorMicrosoft(errorVuelta));
  useEffect(() => { accesoMicrosoft().then(setMicrosoft); }, []);

  async function conMicrosoft() {
    setYendo(true);
    setErrorMs(null);
    try { await entrarConMicrosoft(); } catch { setErrorMs(t.ms_error); setYendo(false); }
  }

  async function enviar(e: FormEvent) {
    e.preventDefault();
    setEnviando(true);
    setError(null);
    try {
      if (recuperar) {
        await pedirRecuperacion(correo.trim());
        setEnviado(true);
        return;
      }
      await entrar(correo.trim(), contrasena);
    } catch {
      setError(t.error_acceso);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <div className="page narrow">
      <p className="eyebrow">{t.acceso_eyebrow}</p>
      <h1>🔐 {t.acceso_titulo}</h1>
      <p className="lead">{microsoft ? t.ms_lead : t.acceso_lead}</p>
      {mensaje && <p className="notice en-alerta">{mensaje}</p>}
      {microsoft && (
        <div className="card en-form">
          <button type="button" className="btn primary" onClick={conMicrosoft} disabled={yendo}>{yendo ? t.ms_yendo : t.ms_entrar}</button>
          {errorMs && <p className="en-error" role="alert">{errorMs}</p>}
        </div>
      )}
      {microsoft && <h2 className="en-acceso-otras">{t.ms_otras}</h2>}
      <form className="card en-form" onSubmit={enviar}>
        {recuperar && <p className="en-hint" style={{ margin: 0 }}>{t.recuperar_lead}</p>}
        <label>{t.correo}
          <input type="email" name="correo" autoComplete="username" required value={correo} onChange={(e) => setCorreo(e.target.value)} />
        </label>
        {!recuperar && (
          <label>{t.contrasena}
            <input type="password" name="contrasena" autoComplete="current-password" required value={contrasena} onChange={(e) => setContrasena(e.target.value)} />
          </label>
        )}
        {error && <p className="en-error" role="alert">{error}</p>}
        {enviado && <p className="notice en-alerta en-alerta-pos" role="status" style={{ margin: 0 }}>{t.recuperar_enviado}</p>}
        <button className="btn primary" type="submit" disabled={enviando || enviado}>
          {recuperar ? t.recuperar_boton : enviando ? t.entrando : t.entrar}
        </button>
        <button type="button" className="en-enlace" onClick={() => { setRecuperar(!recuperar); setEnviado(false); setError(null); }}>
          {recuperar ? t.recuperar_volver : t.recuperar_enlace}
        </button>
      </form>
    </div>
  );
}
