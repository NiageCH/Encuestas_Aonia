# Progreso

Plan de trabajo en `docs/ESPECIFICACION.md` §9.

| Paso | Estado |
|---|---|
| 1. Repositorio, estructura, README, PROGRESO | Hecho |
| 2. Supabase local: migraciones, RLS, RPC, tests de anonimato | Hecho en local; proyecto en la nube creado en Irlanda (UE) y enlazado el 22/10/2026 |
| 3. ETL y validación | Hecho (validación completa en verde; personal en inglés cargado en local el 23/12/2026, falta la nube) |
| 4. Auth, perfiles, invitaciones, doble factor | Hecho en local (falta Brevo, en el despliegue) |
| 5. Diseño de la intranet y vistas por colectivo | En curso: alumnos, familias y personal hechas en local |
| 6. Panel general | Hecho en local (preguntas comunes candidatas, pendientes de confirmar) |
| 7. Vista e informes de profesor | Hecho con la asignación real de Alexia (en local); falta que el colegio confirme los departamentos |
| 8. Informes de responsables | Hecho: Equipo de Individualización, departamentos con 5 o más y Superiores (no docentes); vista y PDF |
| 9. Administración de usuarios y registro | Hecho en local |
| 10. Despliegue | Entorno de pruebas de Niage. Producción la alojan e integran el Colegio y su equipo técnico (14/12/2026): `docs/TRASPASO.md` |

## Histórico de 2018/19 a 2023/24 cargado en local (rama `integracion`, 23/12/2026)

- **Los seis cursos están cargados en local, cada uno verificado con 0 diferencias** con `etl/verificar_curso.py`, que
  recuenta desde los ficheros originales. Detalle y criterios en `docs/FASE3_HISTORICO.md`; cifras en
  `datos_locales/informes/historico/INFORME_HISTORICO.md` §8.
- **Herramientas nuevas:**
  - `etl/tabla_analisis.py`: tablas de análisis al formato de exportación.
  - `etl/verificar_curso.py`.
  - Informe de carga con descartes, avisos y notas del curso.
- **Personal de 2021/22 cargado:** los ficheros de 2023 son copias de los de 2022, según el número de encuesta y la fecha
  de creación.
- **Falta el personal de 2022/23:** hay que pedirlo al Colegio.
- **Decisiones de Rodrigo:**
  - PIM unificado.
  - «Very little» = 2 y «Nothing» = 1 son una suposición, anotada en cada uso.
  - Secretaría, Monitores y «he aprendido» siguen separadas hasta que confirme el Colegio.
- **Pendiente:** la subida a la nube, con su visto bueno.

## Personal en inglés, plazos y plan aprobado (rama `integracion`, 23/12/2026)

- **Cuestionario de personal en inglés de 2025/26 (`Employee_2526.csv`), cargado en local:**
  - `etl/personal_en_2526.py` pasa sus textos al español (cabeceras, ítems, departamentos, opciones, «Yes»/«No» y «N/A»). Las preguntas caen en los mismos códigos del diccionario, dentro del cuestionario «PER» con idioma «en».
  - Cada texto está emparejado por posición dentro de su bloque y revisado uno a uno.
  - Dos afirmaciones de la matriz de departamentos solo existen en inglés: no se cargan (decisión del 23/12/2026; equivalen a un desglose por idioma, especificación §5.11). El informe de carga las anota como descarte.
  - Sus respuestas abiertas se cargan con las españolas, en la misma pregunta y con las mismas reglas (solo Dirección y administración).
  - La validación suma al control del prototipo (que solo tenía el español) las 4 respuestas leídas directamente del fichero, solo si la base las tiene.
  - Fichero de ejemplo inventado (`etl/ejemplos/encuesta_facil/Employee_2526.csv`) y `etl/tests/test_personal_en.py`.
- **Plazos:** en `docs/PROTECCION_DATOS_DPD.md`, propuesta de 10 cursos, justificada por la evolución, con lo que borraría el sistema con 5. El borrado sigue sin programar.
- **Plan de subida** (DESPLIEGUE §17), aprobado con un cambio: tampoco se programan los avisos hasta el traspaso.
  - `copia_nube.py --ensayo` deja la base restaurada encendida para el ensayo de migraciones; `--parar` la apaga.
  - No se ejecuta hasta que Rodrigo cierre el §13.
- **Histórico:** alcance decidido (de 2018/19 a 2023/24, sin abiertas, sexo ni nombres, plan gratuito). Estimación recalculada: unos 6 días (`datos_locales/informes/historico/INFORME_HISTORICO.md`).

## Histórico, delegado de protección de datos, SharePoint y plan de subida (rama `integracion`, 23/12/2026)

- **Histórico:**
  - 184 ficheros (2011/12 a 2025/26) movidos a `datos_locales/fuentes/historico/`, con la huella de cada uno comprobada; git no los ve.
  - Informe previo a la carga en `datos_locales/informes/historico/INFORME_HISTORICO.md` (fuera de git), sin cargar nada.
  - Hallazgos principales:
    - personal 2022/23 no está: los ficheros «2022» y «2023» son la misma encuesta de 2021/22;
    - sin cambios de escala reales;
    - unas 300 preguntas del cuestionario antiguo (hasta 2017/18) sin equivalente;
    - el histórico completo no cabe en el plan Free;
    - con el plazo de 5 cursos, el borrado automático eliminaría de 2011/12 a 2021/22.
  - `Employee_2526.csv` es el cuestionario de personal en inglés de 2025/26 que faltaba (4 respuestas). Corrección: no tiene 15 preguntas propias; esas 15 están en el español con otro formato. Las propias son dos afirmaciones de la matriz de departamentos.
- **Para el delegado de protección de datos del Colegio:** `docs/PROTECCION_DATOS_DPD.md`, con el aviso de privacidad, los plazos y los textos de difusión, y los puntos que tiene que decidir. No se ha enviado.
- **SharePoint:** documentado como mejora posible en `docs/TRASPASO.md` §10.1, sin construir.
- **Plan de subida** de `integracion` a `main` y a la nube: `docs/DESPLIEGUE.md` §17. Pendiente del visto bueno de Rodrigo y del cierre del §13.

## Traspaso al Colegio: preparación (14/12/2026)

El Colegio pide el proyecto completo para alojarlo e integrarlo en su intranet. No se entrega nada hasta cerrar la propiedad del código con Aonia y firmar el encargo de tratamiento.
- **Hecho:** `docs/TRASPASO.md` (compilar y desplegar desde cero, secretos sin valores, funciones, sin almacenamiento de archivos, carga y formato, Microsoft Forms, ramas, anonimato, traspaso de Supabase y claves que renovar). `DESPLIEGUE.md` con un solo plan; `MIGRACION_SERVIDOR_COLEGIO.md`, descartado.
- **Nube:** copia del 14/12/2026 comprobada (restaurada aparte: recuento, validación, usuarios y registro idénticos) y guardada cifrada (`datos_locales/copias/nube_2026-12-14_1249.dmg`, AES-256, clave en el Llavero de Rodrigo). Cuentas de demo eliminadas con la función de Accesos (anotado en el registro) y `demo_accesos.txt` borrado. Lista de usuarios sin contraseñas ni factores en `datos_locales/`.
- **`copia_nube.py`:** la nube va una versión de Auth y Storage por delante de la Supabase local; la prueba de restauración deja fuera solo en esos esquemas las columnas o tablas que aquí no existen y avisa de cuántos valores no nulos tenían (hoy, ninguno). Nueva opción `--comprobar` para comprobar una copia ya hecha.
- **Historial de git** (133 commits, todas las ramas): sin claves ni contraseñas (solo la `postgres:postgres` pública de la base local), sin ficheros de datos, sin ninguno de los nombres ni correos del profesorado de Alexia, sin textos de respuestas y sin cifras de resultados.
- **Ramas:** `acceso-microsoft` (migración 51) y `fase2` (52 a 67) renumeradas por encima de la 50, sin unir a `main`. Antes de unirlas hay que rehacer las funciones que `main` cambió después (`TRASPASO.md` §7).
- **Cifra de la verificación de informes:** 390.533 era la del 10/11/2026 (profesorado, jefaturas, Equipo de Individuación y tabla del informe del profesor/a). El 11/11/2026 se añadieron tutoría y servicios (9.456 cifras más): 399.989 en la nube con 15 servicios; 399.972 en local con 14, tras unir Administración y Atención al cliente (17 cifras menos).

## Administración unida y envío real preparado (rama `servicio-administracion-unido`, 11/11/2026)

- **Administración:** Mark confirma que «Atención al cliente» (encuesta del alumnado de PAI) es Administración. Un solo informe: en la tabla del alumnado, la pregunta de Bachillerato («Administración») y la de PAI («Atención al cliente»), cada una con su cifra, sin mezclar respuestas. 14 servicios. `cargar_informes_2526.py` borra el servicio que ya no está en la lista si no tiene responsable ni enlaces enviados; si los tiene, no carga nada y avisa.
- **PDF de tutoría y servicios:** la cifra de la línea de referencia ya no se monta sobre el texto, y la nota «menos de 5» no sale dos veces en la versión del destinatario.
- **Envío real preparado, sin activar** (`docs/ENVIO_REAL.md`): migración 50 (la pantalla sabe el modo), «Cómo se envía» en modo activo (prueba por defecto o a cada destinatario), envío por tandas en la Edge Function y comprobación previa `etl/comprobar_envio_real.py`. Se activa solo con la confirmación escrita del Colegio.
- **Probado:** 675 tests de la base (nuevo: 36) y 290 de la web; verificación independiente con 0 diferencias en local; los dos cerrojos y la vuelta atrás, en local.

## Tutoría, servicios, envío en un paso y guía para desarrolladores (rama `tutoria-servicios-envio`, 11/11/2026)

