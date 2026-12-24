# Despliegue

## Plan de producción (decisión del 14/12/2026)

**Producción la alojan e integran el Colegio y su equipo técnico, en su propio entorno.** Niage entrega el proyecto completo y no despliega producción. Quedan descartados los dos planes anteriores: la nube en cuentas del Colegio o de Aonia con Niage desplegando, y el servidor Linux del Colegio con Supabase autoalojado (`MIGRACION_SERVIDOR_COLEGIO.md`, descartado).

Cómo se compila y se despliega desde cero, qué secretos hay, cómo se traspasa el proyecto de Supabase y qué claves se renuevan: **`docs/TRASPASO.md`**.

### Condiciones antes de entregar nada

| Qué | Quién |
|---|---|
| Propiedad del código | Aonia y Niage |
| Encargo de tratamiento (RGPD), con los subencargados que sigan (Supabase, y el alojamiento y el correo que elija el Colegio) y la conservación: propuesta de 5 cursos para las respuestas; 2 años para descargas, envíos, enlaces y aperturas (aprobado el 28/10/2026). Debe recoger también que Dirección y administración ven resultados de menos de 5 (§5.0 de la especificación), que se tratan las respuestas abiertas tal cual (§7.9) y que se envían enlaces personales con registro de aperturas (§7.10) | Colegio, Aonia y Niage |

### Qué se entrega, cuando se cumplan las condiciones

1. **Código** con su historial: repositorio en la versión etiquetada `fase1-v1.0` y las ramas `acceso-microsoft` y `fase2` (estado y advertencias en `TRASPASO.md` §7).
2. **Base de datos:** el traspaso del proyecto de Supabase a una organización del Colegio (`TRASPASO.md` §9) o una copia cifrada y comprobada, por un canal acordado.
3. **Scripts de carga** (`etl/`) con su formato y ficheros de ejemplo inventados (pendientes de preparar).
4. **Funciones de servidor** (`supabase/functions/`), que van en el repositorio y, con el traspaso, también en el proyecto.
5. **Lista de usuarios:** nombre, correo, rol, etapa y estado, sin contraseñas ni factores de doble factor, aparte del repositorio.

### Lo que hace Niage hasta entonces

- Mantener el entorno de pruebas (`encuestas-sfp.niage.eu`, proyecto `osxjfmnhcyybgffanlqo`) como hasta ahora: cada subida, con el orden de siempre y la lista del §9.
- El envío real de informes sigue desactivado (`docs/ENVIO_REAL.md`).
- No se traspasa ninguna cuenta ni se envía nada al Colegio sin el visto bueno de Rodrigo.
- Tras el traspaso, retirar el entorno de pruebas con una copia final cifrada.

---

# Historial del entorno de pruebas de Niage

Lo que sigue es el registro de cada subida al entorno de pruebas desde el 22/10/2026. Sirve como referencia del orden de trabajo y de las comprobaciones, que siguen valiendo en cualquier entorno. Donde dice «paso a producción en las cuentas del Colegio», hoy se lee: lo hace el equipo técnico del Colegio, con `TRASPASO.md`.

## 4. Entorno de pruebas: encuestas-sfp.niage.eu (22/10/2026)

Hasta que el Colegio tenga `encuestas.sfpaula.com`, las pruebas van en un subdominio de Niage.
Supabase: proyecto `osxjfmnhcyybgffanlqo` (Irlanda, UE, plan Free), sin datos reales.

### Alojamiento: Clever Cloud (empresa francesa, región París)

1. Crear una aplicación **Static** en la región **Paris (par)**, tamaño mínimo (nano).
2. Despliegue desde el equipo de Rodrigo con clever-tools (Clever pide acceso OAuth a todos los
   repositorios de NiageCH, y no se autoriza). Aplicación `Encuestas-SFP`, enlazada con
   `npx clever-tools link` (el enlace, `.clever.json`, no va a git). Para publicar una versión:
   primero `git push origin main`, para que GitHub y Clever tengan la misma, y después
   `npx clever-tools deploy` (sube el último commit; Clever compila y sirve). Estado y registro:
   `npx clever-tools status` y `npx clever-tools logs`.
   **Despliegue automático (más adelante):** acción de GitHub con las claves de un usuario de
   Clever exclusivo para despliegues, miembro solo de una organización de Clever que contenga
   únicamente esta aplicación, y secretos en un entorno protegido de GitHub del repositorio
   Encuestas_Aonia limitado a `main`. Las claves de Clever tienen los permisos de su usuario, no
   de una aplicación: de ahí el usuario y la organización exclusivos.
3. Variables de entorno de la aplicación:

   | Variable | Valor |
   |---|---|
   | `CC_BUILD_COMMAND` | `npm ci --ignore-scripts && npm run build` |
   | `VITE_SUPABASE_URL` | `https://osxjfmnhcyybgffanlqo.supabase.co` |
   | `VITE_SUPABASE_ANON_KEY` | clave pública *anon* (Project Settings → API). Es pública por diseño. |

   `--ignore-scripts` evita descargar la CLI de Supabase en cada compilación. No se pone
   `CC_WEBROOT`: el `Caddyfile` de la raíz sirve `dist/` con las cabeceras de seguridad (política
   de contenidos que solo permite conectar con el propio origen y con `VITE_SUPABASE_URL`, HSTS,
   sin marcos, sin rastreo de origen). Probado en local con Caddy 2.11.
4. Dominio: añadir `encuestas-sfp.niage.eu` en la aplicación (Domain names) y activar «Force
   HTTPS». Clever Cloud genera el certificado de Let's Encrypt solo, durante los 3 días
   siguientes a añadir el dominio.

