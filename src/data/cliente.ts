// Única puerta al backend. Si el colegio decide poner su propio backend, se sustituye
// src/data/ sin tocar las vistas.

import { createClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const clave = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;

if (!url || !clave) {
  throw new Error("Faltan VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY (ver .env.example)");
}

// Los enlaces de invitación y de recuperación de contraseña llegan con los tokens en el «#»
// de la dirección (type=invite o type=recovery). Se lee aquí, antes de que el cliente los
// consuma, para pedir la contraseña nueva al entrar.
export const tipoEnlace: "invite" | "recovery" | null = (() => {
  const tipo = new URLSearchParams(window.location.hash.replace(/^#/, "")).get("type");
  return tipo === "invite" || tipo === "recovery" ? tipo : null;
})();

// Vuelta de Microsoft sin sesión (rechazada por el servidor o cancelada): llega con «error_description» en el «#».
export const errorVuelta: string | null = (() => {
  const p = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  return p.get("error") ? (p.get("error_description") ?? p.get("error")) : null;
})();
if (errorVuelta) window.history.replaceState(null, "", window.location.pathname + window.location.search);

export const supabase = createClient(url, clave, {
  auth: { persistSession: true, autoRefreshToken: true },
});

/** Curso que muestran las vistas de resultados e informes. Lo fija App con el selector de curso
 *  (src/componentes/SelectorCurso.tsx) antes de pintar las vistas, que se vuelven a montar al cambiarlo. */
let cursoVista = "2025/26";
export const curso = () => cursoVista;
export function fijarCurso(c: string) { cursoVista = c; }