Respuestas de Mark: el informe de tutoría va solo al tutor/a (no al cotutor/a); el de servicio, solo al responsable (sin copia al directivo), con una lista que mantiene administración desde la aplicación; la labor tutorial de familias y personal, solo como referencia del Colegio. Especificación §7.12 a §7.14.
- **Hecho:** migración 49 (tablas de tutoría y servicios, informes con las dos versiones sobre `public.resultados`, responsables de servicio, envío en un paso con exclusiones, comprobación de lo visible y aviso de ya enviado, enlace y descarga de los dos informes nuevos); pantallas Informes por persona › Tutoría y › Servicios (con la lista de responsables para administración), PDF completo y del destinatario, enlace personal, y Envío de informes rehecho (tipo de informe, todos sus destinatarios o acotar, vista previa con avisos separados, casillas, «Ver como lo recibe»). Correo de la Edge Function para los dos informes nuevos.
- **Carga:** `etl/informes_2526.py` y `etl/cargar_informes_2526.py` (qué preguntas van en cada informe: 15 servicios; 14 desde que Administración y Atención al cliente son uno), `etl/cargar_tutores_2526.py` (hoja «Tutores» de Alexia; los 35 grupos con encuesta tienen tutor/a). En `preparar_local.sh`.
- **Grupos «.Comp»:** se emparejan con el grupo de la encuesta del mismo curso y letra, como la asignación. Aplicado solo en local; **en la nube, a la espera de que Rodrigo lo confirme**.
- **Probado:** 661 tests de la base (nuevo: 35) y 290 de la web; verificación independiente ampliada a tutoría y servicios (también frente a la hoja de Alexia y al catálogo), 0 diferencias en local; recorrido en el navegador con administración (pantallas, PDF, responsable, envío de tutoría, servicios y profesorado, muestra) y con la coordinación (no llega), sin errores en consola, también en móvil.
- **Pendiente:** responsables de servicio (los pone el Colegio desde la aplicación). Subido a la nube el 11/11/2026; «Atención al cliente» resuelto en la rama siguiente.
- **Guía para desarrolladores:** `docs/GUIA_DESARROLLO.md` (entorno local, organización del código y de la base de datos, reglas, comprobaciones antes de cada cambio y despliegue).

## Encabezados y notas del informe del profesor/a (rama `informe-profesor-encabezados`, 10/11/2026)

Petición de Mark: en «Detalle por pregunta» leyó la columna «Profesor/a» como media de las de PAI y Bachillerato. Comprobación independiente sobre los datos (cifras fuera de git): la columna del docente es la media de sus clases propias visibles (la captura era la versión docente en PDF); las de PAI y Bachillerato, todo el alumnado de la etapa sobre todo el profesorado; la «·» del Colegio, porque esa pregunta solo está en PAI y Bachillerato (migración 47). Especificación §7.2.
- **Hecho:** encabezados «Este profesor/a (sus clases)» y «… (todo el profesorado)», también en las tarjetas; texto de introducción; con dos etapas o más, columnas por pares (su media en la etapa y la de todo el profesorado); notas en lugar de «·» o huecos, también en el detalle por clase; la tabla por pregunta ahora también en la pantalla del enlace personal. Pantalla, PDF completo y docente y enlace, con un solo modelo (`src/data/tablaProfesor.ts`).
- **Migración 48:** la media de todo el profesorado de una etapa sale aunque todas las clases del docente en esa etapa estén ocultas (antes faltaba en 28 preguntas de docentes de PAI, versión docente).
- **Probado:** 614 tests de la base (nuevo: 34) y 81 de la web; validación de 2025/26 con las tres diferencias esperadas; capturas y PDF de dos docentes en las dos versiones y en móvil; desplegables y filtros cambiados a mano con Dirección, administración y coordinación (DESPLIEGUE §9), sin fallos ni errores en consola.
- **Pendiente de Mark (sin construir):** informe por tutor/a, informe por servicio y envío en un paso por tipo de informe. Construido el 11/11/2026 (arriba).
- **Comprobación independiente de los informes** (`etl/verificar_informes_2526.py`, 10/11/2026): recalcula desde las respuestas, sin funciones de la plataforma, todos los informes del profesorado, de las jefaturas y del Equipo de Individuación, versión completa y del destinatario, y la tabla del frontend. En local: 390.533 cifras comparadas y 15.849 comprobaciones del criterio de anonimato, 0 diferencias. En la lista de cada carga y de cada cambio en los informes (README, DESPLIEGUE §9).
- **Nube, 10/11/2026:** la verificación da lo mismo que en local (390.533 cifras, 0 diferencias). Los 614 tests de la base pasan en la nube en tres tandas cortas. Las tandas completas de la tarde se cortaban porque la contraseña temporal del rol de la CLI (`cli_login_postgres`) vale unos 5 minutos y la nube iba lenta (15 minutos por tanda): las conexiones posteriores fallaban la autenticación y el pooler bloqueó la IP un rato. Con la nube lenta, pasar los tests en tandas de menos de 5 minutos.
- **Cuenta técnica de verificación** (`etl/cuenta_tecnica.py`, en la validación y en la verificación): acceso de Dirección que solo existe en transacciones que se deshacen (invisible para otras sesiones, sin poder entrar, nada queda si se interrumpe; probado con SIGTERM y SIGKILL). Su alta temporal y su baja, con el resultado, quedan en el registro de actividad con un texto que lo explica.

## Detalle por clase en la versión docente, supresión conjunta y lo que llega al navegador (rama informe-docente-clases, 06/11/2026)

Petición de Mark: el informe que recibe cada docente lleva también cada pregunta en cada clase (asignatura y grupo). Especificación §7.2 y §5, puntos 16 y 17.
- **Detalle por clase:** en pantalla (vista del profesor/a, ahora en una sola llamada, `detalle_profesor`), en el PDF y en el enlace personal. Mínimo de 5 y complementaria en cada celda, más el paso por clase (`privado.complementaria_por_clase`). Una clase oculta sale en una línea, sin sus preguntas. La versión completa no cambia.
- **Supresión conjunta** (migración 46): la coordinación ya no puede despejar una celda oculta comparando la tabla de un bloque con las de sus preguntas o con la satisfacción general. Con 2025/26, con el cálculo anterior podía despejar 34 celdas; ahora ninguna (comprobado por etapa, sin dimensiones, por grupo, por asignatura y por las dos), a cambio de 72 celdas ocultas más. La validación (`etl/validar_2526.py`) da tres diferencias esperadas con el prototipo: tres preguntas de 45 a 47 respuestas ocultas en el total de su cuestionario con el criterio de la coordinación, para proteger una pregunta o bloque de menos de 5.
- **Lo que llega al navegador** (migración 47, revisión de todas las funciones y tablas por rol): comparación del informe solo con la media y sin el Colegio cuando sale de dos etapas; docentes nombrados por menos de 5 fuera de listas e informes; `resultados_profesor` solo del profesorado; comparación por recomendación solo de Dirección y administración; referencia de familias solo con sus métricas; aspectos con mayor y menor valoración sin preguntas ocultas; correos del profesorado fuera de la lectura directa.
- **Recuento con 2025/26 (versión docente):** 1.990 de 11.648 celdas ocultas (17 %): 1.023 por menos de 5 y 967 por complementaria. Bachillerato: 639 de 1.617 (40 %). PAI: 1.261 de 8.225; Primaria: 90 de 1.806. Las clases compartidas cuentan una vez en el informe de cada docente.
- **Lectura en la nube (solo lectura, 06/11/2026):** la versión docente solo la han abierto las pruebas de Rodrigo (4 enlaces de prueba, 7 aperturas y descargas, y una descarga desde la plataforma); uno de los enlaces, a Mark, abierto por él.
- **Probado:** 608 tests de la base (nuevos: 31, 32 y 33) y 71 de la web. Capturas en `datos_locales/capturas_clases/`.
- **Queda, sin cambiar (bajo):** la coordinación lee de la tabla de cuestionarios el número de respuestas incompletas de todos (cifras de todo el cuestionario, no de personas).

## Fase 2: renumeración de las migraciones (14/12/2026)

Las 16 migraciones de la Fase 2 pasan de `20261028000026` a `041` a `20261214000052` a `067`, por encima de las de `main` (hasta la 50). Las de `main` 30, 31 y 32 tenían la misma marca que tres de estas, y `supabase db push` las habría confundido. Los nombres no cambian. En este documento y en `docs/FASE2_ESPECIFICACION.md`, «migración N» se refiere al número antiguo:

| Antes | Ahora |
|---|---|
| 26 | 52 |
| 27 | 53 |
| 28 | 54 |
| 29 | 55 |
| 30 | 56 |
| 31 | 57 |
| 32 | 58 |
| 33 | 59 |
| 34 | 60 |
| 35 | 61 |
| 36 | 62 |
| 37 | 63 |
| 38 | 64 |
| 39 | 65 |
| 40 | 66 |
| 41 | 67 |

**Antes de unir la rama a `main`:** sale del `main` del 28/10/2026 y le faltan 24 commits (migraciones 30 a 50). Sus migraciones vuelven a crear 8 funciones que `main` cambió después: `privado.celdas`, `privado.clases`, `privado.media_alumnos_departamentos`, `privado.resolver`, `public.informe_profesor`, `public.listar_profesores`, `public.registrar_descarga` y `public.resultados_profesor`. Con la numeración nueva se aplicarían sin errores, pero sustituirían las versiones de `main` y se perderían, entre otras cosas, el criterio de Dirección (30), la supresión conjunta (46) y lo que llega al navegador (47). Hay que unir `main` en la rama, rehacer esas funciones partiendo de la versión de `main` con el cambio de la Fase 2, y pasar los tests, la validación y la verificación de informes (`docs/TRASPASO.md` §6 y §7). No se ha unido a `main`.

## Acceso con Microsoft: renumeración e integración con main (14/12/2026)

- `20261104000044_acceso_microsoft.sql` pasa a `20261214000051_acceso_microsoft.sql`, por encima de las migraciones de `main` (hasta la 50), para que `supabase db push` no la salte ni choque.
- **`main` unida a la rama** (hasta `fase1-v1.0`). La migración 51 volvía a crear `public.informe_enlace` y `public.descarga_enlace` con la versión del 04/11/2026, sin tutoría ni servicios: con `main` debajo fallaban 3 tests (`35_tutoria_servicios_envio`, 43, 44 y 46). Ahora parten de la versión de la migración 49 y solo añaden la comprobación de la sesión de Microsoft. `privado.exigir_o_enlace` no cambió en `main` después de la 32: se queda con el cambio de Microsoft (con el ajuste del enlace, también con sesión).
- Conflictos resueltos: la función `enviar-informes` (cuentas «solo informe» de Microsoft dentro del envío por tandas), la pantalla del enlace (Microsoft y los informes de tutoría y servicios), Usuarios y estilos.
- **Probado:** todas las migraciones desde cero y 709 tests de la base (los 675 de `main` y los 34 de Microsoft), tipos sin errores y 85 tests de la web. Queda integrable con `main`; no se ha unido. Sigue faltando la prueba real con la organización del Colegio.

## Paso 1 · Repositorio (13/10/2026)