### DNS en niage.eu (GoDaddy, servidores ns41/ns42.domaincontrol.com)

| Tipo | Nombre | Valor | TTL |
|---|---|---|---|
| CNAME | `encuestas-sfp` | `domain.par.clever-cloud.com.` | 1 hora |

### Valores de la nube

- Secreto de la función de invitaciones: `SITIO_URL=https://encuestas-sfp.niage.eu`
  (`npx supabase secrets set SITIO_URL=https://encuestas-sfp.niage.eu`).
- Auth → URL Configuration: Site URL `https://encuestas-sfp.niage.eu`; Redirect URLs solo
  `https://encuestas-sfp.niage.eu/**` (sin `127.0.0.1` ni `localhost`, que quedan solo en el
  `config.toml` local).

### Correo de pruebas: Brevo con remitente encuestas@niage.eu

1. Cuenta de Brevo (plan gratuito, 300 correos al día). Senders, Domains & Dedicated IPs →
   Domains → añadir `niage.eu` y autenticarlo de forma manual.
2. Registros DNS en niage.eu (los valores exactos de la verificación y de DKIM los da Brevo al
   añadir el dominio):

   | Tipo | Nombre | Valor |
   |---|---|---|
   | TXT | `@` | `brevo-code:…` (verificación, la da Brevo) |
   | CNAME | `brevo1._domainkey` | el destino `….dkim.brevo.com` que indique Brevo |
   | CNAME | `brevo2._domainkey` | el destino `….dkim.brevo.com` que indique Brevo |
   | TXT | `_dmarc` | `v=DMARC1; p=none; rua=mailto:rua@dmarc.brevo.com` |
   | TXT | `@` | `v=spf1 include:spf.brevo.com ~all` |

   niage.eu no tiene hoy ni SPF ni DMARC (solo un TXT de verificación de Canva, que se queda),
   así que se crean nuevos. El SPF no es imprescindible con Brevo (DKIM basta para DMARC), pero
   no estorba porque el dominio no envía correo por otra vía. niage.eu **no tiene MX**: las
   respuestas a encuestas@niage.eu no llegarían a ningún buzón.
3. Remitente en Brevo: `encuestas@niage.eu`, nombre «Encuestas CIS-SFP».
4. Clave SMTP en Brevo (SMTP & API → SMTP keys) y en Supabase, Authentication → Emails → SMTP
   Settings: host `smtp-relay.brevo.com`, puerto `587`, usuario el login SMTP de Brevo,
   contraseña la clave SMTP, remitente `encuestas@niage.eu`, nombre «Encuestas CIS-SFP». La clave
   solo se escribe en el panel de Supabase; nunca en git.
5. Authentication → Rate Limits: subir el límite de correos por hora (por ejemplo, 60) cuando
   el SMTP propio esté activo.

## 5. Carga de los datos reales en la nube (hecha el 22/10/2026, con autorización escrita del Colegio)

**Qué se sube** (todo sale de `datos_locales/`, que no va a git; la carga va directa a la base
de datos por conexión cifrada, sin pasar por el alojamiento web):

| Paso | Orden | Qué sube |
|---|---|---|
| 1 | `etl/cargar_2526.py --remoto` | 8 cuestionarios, 890 respuestas, unas 132.000 valoraciones, diccionario de 340 preguntas, tramos de tutoría (18) y atribuciones por nombre (388). Sin IP, fechas, identificadores, sexo ni respuestas abiertas; los nombres que escriben los alumnos no se cargan, solo el docente atribuido. |
| 2 | `etl/cargar_asignaciones.py datos_locales/asignacion_2526_desde_alexia.xlsx --remoto` (con la Fase 2 integrada: `--remoto --aplicar --motivo "…"`) | 799 asignaciones de 97 docentes: nombre, apellidos, correo del Colegio, departamento y situación (alta o baja). **Son datos personales del personal docente**: por eso hace falta la autorización. |
| 3 | `etl/cargar_responsables.py --remoto` | 7 jefaturas de departamento (9 cargos: uno por departamento oficial; dos personas tienen dos departamentos) y 4 responsables del Equipo de Individuación (nombre y correo). |

Requisito: `DATABASE_URL` en el `.env` de Rodrigo con la cadena de conexión del proyecto
(Supabase → Connect → *Session pooler*, IPv4), con su contraseña. Solo en su equipo; nunca en git.

**Cómo se comprueba**

1. `etl/validar_2526.py --remoto`: la misma validación que en local (tabla de control, 494
   preguntas, asignaturas, grupos, etapas y segmentos) contra la nube, dentro de una transacción
   que se deshace. Informe en `datos_locales/informes/validacion_2526_nube.md`, que debe dar el
   mismo resultado que `validacion_2526.md` (hoy: todo en verde, sin diferencias).
2. `etl/verificar_informes_2526.py --remoto`: recálculo independiente de todos los informes (profesorado,
   jefaturas y Equipo de Individuación, versión completa y del destinatario) contra la nube, en una transacción
   que se deshace. Debe dar 0 diferencias, como en local.
3. Recuento de la nube igual al local: `etl/borrar_2526.py --remoto` sin `--confirmar` solo muestra
   el recuento (cuestionarios, respuestas, valoraciones, atribuciones, tramos, grupos, asignaturas,
   departamentos, asignaciones, cargos, personas y preguntas).
3. `npx supabase test db --linked` (los tests usan su propio curso inventado y no dejan nada).
4. Revisión en la web por Rodrigo: Inicio, Alumnado, Familias, Personal e informes, con la franja
   «Resultados en validación».

