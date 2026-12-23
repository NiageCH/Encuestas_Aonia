# Plataforma de encuestas de satisfacción · CIS-SFP

Aplicación web para que el equipo directivo del Colegio Internacional de Sevilla – San Francisco de Paula consulte los resultados de las encuestas de satisfacción de alumnos, familias y personal, con usuarios propios, permisos por rol e informes PDF por profesor y por responsable. Desarrolla Niage Technology (Rodrigo) para Aonia.

**Fase actual: 1** (resultados 2025/26). Fase 2: gestión y publicación de encuestas. Fase 3: histórico. Diseña la Fase 1 para que las otras dos se construyan encima.

La especificación completa está en `docs/ESPECIFICACION.md`. Léela antes de empezar cada paso del plan.

## Reglas que no se rompen

1. **Mínimo de 5 respuestas según el rol** (criterio confirmado por escrito por Mark el 28/10/2026; especificación §5.0), aplicado siempre en el servidor:
   - **Coordinación y el informe que recibe cada docente** (versión docente, también por su enlace personal): mínimo de 5 en todo resultado agregado **con supresión complementaria** (§5). Las combinaciones de filtros también lo cumplen.
   - **Dirección y administración:** ven todos los resultados, también los de menos de 5, con la marca «menos de 5» y su número de respuestas, sin supresión complementaria. En vistas, informes, CSV y PDF.
2. **Sin datos identificativos:** no se cargan IPs, identificadores de Encuesta Fácil, fechas de respuesta ni **sexo**. Las **respuestas abiertas** se cargan tal cual (desde el 28/10/2026, §7.9), **solo para Dirección y administración**, nunca para la coordinación ni en los informes del profesorado, sin enlace con las respuestas cerradas de la misma persona; cada consulta y exportación queda en el registro.
3. **Las respuestas individuales nunca se leen desde el cliente.** Solo RPC (`security definer`) que aplican permisos y el criterio de anonimato de cada rol. Única excepción: los textos de las respuestas abiertas, sueltos, para Dirección y administración (§7.9). Las exportaciones CSV y los PDF salen de esas mismas RPC.
4. **Nada de datos del colegio ni secretos en git.** Ni ficheros de encuestas, ni resultados agregados reales, ni claves. Todo eso vive en `datos_locales/` (ignorado) y en variables de entorno.
5. **Acceso con Microsoft (Entra ID) para el Colegio** (decisión del 04/11/2026, especificación §7.11), desde el paso a producción en las cuentas del Colegio; hasta entonces, correo y contraseña. Correo y contraseña solo para Niage y la cuenta de emergencia del Colegio. Sin altas automáticas: solo entra quien tiene perfil activo. Doble factor de Microsoft para todos y el nuestro también para administración. El informe de cada docente se abre siempre con la cuenta de Microsoft del destinatario. El correo puede salir por el servidor de correo del colegio (Microsoft 365). De SharePoint solo se leen ficheros.
6. **Estilo de la intranet CIS-SFP** (`referencia/plantilla-intranet-cis-sfp.html`): bloques A y B copiados tal cual, estilos propios con prefijo `en-`, sin peticiones externas. Colores: los de `:root` de la intranet y, para gráficos, indicadores y alertas, la paleta de `src/paleta.ts` (variables `--en-*`, también en los PDF), con sus reglas de uso (especificación, «Paleta»): solo petróleo y positivo como texto sobre blanco, alertas con el color en el borde o un fondo suave y texto oscuro, y cifras o etiquetas visibles en todos los gráficos.
7. **Español por defecto**, con todos los textos visibles en un diccionario `I18N.es`.
8. **Textos sin guiones largos como puntuación.** Rangos con "a" ("de 1 a 6").

## Arquitectura

- GitHub privado (organización Niage) · Vite + React + TypeScript · alojamiento web en Clever Cloud (París), entorno de pruebas en `encuestas-sfp.niage.eu`, desplegado con `npx clever-tools deploy` (despliegue automático desde GitHub, pendiente).
- Supabase (Irlanda, UE; proyecto `osxjfmnhcyybgffanlqo`, plan Free hasta las pruebas con el colegio): Auth (correo y contraseña, alta por invitación, doble factor obligatorio para administradores; con el paso a producción, Microsoft para el Colegio, §7.11), Postgres con RLS, RPC de agregación.
- Brevo como SMTP de Supabase Auth, configurado solo en el panel de Supabase (remitente provisional `encuestas@niage.eu`; previsto `encuestas@sfpaula.com`).
- ETL en Python (`etl/`), ejecutado en local por Niage con la clave de servicio de `.env`.
- Toda la lógica de datos del frontend en `src/data/`: el Colegio alojará e integrará la plataforma en su entorno (`docs/TRASPASO.md`).

## Estructura del repositorio

```
src/          frontend (vistas, componentes, src/data/ para el acceso a datos)
supabase/     migraciones, políticas RLS, funciones RPC, tests
etl/          carga de Encuesta Fácil, diccionario, plantillas Excel
docs/         ESPECIFICACION.md, PROGRESO.md, manuales
referencia/   plantilla de la intranet y mockups (sin datos reales)
datos_locales/  NO va a git: fuentes, validación y prototipo con datos reales
```