- Repositorio git en `main`, remoto `origin` en `NiageCH/Encuestas_Aonia` (privado).
- `.gitignore`: `datos_locales/`, `.env*` (salvo `.env.example`), `node_modules/`, `dist/`, temporales de Supabase y Python, y cualquier `.csv` o `.xlsx` fuera de `etl/plantillas/`.
- Estructura `src/data/`, `etl/plantillas/`, `supabase/`, `docs/`.
- README con la comprobación previa a cada push.

## Paso 2 · Supabase en local (13/10/2026)

Hecho:
- CLI de Supabase como dependencia de desarrollo (`npx supabase`, versión 2.120). Postgres 17.
- Puertos locales 554xx, porque en el equipo hay otro proyecto Supabase con los puertos por defecto.
- `config.toml`: alta libre desactivada, TOTP activado, enlaces de correo de 24 horas (`otp_expiry = 86400`), contraseñas de 10 caracteres como mínimo con letras y números.
- Migraciones:
  1. `catalogo`: modelo del §4 (curso en las tablas de catálogo, pregunta sin curso, escala en la pregunta, `opcion`, `asignacion_docente` con clave de cuatro columnas). Trigger: un bloque no mezcla escalas.
  2. `respuestas`: esquema `privado` (no expuesto por la API) con RLS sin políticas. Segmentos de personal en columnas tipadas (`docente`, `antiguedad`, `departamento_equipo`); sin sexo. Triggers de integridad: grupo o etapa según el colectivo, valor dentro de la escala, asignatura si y solo si la pregunta es por asignatura.
  3. `usuarios_permisos`: `usuario_perfil`, `registro_actividad` (solo escritura desde el servidor), esquema `permisos` con las funciones de rol, RLS en todas las tablas de `public`. El administrador necesita `aal2`.
  4. `motor_anonimato`: resolución del filtro con permisos, cálculo de celdas con `GROUPING SETS` y supresión (mínimo de 5 y complementaria iterativa en filas, columnas y márgenes).
  5. `rpc_resultados`: `resultados`, `resumen`, `detalle_preguntas`, `listar_profesores`, `resultados_profesor`. Solo `authenticated`.
- Tests pgTAP (109, todos en verde): acceso, anonimato, cálculos, profesor y roles, integridad de la carga.
- `supabase/scripts/probar_mfa_local.py`: prueba de principio a fin del doble factor contra la API local.

Decisiones de diseño:
- **Filtro = parte de su partición.** Un filtro que selecciona una parte (grupo, asignatura, etapa en familias, segmento de personal) se calcula como dimensión del conjunto completo. Así una parte suprimida por complementaria sigue suprimida si se pide sola.
- **La complementaria se aplica en líneas con el total visible.** Si el total de una fila o columna ya está oculto, sus partes no se fuerzan (no se pueden deducir por resta).
- **Las partes suprimidas no devuelven n, media ni distribución.** Motivos: `menos_de_5`, `complementaria` o `sin_datos`. La vista mostrará "menos de 5" solo en el primero.
- **Vista de profesor:** cada combinación asignatura y grupo toma su estado de la tabla asignatura por grupo de su cuestionario. La media global se calcula con las combinaciones visibles, ponderada por valoraciones (equivale a la media agrupada).
- **Coordinación en la vista de profesor:** recibe la media de su etapa, pero no la del colegio (la tabla del §6 dice "solo los resultados de esa etapa"). **A confirmar con Rodrigo.**
- **"Lo más valorado":** porcentaje sobre quienes contestan la pregunta, como el `topn` del prototipo.
- **Administrador sin `aal2`:** puede leer su propio perfil (para que la interfaz sepa que debe pedir el código), pero ninguna RPC ni ningún otro dato.

Pendiente del paso 2:
- ~~Crear el proyecto en la nube y enlazarlo~~ Hecho el 22/10/2026 (Irlanda, UE, plan Free). La decisión del colegio sobre Supabase sigue pendiente.
- ~~RPC de exportación CSV con registro de actividad~~ Hecho el 22/10/2026 (migración 23).
- `ultimo_acceso` y aviso de 90 días (paso 4).
- Forma de carga de la ETL: conexión directa a Postgres o RPC de carga solo para `service_role` (paso 3).

Notas técnicas:
- En `config.toml`, `[auth.email] enable_signup` debe quedar en `true`: en `false` desactiva también el login con correo. El alta libre se bloquea con `[auth] enable_signup = false`.

## Paso 3 · ETL y validación (13 y 14/10/2026)

Hecho:
- `etl/encuesta_facil.py` (lectura de CSV y XLSX, normalización), `etl/cuestionarios_2526.py` (reglas por fichero: cada columna se carga o se descarta con motivo; una columna sin regla detiene la carga), `etl/cargar_2526.py` (carga repetible en una transacción, informe en `datos_locales/informes/`) y `etl/validar_2526.py` (compara las RPC con los agregados del prototipo).
- Carga local: 8 cuestionarios, 890 respuestas, unas 132.000 valoraciones, 340 preguntas en el diccionario.
- Migración 7: `respuesta_etapa` (familias con varias etapas), departamento como dimensión del ítem, bloque de reuniones de departamento aislado, alumnos sin grupo, n = personas con alguna respuesta válida.
- Validación: tabla de control, 494 preguntas, asignaturas, grupos, etapas y segmentos; todo cuadra con los criterios acordados.
- Tests: 133 en verde. Los datos de los tests usan un curso ficticio (2000/01) para convivir con la carga real.

Decisiones (14/10/2026):
- Abandonadas: se cargan con lo que contestaron; n = personas con alguna respuesta válida.
- Profesorado: media agrupada (§3). El prototipo publicó otra fórmula; brecha máxima 0,011, que cambia la cifra redondeada de un cuestionario (valores en `datos_locales/validacion_2526.md`).
- Media de grupo: todas sus valoraciones. Test de que la resta no destapa una celda oculta.
- Personal: se excluye la respuesta sin segmento (1). Los valores de control de personal se recalcularon (en `datos_locales/validacion_2526.md`).
- Departamento en personal: no viene; plan alternativo del §7.3. Sí se cargan las reuniones de departamento (21 afirmaciones × 8 departamentos) y el bloque del Equipo de Individualización (18 tutores).

Pendiente del paso 3:
- ~~Cuestionario de personal en inglés~~ Cargado en local el 23/12/2026 (apartado «Personal en inglés, plazos y plan aprobado»).
- Lista definitiva de preguntas comunes para `pregunta_comun` (paso 6).

## Paso 5 · Vistas (14/10/2026, en curso)

Hecho:
- Frontend Vite + React + TypeScript con los bloques A y B de la plantilla (`scripts/extraer_plantilla.py`), estilos propios `en-`, textos en `src/i18n.ts` y acceso a datos solo en `src/data/`.
- Acceso provisional con correo y contraseña (usuarios locales con `supabase/scripts/crear_usuario_local.py`).
- Menú: Inicio · Alumnos · Familias · Personal, y Usuarios para administradores (§7.0). Personal tiene dos apartados: Encuesta de personal (filtros de uno en uno) e Informes por persona por jerarquía (Dirección, Equipos, Departamentos, Profesores), cada nivel con su PDF. La coordinación solo ve Informes por persona → Profesores de su etapa.
- Alumnos: filtros de cuestionario y grupo, indicadores, profesorado por asignatura, bloques y recomendación.
- Familias: etapas (con la parte implícita «Sin etapa», §5.6), valoración general destacada y por etapa, bloques, detalle por pregunta, recomendación y lo más valorado.
- Personal: un filtro a la vez (docentes, no docentes, antigüedad), eNPS, dimensiones, Superiores (solo lo contestó el personal no docente), reuniones de departamento por departamento, Equipo de Individualización, detalle, recomendación, lo más valorado y dato de idioma.
- Información emergente en todos los gráficos, también con teclado.
- Migración 8: idioma como clave de partición de personal y `cuestionario.idiomas_cargados`.
- Tests: 142 en verde.

- Recomendación (§7.8): reparto como dato principal e «Índice de recomendación» como secundario, sin siglas.
- Idioma de personal: recuento informativo exacto (`recuento_idiomas`), fuera de la supresión (§5.11); no es filtro (migración 9).
- Panel general (paso 6): indicadores por colectivo, recomendación comparada con barras de reparto (alumnos en dos: Primaria y PAI con Bachillerato, migración 10), 26 preguntas comunes candidatas (`etl/preguntas_comunes_2526.py`) y lo más valorado comparado.

- Plantilla de asignación para el colegio: `etl/plantillas/asignacion_docente_2526.xlsx` (curso, grupo, asignatura, apellidos, nombre, correo, departamento; hojas de instrucciones y listas). Carga con `etl/cargar_asignaciones.py` (lo que no casa va a un informe para revisarlo a mano).
- Vista de profesor (paso 7) en Personal → Informes por persona → Profesores: buscador, combinaciones asignatura y grupo, media global con las visibles, comparación con etapa y colegio, detalle por pregunta. La coordinación solo ve a los profesores de su etapa. Probada con 193 docentes inventados (`etl/ejemplo_asignaciones.py`, en `datos_locales/`).

- PDF por profesor (paso 7): individual y en lote (ZIP, `Informe_2526_Apellidos_Nombre.pdf`), con cabecera del colegio, Raleway y colores de la intranet, y nota al pie de lo oculto. Datos de la RPC `informe_profesor` (migración 11), que deja cada generación en el registro de actividad, marcando el lote.

- Responsables (paso 8), ahora dentro de Personal → Informes por persona (Dirección: Superiores y valoración del centro; Equipos; Departamentos: reuniones y media de sus profesores según los alumnos, migración 14). Informes por ámbito: Equipo de Individualización (tutores), cada departamento con su resultado visible y Superiores (personal no docente, con la nota de que no se puede atribuir a un jefe concreto). Vista y PDF individual; RPC `informe_responsable` (migración 12) con registro de actividad al generar el PDF.

## Pasos 4 y 9 · Acceso y administración de usuarios (15/10/2026)

- Invitación por correo (Edge Function `admin-usuarios`, solo administradores con aal2): crea el perfil con rol y etapa y lo registra; reenvío para quien no ha entrado; nunca duplica ni borra a un usuario ya existente (un primer diseño sí lo hacía y lo detectó la prueba).
- Pantallas: crear contraseña al aceptar la invitación, recuperar contraseña, doble factor de administradores (QR la primera vez, código después).
- «Usuarios» (solo administradores): indicadores del mockup, tabla con rol, estado, último acceso, aviso a los 90 días y doble factor; cambiar rol y etapa, desactivar y reactivar (con confirmación), reenviar invitación; registro de actividad legible.
- Migración 13: último acceso por disparador, RPC de administración con reglas (no desactivarse ni quitarse el rol a uno mismo, siempre un administrador activo) y registro de cada cambio.
- Plantillas de correo en español; enlaces de 24 horas.
- Pruebas: 174 tests SQL y `supabase/scripts/probar_invitacion_local.py` (17 comprobaciones de principio a fin).