**Cómo se borraría:** `etl/borrar_2526.py --remoto --confirmar`. Borra en una sola transacción
todo lo del curso 2025/26 (respuestas, catálogo, asignaciones, cargos, atribuciones y las
personas y preguntas que ya no use ningún curso), comprueba que no queda nada y, si quedara algo,
lo deshace todo. No toca usuarios, perfiles ni el registro de actividad. Probado en local
(borrado completo, recarga y validación en verde).

**Franja de validación:** la aplicación y los PDF muestran «Resultados en validación. Pendientes de
revisión final con el Colegio». Se quita poniendo `VITE_AVISO_VALIDACION=no` en las variables de
Clever Cloud y volviendo a desplegar.

## 6. Criterio de anonimato de Dirección, respuestas abiertas y envío al profesorado (rama `anonimato-direccion`)

Confirmado por escrito por Mark el 28/10/2026. **No se sube nada hasta el visto bueno de Rodrigo.** Orden, como siempre:

1. Copia de la nube (`copia_nube.py`) y recuento de 2025/26 (`etl/borrar_2526.py --remoto`, sin `--confirmar`).
2. Merge a `main`, comprobación de que no entra ningún fichero de datos, y push (Rodrigo).
3. Migraciones: `npx supabase db push --dry-run` y después `npx supabase db push`. Son tres:
   - `20261028000030_criterio_direccion`: criterio de Dirección y dos versiones del informe del profesor/a.
   - `20261028000031_respuestas_abiertas`: tablas vacías y RPC; registro de descargas con la vista «abiertas».
   - `20261028000032_envio_informes`: enlaces personales, en **modo de pruebas**.
4. Tests en la nube: `npx supabase test db --linked`. Validación: `etl/validar_2526.py --remoto` (las cifras de la versión docente no cambian). Recuentos iguales antes y después.
5. **Edge Function** `npx supabase functions deploy enviar-informes` y sus secretos (`npx supabase secrets set ...`):
   - `SITIO_URL` (la de la web), `REMITENTE` (por ahora `encuestas@niage.eu`), `SMTP_HOST`, `SMTP_PORT=465`, `SMTP_USER`, `SMTP_PASS` (los de Brevo: Supabase no deja salir correo por los puertos 25 y 587).
   - **No** poner `ENVIO_PROFESORADO` hasta que exista `encuestas@sfpaula.com` y el Colegio lo autorice.
6. Web: `npx clever-tools deploy`.
7. **Respuestas abiertas en la nube, en este mismo paso** (con el visto bueno de Rodrigo) (15 preguntas y 730 respuestas; las del Plan de Igualdad no se cargan hasta que el Colegio decida quién puede verlas): `etl/cargar_abiertas_2526.py --ensayo` (recuento) y `etl/cargar_abiertas_2526.py --remoto`. Ojo: `cargar_2526.py` borra las abiertas al recargar el curso; hay que volver a cargarlas después.
8. Comprobaciones en la web publicada (Rodrigo, con su cuenta): un resultado de menos de 5 marcado como Dirección; la versión completa y la docente de un informe; las dos versiones de un informe de jefatura; la pantalla de respuestas abiertas y su registro; un envío de prueba a un correo de Niage, abrir el enlace y ver la apertura en «Enlaces enviados».
9. **Para enviar de verdad** (más adelante; qué se cambia, qué se comprueba antes y cómo se vuelve atrás: `docs/ENVIO_REAL.md`): dominio `sfpaula.com` en Brevo, `REMITENTE=encuestas@sfpaula.com`, `ENVIO_PROFESORADO=activo` y, en la base de datos, `update privado.configuracion_envio set modo = 'activo'`. Las dos cosas a la vez; si falta una, no sale nada al profesorado.

## 7. Plan de Igualdad y textos oficiales de familias en las respuestas abiertas (rama `abiertas-igualdad-familias`, 30/10/2026)

Sin migraciones ni cambios en la Edge Function. Orden:
1. Copia de la nube y recuento de 2025/26 y de las respuestas abiertas (15 preguntas, 730 respuestas).
2. Unión a main y comprobación; Rodrigo hace el push.
3. `etl/cargar_abiertas_2526.py --ensayo` (recuento) y `etl/cargar_abiertas_2526.py --remoto`: borra las abiertas de 2025/26 y las vuelve a cargar todas (18 preguntas, 750 respuestas). El registro de consultas guarda el código de la pregunta, no su identificador: no se pierde nada.
4. Recuento después: 2025/26 idéntico; abiertas, alumnado 616, familias 79 y personal 55.
5. Web (`npx clever-tools deploy`): la pantalla de familias muestra el texto oficial.

## 8. Navegar al detalle al pulsar (rama `detalle-al-pulsar`, 30/10/2026)

Orden, como siempre:
1. Copia de la nube (`copia_nube.py`) y recuento de 2025/26.
2. Unión a main y comprobación; Rodrigo hace el push.
3. Migración `20261030000042_profesores_de_clase` (`npx supabase db push`): una RPC nueva que solo devuelve identificadores de docentes. **Numeración:** 42, por encima de las migraciones locales de la Fase 2 (33 a 41), que no están en la nube. Cuando la Fase 2 se suba, irán por detrás de la 42 y habrá que subirlas con `--include-all` o renumerarlas.
4. Tests en la nube (`npx supabase test db --linked`, 538) y validación (`etl/validar_2526.py --remoto`): sin diferencias, no cambia ninguna cifra.
5. Web (`npx clever-tools deploy`).
6. Comprobación en la web publicada: un departamento de Personal lleva a su jefatura, con «Volver»; una asignatura de Alumnado, a su profesorado.

## 9. Lista de comprobación de cada subida de la web (desde el 03/11/2026)

