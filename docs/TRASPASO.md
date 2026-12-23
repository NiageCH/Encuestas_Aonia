# Traspaso de la plataforma al equipo técnico del Colegio

Documento para un equipo técnico que no conoce el proyecto y va a alojar, integrar y mantener la plataforma. Estado a 14/12/2026, versión `fase1-v1.0` de `main`.

**Condiciones previas al traspaso:** antes de entregar nada, Aonia, el Colegio y Niage tienen que cerrar la propiedad del código y firmar el encargo de tratamiento (RGPD). Este documento se puede leer antes; el código, los datos y las cuentas no se entregan hasta entonces.

Otros documentos del repositorio:
- `docs/GUIA_DESARROLLO.md`: entorno local, organización del código y de la base de datos, comprobaciones antes de cada cambio.
- `docs/ESPECIFICACION.md`: qué hace la plataforma y por qué (roles §6, anonimato §5, funcionalidades §7).
- `docs/DESPLIEGUE.md`: el plan de despliegue y el historial de cada subida.
- `docs/ENVIO_REAL.md`: cómo pasar el envío de informes por correo del modo de pruebas al real.
- `docs/MICROSOFT_SISTEMAS.md`: qué se configura en Entra ID para entrar con Microsoft.
- `CLAUDE.md`: reglas del proyecto en una página.

---

## 1. Qué es y de qué piezas está hecha

Aplicación web para que el equipo directivo del Colegio consulte los resultados de las encuestas de satisfacción de 2025/26 (alumnado, familias y personal), con usuarios propios, permisos por rol e informes PDF por docente, jefatura, Equipo de Individuación, tutoría y servicio.

| Pieza | Tecnología | Dónde está hoy (entorno de Niage) |
|---|---|---|
| Web | Vite 5, React 18 y TypeScript 5.6. Es estática: HTML, CSS y JS. Los PDF, CSV y ZIP se generan en el navegador | Clever Cloud (París), aplicación Static con el `Caddyfile` de la raíz. Pruebas en `encuestas-sfp.niage.eu` |
| Base de datos y acceso | Supabase: Postgres 17 con RLS y funciones RPC, Auth (correo y contraseña, invitación, doble factor TOTP) | Proyecto `osxjfmnhcyybgffanlqo`, región Irlanda (eu-west-1), organización de Niage, plan Free |
| Funciones de servidor | 2 Edge Functions de Supabase (Deno) | En el mismo proyecto (§4) |
| Correo | SMTP de Brevo, para Auth y para la función `enviar-informes` | Cuenta de Brevo de Niage, remitente `encuestas@niage.eu` |
| Carga de datos | Scripts de Python 3 (`etl/`) con conexión directa a Postgres | Se ejecutan en el equipo de quien carga, nunca en el servidor |

**No hay almacenamiento de archivos.** Supabase Storage no se usa: no hay ningún bucket ni objeto (comprobado en la nube el 14/12/2026), y ningún fichero sube al servidor. Los informes se generan en el navegador a partir de las RPC. Los ficheros de las encuestas solo existen en el equipo de quien carga.

**No hay tareas programadas** (sin `pg_cron`) ni servicios de terceros en la web: sin analítica, sin fuentes externas, sin CDN. La política de contenidos solo permite conectar con el propio origen y con el proyecto de Supabase.

---

## 2. Compilar y desplegar desde cero en otro entorno

### 2.1 Requisitos del equipo de trabajo

- Node.js 20 o posterior (probado con 24) y npm.
- Docker, para la Supabase local de desarrollo y de pruebas.
- Python 3.11 o posterior, para la carga de datos.
- La CLI de Supabase va como dependencia de desarrollo (`npx supabase`, versión 2.120).

### 2.2 En local, para comprobar que todo funciona

```sh
npm install
python3 -m venv .venv && .venv/bin/pip install -r etl/requirements.txt
npm run db:start          # Supabase local en Docker, puertos 554xx
npm run db:reset          # aplica las migraciones desde cero
npm run db:test           # tests pgTAP de la base (675 en la versión fase1-v1.0)
npm test                  # tests de la web (vitest)
npm run dev               # web en http://127.0.0.1:5173 (VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY en .env.local, valores de «npx supabase status»)
```