Pendiente: Excel de asignación del colegio, revisión en móvil e iPad; en el despliegue, Brevo y el remitente.

## Navegación de Personal (15/10/2026)

- `src/navegacion.ts`: rutas, direcciones antiguas (`#/profesorado`, `#/responsables`) y permisos por rol; 10 tests (12 desde el 22/10/2026) con `npm test` (vitest).
- `supabase/tests/08_personal_informes.sql`: lo que cada rol puede pedir al servidor en la nueva navegación (la coordinación, solo Profesores de su etapa) y la media de departamento según los alumnos (solo combinaciones visibles).
- Total: 194 tests SQL y 10 de navegación.

## Asignación real de profesores (20/10/2026)

- El colegio entrega el listado de Alexia (grupos, asignaturas y docentes de 2025/26), en `datos_locales/fuentes/`. No trae departamento.
- `etl/convertir_alexia_2526.py` lo pasa al formato de la plantilla:
  - Equivalencias por cuestionario: las encuestas agrupan varias materias de Alexia en una pregunta («Lengua española o lengua adaptada»).
  - No se cargan tutorías, refuerzos, CICE, Mindfulness, Unidad de Indagación, Aprendizaje Interdisciplinario, Música PIM de Primaria, Monografía y similares, porque los alumnos no las valoran.
  - No se atribuyen «Inmersión lingüística» ni «Optativa» de la encuesta: sus grupos no son grupos de clase.
  - Departamento propuesto por lo que imparte cada docente (26 a revisar), en la hoja «Departamentos», que manda al cargar.
- Cargado en local: 97 docentes, 799 filas, 396 combinaciones grupo y asignatura, 135 con varios docentes (cada docente recibe el resultado de la combinación).

## Respuestas del colegio (21/10/2026)

Recibidas. Los datos personales (usuarios iniciales, contacto técnico, jefes de departamento y del Equipo de Individuación) están en `datos_locales/responsables_2526.xlsx`, fuera de git. Especificación actualizada (§4, §5.9, §5.12 a §5.14, §7.0, §7.2, §7.3, §7.5 y §10).

Decidido por el colegio:
- Nombres oficiales de los nueve departamentos y «Equipo de Individuación».
- Informe de departamento por jefe, con sus departamentos dentro.
- Informe de profesor con «Sus clases» y «Valoraciones compartidas»; media global solo con las propias; los dados de baja se incluyen.
- Acceso con correo y contraseña; Microsoft queda para más adelante, con la autenticación aislada.

Análisis hechos, a la espera de decisión (§10, puntos 11 a 14):
- Atribución por el nombre del profesor (Y10 a Y12) y de la optativa (Y6 a Y9).
- Equipo de Individuación por jefe con el tramo de tutoría.
- Los dos departamentos de un mismo jefe, juntos.
- Huecos de Alexia en Inglés de Y10 y Y12.

Hecho (21/10/2026, fases A y B del plan):
- Migración 16: departamentos oficiales y su equivalencia con la encuesta, situación de cada docente, tramo de tutoría y atribución a un docente, clases propias, compartidas y atribuidas, informes por jefe y por tramo, conjuntos de partes ocultas.
- Carga: `etl/departamentos_2526.py` (nombres oficiales y equivalencias), `etl/convertir_alexia_2526.py` (aplica la revisión del colegio y reparte Inglés y Adquisición; los 9 dudosos, donde más clases dan, con un Excel para el colegio), `etl/atribucion_2526.py` (nombre del profesor y optativa) y `etl/cargar_responsables.py` (jefes y responsables del equipo, desde `datos_locales/responsables_2526.xlsx`).
- En local: 9 cargos de jefe de departamento y 4 del equipo; tramos 7, 5, 4 y 2; 331 respuestas atribuidas (Inglés de Y10 y Y12 sin atribuir).
- Vistas y PDF: informe del profesor con «Sus clases» y «Valoraciones compartidas»; Departamentos por jefe (un PDF por persona con sus departamentos); Equipos con todo el equipo y cada tramo (el compartido, con nota); «Individuación» en todos los textos.
- Tests: 234 SQL (40 nuevos, entre ellos que el tramo no es accesible desde ninguna otra RPC) y 10 de navegación. Las migraciones se aplican desde cero sin errores.

Respuestas del colegio del 22/10/2026:
- Lengua y Literatura Inglesas y Adquisición de Lenguas van unidos, como Artes Visuales y Tecnología con Educación Física: los 9 docentes dudosos no necesitan revisión.
- Inglés de Y10 y Y12: sustituciones por bajas. La valoración va al profesor nombrado aunque no sea el titular (migración 17). Inglés de Y12, atribuido; en Y10 D falta un docente que no está en Alexia (plantilla en `datos_locales/docentes_adicionales_2526_plantilla.xlsx`).
- Inicio de sesión con la nueva intranet: se verá más adelante; la autenticación sigue aislada en `src/data/sesion.ts`.
- En local: 388 respuestas atribuidas. Tests: 237 SQL.

Supabase en la nube (22/10/2026, Irlanda, plan Free, sin datos reales):
- 17 migraciones aplicadas. Tests contra la nube: 241 en verde, sin dejar ningún registro (recuento de las 26 tablas, Auth incluido, idéntico antes y después). Los tests preparan los datos como postgres y comprueban como anon y authenticated (hay tests que lo verifican).
- Seguridad: RLS en las 24 tablas; el esquema privado no está expuesto por la API (solo public y graphql_public) y anon no lee ni ejecuta nada. Revisor de Supabase: sin errores; avisa de las funciones security definer (intencionado, regla 3) y de una política mejorable (migración 18, preparada en local).
- Función admin-usuarios subida y activa (exige sesión). Falta el secreto SITIO_URL cuando haya alojamiento.
- Correo: el de Supabase por defecto, solo para pruebas internas, hasta tener encuestas@sfpaula.com. No se invita a nadie del colegio.

Web de pruebas (22/10/2026): Clever Cloud, región París, aplicación `Encuestas-SFP`, desplegada desde el equipo de Rodrigo con clever-tools (versión f075817). Cabeceras de seguridad comprobadas desde fuera. Subdominio `encuestas-sfp.niage.eu` con su CNAME; certificado de Let's Encrypt en curso.

Acceso en la nube (22/10/2026): configuración de Auth en `supabase/config.toml`, sección `[remotes.pruebas]`, aplicada con `npx supabase config push` tras revisar `npx supabase config diff`. Alta libre e inicio anónimo desactivados (comprobado), enlaces de 24 horas, contraseñas de 10 con letras y números, plantillas en español con pie de contacto, Site URL y Redirect URLs del subdominio. El SMTP de Brevo no se declara en el repositorio: vive solo en el panel. Invitación de prueba enviada a rodrigo@niage.es (sin perfil todavía).

Decisión del 22/10/2026: no se cargan datos inventados en la nube; las pruebas con el colegio serán con los datos reales de 2025/26, cuando el colegio lo autorice. Preparado: carga, validación contra la nube (`validar_2526.py --remoto`) y borrado (`borrar_2526.py`), en `docs/DESPLIEGUE.md` §5. Estado vacío en todas las pantallas de resultados y franja «Resultados en validación» en la aplicación y los PDF (se quita con `VITE_AVISO_VALIDACION=no`).

Carga real en la nube (22/10/2026, con autorización escrita del colegio): migración 20 y web desplegadas; encuestas, asignaciones y responsables cargados. Validación contra la nube idéntica a `validacion_2526.md` (sin diferencias) y recuento idéntico al local; tests en la nube en verde sin dejar registros. Revisión interna en curso (lista en `datos_locales/Revision_interna_2526.xlsx`, PDF en `datos_locales/informes/revision_2526/pdf/`); no se invita a nadie del colegio todavía.
- Fallos encontrados al preparar la revisión y corregidos en local (migración 21, 251 tests): el informe de 10 profesores daba error (pregunta que no está en todos sus cuestionarios con atribuciones en otro) y la optativa salía también grupo a grupo, contando doble en la media global. Pendiente de subir a la nube.

Panel de Inicio con puntos de mejora (22/10/2026, migración 22): puntos fuertes y de mejora por colectivo, «En qué se diferencian quienes no recomendarían el Colegio» y «Lo menos elegido». 273 tests (22 nuevos en `10_panel_mejora.sql`).

Exportación de cada vista (22/10/2026, migración 23, §7.6): botones «CSV para Excel» y «PDF» en el Panel general, Alumnos, Familias y Personal, con lo que se ve en pantalla y los filtros activos (Familias y Personal, con el detalle de todos los bloques). Los datos salen de las mismas RPC que la pantalla; `registrar_exportacion` deja cada exportación en el registro de actividad (vista, formato y filtros) y rechaza a quien no puede ver la vista. CSV en UTF-8 con BOM, punto y coma y coma decimal, comprobado abriéndolo con Excel en macOS (es_ES). Celdas ocultas con «menos de 5», «oculto» o «sin datos», nunca en blanco. Cabecera con colegio, curso, vista, filtros, fecha y la franja de validación si está activa. Archivos `Encuestas_2526_<Vista>[_<Filtro>].csv|pdf`. 289 tests de base de datos (16 nuevos en `11_exportacion.sql`) y 9 del CSV (`src/exportacion/csv.test.ts`). Subida el 22/10/2026: GitHub (ac51a94), migración 23 en la nube con 289 tests en verde y recuento sin cambios, y web desplegada.
- Quedaba pendiente desde el paso 2 («RPC de exportación CSV con registro de actividad») y no se hizo al cerrar las vistas.

«Informes por persona» en el menú de arriba (22/10/2026): Inicio · Alumnos · Familias · Personal · Informes por persona · Usuarios. Dentro, Dirección, Equipos, Departamentos y Profesores; la coordinación entra directamente en Profesores y ya no ve la entrada Personal. Personal queda como la encuesta, con un enlace corto a la nueva sección. Direcciones nuevas `#/informes/<nivel>`; las antiguas (`#/personal/informes/<nivel>`, `#/profesorado`, `#/responsables`) llevan a su sitio. 12 tests de navegación.