## Comandos

```sh
npm install          # dependencias (incluye la CLI de Supabase)
npm run db:start     # Supabase local (Docker), puertos 554xx
npm run db:reset     # recrea la base de datos con las migraciones
bash supabase/scripts/preparar_local.sh   # base local desde cero con los datos reales de 2025/26 y usuarios de prueba
npm run db:test      # tests pgTAP (supabase/tests); en la nube: npx supabase test db --linked
npm test             # tests del frontend (vitest)
.venv/bin/python -m unittest discover -s etl/tests   # tests del ETL (base local): conexión vigilada contra atascos del pooler, registro de la cuenta técnica
python3 supabase/scripts/probar_mfa_local.py   # prueba el doble factor del administrador
python3 supabase/scripts/probar_invitacion_local.py   # prueba invitaciones, contraseñas y permisos
python3 supabase/scripts/probar_restablecer_mfa_local.py   # restablecer el doble factor de otra persona, con el correo de aviso (con functions serve)
.venv/bin/python etl/cargar_2526.py            # carga 2025/26 (--ensayo: sin tocar la base de datos)
.venv/bin/python etl/cargar_curso.py --curso 2024/25 --fuentes CARPETA [--correspondencias JSON] [--ensayo]   # curso anterior casado con el diccionario (docs/FASE3_HISTORICO.md)
.venv/bin/python etl/validar_2526.py           # validación contra el prototipo (--remoto: la nube)
.venv/bin/python etl/verificar_informes_2526.py   # recálculo independiente de todos los informes, completa y destinatario (--remoto: la nube); tras cada carga y cada cambio en los informes
.venv/bin/python etl/borrar_2526.py            # borra el curso 2025/26 (sin --confirmar solo muestra el recuento)
.venv/bin/python etl/convertir_alexia_2526.py      # listado de Alexia → plantilla de asignación (datos_locales/)
.venv/bin/python etl/cargar_asignaciones.py RUTA.xlsx [--aplicar [--motivo "…"]]  # asignación de profesores: vista previa; aplica con la misma comprobación que la pantalla
.venv/bin/python etl/cargar_abiertas_2526.py         # respuestas abiertas de 2025/26 (--ensayo: solo el recuento, sin textos)
npx supabase functions serve                         # en local, para probar la Edge Function nueva enviar-informes (correo al buzón de pruebas)
.venv/bin/python etl/cargar_responsables.py          # jefes de departamento y del Equipo de Individuación (datos_locales/)
.venv/bin/python etl/cargar_informes_2526.py         # qué preguntas van en los informes de tutoría y de servicios (etl/informes_2526.py)
.venv/bin/python etl/cargar_tutores_2526.py          # tutor/a de cada grupo, desde la hoja «Tutores» de Alexia (--ensayo: solo el emparejamiento)
.venv/bin/python etl/comprobar_envio_real.py         # antes de pasar el envío al modo real (docs/ENVIO_REAL.md); solo lee (--remoto: la nube)
npm run dev                                    # frontend en http://127.0.0.1:5173
python3 supabase/scripts/crear_usuario_local.py CORREO CLAVE direccion   # usuario de prueba local
python3 scripts/extraer_plantilla.py           # regenera los bloques A y B de la plantilla
.venv/bin/python scripts/generar_recursos_pdf.py   # logos PNG y Raleway TTF para los PDF
```

Despliegue: orden y comandos en README («Despliegue») y `docs/DESPLIEGUE.md`. **Producción la alojan e integran el Colegio y su equipo técnico** (decisión del 14/12/2026): el traspaso, en `docs/TRASPASO.md`; no se entrega nada hasta cerrar la propiedad del código con Aonia y firmar el encargo de tratamiento. `docs/MIGRACION_SERVIDOR_COLEGIO.md` está descartado. Guía para desarrolladores (entorno, organización, reglas, comprobaciones y despliegue): `docs/GUIA_DESARROLLO.md`.

## Estado

Lleva el avance en `docs/PROGRESO.md`: qué está hecho, qué falta y qué está bloqueado. Actualízalo al terminar cada paso.

Bloqueos actuales (detalle en la especificación §10):
- Cuestionario de personal en inglés (4 respuestas): cargado en local el 23/12/2026 (`etl/personal_en_2526.py`); falta la nube (DESPLIEGUE §17.7); sus abiertas se cargan con las españolas y sus dos afirmaciones solo en inglés quedan fuera (§5.11).
- Inglés de Y10 D: falta el docente que no está en Alexia (sustitución) para atribuirle sus valoraciones.
- Departamento o equipo en la encuesta de personal: no viene en 2025/26; se aplica el plan alternativo (§7.3).
- Acceso con Microsoft (rama `acceso-microsoft`): falta el segundo entorno de pruebas en la nube (límite de proyectos gratuitos de Supabase) y la aplicación de Microsoft de sistemas (`docs/MICROSOFT_SISTEMAS.md`).