Antes de subir (en local, con la versión que se va a publicar) y después (en la web publicada), con cada rol (Dirección, administración y una coordinación):
1. **Cambiar a mano cada desplegable y cada filtro de cada pantalla**, no solo llegar a la pantalla ya filtrada por la dirección de la página. Varias veces seguidas y volviendo al valor de partida, con y sin `?volver`:
   - Alumnado: cuestionario, grupo y bloque del detalle;
   - Familias: etapa y bloque del detalle;
   - Personal: los cinco segmentos y el bloque del detalle;
   - Informes por persona: cada nivel, un tramo de Equipos, otra jefatura en Departamentos, un docente y la búsqueda en Profesorado, otro grupo en Tutoría, otro servicio en Servicios (y, con administración, poner y quitar un responsable) y, en Envío, cada tipo de informe, cada forma de acotar, la vista previa, quitar a alguien y «Ver como lo recibe»;
   - Respuestas abiertas: colectivo, pregunta y sus filtros.
   Cada cambio debe quedarse (el desplegable muestra lo elegido) y no borrar los demás filtros.
2. Los destinos al pulsar (§8) y «Volver» y «Quitar el filtro».
3. Sin errores en la consola del navegador.
4. **Si la subida cambia los informes** (profesorado, jefaturas, Equipo de Individuación, tutoría, servicios, sus funciones o sus tablas en la web) **o tras una carga de datos:** `etl/verificar_informes_2526.py` en local antes de subir y con `--remoto` después, con 0 diferencias.

Motivo: el 03/11/2026 el cuestionario de Alumnado no se podía cambiar a mano en producción (detalle-al-pulsar); las pruebas solo habían llegado a la pantalla ya filtrada. Se volvió a la web anterior el mismo día y se corrigió en la rama `correccion-filtros` (§10).

## 10. Corrección de los filtros (rama `correccion-filtros`, 03/11/2026)

Sin migraciones ni cambios en la base de datos. Orden:
1. Unión a main y comprobación de ficheros; Rodrigo hace el push.
2. Web (`npx clever-tools deploy`): vuelve la navegación al detalle, con la corrección.
3. Comprobación en la web publicada con la lista del §9.

## 11. Acceso con Microsoft (rama `acceso-microsoft`, 04/11/2026)

Se publica **con el paso a producción en las cuentas del Colegio, no antes**. No se une a main hasta entonces, y nada de esto toca el entorno actual (`osxjfmnhcyybgffanlqo`, `encuestas-sfp.niage.eu`). Funcionamiento en la especificación §7.11; lo que configura sistemas, en `docs/MICROSOFT_SISTEMAS.md`.

**Qué lleva:**
- migración 51 (`20261214000051_acceso_microsoft.sql`; era la 44 hasta el 14/12/2026);
- las Edge Functions `admin-usuarios` y `enviar-informes`;
- la web: «Entrar con Microsoft», el enlace del informe con Microsoft y «Dar acceso» en Usuarios.

Con el interruptor `privado.configuracion_acceso.microsoft` apagado, todo funciona como hoy.

### Segundo entorno de pruebas en la nube

**Bloqueado el 04/11/2026.** Supabase deja dos proyectos gratuitos activos por cuenta, y la de Rodrigo ya tiene dos (Encuestas-CSFP e IWL-Platform). Opciones, a decidir por Rodrigo:
- pausar otro proyecto;
- pasar la organización de Encuestas al plan Pro;
- crearlo en una organización del Colegio o de Aonia.

Cuando exista:
1. Crear el proyecto en la región de Irlanda (`eu-west-1`). La contraseña de la base va a `datos_locales/`.
2. Añadir a `supabase/config.toml` un bloque `[remotes.microsoft]` con su `project_id` y:
   - `[remotes.microsoft.auth]`: `site_url` y `additional_redirect_urls` de la web de pruebas, y `enable_signup = false`;
   - `[remotes.microsoft.auth.hook.custom_access_token]`: `enabled = true`, `uri = "pg-functions://postgres/privado/gancho_acceso"`;
   - `[remotes.microsoft.auth.external.azure]`: `enabled = true`, `client_id`, `secret = "env(SUPABASE_AUTH_EXTERNAL_AZURE_SECRET)"`, `url = "https://login.microsoftonline.com/<id de la organización>"`.
   Nada de esto va en la configuración de arriba ni en `[remotes.pruebas]`: el entorno actual no cambia.
3. Migraciones con `npx supabase db push --db-url …` y configuración con `npx supabase config push --project-ref <nuevo>`, **nunca** con el proyecto enlazado.
4. Solo datos de ejemplo (`supabase/tests/fixtures/datos_ejemplo.psql`) y las cuentas de prueba de sistemas: ningún dato real del Colegio.
5. Encender el interruptor: `update privado.configuracion_acceso set microsoft = true, correos_contrasena = '{<cuenta de emergencia>}';`.
6. Desplegar las dos Edge Functions con `--project-ref <nuevo>`.
7. Servir la web de la rama apuntando a ese proyecto, en local o en una aplicación aparte de Clever.
8. Probar la tabla de cuentas de `docs/MICROSOFT_SISTEMAS.md` §7, más:
   - Niage y la cuenta de emergencia con contraseña;
   - administración con Microsoft y nuestro código;
   - un envío de prueba con el informe abierto por el destinatario con Microsoft, y no con otra cuenta.

### En producción (lo hace el equipo técnico del Colegio, con `TRASPASO.md`)