Paso de encuestas-sfp.niage.eu a encuestas.sfpaula.com (cuando el colegio publique su DNS):
- DNS del colegio: CNAME `encuestas` → `domain.par.clever-cloud.com.` (lo crea su contacto técnico).
- Clever Cloud: añadir `encuestas.sfpaula.com` a la aplicación (certificado automático) y, cuando funcione, quitar el subdominio de Niage.
- Supabase: `SITIO_URL=https://encuestas.sfpaula.com`; Auth → Site URL y Redirect URLs con `https://encuestas.sfpaula.com/**`, quitando las de niage.eu.
- Correo: dominio `sfpaula.com` en Brevo con sus registros (verificación, DKIM, DMARC; revisar el SPF y el DMARC que ya tenga el colegio para no romper su correo), remitente `encuestas@sfpaula.com` (buzón que crea su contacto técnico) en el SMTP de Supabase. Retirar `niage.eu` de Brevo y sus registros DNS si ya no se usan.
- Plantillas de correo (`supabase/templates/` y panel de Supabase): cambiar el pie «Para cualquier duda, escribe a rodrigo@niage.es» por el contacto que decida el colegio.
- Cabeceras: el Caddyfile no cambia (toma la dirección de Supabase de la variable del alojamiento).
- Plan Pro de Supabase antes de las pruebas con el colegio.
- Invitaciones enviadas antes del cambio: sus enlaces llevan al subdominio de Niage; reenviarlas tras el cambio.

Orden de carga: `cargar_2526.py` → `convertir_alexia_2526.py` → `cargar_asignaciones.py` → `cargar_responsables.py`.

## Ajustes de coordinación e identificadores (rama `fase1-coordinacion`, 26/10/2026)

- Migración 24: identificador aleatorio en `privado.respuesta` y `respuesta_item`; las respuestas existentes se renumeran y se reescriben en orden aleatorio en la misma transacción (probado sobre los datos reales: recuento y validación idénticos, ningún identificador consecutivo).
- Migración 25: referencia del colegio en Familias para la coordinación (`"referencia": true` en el filtro, solo el total, sin filtros ni repartos).
- Familias, coordinación: mensaje con curso y etapa cuando su etapa no llega a 5, bloque «Referencia: familias de todo el Colegio» y marca de la media del colegio en cada bloque; también en el CSV y el PDF.
- Mensajes revisados (26/10/2026): «En 2025/26 respondieron menos de 5 familias de [etapa]. Con menos de 5 no se muestran resultados, para proteger el anonimato» para cualquier rol que elija esa etapa; por supresión complementaria, el texto de la resta. La referencia del colegio dice claramente que no es de su etapa. Alumnos: ninguna etapa ni grupo baja de 5 en 2025/26, pero 5 grupos están ocultos por complementaria (Y3 C, Y9 D, Y10 C, Y10 D, Y11 C); al elegirlos, mensaje de la resta y el total del cuestionario como referencia.
- **Corregido: «Todavía no hay resultados» tras iniciar sesión como administrador** (26/10/2026). La web preguntaba qué había cargado antes de pedir el código; con la sesión sin verificar, el servidor devolvía una lista vacía sin error, y al pasar el código no volvía a preguntar. Los datos nunca estuvieron en peligro (recuento de la nube idéntico al del 22/10). Ahora la web no pide nada hasta que la sesión puede ver resultados y vuelve a preguntar al pasar el código; la pregunta la responde el servidor (`colectivos_cargados`, migración 26), que da error a quien no tiene acceso, y la pantalla distingue «no hay datos», «No tienes acceso a estos datos» y «No se han podido cargar los resultados».
- `supabase/scripts/preparar_local.sh`: recrea la base local con los datos reales y los usuarios de prueba (contraseñas en `datos_locales/usuarios_locales.txt`).
- Subido a la nube el 26/10/2026 (migraciones 24 a 26, 309 tests, recuento y validación idénticos antes y después; web desplegada con `f8c677b`).

## Sesión, caché y usuarios (rama `fase1-coordinacion`, 26/10/2026, pendiente de subir)

- **Navegador normal frente a incógnito.** La caché ya estaba bien (`index.html` sin caché, ficheros con huella con caché de un año); se amplía «sin caché» a todo lo que no lleva huella. La sesión guardada se valida con el servidor al abrir, antes de pedir datos: si no la reconoce, se borra y se vuelve al acceso; un fallo de red no la cierra. Mientras dura la validación se ignoran los avisos de Supabase, que al recuperar la sesión la emitía como iniciada y hacía pedir datos sin validar. La versión de la web (commit) se guarda con la sesión; si al abrir no coincide con la publicada, la sesión se renueva con el servidor. Un administrador sin doble factor va a pedir el código también al abrir con la sesión guardada, sin pedir ningún dato.
- **Usuarios, maquetación.** «Nuevo acceso» ya no se monta sobre la tabla ni la tapa: en pantallas anchas va al lado, con separación; por debajo de 1200 px, debajo. En móvil, cada usuario es una ficha y nada ensancha la página (comprobado a 1366, 1000 y 390 px).
- **Eliminar usuario** (migración 27, `admin_eliminar_usuario`): solo administración con doble factor; confirmación escribiendo el correo, también comprobada en el servidor; nadie se elimina a sí mismo ni al último administrador activo. Borra la cuenta y, en cascada, perfil, doble factor, sesiones y el código de una invitación pendiente. El registro de actividad conserva sus acciones pasadas con el nombre y el correo que tenía (columnas `usuario_nombre` y `usuario_correo`), y las que iban dirigidas a él ganan su correo en el detalle; la relación del registro con el usuario es «a nulo», nunca en cascada, y anota quién lo eliminó y cuándo. «Desactivar» se mantiene.
- 333 tests pgTAP (24 nuevos en `14_eliminar_usuario.sql`, incluido que no desaparece ninguna entrada y que el destinatario eliminado conserva nombre y correo) y 33 del frontend. Prueba de punta a punta en local con un navegador sin ventana: eliminar desde la pantalla, sesión revocada, versión distinta y doble factor al abrir.

## Paleta y retoques de textos (rama `paleta`, 26/10/2026)

- Paleta de gráficos, indicadores y alertas en `src/paleta.ts` (variables `--en-*` y PDF): escalas en tonos de positivo y negativo, del 1 a la izquierda al 6 a la derecha; recomendación; series; alertas con borde y fondo suave; cifras y etiquetas en todos los gráficos (especificación, «Paleta»).
- Pie de los PDF: «Colegio Internacional de Sevilla, San Francisco de Paula · Confidencial»; sin guiones como puntuación en la web ni en los PDF.
- Leyenda de los PDF: «menos de 5» y «oculto» en líneas separadas.
- Preguntas con la primera letra en mayúscula en la web, los PDF y los CSV (se aplica al recibir los datos; el texto guardado no cambia).
- Puntos fuertes y de mejora: número de orden junto a la pregunta. Tarjetas de Inicio: cifra y escala en una sola línea.

## Fase 2 · Gestión de encuestas (rama `fase2`, en local; 26/10/2026)

- Especificación aprobada con ajustes: `docs/FASE2_ESPECIFICACION.md` (aparato compartido configurable por cuestionario, cambio de escala marcado para la Fase 3, decisiones del §11).
- Propuesta de cuestionarios 2026/27 para el Colegio en `datos_locales/fase2/` (Excel, resumen y Word para presentar).
- Hecho: migraciones 26 y 27 (estados, banco de preguntas con versiones, editor, duplicado de cursos; las funciones de resultados solo ven cuestionarios cerrados), pantalla «Encuestas» para administradores con editor y vista previa. Duplicados en local los 8 cuestionarios de 2025/26 en 2026/27.
- Comprobado: las migraciones aplicadas desde cero dan el mismo esquema que el local (`supabase db diff`); 2025/26 sigue validando igual.
- Hecho también (migración 28): enlaces por grupo o colectivo, publicación, formulario sin sesión (`#/r/<enlace>`), Edge Function `enviar-respuesta` con protecciones sin servicios externos ni IP, seguimiento sin resultados y cierre automático. Prueba de punta a punta: `python3 supabase/scripts/probar_formulario_local.py`.
- Hecho también: hoja de códigos QR por grupo (imprimir y proyectar), respuestas reescritas en orden aleatorio al cerrar, ninguna hora guardada en retos ni recuentos. Rama rebasada sobre `fase1-coordinacion` y migraciones renumeradas (26 a 28). 420 tests pgTAP.
- Hecho también (migraciones 29 y 30): «Nueva encuesta» (desde cero, duplicando o desde una plantilla), tipo de encuesta (satisfacción u «otra»), una sola de satisfacción por colectivo y curso, informes por persona solo de satisfacción, vista «Otras encuestas» con exportación y etiquetas de escala. Validación de 2025/26 idéntica; 459 tests pgTAP y 45 del frontend.
- Hecho también: solape de PAI (opción 2, migración 31), paleta en las pantallas de la Fase 2, editor en pestañas (Contenido, Enlaces y QR, Publicación y Seguimiento) con lo que falta para publicar arriba y enlazado, y botones Publicar, Compartir enlaces y Ver participación en la lista (27/10/2026).
- Hecho también: Asignación docente por curso (migración 32): plantilla o listado de Alexia, vista previa, aplicar con registro, bloqueo con encuestas publicadas o cerradas (solo Niage, con motivo), alumnos por grupo y topes; `cargar_asignaciones.py` usa la misma comprobación del servidor. Probado con el listado real de 2025/26. 527 tests de base y 72 del frontend. Detalle en `docs/FASE2_ESPECIFICACION.md` §13.
- Hecho también: departamento y situación por curso en los informes (migración 33; en 2025/26, sin cambios). Informe de impacto de la correspondencia nueva en 2025/26 (ninguno) y Excel de materias de Alexia para el colegio, en `datos_locales/`. 533 tests de base.
- Hecho también: grupos concretos en las encuestas de alumnos (por defecto, todos los de los niveles), con «Confirmar grupos» al duplicar, avisos de grupos en dos encuestas de satisfacción o en ninguna, y grupos del curso creados al aplicar la asignación (plantilla o Alexia) o a mano (migración 34). Probado con el listado de Alexia de 2025/26 en un 2026/27 sin grupos: 35 grupos nuevos y la misma asignación de 2025/26 fila a fila. 576 tests de base y 76 del frontend. Detalle en `docs/FASE2_ESPECIFICACION.md` §14.
- Hecho también: curso nuevo sin Niage (migración 35): al duplicar se copian asignaturas (con su origen), departamentos y responsables; asignaturas nuevas desde la vista previa de Alexia; asignaturas y departamentos a mano; pantalla «Responsables del curso» con vista previa y registro. 617 tests de base y 78 del frontend. Simulacro de campaña completo en local: todo el recorrido sin Niage salvo ver los resultados (informe en `datos_locales/informes/simulacro_campana_2026-27.md`).
- Hecho tras el simulacro: los mensajes de cierre ya no dicen que los resultados están en la plataforma; cerrar una encuesta pide confirmación con sus respuestas, avisa de que no se deshace y ofrece ampliar el plazo.
- Hecho también (27/10/2026): selector de curso en vistas e informes (migración 37; por defecto, el último curso con alguna encuesta cerrada) y página «Campaña» por curso (migración 38): participación para administración, dirección y, de su etapa, la coordinación; preparación con pasos, avisos y acciones en bloque solo para administración. 658 tests de base y 92 del frontend. Segundo simulacro completo de 2026/27: preparar, asignar, publicar las 8 en tres acciones en bloque, responder, cerrar y ver los resultados de 2026/27 sin Niage (informe en `datos_locales/informes/simulacro_campana_2026-27_v2.md`). Detalle en `docs/FASE2_ESPECIFICACION.md` §16 y §17.
- Hecho también (28/10/2026): mismas etiquetas para todo el bloque en las escalas distintas de 1 a 6 (migración 40), enlace fijo de Inicio a la participación de la campaña también tras el cierre (migración 41) y la guía con «saca el listado de Alexia al empezar el curso». Script `supabase/scripts/simular_respuestas_local.py` para probar o enseñar una campaña. Guion de demostración para Mark en `datos_locales/fase2/guion_demo_fase2.md`. La Fase 2 no se despliega hasta que el Colegio valide la Fase 1.
- Pendiente: revisión en pantalla, aparatos compartidos (sistemas) y las decisiones del colegio (grupos de competencias, materias de Alexia, nombres de asignaturas, clases con 4 o más profesores). No se ha tocado la nube ni `main`.

