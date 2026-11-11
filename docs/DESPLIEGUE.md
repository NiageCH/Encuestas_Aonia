# Despliegue (paso 10)

Plan para pasar de Supabase local a producción. Nada de esto se ha ejecutado todavía: cada paso
en la nube lo autoriza Rodrigo antes de hacerlo.

## 0. Bloqueante previo

| Qué | Quién | Por qué |
|---|---|---|
| Confirmación de sistemas del Colegio de que aceptan Supabase (§10, pregunta 4) | Rodrigo con sistemas | Su guía técnica dice que las herramientas con servidor, base de datos o usuarios las alojan ellos. Si no aceptan, el frontend no cambia (todo el acceso a datos está en `src/data/`), pero hay que rehacer el backend en su infraestructura. |
| Contratos de tratamiento de datos (RGPD) | Rodrigo (Niage) con el Colegio y Aonia | Niage actúa como encargado del tratamiento. Supabase y Brevo tienen sus propios acuerdos de tratamiento (DPA) que hay que aceptar al crear las cuentas. Incluir en el encargo: el registro de descargas (quién descargó qué PDF, CSV o ZIP, cuándo y con qué código) se conserva **dos años desde cada descarga** y después se borra (aprobado el 28/10/2026; especificación §7.7). Incluir también (criterio confirmado por Mark el 28/10/2026): Dirección y administración ven resultados de menos de 5 respuestas (§5.0); se tratan las **respuestas abiertas** tal cual, que pueden contener datos personales de terceros (§7.9); y se envían por correo **enlaces personales al profesorado**, con registro de cada apertura (§7.10). Conservación (28/10/2026): las respuestas (también las abiertas), propuesta de **5 cursos y después se borran**, pendiente de confirmar por el Colegio; los envíos de informes, los enlaces y sus aperturas, dos años, como las descargas. |

## 1. Lo que necesito de Rodrigo

| # | Qué | Detalle | Dónde va |
|---|---|---|---|
| 1 | **Proyecto Supabase** en la región **Irlanda, UE (eu-west-1)**, en la organización de Niage. **Creado el 22/10/2026** (`osxjfmnhcyybgffanlqo`, plan Free) | Pasar al plan **Pro** antes de las pruebas con el Colegio: los proyectos gratuitos se pausan tras una semana sin uso y no tienen copias de seguridad diarias. | — |
| 2 | **Referencia del proyecto** (project ref) y **contraseña de la base de datos** | Para enlazar el repositorio (`supabase link`) y subir las migraciones. | Solo en el equipo de Rodrigo (`.env`, fuera de git) |
| 3 | Que Rodrigo ejecute `npx supabase login` en su equipo | La CLI necesita su token personal; no se comparte. | Su equipo |
| 4 | **Clave anon** y **URL** del proyecto | Son públicas por diseño (van en el frontend; la seguridad la dan RLS y las RPC). | Variables del alojamiento web |
| 5 | **Clave de servicio** (service_role) | Solo para la ETL en local. La Edge Function la recibe de Supabase sin que la tengamos que copiar. | `.env` local de Rodrigo, nunca en git ni en el alojamiento |
| 6 | **Cuenta de Brevo** (plan gratuito: 300 correos al día, suficiente) | Clave SMTP para Supabase Auth. | Panel de Supabase (SMTP) |
| 7 | **Remitente provisional de Niage** verificado en Brevo | Mientras el Colegio no publique sus registros DNS (spec §3). | Brevo |
| 8 | **Alojamiento web** con región UE y despliegue automático desde GitHub | Decisión pendiente (ver abajo). Acceso a la cuenta o invitación al repositorio. | — |
| 9 | **Registros DNS del Colegio** | `encuestas.sfpaula.com` (CNAME al alojamiento) y, para enviar desde `encuestas@sfpaula.com`, los que indique Brevo al dar de alta el dominio (código de verificación, DKIM y DMARC). | Sistemas del Colegio |
| 10 | **Primer administrador** | El correo con el que entrará Rodrigo en producción; los demás se invitan desde la aplicación. | — |
| 11 | **Excel de asignación docente** y lista de jefaturas | Para que los informes de profesores y departamentos sean reales (sin él, se despliega sin asignaciones). | ETL |

### Alojamiento web: decisión pendiente

La aplicación es estática (HTML, CSS y JS): el alojamiento solo sirve ficheros; los datos van
del navegador a Supabase (Irlanda, UE) y nunca pasan por él. Aun así, la especificación pide región
UE y despliegue automático desde GitHub. Opciones a valorar:

- **Proveedor europeo** (por ejemplo, Clever Cloud o Scaleway): datos y empresa en la UE. Hay
  que comprobar que el despliegue automático desde GitHub y el certificado del dominio propio
  funcionan como esperamos.