El orden de `TRASPASO.md` §2 y la lista de §9, más:
1. **Antes:** sistemas configura la aplicación de producción (`docs/MICROSOFT_SISTEMAS.md`, una de las dos variantes de doble factor) y nos pasa los identificadores y el secreto.
2. **Cruce de correos:** las cuentas de la plataforma con el correo principal de cada persona en Microsoft. Se corrigen los alias y las cuentas sin correo.
3. **Cuenta de emergencia:**
   - de administración, con contraseña y doble factor;
   - se guarda donde decida el Colegio;
   - su correo va en `correos_contrasena`.
4. Migración 51, las Edge Functions y la configuración de Auth del proyecto de producción: proveedor de Microsoft limitado a la organización, gancho y `enable_signup = false`.
5. Encender el interruptor. Comprobar:
   - una cuenta del Colegio con contraseña es rechazada;
   - con Microsoft, entra;
   - Niage y emergencia entran con contraseña.
6. Anotar la fecha de caducidad del secreto en la lista de claves.

### Probado en local (04/11/2026)

- **Tests de la base:** 575, todos bien. Son los 541 de antes más los 34 de `30_acceso_microsoft.sql`.
- **Tests de la web:** 67.
- **De punta a punta, con el gancho activado en la Supabase local de pruebas:**
  - apagado, todo como hoy;
  - encendido, el Colegio con contraseña es rechazado con el mensaje en español, Niage entra, la sesión con contraseña ya abierta no se renueva y un perfil desactivado es rechazado.
- **Navegador, en ordenador y móvil:**
  - la pantalla de acceso con «Entrar con Microsoft» y el formulario para Niage y emergencia;
  - el botón lleva al proveedor `azure` con vuelta a la web;
  - el motivo de un rechazo se ve en español;
  - el enlace del informe pide Microsoft y no enseña nada;
  - apagado, todo como hoy.
- **Falta:** el inicio de sesión real con Microsoft, que necesita la aplicación de sistemas y el segundo entorno.

## 12. Detalle por clase, supresión conjunta y lo que llega al navegador (rama `informe-docente-clases`, 06/11/2026)

Visto bueno de Rodrigo el 06/11/2026. Orden de siempre:
1. Copia de la nube (`copia_nube.py`) y prueba de restauración; recuento de 2025/26 (`etl/borrar_2526.py --remoto`, sin `--confirmar`).
2. Unión a main (con los dos commits pendientes) y comprobación de que no entra ningún fichero de datos; push (Rodrigo).
3. Migraciones (`npx supabase db push --dry-run` y `npx supabase db push`): 45 (detalle por clase), 46 (supresión conjunta) y 47 (lo que llega al navegador). **Numeración:** la 44 es la de Microsoft, que no está en main; cuando se suba irá por detrás de estas y habrá que subirla con `--include-all` o renumerarla.
4. Tests en la nube (`npx supabase test db --linked`, 608) y validación (`etl/validar_2526.py --remoto`: tres diferencias esperadas, las de §5 punto 16 de la especificación). Recuento igual antes y después.
5. Web (`npx clever-tools deploy`).
6. Comprobación en la web publicada, con la lista del §9 (cada desplegable a mano, en cada pantalla y rol): el detalle por clase en la vista del profesor/a (Dirección y una coordinación), un PDF en versión docente y un envío de prueba abierto por el enlace.


## 13. Administración unida, envío real preparado y versión `fase1-v1.0` (rama `servicio-administracion-unido`, 14/12/2026)

**Propuesto a Rodrigo el 14/12/2026; no se sube nada hasta su visto bueno.** El envío real sigue desactivado: esta subida no toca `privado.configuracion_envio.modo` (sigue en `pruebas`) ni pone `ENVIO_PROFESORADO`.

Hecho antes de proponerlo:
- Copia de la nube del 14/12/2026, comprobada y cifrada (`datos_locales/copias/nube_2026-12-14_1249.dmg`).
- En local: 675 tests de la base, 85 de la web (`npx vitest run --dir src`: desde la raíz, `npm test` también cuenta las copias de `.worktrees/` y da una cifra mayor), tipos sin errores, verificación de informes y validación.
- En la nube, «Atención al cliente» no tiene responsable ni enlaces: la carga de servicios lo puede quitar.

Orden:
1. Recuento de 2025/26 en la nube (`etl/borrar_2526.py --remoto`, sin `--confirmar`).
2. Unión a `main` y comprobación de que no entra ningún fichero de datos; push; etiqueta `fase1-v1.0` en `main` y push de la etiqueta.
3. Migración 50 (`npx supabase db push --dry-run`, debe listar solo la `20261111000050_envio_real_preparado`, y `npx supabase db push`). Solo añade `public.admin_envio_modo()`, de lectura.
4. Edge Function: `npx supabase functions deploy enviar-informes` (envío por tandas y «Cómo se envía»). Sin cambiar ningún secreto.
5. Servicios: `etl/cargar_informes_2526.py --remoto` (14 servicios: Administración con la pregunta de Bachillerato y la de PAI, cada una con su cifra; quita «Atención al cliente»).
6. Tests en la nube (`npx supabase test db --linked`, 675, en tandas si va lenta), recuento igual que en el paso 1, `etl/verificar_informes_2526.py --remoto` (399.972 cifras, 0 diferencias) y `etl/validar_2526.py --remoto` (las tres diferencias esperadas).
7. `etl/comprobar_envio_real.py --remoto`: debe decir modo `pruebas` y envío bloqueado.
8. Web (`npx clever-tools deploy`) y lista del §9 con Dirección, administración y una coordinación: Informes por persona › Servicios › Administración (pantalla y PDF en las dos versiones) y Envío de informes sin la opción de envío real.

## 14. Avisos por correo a administración (Fase 2, rama `integracion`, 21/12/2026)