## Revisión de lenguaje de Aonia (rama `lenguaje-aonia`, 27/10/2026, desplegada)

- Términos inclusivos y uniformes (alumnado, profesorado, profesor/a, personal) en menús, títulos, filtros, leyendas, avisos, PDF, CSV y nombres de archivo; indicadores renombrados («Aspectos con mayor y menor valoración», «Aspectos más destacados», «Aspectos menos destacados»); recomendación en respuestas favorables, neutras y desfavorables. Glosario en `docs/GLOSARIO.md` y test `src/glosario.test.ts`.
- CSV con los enunciados exactamente como están guardados; mayúscula inicial solo en la web y los PDF.
- Tablas sin celdas partidas palabra a palabra: anchos de columna en los PDF según su contenido, rangos sin partir, anchos mínimos y filas apiladas en móvil.
- Propuestas aprobadas y aplicadas (27/10/2026): notas sin interpretaciones, jefaturas, persona responsable directa, rol «Administración», menú «Accesos», «Te damos la bienvenida», «Colegio» con mayúscula, «Mayor valoración» primero, rangos sin partir también en la web, plantilla Excel de asignación, mensajes del servidor (migración 20261027000028, que solo cambia textos, y Edge Function `admin-usuarios`), especificación, README y documentos de despliegue. 337 tests de base y 44 del frontend; validación de 2025/26 sin diferencias.
- En fase2: migración 20261214000062, antes 20261028000036 (la misma lista de mensajes, para las funciones que la Fase 2 vuelve a crear), hoja «Alumnado» en la plantilla de la asignación (se siguen leyendo las que dicen «Alumnos»), pantallas de responsables y departamentos con «jefatura» y `docs/FASE2_ESPECIFICACION.md` revisada. 621 tests de base y 83 del frontend.
- Desplegada el 27/10/2026: copia previa de la nube, migración 20261027000028, función `admin-usuarios`, 337 tests en la nube, validación y recuento sin diferencias, web publicada desde `b743c86` (el commit `705998c` solo arregla un test).

## Protección de PDF y CSV y registro de descargas (rama `proteccion-descargas`, 27/10/2026, aprobada el 28/10/2026)

- Marca de agua en todas las páginas de todos los PDF, pie con «Descargado por… · Código…», propiedades (título, autor, asunto «Confidencial») y restricción de copia y edición (AES-256 con `@cantoo/pdf-lib` 2.11.1, dependencia nueva). CSV con «Confidencial · Uso exclusivo del Colegio», quién, cuándo y el código.
- Registro de descargas (migración 20261027000029): un código único por descarga y por cada informe de un ZIP, inalterable (trigger), pestaña «Descargas» en Accesos con filtros, búsqueda por código y exportación. Detalle en `docs/ESPECIFICACION.md` §7.7.
- 371 tests de base y 49 del frontend. Capturas en `datos_locales/capturas_descargas/`.
- Conservación del registro de descargas: dos años desde cada descarga y borrado después (aprobada el 28/10/2026; va en el encargo de tratamiento, `docs/DESPLIEGUE.md`). Pendiente: construir el borrado periódico (hoy el registro no deja borrar nada).
- Desplegada el 28/10/2026: copia previa `datos_locales/copias/nube_2026-10-28_0830` (comprobada), migración 20261027000029, 371 tests en la nube, validación y recuento sin diferencias, web publicada desde `f2dd38c`. Pendiente: que Rodrigo haga una descarga real en la web publicada y la busque por su código en Accesos › Descargas. Ya está también en `fase2`.

## Criterio de anonimato de Dirección, respuestas abiertas y envío al profesorado (rama `anonimato-direccion`, 28/10/2026, desplegada el 29/10/2026)

Confirmado por escrito por Mark el 28/10/2026. Visto bueno de Rodrigo el 29/10/2026. **Desplegado el 29/10/2026:**
- copia previa `datos_locales/copias/nube_2026-10-29_0935`, restaurada y comprobada; recuento de 2025/26 idéntico antes y después;
- migraciones 30, 31 y 32 en la nube; 512 tests en la nube en verde; validación sin diferencias (el validador compara ahora con el criterio de la versión docente, el del prototipo);
- Edge Function `enviar-informes` con el remitente provisional `encuestas@niage.eu`, en **modo de pruebas** (sin `ENVIO_PROFESORADO`): no se envía nada al profesorado. Datos SMTP de Brevo puestos el 29/10/2026; envío de prueba a rodrigo@niage.es el 29/10/2026: correo, enlace y apertura registrados; la descarga del PDF desde el enlace no quedó registrada (pendiente de repetir);
- web desplegada (`d426edf`);
- respuestas abiertas en la nube: 15 preguntas y 730 respuestas (alumnado 616, familias 79, personal 35), sin el Plan de Igualdad.

Lo construido:
- **Criterio según el rol** (§5.0, migración 30): Dirección y administración ven también lo de menos de 5, marcado «menos de 5» con su número, sin complementaria, en vistas, informes, CSV y PDF. La coordinación y la versión docente, como antes.
- **Informe del profesor/a en dos versiones** (§7.2): la completa añade el detalle de cada pregunta en cada clase; la cabecera del PDF dice la versión; en lote se elige.
- **Respuestas abiertas** (§7.9, migración 31, `etl/cargar_abiertas_2526.py`): 15 preguntas y 730 respuestas, cargadas solo en local. Pantalla «Respuestas abiertas» para Dirección y administración, con filtros, registro de cada consulta y exportación con código.
- **Informes de jefatura en dos versiones** (decisión del 28/10/2026): completa («no entregar a la jefatura») y para la jefatura, con el mínimo de 5.
- **Envío al profesorado y a las jefaturas** (§7.10, migración 32, Edge Function `enviar-informes`): enlace personal de 7 días a la versión docente o a la versión para la jefatura, aperturas y descargas registradas, envío individual o por departamento, etapa o tramo con vista previa. En **modo de pruebas**: solo a correos de Niage.
- Respuestas abiertas: 15 preguntas y 730 respuestas al desplegar; el Plan de Igualdad y los textos oficiales de familias llegaron el 30/10/2026 (sección siguiente).
- Conservación para el encargo: respuestas (también las abiertas), propuesta de 5 cursos y borrado después, pendiente de confirmar por el Colegio; envíos y aperturas, dos años.
- Enlace sin sesión: caducado o anulado, aislamiento entre personas y funciones, tokens alterados o inventados y límite de 300 intentos fallidos por minuto, con alerta en el registro (`28_enlace_sin_sesion.sql`).
- Tests: 512 pgTAP (25 a 28 nuevos) y 51 de vitest.
- Decididos por Mark el 30/10/2026: el Plan de Igualdad y los textos de familias (sección siguiente).

## Plan de Igualdad y textos oficiales de familias en las respuestas abiertas (rama `abiertas-igualdad-familias`, 30/10/2026)

Decisión de Mark del 30/10/2026 (§7.9):
- **Plan de Igualdad:** se cargan sus tres preguntas abiertas (20 respuestas), solo para Dirección y administración, con el mismo registro que el resto. Sin migración: cambia solo la carga (`etl/abiertas_2526.py`).
- **Familias:** textos oficiales «¿Qué es lo que echa en falta en el Colegio?» y «Si desea añadir algún comentario, hágalo aquí por favor», sin la nota de «texto deducido». La pantalla de familias muestra el texto oficial.
- Total: 18 preguntas y 750 respuestas (alumnado 616, familias 79, personal 55).
- Tests: 514 pgTAP (dos nuevos en `26_respuestas_abiertas.sql`: la coordinación no ve las del Plan de Igualdad y Dirección sí) y 51 de vitest.
- **Desplegado el 30/10/2026:** copia previa `datos_locales/copias/nube_2026-10-30_1157` (restaurada y comprobada); recuento de 2025/26 idéntico antes y después; respuestas abiertas en la nube, 18 preguntas y 750 respuestas (alumnado 616, familias 79, personal 55); web desplegada (`69a0b52`).

## Navegar al detalle al pulsar (rama `detalle-al-pulsar`, 30/10/2026)