Sin datos reales la plataforma arranca vacía. Para probarla con datos inventados: `supabase/scripts/crear_usuario_local.py` (usuarios) y `etl/ejemplo_asignaciones.py` (docentes inventados). Con los datos reales, `bash supabase/scripts/preparar_local.sh`, que necesita los ficheros de §5 en `datos_locales/`.

### 2.3 En un entorno nuevo

1. **Proyecto Supabase** en una región de la UE, con un plan de pago. El plan gratuito pausa el proyecto tras una semana sin uso y no hace copias diarias. Enlazar el repositorio: `npx supabase link --project-ref <ref>`.
2. **Base de datos:** `npx supabase db push --dry-run`, revisar la lista y `npx supabase db push`. Comprobar `select public.mfa_admin_obligatorio()`, que debe devolver `true`.
3. **Tests en la nube:** `npx supabase test db --linked`. Corren en transacciones que se deshacen y usan un curso inventado (2000/01). La CLI entra con una contraseña temporal de unos 5 minutos: con la nube lenta, mejor en tandas de pocos ficheros.
4. **Auth**, en el panel de Supabase, igual que `supabase/config.toml`:
   - alta libre desactivada (`[auth] enable_signup = false`), pero el acceso con correo activado;
   - enlaces de correo de 24 horas, contraseñas de 10 caracteres como mínimo con letras y números;
   - TOTP activado (el doble factor es obligatorio para administración: lo exige la base de datos);
   - plantillas de `supabase/templates/` (invitación y recuperación, en español);
   - URL del sitio y URL de redirección: la dirección definitiva de la web;
   - SMTP propio (§3).
5. **Funciones:** `npx supabase functions deploy admin-usuarios` y `npx supabase functions deploy enviar-informes`, con sus secretos (§3).
6. **Web:** `npm ci --ignore-scripts && npm run build` con `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY` en el entorno de compilación. Se sirve la carpeta `dist/` en cualquier servidor estático. El `Caddyfile` sirve como referencia de las cabeceras de seguridad (CSP, HSTS, sin marcos). Las rutas van tras «#», así que no hacen falta reglas de reescritura.
7. **Primer administrador:** alta en el panel de Supabase y su perfil con rol `administrador` por SQL. Al entrar, da de alta su doble factor. Los demás usuarios se invitan desde la aplicación (menú Accesos).
8. **Datos:** carga de §5 y comprobaciones con `--remoto` (§6).
9. **Prueba a mano** de `docs/DESPLIEGUE.md` §9 con Dirección, administración y una coordinación.

**Integración en la intranet.** Hoy la plataforma usa el estilo de la intranet (bloques A y B de `referencia/plantilla-intranet-cis-sfp.html`) y se abre como sitio propio. Si se va a incrustar en un marco (`iframe`), hay que cambiar `frame-ancestors 'none'` y `X-Frame-Options DENY` del `Caddyfile`, o sus equivalentes, para permitir solo el origen de la intranet. Si se va a servir bajo la misma dirección que la intranet, la política de contenidos tiene que seguir permitiendo `connect-src` hacia Supabase. El inicio de sesión está aislado en `src/data/sesion.ts`.

---

## 3. Secretos y configuraciones (sin valores)

Ningún valor está en el repositorio. Al traspasar, todos los secretos se renuevan (§9).