Cuando se suba la Fase 2 (con el visto bueno de Rodrigo):
1. Migración 73 (`npx supabase db push`): crea las tablas y activa `pg_cron` y `pg_net`.
2. Edge Function: `npx supabase functions deploy avisos-administracion` (sin verificación de JWT, `config.toml`). Usa los
   secretos de correo de `enviar-informes` y uno propio: `npx supabase secrets set AVISOS_CLAVE=<clave aleatoria de 32+ caracteres>`.
3. En el editor SQL de Supabase, la misma clave y la dirección en Vault, y programar:
   ```sql
   select vault.create_secret('https://<proyecto>.supabase.co/functions/v1/avisos-administracion', 'avisos_url');
   select vault.create_secret('<la misma AVISOS_CLAVE>', 'avisos_clave');
   select privado.programar_avisos();   -- con la migración 75, también el borrado por plazos (05:30 UTC)
   ```
   La clave no se escribe en ningún fichero del repositorio. Para quitarlo: `select cron.unschedule('avisos-administracion');`
   (y `'borrado-plazos'`).
4. Comprobar en Accesos › Avisos que ya no sale «El envío diario no está programado» y apuntar las claves con caducidad
   (contraseña SMTP, secreto de la aplicación de Microsoft).

## 15. Textos editables (Fase 2, rama `integracion`, 21/12/2026)

Al subir la Fase 2: migración 74 y `npx supabase functions deploy enviar-informes` (párrafo y firma del correo). Antes de
publicar ninguna encuesta, el Colegio revisa el aviso de privacidad en Encuestas › Textos comunes.

## 16. Borrado por plazos (Fase 2, rama `integracion`, 21/12/2026)

Migración 75. No borra nada hasta que `privado.programar_avisos()` (§14) programa el trabajo diario `borrado-plazos`.
Antes de programarlo en la nube, confirmar con el Colegio los plazos (Accesos › Avisos › Plazos de conservación; por defecto,
respuestas 5 cursos y registro de descargas 2 años).


## 17. Plan de subida de `integracion` a `main` y a la nube (Fases 2 y 3, aprobado por Rodrigo el 23/12/2026)

**Aprobado con un cambio:** los avisos diarios tampoco se programan hasta el traspaso (17.5). **No se ejecuta hasta que Rodrigo cierre el §13** con la validación desde la otra red.

**No se ejecuta nada hasta el visto bueno de Rodrigo.** Cada paso tiene un resultado esperado. Si no se cumple, se para ahí y se decide antes de seguir.
- Esta subida no toca el envío real: `modo` sigue en `pruebas` y no se pone `ENVIO_PROFESORADO`.
- No activa el acceso con Microsoft: `microsoft` sigue en falso y el gancho de Auth no se registra.
- No publica ninguna encuesta ni envía nada al Colegio.

**Condiciones previas:**
- §13 cerrado: Rodrigo pasa la validación desde la otra red y la verificación da 0 diferencias.
- Decididos los puntos de «Qué queda sin programar» de este apartado.

**Qué sube:**
- 47 commits;
- migraciones 51 a 75 (25);
- cuatro Edge Functions: `admin-usuarios`, `avisos-administracion` (nueva), `enviar-informes` y `enviar-respuesta` (nueva);
- la web con las Fases 2 y 3.

`main` tiene un commit que `integracion` no tiene (`verificacion-reintentos`: conexión vigilada y validación). La unión es una fusión sin conflictos (`git merge-tree`), no un avance rápido. Por eso todas las comprobaciones locales se hacen sobre el resultado de la fusión.

### 17.1 Antes, en local (sin tocar la nube)

1. **Fusión de prueba:** `main` en `integracion`, en local y sin push. Batería completa sobre el resultado:
   - `preparar_local.sh`;
   - tests de la base (hoy 1.208);
   - tests de la web (`npx vitest run --dir src`, hoy 141) y tipos;
   - tests del ETL;
   - `verificar_informes_2526.py`: 0 diferencias;
   - `validar_2526.py`: salida 0.
2. **Sin datos en la unión:** en `git diff --name-only origin/main..integracion` no hay ningún `.csv`, `.xlsx`, `.xls` ni copia, ni nada de `datos_locales/`. El contenido nuevo de `docs/` no lleva nombres ni correos reales.
3. **Lista del §9** en local, con Dirección, administración y una coordinación, y además las pantallas nuevas:
   - Encuestas (editor, vista previa, textos);
   - Accesos › Avisos (plazos);
   - Evolución;
   - Encuestas › Textos comunes.

### 17.2 Copia cifrada y ensayo de las migraciones sobre la copia

4. **Recuento de 2025/26 en la nube** (`etl/borrar_2526.py --remoto`, sin `--confirmar`). Se apunta junto con el tamaño de la base:
   ```sql
   select pg_size_pretty(pg_database_size(current_database()));
   ```
   Hoy el plan es Free, con 500 MB.
5. **Copia de la nube** con `supabase/scripts/copia_nube.py`:
   - restaura en una Supabase aparte (puertos 564xx) y compara recuentos, validación, usuarios, factores de doble factor y registro;
   - se cifra como la del 14/12 (`.dmg` con contraseña) en `datos_locales/copias/`;
   - se anotan la huella SHA-256 y la ruta.