Petición de Mark; propuesta con visto bueno de Rodrigo el 30/10/2026, en los tres pasos propuestos (especificación §7.0, «Navegar al detalle al pulsar»):
- **Mecanismo:** filtros en la dirección de la página, tarjeta con «Pulsa para ver el detalle», Intro y barra espaciadora, móvil con la tarjeta y el enlace «Ver el detalle», banda «Detalle» con «Volver» y «Quitar el filtro», y la página baja al apartado pedido y lo resalta.
- **Destinos en la misma pantalla:** etapas y bloques de Familias; segmentos y dimensiones de Personal; grupos y bloques de Alumnado.
- **Destinos en otra pantalla:** Inicio (recomendación, aspectos, preguntas comunes, más valorados, recomendadores), departamento de Personal → informe de su jefatura centrado en él, asignatura de Alumnado → su profesorado (RPC `profesores_de_clase`, migración 20261030000042), clase del informe del profesor/a → su detalle (versión completa), profesorado de los departamentos de una jefatura.
- **Alumnado (decisión del 30/10/2026):** satisfacción general por grupo y detalle por pregunta de cada bloque, con las escalas de sus encuestas. El CSV y el PDF los incluyen.
- Tests: 538 pgTAP (24 nuevos en `29_detalle_al_pulsar.sql`: cada destino con el criterio de cada rol) y 61 de vitest (10 nuevos en `src/detalle.test.ts`). Pruebas en el navegador en ordenador, con teclado y en móvil, como Dirección y como coordinación; capturas en `datos_locales/capturas_detalle/`.
- **Desplegado el 30/10/2026** (`docs/DESPLIEGUE.md` §8):
  - copia previa `datos_locales/copias/nube_2026-10-30_1339`, restaurada y comprobada;
  - migración 42 en la nube (la única pendiente); 538 tests en la nube en verde; validación sin diferencias; recuento de 2025/26 idéntico antes y después;
  - web desplegada (`991cf49`); comprobada sin sesión: sirve la versión nueva y `profesores_de_clase` rechaza a quien no tiene sesión;
  - segunda base local y web de la rama paradas.
- Con esto, toda la Fase 1 que está en main está en producción. Fuera queda solo la rama `fase2` (local hasta que el Colegio valide la Fase 1).

## Incidencia del 03/11/2026: el cuestionario de Alumnado no se podía cambiar (rama `correccion-filtros`)

- **Causa:** el desplegable hacía dos cambios seguidos de la dirección de la página (el cuestionario y vaciar el grupo) y el segundo partía de la dirección de antes, así que borraba el primero. Venía de detalle-al-pulsar.
- **Respuesta:** el mismo día se volvió a publicar la web anterior (`69a0b52`), comprobada antes en local con la migración 42; la base de datos no se tocó.
- **Corrección:** cada cambio de filtro parte de la dirección actual y el desplegable hace un solo cambio. Test que reproduce el fallo: `src/componentes/Detalle.test.ts`. Revisados a mano todos los filtros de todas las pantallas, con cada rol, con y sin `?volver`.
- **Nueva regla de cada subida:** cambiar a mano cada desplegable de cada pantalla (`docs/DESPLIEGUE.md` §9).

## Tareas con fecha

- **Eliminar las cuentas de demo y borrar `datos_locales/demo_accesos.txt`** (Rodrigo): **29/10/2026** (la demo es el 28/10/2026). Son «Demo Dirección» (demo.direccion@demo.invalid) y «Demo Coordinación» (demo.coordinacion@demo.invalid), en producción y creadas con `datos_locales/scripts/crear_cuentas_demo.py`. Se eliminan en Accesos y el registro de actividad conserva su alta y su eliminación.
- Borrar las copias de la nube con la numeración antigua de migraciones: 02/11/2026.

## Bloqueos

- Cuestionario de personal en inglés (4 respuestas): cargado en local; falta la nube (después de DESPLIEGUE §17, con copia cifrada, recuento antes y después y verificación).
- Inglés de Y10 D: nombre y correo del docente que no está en Alexia (sustitución).
- Departamento o equipo en el fichero de personal: se verifica en el paso 3.

## Destinatarios de prueba fijos (rama `destinatarios-prueba`, 04/11/2026)

- Para la demo con el Colegio: en Envío de informes, el correo de prueba ya no se escribe, se elige en un desplegable entre `rodrigo@niage.es` y `mark.polko@sfpaula.com`. El asunto lleva «[PRUEBA]» y el envío al profesorado sigue bloqueado (modo «pruebas»).
- Migración 43 (`privado.correo_niage` pasa a ser esa lista cerrada) y la Edge Function `enviar-informes` comprueba la misma lista y que el enlace sea de prueba. Tres tests nuevos en `27_envio_informes.sql` (otro correo de Niage o del Colegio, rechazado; el de Mark, aceptado).

## Plan de autonomía del Colegio para la Fase 2 (04/11/2026)

Revisión de autonomía pedida por el Colegio, convertida en plan. La estimación es a nuestro ritmo real: lo ya hecho de la Fase 2 en `fase2` llevó unos tres días. La primera estimación, en jornadas tradicionales (unos 36 días), estaba mal y se ha corregido.

| Bloque | Días | Dónde |
|---|---|---|
| Acceso con Microsoft (§7.11) | 1, **construido el 04/11/2026** (falta probarlo con la organización del Colegio) | Paso a producción |
| Seguridad de cuentas: restablecer el doble factor de otra persona, al menos dos administradores activos, aviso a los 90 días sin uso | 0,5 | Fase 2 |
| Pantalla «Profesorado del curso» (alta, edición, baja, borrado solo sin valoraciones, @sfpaula.com, aviso de docentes sin correo antes de cada envío) | 0,5 a 1 | Fase 2 |
| Preguntas de texto libre en el editor y el formulario, con sus respuestas en la pantalla de respuestas abiertas y en SharePoint | 1 | Fase 2, si se aprueba (hoy la especificación de la Fase 2 recomienda no incluirlas) |
| Bienvenida y aviso de privacidad por encuesta, texto del correo de informes y textos de difusión | 0,5 a 1 | Fase 2 |
| Escritura en SharePoint al cerrar, con su estado | 1 | Fase 2, con el permiso de sistemas |
| Avisos a administración (fallo de envío, de SharePoint, límite de intentos, claves próximas a caducar) | 0,5 | Fase 2 |
| Documentación: técnica para sistemas, manual de administración, guías por rol, guía del profesorado y calendario | 1 a 1,5 | Fase 2 |
| Borrado automático por plazos, avisos también por correo y lista de claves | 1 | Mantenimiento (antes de octubre de 2028) |
| **Total** | **unos 8 días** (Microsoft incluido) | |

**Orden:**
1. Microsoft y la documentación técnica para sistemas, porque necesitan a Manuel.
2. Seguridad de cuentas.
3. Profesorado del curso.
4. Textos.
5. Texto libre.
6. SharePoint y avisos.
7. Manual y guías.

**Pendiente de decidir:**
- texto libre;
- escribir en SharePoint (la regla 5 dice que de SharePoint solo se leen ficheros);
- si @sfpaula.com es obligatorio sin excepciones;
- si al restablecer el doble factor se avisa por correo;
- el plazo de las respuestas (5 cursos).

## Acceso con Microsoft (rama `acceso-microsoft`, 04/11/2026, sin publicar)

Decisiones de Rodrigo del 04/11/2026 (especificación §7.11, regla 5 de CLAUDE.md cambiada):
- Microsoft para el Colegio; correo y contraseña solo para Niage y una cuenta de emergencia.
- Doble factor de Microsoft para todos y el nuestro también para administración.
- El informe del docente siempre con Microsoft y la cuenta del destinatario.
- Se publica con el paso a producción en las cuentas del Colegio.

**Hecho:**
- migración 51 (era la 44 hasta el 14/12/2026), con el interruptor `privado.configuracion_acceso.microsoft` (apagado por defecto), el gancho `privado.gancho_acceso` y el enlace del informe con Microsoft;
- las Edge Functions (cuenta «solo informe» al enviar; «Dar acceso» sin invitación para el Colegio);
- la web: «Entrar con Microsoft», el enlace del informe y Usuarios;
- la guía para sistemas con las dos variantes de doble factor (`docs/MICROSOFT_SISTEMAS.md`);
- el plan de despliegue (`docs/DESPLIEGUE.md` §11).

**Probado en local:**
- 575 tests de la base (34 nuevos) y 67 de la web;
- de punta a punta con el gancho activado;
- navegador, en ordenador y móvil.

**Bloqueado:**
- **Segundo entorno de pruebas en la nube:** Supabase no deja crear un tercer proyecto gratuito (la cuenta ya tiene Encuestas-CSFP e IWL-Platform). Decide Rodrigo: pausar uno, plan Pro o crearlo en una organización del Colegio o de Aonia.
- **Sistemas (Manuel):**
  - registrar la aplicación de Microsoft;
  - elegir la variante de doble factor (acceso condicional o valores predeterminados de seguridad);
  - crear las cuentas de prueba.

## Integración de Fase 1, Fase 2 y acceso con Microsoft (rama `integracion`, 17/12/2026, sin publicar)

Una sola versión con las tres fases para el Colegio. En cada paso: tests pgTAP, verificación independiente de informes y validación de 2025/26.

| Paso | Qué | Tests | Verificación |
|---|---|---|---|
| 0 | Rama desde main (`fase1-v1.0`) | 924 | 0 diferencias |
| 1 | Unión de fase2; `resolver` y `celdas` solo con encuestas cerradas (migración 68) | 924 (12 ficheros con fallos explicados) | 350 (esperadas) |
| 2 | Funciones de informes y profesorado de main con el filtro de cerradas y de satisfacción; departamento por curso | 1008 (2 ficheros: `registrar_descarga`) | 0 |
| 3 | `registrar_descarga` con las vistas nuevas | 1008/1008 | 0 |
| 4 | Tests de fase2 adaptados a la regla del 28/10 (Dirección ve «menos de 5») | 1008/1008 | 0 |
| 5 | Web: curso en la dirección, menús unidos, `curso()` en datos y PDF | 136 web; vistas iguales a main en 14 pantallas | 0 |
| 6 | Prueba de una campaña 2026/27 en local: sin resultados mientras está abierta; al cerrar, Dirección con «menos de 5» y coordinación con supresión y complementaria | todos | 0 |
| 7 | Unión de `acceso-microsoft` (informe por enlace con la sesión de Microsoft) | 1042/1042 | 0 |
| 8 | Fase 3: carga de cursos anteriores y evolución (`docs/FASE3_HISTORICO.md`) | ver abajo | 0 |

Regla de la integración: toda función de resultados usa solo encuestas cerradas; los informes con nombre de persona, solo las de satisfacción.

## Fase 3: histórico y evolución (rama `integracion`, 17/12/2026)