| Nombre | Dónde se configura | Para qué | ¿Secreto? |
|---|---|---|---|
| `VITE_SUPABASE_URL` | Entorno de compilación de la web | Dirección del proyecto | No |
| `VITE_SUPABASE_ANON_KEY` | Entorno de compilación de la web | Clave pública del proyecto. La seguridad la dan RLS y las RPC | No (pública por diseño) |
| `DATABASE_URL` | `.env` del equipo que carga datos | Conexión directa a Postgres para la ETL y las comprobaciones | **Sí** |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | `.env` del equipo que carga datos | Solo scripts locales | **Sí** (la de servicio) |
| Contraseña de la base de datos | Panel de Supabase | Va dentro de `DATABASE_URL` | **Sí** |
| SMTP de Auth (servidor, puerto, usuario, clave, remitente) | Panel de Supabase › Auth › SMTP | Invitaciones y recuperación de contraseña | **Sí** (la clave) |
| `SITIO_URL` | Secreto de las dos funciones | Dirección de la web en los enlaces de los correos | No |
| `REMITENTE` | Secreto de `enviar-informes` | Remitente de los informes (hoy `encuestas@niage.eu`) | No |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS` | Secretos de `enviar-informes` | Envío de informes (Supabase no deja salir por los puertos 25 ni 587: se usa el 465) | **Sí** (`SMTP_PASS`) |
| `ENVIO_PROFESORADO` | Secreto de `enviar-informes` | Cerrojo del envío real. **No existe hoy**, y sin él nada sale a destinatarios reales | No |
| `ENVIO_LIMITE_MS` | Secreto de `enviar-informes`, opcional | Tiempo por tanda de envío; solo para pruebas | No |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` y las demás `SUPABASE_*` | Las pone Supabase en las funciones | No se configuran a mano | **Sí** |
| Proveedor Azure (Microsoft) | Panel de Supabase › Auth › Providers, cuando se active | Id. de aplicación, de inquilino y secreto de cliente (`docs/MICROSOFT_SISTEMAS.md`) | **Sí** (el secreto) |
| `AVISOS_CLAVE` | Secreto de `avisos-administracion` (Fase 2) | Clave que pg_cron manda en la cabecera `x-clave-avisos`; 32 caracteres o más | **Sí** |
| `avisos_url`, `avisos_clave` | Vault de Supabase (Fase 2) | Dirección de la función de avisos y la misma `AVISOS_CLAVE`, para el trabajo diario de pg_cron (`docs/DESPLIEGUE.md` §14) | **Sí** (la clave) |
| `privado.configuracion_envio.modo` | Base de datos | Segundo cerrojo del envío real: `pruebas` o `activo`. Hoy, `pruebas` | No |
| `CC_BUILD_COMMAND` | Clever Cloud | Solo si se sigue usando Clever Cloud | No |

Hay dos correos de prueba fijados en el código: `rodrigo@niage.es` y `mark.polko@sfpaula.com`, en `supabase/functions/enviar-informes/index.ts` y en la migración `20261104000043_destinatarios_prueba`. Tras el traspaso conviene cambiarlos por los del Colegio con una migración nueva.

---

## 4. Funciones de servidor

Toda la lógica de datos está en la base de datos: unas 60 funciones RPC `security definer` en `public` (lista y forma en el README, «RPC») sobre funciones internas de `privado`. La web no lee ninguna tabla de respuestas: solo llama a esas RPC.

Además hay tres Edge Functions (`supabase/functions/`); las dos primeras con verificación de sesión (`verify_jwt`):

| Función | Qué hace | Quién la llama |
|---|---|---|
| `admin-usuarios` | Invita, reenvía la invitación y crea perfiles con rol y etapa. Nunca duplica ni borra una cuenta existente. Deja cada acción en el registro de actividad | Solo administración con doble factor (`aal2`) |
| `enviar-informes` | Envía por correo los enlaces personales a los informes (docentes, jefaturas, tutoría, servicios), por tandas, con los dos cerrojos del envío real. Párrafo adicional y firma, de Textos comunes | Solo administración |
| `avisos-administracion` (Fase 2) | Resumen diario por correo a las cuentas de administración activas: accesos sin uso en 90 días, informes sin enviar, límite de intentos, claves que caducan y borrados por plazo. Sin `verify_jwt`: comprueba `AVISOS_CLAVE` | pg_cron, cada día a las 06:00 UTC |