6. **Ensayo de las migraciones sobre esa copia restaurada**, no sobre la de desarrollo: `copia_nube.py --comprobar <copia del paso 5> --ensayo`.
   - Deja la base restaurada encendida (puerto 56422), con la tabla de migraciones de la nube.
   - Dice cuáles del repositorio están pendientes y escribe los comandos de abajo.
   - Se apaga con `copia_nube.py --parar`.

   Después:
   - `npx supabase db push --db-url <base restaurada> --dry-run`: debe listar exactamente las 25 migraciones, de la `20261214000051` a la `20261222000075`; y `db push --db-url`;
   - tests de la base contra la copia (`npx supabase test db --db-url`): los 1.208;
   - `verificar_informes_2526.py` y `validar_2526.py` con `DATABASE_URL` en la copia: 0 diferencias y salida 0;
   - el recuento de 2025/26 es igual al del paso 4;
   - usuarios, perfiles y factores, iguales a los de antes;
   - el tiempo de cada migración se apunta (para avisar si alguna bloquea la base unos segundos).

   Si algo falla aquí, se corrige en `integracion` y se repite desde el paso 1. La nube no se ha tocado.

### 17.3 Comprobación de cuentas de administración (antes de migrar)

7. Con una consulta de solo lectura en la nube:
   ```sql
   select count(*) filter (where activo), count(*) filter (where activo and f.verificado)
   from public.usuario_perfil p
   left join lateral (select true verificado from auth.mfa_factors m
                      where m.user_id = p.id and m.status = 'verified' limit 1) f on true
   where rol = 'administrador';
   ```
   Se cuentan también las de dominio fuera de Niage, sin mostrar correos.
   - **Tiene que haber al menos dos cuentas activas, y las dos con doble factor verificado.** La migración 70 impide quitar o desactivar una si quedan menos de dos, pero no crea la segunda.
   - **Si hay menos de dos,** se para: Rodrigo decide quién es la segunda (otra cuenta de Niage o la de emergencia del Colegio). Una invitación a una cuenta del Colegio es un envío al Colegio: necesita su visto bueno.
   - Los avisos diarios no se programan en esta subida (17.5), así que ninguna cuenta recibe correos nuevos.

### 17.4 Subida

8. **Unión a `main`** con la fusión probada en 17.1 y la comprobación del paso 2. El push lo hace Rodrigo. Etiqueta `fase2-v1.0` en `main` cuando termine el paso 13, no antes.
9. **Migraciones en la nube:**
   - `npx supabase db push --dry-run`: las mismas 25 del ensayo, ni una más;
   - después `npx supabase db push`;
   - no se usa `supabase config push`: el gancho de Microsoft y la configuración de Auth no se tocan.
10. **Edge Functions:**
    - `npx supabase functions deploy admin-usuarios`, `enviar-informes`, `enviar-respuesta` y `avisos-administracion`;
    - comprobar que `avisos-administracion` y `enviar-respuesta` quedan sin verificación de JWT, como en `config.toml`, y las otras dos con ella;
    - `AVISOS_CLAVE` no se crea todavía: sin ella, `avisos-administracion` responde 401 a todo (exige una clave de 24 o más caracteres);
    - ningún secreto cambia, y `ENVIO_PROFESORADO` sigue sin existir.
11. **Comprobación en la nube:**
    - recuento de 2025/26, igual que en el paso 4;
    - tests de la base (`npx supabase test db --linked`, los 1.208; en tandas si va lenta);
    - `verificar_informes_2526.py --remoto`: 0 diferencias;
    - `validar_2526.py --remoto`: las diferencias esperadas del §13 y ninguna más;
    - `comprobar_envio_real.py --remoto`: modo `pruebas` y envío bloqueado;
    - `privado.configuracion_acceso.microsoft` en falso.
    - Los dos `--remoto` largos los lanza Rodrigo desde la otra red si la conexión de aquí corta, como en el §13.
12. **Web:** `npx clever-tools deploy` desde `main`, y lista del §9 en la web publicada con los tres roles, con las pantallas nuevas del paso 3.
13. **Usuarios iguales:** número de perfiles activos por rol y de factores de doble factor, igual que en el paso 5. Entonces, etiqueta `fase2-v1.0`.

### 17.5 Qué se programa y qué queda sin programar

**Con esta subida no se programa nada:** `privado.programar_avisos()` no se ejecuta, y no se crean `AVISOS_CLAVE` ni los secretos de Vault. Comprobación después del paso 11:
```sql
select count(*) from cron.job;   -- 0
```
En Accesos › Avisos sale «El envío diario no está programado», como debe.

**Queda sin programar hasta el traspaso o hasta que el Colegio confirme:**
- **Avisos diarios a administración** (§14): hasta el traspaso al Colegio. Entonces, con las cuentas de administración del Colegio:
  - `AVISOS_CLAVE` y Vault, como en el §14;
  - `select privado.programar_avisos();`
  - si el borrado aún no está confirmado, `select cron.unschedule('borrado-plazos');` en la misma transacción.
- **Borrado por plazos** (§16): hasta que el delegado de protección de datos confirme los plazos por escrito (`docs/PROTECCION_DATOS_DPD.md`, apartado 3, con la propuesta de 10 cursos).
  - Antes de programarlo, se pone el plazo aprobado en Accesos › Avisos › Plazos de conservación. Hoy el valor por defecto es 5 cursos, que borraría de 2018/19 a 2021/22 si ya están cargados.
  - Hoy en la nube solo está 2025/26, así que esperar no tiene coste.
- **Envío real del informe al profesorado** (`docs/ENVIO_REAL.md`): sin cambios.
- **Acceso con Microsoft** (§11): con el paso a producción en las cuentas del Colegio.
- **Publicar encuestas de la Fase 2:** ninguna se publica hasta que el Colegio revise el aviso de privacidad y los textos (§15) con su delegado.
- **SharePoint:** fuera de esta entrega (`docs/TRASPASO.md` §10.1).

### 17.6 Si algo sale mal