Preparada sin ficheros reales: carga de un curso cualquiera casada con el diccionario (versiones de texto, cambios de escala),
función `evolucion` con el anonimato de cada rol curso a curso y pantalla «Evolución». Probada con 2025/26 y un 2024/25 inventado
a partir de los ficheros de ejemplo. Detalle y pasos para cuando lleguen los ficheros: `docs/FASE3_HISTORICO.md`.

## Fase 2: revisión de pantallas, primera pasada (rama `integracion`, 21/12/2026)

- Barrido automático de 40 rutas (administración, Dirección y coordinación) en escritorio y móvil: errores de la página,
  contenido que se sale de lado y textos sin traducir. Sin errores ni textos sin traducir.
- Corregidos dos desbordes en móvil: el editor de una encuesta (códigos de pregunta largos) y Informes › Tutoría (la
  columna del informe no se encogía).
- Pendiente: la revisión con Dirección y administración de textos y flujos, pantalla a pantalla.

## Fase 2: manuales y guías (rama `integracion`, 21/12/2026)

- `docs/manuales/`: manual de administración (preparar, lanzar, seguir y cerrar una campaña; envío; accesos; avisos;
  conservación), guías de Dirección, de coordinación y del profesorado (cómo llega y se abre el informe) y calendario de
  cada curso (pasos en orden; las fechas de la campaña las pone el Colegio).
- TRASPASO §3 y §4 con lo nuevo de la Fase 2: `AVISOS_CLAVE`, Vault, la función `avisos-administracion` y los trabajos de pg_cron.
- Los manuales describen el acceso con Microsoft del paso a producción; hasta entonces se entra con correo y contraseña.

## Fase 2: borrado por plazos (rama `integracion`, 21/12/2026)

- Plazos configurables en Accesos › Avisos (por defecto, respuestas 5 cursos y registro de descargas 2 años), con lo que
  se borrará y cuándo. Aviso por correo 30 días antes de borrar las respuestas de un curso y aviso cuando se borra; ampliar el
  plazo en ese tiempo lo para. Queda la estructura del curso.
- Trabajo diario `borrado-plazos` (pg_cron, 05:30 UTC), programado con los avisos al desplegar; la migración no programa nada.
- Migración 75; tests `43_fase2_borrado_por_plazo.sql` (23). DESPLIEGUE §16, FASE2_ESPECIFICACION §21.

## Fase 2: textos editables (rama `integracion`, 21/12/2026)

- Por encuesta (editor): bienvenida y aviso de privacidad en «Contenido» (el formulario los muestra: la bienvenida en el
  primer paso, el aviso en «Protección de datos») y el texto de difusión en «Enlaces», con «Copiar texto» que pone la
  dirección de cada enlace en lugar de {enlace}. Se cambian en borrador y publicada, no cerrada; duplicar los copia; publicar
  en inglés pide su inglés. La vista previa los muestra.
- Textos comunes (Encuestas › Textos comunes): el aviso de privacidad por defecto y, del correo de informes, un párrafo
  adicional y la firma. Lo que protege el informe (enlace personal, caducidad, no reenviar, Microsoft) sigue fijo.
- **El aviso de privacidad inicial es un borrador de Niage** que describe lo que hace la plataforma (sin nombre, correo, IP ni
  fecha; resultados agrupados; textos libres solo para Dirección y administración; cinco cursos). Lo debe revisar el Colegio
  antes de publicar ninguna encuesta.
- Migración 74; tests `42_fase2_textos_editables.sql` (24). Edge Function `enviar-informes` con el párrafo y la firma.

## Fase 2: avisos por correo a administración (rama `integracion`, 21/12/2026)

- Decisión del 21/12/2026: un correo a administración con los avisos de 90 días sin uso, fallo de envío, límite de intentos
  y claves próximas a caducar. El de SharePoint se añadirá con la escritura en SharePoint, si se confirma.
- Una vez al día (pg_cron, 06:00 UTC) la Edge Function `avisos-administracion` manda un único resumen a las cuentas de
  administración activas. Cada aviso llega una sola vez (clave única por acceso y último acceso, por envío, por alerta y por
  tramo de caducidad: 30 días, 7 y caducada); si el correo falla, sigue pendiente y se reintenta al día siguiente (hasta 5).
- Accesos › Avisos: los últimos 50 avisos con su estado de correo, si el envío diario está programado y la lista de claves
  (nombre, para qué sirve y fecha; nunca el valor), con alta, cambio de fecha y baja en el registro.
- Probado de punta a punta en local: pg_cron → pg_net con la dirección y la clave en Vault → función → buzón de pruebas.
  Sin la clave, 401.
- Migración 73; tests `41_fase2_avisos_administracion.sql` (22). Despliegue: DESPLIEGUE.md §14.

## Fase 2: preguntas de texto libre (rama `integracion`, 21/12/2026)

- Decisión del 17/12/2026: las mismas reglas que las respuestas abiertas de la Fase 1 (solo Dirección y administración, solo
  con la encuesta cerrada, cada texto suelto y sin vínculo con la respuesta cerrada, registro de cada consulta) y
  desactivables desde el editor. FASE2_ESPECIFICACION.md §6.3 lo recoge.
- Editor: apartado «Preguntas abiertas» (hasta 5; en borrador se añaden, corrigen y quitan; publicada, se activan o
  desactivan). La vista previa las muestra. Publicar pide su inglés si la encuesta va en inglés. Duplicar las copia.
- Formulario: último paso opcional con el aviso de quién las lee y de no escribir nombres; hasta 2000 caracteres.
- La pantalla «Respuestas abiertas» ya las recoge (solo encuestas cerradas, migración 68).
- Migración 72; tests `40_fase2_texto_libre.sql` (33).

## Fase 2: Profesorado del curso (rama `integracion`, 21/12/2026)

- Pantalla «Profesorado del curso» (Encuestas → curso → Profesorado; `#/docentes/AAAA-AA`), solo administración. La asignación
  sigue cargándolo todo de una vez; aquí se da de alta, se corrige o se da de baja a una persona sin subir ficheros.
- Alta con correo del Colegio (@sfpaula.com, o vacío: el envío la deja fuera y lo avisa); si el correo ya es de alguien de otro
  curso, es la misma persona. El nombre y el correo se corrigen siempre, también con encuestas publicadas (un correo mal
  escrito antes del envío). El departamento del curso no se cambia con encuestas publicadas o cerradas, igual que la asignación.
- Baja (situación del curso) siempre. «Quitar del curso», para altas por error: solo sin valoraciones ni informes enviados en
  ese curso y sin encuestas publicadas o cerradas; quita sus clases, tutorías y cargos del curso, y borra a la persona si no le
  queda nada en ningún curso.
- El aviso «sin correo» del envío de informes enlaza con esta pantalla. Todo queda en el registro de actividad.
- Migración 71; tests `39_fase2_profesorado.sql` (26).

## Fase 2: restablecer el doble factor y dos cuentas de administración (rama `integracion`, 19/12/2026)

- Accesos: «Restablecer doble factor» en cada persona que lo tenga (nunca el propio). Borra sus factores, cierra todas sus
  sesiones, le avisa por correo (decisión del 17/12/2026) y anota en el registro el restablecimiento y si el aviso salió. Las
  comprobaciones están en la base de datos (`admin_restablecer_doble_factor`, migración 70): solo administración con su
  doble factor. El correo sale por la Edge Function `admin-usuarios` con el mismo servidor de correo que `enviar-informes`.
- Al menos dos cuentas de administración activas: con dos, no se puede desactivar, quitar el rol ni eliminar a ninguna (si
  no, nadie podría restablecer el doble factor de la que queda). Dar de alta siempre se puede. La pantalla avisa mientras
  haya menos de dos. Antes de publicar, comprobar que en la nube haya al menos dos activas (la regla no impide publicar, pero mientras haya una sola no se podría restablecer su doble factor).
- Tests: `38_fase2_seguridad_cuentas.sql` (22) y `14_eliminar_usuario.sql` adaptado; de punta a punta,
  `supabase/scripts/probar_restablecer_mfa_local.py` (función servida en local y correo en el buzón de pruebas).
- Batería: 1080 pgTAP, 139 web, 12 ETL, verificación con 0 diferencias, validación sin diferencias.

## Verificación contra la nube sin colgarse (rama `verificacion-reintentos`, 18/12/2026)

El 17/12/2026, en el paso 6 de §13 (DESPLIEGUE.md), la verificación y la validación contra la nube se quedaron colgadas varias
veces durante horas: la conexión hasta el pooler de Supabase se atascaba a ratos sin dar error (las consultas pequeñas iban
bien; en una prueba, las 132.088 valoraciones llegaron en 8 s y en la siguiente no llegaron). Supabase no publicó ninguna
incidencia del pooler en eu-west-1 (sí, sin región, «Intermittent 526 errors when connecting to projects» a las 00:11 UTC del 18/12);
el proyecto estaba sano y con 14 de 60 conexiones. La conexión directa sin pooler no se pudo probar: en el plan gratuito solo va por
IPv6 y la red de Niage no lo tiene.

- `etl/conexion_vigilada.py`: tope para conectar; cada espera de la base de datos (consultas, commit, puntos de guardado) tiene un
  límite de 60 s y, si pasa sin respuesta, se corta la conexión; el servidor cierra las transacciones paradas más de 60 s; y cada
  conexión nueva termina antes las sesiones del servidor que se cortaron, que seguían vivas con sus bloqueos (sin eso, la
  reconexión esperaba por la cuenta técnica a medio crear de la sesión cortada y volvía a cortarse).
- Comprobado en local con un atasco de 25 s en mitad de la verificación y de la validación completas: un corte, una reconexión
  y el mismo resultado (0 diferencias). El primer diseño (un hilo que miraba el estado de la conexión cada segundo) sumaba
  consultas seguidas como si fueran una y cortó la verificación local sin atasco: descartado, con su test.
- La verificación reconecta dentro de su reintento; la validación repite la pasada entera (hasta 3 veces) y ya no confunde un corte
  con una pregunta inexistente.
- Cuenta técnica: cada uso anota al empezar la baja de los usos anteriores que se quedaron sin ella (más de 12 horas), con el
  motivo. En la nube quedaban 5 del 17 y 18/12, de los intentos parados a la fuerza; ninguna cuenta (0 usuarios
  `verificacion@local`, 0 perfiles): la cuenta solo existe dentro de transacciones que se deshacen.
- Tests: `etl/tests/test_conexion_vigilada.py` (12), con un proxy que reproduce el atasco del pooler.
- §13 sigue abierto hasta repetir la verificación y la validación contra la nube con 0 diferencias.