**Trabajos programados (Fase 2, pg_cron):** `borrado-plazos` (05:30 UTC, SQL: `privado.borrar_por_plazo()`) y `avisos-administracion` (06:00 UTC, llama a la función con pg_net). Los programa `privado.programar_avisos()` al desplegar; ninguna migración programa nada. Se ven en `cron.job` y se quitan con `cron.unschedule`.

El enlace personal de cada informe se abre sin sesión con un código de un solo destinatario (`public.informe_enlace`, `public.descarga_enlace`), con límite de intentos fallidos y registro de aperturas. Con el acceso con Microsoft (§7) se abre siempre con la cuenta del destinatario.

---

## 5. Scripts de carga y formato que esperan

Todos en `etl/`. Leen de `datos_locales/` (fuera de git) y cargan en una sola transacción: o entra todo o nada. Por defecto van contra la base local; para otra base hay que poner `DATABASE_URL` y pasar `--remoto`, para no cargar en la nube por error. Los que tienen `--ensayo` convierten y resumen sin tocar la base.

| Orden | Script | Entrada | Qué carga |
|---|---|---|---|
| 1 | `cargar_2526.py` | Exportaciones de Encuesta Fácil en `datos_locales/fuentes/` | Cuestionarios, preguntas y respuestas de 2025/26. Repetible: borra antes el curso |
| 2 | `convertir_alexia_2526.py` | Listado de Alexia de grupos, asignaturas y docentes | Lo pasa al formato de la plantilla de asignación |
| 3 | `cargar_asignaciones.py RUTA.xlsx` (vista previa) y después `--aplicar` (con encuestas publicadas o cerradas, también `--motivo "…"`) | Plantilla `etl/plantillas/asignacion_docente_2526.xlsx` rellena o el listado de Alexia | Qué docente da cada asignatura en cada grupo. Lo que no casa va a un informe. Desde la Fase 2 también se hace en la pantalla «Asignación docente» de cada curso, con la misma comprobación |
| 4 | `cargar_responsables.py` | `datos_locales/responsables_2526.xlsx` | Jefaturas de departamento y del Equipo de Individuación |
| 5 | `cargar_abiertas_2526.py` | Las mismas exportaciones | Respuestas abiertas, tal cual y sin enlace con las cerradas. Después de `cargar_2526.py`, que las borra |
| 6 | `cargar_informes_2526.py` | `etl/informes_2526.py` | Qué preguntas van en los informes de tutoría y de servicios |
| 7 | `cargar_tutores_2526.py` | Hoja «Tutores» del listado de Alexia | Tutor o tutora de cada grupo |
| | `borrar_2526.py` | | Recuento del curso; con `--confirmar`, lo borra |

**Formato de Encuesta Fácil (2025/26)**, leído por `etl/encuesta_facil.py`. Detalle en la especificación §2:
- CSV o XLSX. Unas filas de metadatos; la fila de preguntas, que empieza por «IDCuestionario» y se localiza por contenido; debajo, la fila de subtítulos («Valor», «Respuesta», «Respuesta abierta» o el texto de una opción); después, los datos.
- Cada valoración trae una columna con el valor numérico y otra con su etiqueta. Se usa el valor. NS/NC se reconoce por la etiqueta, no por el número.
- Las reglas de cada fichero están en `etl/cuestionarios_2526.py`: cada columna se carga o se descarta con un motivo, y una columna sin regla detiene la carga. Así un cambio en el cuestionario no pasa en silencio.
- **Siempre se descartan:** identificador, fechas y horas, IP, correo, nombre y apellidos, parámetros de usuario, sexo y las preguntas cerradas del Plan de Igualdad. El nombre del docente que escribe el alumnado solo se usa en memoria para atribuir la respuesta, y nunca se guarda.

**Ejemplos.** La plantilla de asignación (`etl/plantillas/`) lleva datos inventados, y `etl/ejemplo_asignaciones.py` genera docentes inventados. **Pendiente antes de la entrega:** ficheros de ejemplo de Encuesta Fácil con respuestas inventadas para cada cuestionario, porque los reales no pueden ir en el repositorio.