- **Antes del paso 9:** no se ha tocado la nube. Se para y se corrige en `integracion`.
- **Después de las migraciones:** primero se corrige hacia delante con una migración nueva, probada en local y en la copia.
  - Si los datos de 2025/26 o los usuarios no cuadran y no se puede corregir, se restaura la copia del paso 5. En el plan Free no hay restauración a un momento dado.
  - Antes de restaurar, se avisa a Rodrigo y se para la web.
- **Web:** se vuelve a desplegar la versión anterior de `main` (etiqueta `fase1-v1.0`).
- **Funciones:** se despliegan desde esa misma etiqueta. `avisos-administracion` no tiene nada programado ni clave: basta con borrarla (`npx supabase functions delete avisos-administracion`).

### 17.7 Recarga de 2025/26 en la nube con el cuestionario en inglés (paso aparte, después del §17)

Decidido por Rodrigo el 23/12/2026: paso aparte, después de esta subida y con su visto bueno. Cargado en local el 23/12/2026 (`etl/personal_en_2526.py`): sus valoraciones y sus respuestas abiertas (estas, solo para Dirección y administración); sus dos afirmaciones solo en inglés quedan fuera (especificación §5.11).

En la nube solo entra recargando 2025/26 entero (`cargar_2526.py` borra el curso y lo vuelve a cargar):
1. **Copia cifrada** como en el paso 5, con su comprobación (`copia_nube.py --comprobar`).
2. **Recuento antes:** `borrar_2526.py --remoto` sin `--confirmar` (solo cuenta) y las respuestas abiertas por cuestionario; se guardan en `datos_locales/informes/`.
3. **Recarga** con la secuencia del §5: carga, asignaciones (aplicadas con la misma revisión), responsables, abiertas, informes y tutores.
4. **Recuento después:** mismas cifras que antes, salvo personal: 4 respuestas más (idioma inglés) y sus abiertas. Cualquier otra diferencia detiene el paso y se restaura la copia.
5. **Verificación** (`verificar_informes_2526.py --remoto`, 0 diferencias) y **validación** (`validar_2526.py --remoto`, salida 0).

Las asignaciones y cargos se vuelven a cargar desde `datos_locales/`; si en la nube se cambió alguno desde la pantalla después de la última carga, se exporta antes y se compara.

### 17.8 Carga del histórico en la nube (preparada; espera al encargo firmado y al plazo de conservación)

**Decisión de Rodrigo del 24/12/2026:** el histórico no se sube hasta que el Colegio firme el encargo de tratamiento y fije
el plazo de conservación de las respuestas (`docs/PROTECCION_DATOS_DPD.md` §3).

**Alcance decidido el 23/12/2026:**
- de 2018/19 a 2023/24;
- sin respuestas abiertas, sexo ni nombres escritos a mano;
- en el plan gratuito.

**Hecho en local el 23/12/2026:** los seis cursos cargados y verificados con 0 diferencias, y la batería completa en verde
con el histórico cargado (`docs/FASE3_HISTORICO.md`; cifras en `datos_locales/informes/historico/INFORME_HISTORICO.md` §8).

**Condiciones, las tres:**
1. Encargo firmado.
2. Plazo de las respuestas fijado por escrito. Con 5 cursos, 2018/19 a 2021/22 ya han vencido, y subirlos no tendría sentido.
3. Visto bueno de Rodrigo para esta subida.

**Pasos (cada uno con su resultado esperado; si no se cumple, se para):**
1. **Plazo en la plataforma:** Accesos › Avisos › Plazos de conservación, con el valor firmado. Antes de seguir:
   ```sql
   select curso, vencido from privado.cursos_con_respuestas();   -- ningún curso del histórico vencido
   select count(*) from cron.job;                                -- 0: el borrado sigue sin programar
   ```
2. **Copia cifrada de la nube** como en el paso 5 (`copia_nube.py`, comprobada y cifrada en `datos_locales/copias/`).
3. **Tamaño de la base antes:** `select pg_size_pretty(pg_database_size(current_database()));`. Se esperan entre 150 y
   200 MB más, dentro de los 500 MB del plan Free.
4. **Carga, del curso más reciente al más antiguo** (algunas correspondencias apuntan a preguntas que crea un curso posterior).
   Cada carga es una transacción: si se corta, no queda nada a medias.
   ```sh
   F=datos_locales/fuentes/historico
   for c in 2324:2023/24 2223:2022/23 2122:2021/22 2021:2020/21 1920:2019/20 1819:2018/19; do
     .venv/bin/python etl/cargar_curso.py --curso ${c#*:} --fuentes $F --correspondencias etl/cursos/${c%%:*}.json --nuevas --remoto || break
     .venv/bin/python etl/verificar_curso.py --curso ${c#*:} --fuentes $F --correspondencias etl/cursos/${c%%:*}.json --remoto || break
   done
   ```
   - Cada carga da las mismas preguntas iguales, por correspondencia y sin casar que en local (`carga_AAAA.md`).
   - Cada verificación da 0 diferencias, 0 solo en el fichero y 0 solo en la base.
5. **2025/26 sin cambios:** `verificar_informes_2526.py --remoto --intentos 10` con 0 diferencias y
   `validar_2526.py --remoto --intentos 10` con salida 0.
6. **Tests en la nube** (`npx supabase test db --linked`): pasan con el histórico cargado (los tests 13 y 43 ya no
   dependen de los datos).
7. **Tamaño de la base después**, y Evolución revisada en la web con Dirección y con una coordinación.

**Si algo sale mal:** una carga cortada no deja nada. Un curso cargado con diferencias se vuelve a cargar, porque la carga
es repetible y borra antes solo los cuestionarios de la ETL de ese curso. Si hay que quitarlo todo, se restaura la copia del
paso 2.