- **Netlify, Vercel o Cloudflare Pages:** muy cómodos (GitHub, certificados y vistas previas),
  pero son empresas de EE. UU. con red de distribución mundial.

Recomendación: proveedor europeo, por coherencia con la guía del Colegio. Decide Rodrigo.

## 2. Orden de trabajo

Cada paso se comprueba antes de pasar al siguiente. En cada subida de la web, además, la lista de comprobación del §9.

1. **Supabase en la nube** (Rodrigo crea el proyecto; yo preparo y él ejecuta o autoriza):
   - `npx supabase link --project-ref <ref>`
   - `npx supabase db push` (las 14 migraciones)
   - `npx supabase functions deploy admin-usuarios`
   - `npx supabase secrets set SITIO_URL=<dirección provisional del alojamiento>`
   - Configuración de Auth igual que `supabase/config.toml`: alta libre desactivada, enlaces de
     24 horas, contraseñas de 10 caracteres con letras y números, TOTP activado, plantillas de
     correo en español (`supabase/templates/`), URL del sitio y de redirección.
   - Comprobar que el doble factor es obligatorio: `select public.mfa_admin_obligatorio()` debe devolver `true` (el interruptor `app.mfa_admin_obligatorio` solo existe en local).
   - Tests de la base de datos contra la nube: `npx supabase test db --linked` (corren en
     transacciones que se deshacen; no dejan datos).
2. **Carga de datos en la nube:** `DATABASE_URL` de producción en el `.env` local de Rodrigo,
   `etl/cargar_2526.py --remoto` y validación contra la nube (`etl/validar_2526.py`, con la misma
   opción). **No se cargan los docentes de ejemplo.**
3. **Correo:** Brevo con el remitente provisional de Niage → SMTP en Supabase Auth → prueba de
   invitación y de recuperación de contraseña a un correo de Rodrigo.
4. **Alojamiento web:** conectar el repositorio, variables `VITE_SUPABASE_URL` y
   `VITE_SUPABASE_ANON_KEY`, orden de compilación `npm ci && npm run build`, carpeta `dist`.
   Cabeceras de seguridad (política de contenidos que solo permita conexiones al proyecto de
   Supabase). Las rutas van tras «#», así que no hacen falta reglas de reescritura.
5. **Primer administrador:** alta de Rodrigo desde el panel de Supabase y su perfil de
   administrador con una sentencia SQL; al entrar, alta del doble factor. Desde ahí, invitaciones
   desde la aplicación.
6. **Dominio:** registro DNS de `encuestas.sfpaula.com` (sistemas del Colegio) → certificado en el
   alojamiento → actualizar URL del sitio y de redirección en Auth y `SITIO_URL`.
7. **Remitente del Colegio:** dominio `sfpaula.com` en Brevo con sus registros DNS → cambiar el
   remitente a `encuestas@sfpaula.com`.
8. **Pruebas finales:** móvil, iPad y escritorio; cada rol con un usuario real; PDF individuales y
   en lote; exportaciones.
9. **Documentación:** manual de administración y guía de uso de una página.
10. **Tarjeta en la intranet** del Colegio que enlace a `encuestas.sfpaula.com`.

## 3. Lo que preparo antes, sin tocar la nube

- Opción `--remoto` en `etl/validar_2526.py` (hoy solo valida contra la base de datos local).
- Fichero de configuración del alojamiento elegido, con las cabeceras de seguridad.
- Guion SQL del primer administrador.
- Lista de comprobación de la configuración de Auth para compararla con el panel.
- Borradores del manual del administrador y de la guía de usuario.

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
| 2 | `etl/cargar_asignaciones.py datos_locales/asignacion_2526_desde_alexia.xlsx --remoto` | 799 asignaciones de 97 docentes: nombre, apellidos, correo del Colegio, departamento y situación (alta o baja). **Son datos personales del personal docente**: por eso hace falta la autorización. |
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
- migración 44 (`20261104000044_acceso_microsoft.sql`);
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

### En el paso a producción en las cuentas del Colegio

El orden de siempre (§2 y la lista de §9), más:
1. **Antes:** sistemas configura la aplicación de producción (`docs/MICROSOFT_SISTEMAS.md`, una de las dos variantes de doble factor) y nos pasa los identificadores y el secreto.
2. **Cruce de correos:** las cuentas de la plataforma con el correo principal de cada persona en Microsoft. Se corrigen los alias y las cuentas sin correo.
3. **Cuenta de emergencia:**
   - de administración, con contraseña y doble factor;
   - se guarda donde decida el Colegio;
   - su correo va en `correos_contrasena`.
4. Migración 44, las Edge Functions y la configuración de Auth del proyecto de producción: proveedor de Microsoft limitado a la organización, gancho y `enable_signup = false`.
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