**Qué cambiaría con Microsoft Forms.** La exportación de Forms es un Excel con una fila por respuesta y una columna por pregunta. Además de comprobarlo con una exportación real:
- Hace falta un lector nuevo en lugar de `encuesta_facil.py`: Forms no trae filas de metadatos ni la fila de subtítulos, y la cabecera es el texto de la pregunta.
- Las preguntas de escala (Likert) suelen exportar la **etiqueta**, no el número, así que el valor sale de la correspondencia etiqueta y valor de cada escala. Las preguntas de clasificación y de recomendación traen el número. La selección múltiple viene en una celda, separada por «;».
- Las columnas de identificación (Id, hora de inicio y de finalización, correo, nombre) se descartan igual que hoy. Conviene configurar el formulario para que no recoja el nombre.
- Las reglas por fichero de `cuestionarios_2526.py` se reescriben para los textos de Forms. El modelo de datos, las RPC y el anonimato no cambian.
- La Fase 2 (§7) trae su propio formulario dentro de la plataforma. Si se usa, Forms deja de ser necesario para las encuestas de satisfacción.

---

## 6. Modelo de anonimato: no se toca sin rehacer la verificación

Detalle en la especificación §5 y en `docs/GUIA_DESARROLLO.md` §4.

- **Coordinación y destinatarios de informes** (docentes, jefaturas, tutoría, servicios): ningún resultado con menos de 5 respuestas, y **supresión complementaria**. Si en un total con sus partes queda oculta una sola parte, se oculta otra, también entre tablas relacionadas (un bloque con sus preguntas, la satisfacción general con sus bloques). Así ninguna cifra oculta se puede despejar restando.
- **Dirección y administración:** lo ven todo, con la marca «menos de 5», sin supresión complementaria.
- Se aplica **solo en el servidor**, en un único sitio: `privado.ve_menos_de_5()` decide el criterio, `privado.celdas_suprimidas()` aplica el mínimo y la complementaria a la vez en todas las tablas comparables, y `privado.fila()` decide lo que sale. Ninguna política RLS deja leer `privado`.
- Las RPC son la única puerta. Cualquier informe nuevo debe construirse sobre `public.resultados` o `privado.celdas_suprimidas`, nunca con una suma propia.

**Por qué no se toca sin rehacer la verificación.** El cálculo tiene casos que no se ven a simple vista. Por ejemplo, el 06/11/2026 se comprobó que, con el cálculo anterior, una coordinación podía despejar 34 celdas ocultas comparando tablas que, una a una, cumplían el mínimo de 5 (migración 46). Cada cambio en la carga, en las RPC de informes o en las tablas de la web exige, en local y después en la nube con `--remoto`:

```sh
npm run db:test                                   # 675 tests; los de anonimato intentan saltar la regla por resta y combinando filtros
.venv/bin/python etl/validar_2526.py              # comparación con los valores de control del prototipo
.venv/bin/python etl/verificar_informes_2526.py   # recálculo independiente de todos los informes: debe dar 0 diferencias
```

`verificar_informes_2526.py` recalcula desde las respuestas, sin usar ninguna función de la plataforma, cada cifra de cada informe en las dos versiones y el motivo de cada celda oculta. Con 2025/26 compara 399.989 cifras y 16.234 comprobaciones del criterio (nube, 11/11/2026). Si se añade un informe, hay que añadirlo también a este script. Las dos comprobaciones de Python usan una **cuenta técnica de verificación** (`etl/cuenta_tecnica.py`) que solo existe dentro de transacciones que se deshacen y deja su uso en el registro de actividad.

---

## 7. Ramas que no están en `main`

| Rama | Estado | Qué falta |
|---|---|---|
| `acceso-microsoft` | **Construida y probada en local, sin probar con la organización del Colegio.** Interruptor de acceso, gancho de inicio de sesión que solo deja entrar a quien tiene perfil activo, informe del docente con la cuenta del destinatario y pantallas. Migración renumerada a la 51, `main` unida y sus funciones adaptadas: 709 tests en verde (14/12/2026) | Registro de la aplicación en el Entra ID del Colegio (`docs/MICROSOFT_SISTEMAS.md`), cuentas de prueba y un entorno de pruebas con datos de ejemplo |
| `fase2` | **En local, pendiente de decisiones del Colegio.** Gestión de encuestas: editor con banco de preguntas, enlaces y QR por grupo, formulario sin sesión, asignación docente desde Alexia, página «Campaña» y selector de curso. Dos simulacros completos de 2026/27 sin Niage. Migraciones renumeradas a la 52 y siguientes (14/12/2026) | Decisiones del Colegio (grupos de competencias, materias de Alexia, nombres de asignaturas, clases con 4 o más docentes), aparatos compartidos (sistemas), y que el Colegio valide la Fase 1. Unir `main` y adaptar sus funciones (abajo) |

**Atención al integrarlas.** Las dos ramas salieron de un `main` anterior (04/11 y 28/10) y sus migraciones vuelven a crear funciones que `main` cambió después:
- `acceso-microsoft`: **resuelto en la rama el 14/12/2026.** Las dos funciones del enlace personal (`informe_enlace` y `descarga_enlace`) parten ya de la versión de la migración 49.
- `fase2`: 8 funciones, entre ellas el núcleo del anonimato (`privado.celdas`, `privado.resolver`, `public.informe_profesor`), cambiadas en las migraciones 30 a 50.

Con la numeración nueva se aplican sin errores, pero, aplicadas tal cual, **sus versiones antiguas sustituirían a las de `main`** y se perdería, entre otras cosas, la supresión conjunta de la migración 46. Al integrar cada rama hay que unir `main`, rehacer esas funciones partiendo de la versión actual de `main` y pasar las tres comprobaciones de §6.

---

## 8. Datos y usuarios

- En el repositorio no hay ningún dato del Colegio: ni ficheros de encuestas, ni resultados, ni nombres o correos del profesorado (comprobado en todo el historial el 14/12/2026). Los tests usan un curso y cifras inventados.
- Los datos viven en la base de datos de Supabase y, para la carga, en `datos_locales/` del equipo de Niage. Su entrega, si se hace, va aparte del código y bajo el encargo de tratamiento: una copia cifrada de la base o el traspaso del proyecto (§9).
- La lista de usuarios (nombre, correo, rol, etapa y estado, sin contraseñas ni factores de doble factor) se entrega aparte, no en el repositorio.
- Conservación: propuesta de 5 cursos para las respuestas y 2 años para el registro de descargas (aprobado), pendiente de confirmar por escrito en el encargo de tratamiento.

---

## 9. Traspasar el proyecto de Supabase y qué renovar después

El proyecto está en una organización de Supabase de Niage **que tiene otros proyectos**: se traspasa el proyecto, no la organización.

**Traspaso** (Supabase: Project Settings › General › Transfer project; comprobar en su documentación los requisitos vigentes al hacerlo):
1. Antes: copia cifrada y comprobada de la base (`supabase/scripts/copia_nube.py`, que la restaura en una base aparte y compara recuentos, validación y usuarios), y recuento de 2025/26.
2. El Colegio crea su organización en Supabase, con el plan que vaya a usar, y da a la persona de Niage que hace el traspaso un rol que le permita recibir proyectos.
3. Niage traspasa el proyecto a esa organización. La región no cambia (Irlanda), y la base, Auth, los usuarios, las funciones y sus secretos van con el proyecto.
4. Comprobación inmediata: el recuento de 2025/26 es el mismo, la web entra con un usuario de Dirección y las dos funciones responden.
5. El Colegio quita a Niage de su organización cuando lo decida.

**Renovar después, en este orden:**
1. **Contraseña de la base de datos** (invalida las `DATABASE_URL` de Niage).
2. **Claves de API.** Crear claves nuevas (publicable y secreta) y retirar las antiguas, o rotar el secreto JWT. Rotar el secreto invalida la clave `anon`, la `service_role` y todas las sesiones abiertas. Después, recompilar la web con la clave pública nueva y actualizar el `.env` de quien cargue datos.
3. **SMTP.** La cuenta de Brevo es de Niage: el Colegio pone su propio servicio de correo (o su Microsoft 365) en Auth y en los secretos `SMTP_*` y `REMITENTE` de `enviar-informes`. Niage revoca su clave de Brevo.
4. **Secretos de las funciones:** `SITIO_URL` con la dirección definitiva. Revisar que `ENVIO_PROFESORADO` sigue sin existir hasta que se autorice el envío real.
5. **Proveedor de Microsoft**, si ya está activo: secreto de cliente nuevo en Entra ID.
6. **Cuentas de Niage en la plataforma** (`rodrigo@niage.es` y cualquier otra): desactivarlas o eliminarlas desde Accesos, dejando antes otro administrador activo del Colegio y la cuenta de emergencia.
7. **Correos de prueba fijados en el código** (§3): cambiarlos con una migración.
8. **Accesos de Niage fuera de Supabase:** tokens de la CLI, repositorio de GitHub (traspaso o copia), aplicación de Clever Cloud y DNS de `encuestas-sfp.niage.eu`. El entorno de pruebas de Niage se retira con una copia final.

---

## 10. Mejoras posibles (fuera de esta entrega)

### 10.1 Leer las exportaciones directamente de SharePoint

**Estado:** no está construido ni previsto en esta entrega (decisión del 23/12/2026). Queda como mejora posible.

**Hoy:**
- Las exportaciones de Encuesta Fácil están en el SharePoint del Colegio (sitio `sfpaula`, biblioteca `VdAE/Encuestas`).
- Una persona las descarga a mano a `datos_locales/fuentes/` y lanza la carga (§5).
- La plataforma no tiene ningún acceso a SharePoint.

**La mejora:** la carga lee los ficheros de esa biblioteca con Microsoft Graph, sin descarga manual.
- **Aplicación en Entra ID, propia para esto.** No se reutiliza la del acceso con Microsoft (`docs/MICROSOFT_SISTEMAS.md`), para que cada una tenga solo su permiso.
  - Permiso de aplicación **`Sites.Selected`**, con el consentimiento de un administrador del Colegio.
  - Después, un administrador de SharePoint concede a esa aplicación el rol **`read`** solo sobre el sitio `sfpaula` (`POST /sites/{id-del-sitio}/permissions`). Sin esa concesión, `Sites.Selected` no da acceso a nada.
  - No vale `Sites.Read.All` ni `Files.Read.All`: abren todo el SharePoint del Colegio.
- **Credencial:** un certificado mejor que un secreto de cliente, con caducidad anotada en «Claves que caducan» (Accesos › Avisos). Vive donde se ejecute la carga: en el `.env` de quien carga, nunca en git ni en la web. Si algún día la carga va en una función de servidor, en sus secretos.
- **Qué hace la carga:**
  - lista la biblioteca, descarga los ficheros del curso a `datos_locales/fuentes/` (o a memoria) y sigue como hoy, con los mismos descartes (sin IP, fechas, identificadores ni sexo);
  - nunca escribe, mueve ni borra en SharePoint.
- **Comprobaciones al construirla:**
  - con la aplicación, otro sitio del Colegio responde 403;
  - una escritura responde 403;
  - el recuento y la verificación de informes dan lo mismo que con la descarga manual.

**Cambio en la regla 5** (`CLAUDE.md` y especificación §7.11), que hoy dice «De SharePoint solo se leen ficheros». Pasaría a:

> De SharePoint solo se leen ficheros, del sitio de las encuestas y con una aplicación de Entra ID propia con `Sites.Selected` y permiso de lectura sobre ese sitio. Nunca se escribe, ni se usan permisos que abran otros sitios.

**Antes de construirla:**
- el Colegio aprueba la aplicación y la concesión sobre el sitio;
- se añade al encargo de tratamiento como acceso nuevo del encargado a los ficheros de origen.
