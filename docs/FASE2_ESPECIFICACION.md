# Fase 2 · Gestión y publicación de encuestas

> **14/12/2026:** las migraciones de la Fase 2 se han renumerado de la 26 a la 41 a la 52 a la 67 (tabla en `docs/PROGRESO.md`). Aquí se conservan los números antiguos.

Especificación para construir la gestión de encuestas sobre el modelo de datos de la Fase 1. Estado: **aprobada por Rodrigo el 26/10/2026**, con los ajustes incorporados (dispositivos compartidos, cambio de escala marcado y decisiones del §11). Se construye en la rama `fase2`, en local: primero banco de preguntas, editor, estados, duplicado de 2025/26 y vista previa; la publicación y el formulario, después.

Todo lo de la Fase 1 sigue vigente (`CLAUDE.md` y `docs/ESPECIFICACION.md`): mínimo de 5 con supresión complementaria, sin datos identificativos, respuestas individuales solo dentro de RPC agregadas, nada de datos del Colegio en git y textos sin guiones largos como puntuación.

Los ejemplos de este documento son **inventados**: no reproducen preguntas, personas ni cifras del Colegio.

---

## 1. Objetivo y principio rector

### 1.1 Objetivo

Que la administración del Colegio cree, publique y cierre las encuestas del alumnado, familias y personal desde la propia plataforma, en lugar de Encuesta Fácil, y que:

1. los resultados de 2026/27 aparezcan **en las vistas actuales sin cambiar nada** (Inicio, Alumnado, Familias, Personal, Informes por persona, PDF y exportaciones);
2. la Fase 3 pueda **comparar años** pregunta a pregunta, porque una pregunta que se mantiene conserva su identificador.

### 1.2 Principio rector: un único modelo

La Fase 2 **no crea un segundo modelo de respuestas**. Las respuestas que llegan por el formulario se guardan en las mismas tablas en las que hoy carga la ETL (`privado.respuesta`, `respuesta_item`, `respuesta_opcion`, `respuesta_etapa`, `respuesta_docente`, `respuesta_tramo`). Las RPC de resultados no saben si una respuesta vino de un fichero de Encuesta Fácil o del formulario, y no tienen por qué saberlo.

Lo que añade la Fase 2 es **el ciclo de vida del cuestionario** (borrador, publicada, cerrada), **el banco de preguntas versionado**, **los enlaces de respuesta** y **el envío anónimo**.

### 1.3 Tablas que se reutilizan tal cual

| Tabla | Uso en la Fase 2 |
|---|---|
| `curso`, `colectivo`, `etapa` | Sin cambios. Se da de alta el curso `2026/27`. |
| `grupo`, `asignatura`, `departamento`, `asignacion_docente`, `persona_responsable`, `cargo` | Sin cambios. Se cargan para 2026/27 antes de publicar (la asignación docente alimenta la lista de profesores del formulario). |
| `bloque` | Sin cambios. El editor crea los bloques de cada cuestionario. |
| `pregunta_cuestionario` | Sin cambios de estructura. El editor fija bloque, orden y `por_asignatura`. |
| `opcion` | Sin cambios. Opciones de «elige hasta 3» y de opción única. |
| `pregunta_comun` | Sin cambios. Pasa a mantenerse desde el banco de preguntas. |
| `privado.respuesta` y tablas hijas | Sin cambios de estructura. Las escribe el envío del formulario. |
| `usuario_perfil`, `registro_actividad`, `permisos.*` | Sin cambios. Se añaden acciones nuevas al registro (§8). |

### 1.4 Lo que se añade

| Cambio | Tipo | Por qué no rompe las RPC actuales |
|---|---|---|
| `cuestionario.estado` (`borrador`, `publicada`, `cerrada`) | Columna nueva | El valor por defecto es `cerrada`, de modo que los cuestionarios de 2025/26 y los que cargue la ETL quedan cerrados sin tocar la carga ni los datos de prueba; el editor crea siempre en `borrador`. Las RPC añaden un único filtro: solo calculan sobre cuestionarios `cerrada` (§9). Hoy todos lo son. |
| `cuestionario.abre_en`, `cuestionario.cierra_en` (fecha y hora) | Columnas nuevas, opcionales | Las RPC no las leen. |
| `cuestionario.origen_id` | Columna nueva, opcional | Apunta al cuestionario del que se duplicó. Solo informativa. |
| `cuestionario.dispositivo_compartido` | Columna nueva, booleana; por defecto sí en el alumnado y no en familias y personal | Comportamiento del formulario en aparatos compartidos (§6.5). Las RPC no la leen. |
| `cuestionario.titulo_en`, `bloque.nombre_en`, `opcion.texto_en` | Columnas nuevas, opcionales | Textos en inglés. Las vistas siguen leyendo los textos en español. |
| `pregunta.anterior_id`, `pregunta.cambio_respecto_anterior` (`escala`, `sentido`, `fusion`) | Columnas nuevas, opcionales | Enlazan una pregunta nueva con la que sustituye (§2.3). Las RPC no las leen; las usará la Fase 3. |
| `cuestionario.idiomas_cargados` | Ya existe | En la Fase 2 se fija al publicar: los idiomas con todos sus textos completos. |
| Valor `opcion_unica` en el tipo `tipo_pregunta` | Valor nuevo de un tipo enumerado | Añadir un valor no cambia los existentes. Las RPC lo tratan como la selección (porcentaje por opción). |
| `pregunta.version_actual` | Columna nueva, entero, por defecto 1 | Las RPC siguen leyendo `pregunta.texto_es` y `texto_en`, que siempre contienen la versión actual. |
| `public.pregunta_version` | Tabla nueva | Histórico de textos. Ninguna RPC actual la lee. |
| `pregunta_cuestionario.version` | Columna nueva, entero | Fija qué versión del texto se publicó en ese cuestionario. Las RPC no la necesitan. |
| `pregunta_cuestionario.condicion` | Columna nueva, opcional (jsonb) | Pregunta o bloque que solo se muestra según una respuesta anterior (§3.6). Las RPC no la leen. |
| `public.enlace_respuesta` | Tabla nueva | Enlaces por colectivo y grupo o etapa. Fuera de las RPC de resultados. |
| `privado.envio_control` | Tabla nueva, sin relación con las respuestas | Contadores por enlace y ventana de tiempo para frenar abusos (§6.6). No contiene ningún dato de la persona. |
| `privado.codigo_acceso` | Tabla nueva, solo si se elige la opción C de duplicados (§5.4) | Códigos de un solo uso, sin relación con la respuesta. |

---

## 2. Banco de preguntas reutilizable entre cursos

### 2.1 Identificador estable

La pregunta ya es independiente del curso en la Fase 1: `pregunta.codigo_diccionario` es único y una misma pregunta aparece en varios cuestionarios mediante `pregunta_cuestionario`. La Fase 2 lo formaliza:

- **Una pregunta que se mantiene de un curso a otro conserva su `codigo_diccionario` y su `id`.** Así, la Fase 3 compara la misma pregunta entre años sin tablas de equivalencia.
- El código se elige al crear la pregunta y no se cambia nunca. Formato: minúsculas, números y guion bajo, con un prefijo de tema (`centro_`, `prof_`, `serv_`...). Ejemplo inventado: `serv_comedor_variedad`.

### 2.2 Versiones del texto

Tabla `public.pregunta_version`:

| Columna | Contenido |
|---|---|
| `pregunta_id` | La pregunta |
| `version` | 1, 2, 3... |
| `texto_es`, `texto_en` | Textos de esa versión |
| `motivo` | Por qué cambió (texto breve de la administración) |
| `creada_en`, `creada_por` | Cuándo y quién |

Reglas:

1. Al cambiar el texto de una pregunta que **ya se ha publicado alguna vez**, no se sobrescribe: se crea una versión nueva y `pregunta.version_actual` sube.
2. `pregunta.texto_es` y `texto_en` siempre reflejan la versión actual (las vistas no cambian).
3. Cada `pregunta_cuestionario` guarda la versión que se publicó. El PDF y la Fase 3 pueden mostrar el texto exacto que vio cada curso.
4. Mientras una pregunta solo está en borradores, su texto se edita libremente sin versionar.

### 2.3 Cambio menor o pregunta nueva

| Cambio | Ejemplo inventado | Qué se hace | Comparable entre años |
|---|---|---|---|
| Ortografía, puntuación, tratamiento (tú o usted) | «el comedor» → «El comedor» | Versión nueva | Sí |
| Mejora de redacción sin cambiar lo que se pregunta | «Me siento a gusto en clase» → «En clase me siento a gusto» | Versión nueva | Sí |
| Corrección de la traducción al inglés | Solo cambia `texto_en` | Versión nueva | Sí |
| Cambio de lo que se mide | «La comida es variada» → «La comida es sana» | **Pregunta nueva** con otro código | No |
| Cambio de escala | De 1 a 10 a de 0 a 10 en la recomendación | **Pregunta nueva** enlazada con la anterior y marcada como cambio de escala | Con nota: la Fase 3 las muestra juntas con el aviso «La escala cambió en 2026/27» |
| Unir dos preguntas en una | Dos preguntas sobre limpieza y orden → una sobre ambas | **Pregunta nueva** enlazada con una de las antiguas y marcada como fusión | No (la Fase 3 puede enseñar la anterior como referencia, con aviso) |
| Cambio de colectivo destinatario | Pasa de familias al alumnado | Pregunta nueva para el nuevo colectivo | No |

Cuando una pregunta nueva sustituye a otra, se guarda el enlace (`pregunta.anterior_id`) y el tipo de cambio (`escala`, `sentido` o `fusion`). Así la Fase 3 sabe qué series puede unir y con qué nota, sin tablas de equivalencia aparte.

En caso de duda, el editor muestra la advertencia «¿Cambia lo que se pregunta? Si es así, crea una pregunta nueva para no mezclar resultados de distintos años». La decisión final es de la administración.

### 2.4 La escala es propiedad de la pregunta

Como ya hace la Fase 1, `pregunta.tipo`, `escala_min` y `escala_max` pertenecen a la pregunta y no al cuestionario. El trigger `validar_escala_bloque` ya impide mezclar escalas en un bloque. Una pregunta publicada **no puede cambiar de escala**: el editor lo bloquea y ofrece crear una pregunta nueva.

### 2.5 Preguntas comunes entre colectivos

Para que el panel de Inicio compare de verdad, una pregunta común es **una sola pregunta del banco usada en los tres cuestionarios**, con la misma redacción adaptada solo en la persona gramatical si hace falta y la misma escala. El banco marca la pregunta como común y `pregunta_comun` se rellena sola al publicar. Si un colectivo necesita otra redacción que cambie lo que se pregunta, deja de ser común.

---

## 3. Editor de cuestionarios

### 3.1 Datos del cuestionario

| Campo | Valores |
|---|---|
| Curso | Por defecto, el siguiente al último con datos |
| Colectivo | Alumnado, familias o personal |
| Etapa | Obligatoria en el alumnado (un cuestionario por etapa o tramo, como en 2025/26); vacía en familias y personal |
| Código y título | Ejemplo inventado: `ALU_PRI`, «Alumnado de Primaria» |
| Idiomas | Español siempre; inglés si se va a ofrecer |

### 3.2 Bloques y orden

- Bloques con nombre en los dos idiomas, orden y la marca «entra en la media» (ya existe en `bloque.entra_en_media`).
- Preguntas dentro de cada bloque, ordenadas arrastrando o con flechas (con flechas también por teclado).
- Una pregunta se añade **desde el banco** (buscador por código o texto) o se crea nueva, que pasa al banco.

### 3.3 Tipos de pregunta

| Tipo | Guardado | Notas |
|---|---|---|
| Escala de 1 a 6 con NS/NC | `tipo = escala`, `escala_min = 1`, `escala_max = 6`; NS/NC en `respuesta_item.ns_nc` | Tipo por defecto. Etiquetas de los extremos en los dos idiomas. |
| De 0 a 10 | `tipo = recomendacion`, escala de 0 a 10 | Recomendación. El índice de recomendación lo calculan las RPC actuales. |
| Opción única | `tipo = opcion_unica` (valor nuevo) con sus `opcion` | Para preguntas de clasificación: docente o no docente, antigüedad, etapas de los hijos. Ver §3.4. |
| Elige hasta 3 | `tipo = seleccion_multiple` con sus `opcion`; tope configurable (por defecto 3) | «Lo más valorado». |
| Matriz por asignatura y profesor | `pregunta_cuestionario.por_asignatura = true`; una fila por asignatura del grupo | Las asignaturas salen de la asignación docente del grupo; ver §6.4. El editor permite limitar la matriz a una lista de asignaturas (por ejemplo, en Primaria solo las principales y la tutoría). |

### 3.4 Preguntas de clasificación

Las preguntas que hoy alimentan columnas de `privado.respuesta` (grupo, etapa, docente, antigüedad, tramo) **no se guardan como respuestas**: el editor las ofrece como «datos del enlace o de clasificación» con un destino fijo.

| Dato | De dónde sale en la Fase 2 | Dónde se guarda |
|---|---|---|
| Grupo (alumnado) | Del enlace: cada grupo tiene el suyo | `respuesta.grupo_id` |
| Etapas de los hijos (familias) | Pregunta de opción múltiple fija | `respuesta_etapa` |
| Docente o no docente, antigüedad (personal) | Preguntas de opción única fijas | `respuesta.docente`, `respuesta.antiguedad` |
| Tramo de tutoría (personal, Equipo de Individuación) | Opción única, solo si contesta ese bloque | `respuesta_tramo` |

Así los triggers de integridad de la Fase 1 siguen validando cada respuesta y no aparecen dimensiones nuevas sin pasar por el motor de anonimato.

### 3.5 Textos en dos idiomas y control de paridad

- Cada texto visible (título, bloques, preguntas, opciones, etiquetas de escala, avisos) tiene versión en español y en inglés.
- El editor muestra un **contador de paridad**: «Inglés: 42 de 45 textos». No se puede publicar en inglés con textos vacíos.
- Si el inglés está incompleto, se puede publicar solo en español (decisión de la administración, con aviso).

### 3.6 Preguntas y bloques condicionados

Para que solo conteste quien puede valorar algo (en 2025/26 hubo servicios con NS/NC por encima del 75 %), una pregunta o un bloque puede mostrarse **solo según una respuesta anterior**:

- **Pregunta de uso que no se guarda.** Ejemplo inventado: «¿Usas el servicio de comedor?» (sí o no). Si contesta sí, ve las preguntas del comedor. La respuesta de uso **no se guarda**: solo decide qué se muestra. Así no aparece ninguna dimensión nueva que haya que proteger.
- **Condición sobre un dato de clasificación que ya existe.** Ejemplo inventado: una pregunta sobre el Bachillerato solo para familias que marcan esa etapa. No añade dimensiones: la etapa ya se protege con el mínimo de 5 y la complementaria.
- No se permiten condiciones sobre otras respuestas de valoración (por ejemplo, «si valora el comedor con 1, pregunta por qué»): cruzarían resultados y abrirían la puerta a preguntas abiertas.

El servidor comprueba al guardar el envío que no llegan respuestas a preguntas que no debían mostrarse.

### 3.7 Vista previa

Botón «Vista previa» que abre el formulario tal como lo verá quien responde, en móvil y en escritorio, en los dos idiomas, **sin guardar respuestas** (los envíos de la vista previa no llegan al servidor).

### 3.8 Validaciones

| Momento | Comprobación |
|---|---|
| Al guardar | Código único; cada pregunta en un bloque; sin escalas mezcladas en un bloque (trigger existente); opciones con código único |
| Al publicar | Además: periodo de apertura y cierre válido; al menos un enlace; paridad completa en los idiomas ofrecidos; en el alumnado, asignación docente cargada para los grupos con matriz; ninguna pregunta abierta sin decisión aprobada (§6.3); condiciones válidas (§3.6); estimación de duración mostrada |

---

## 4. Estados del cuestionario

```
borrador ──publicar──▶ publicada ──cerrar──▶ cerrada
   ▲                       │
   └──────duplicar─────────┘   (y también desde cerrada)
```

| Estado | Qué se puede hacer | Qué ven los resultados |
|---|---|---|
| Borrador | Editar todo, vista previa, borrar | Nada |
| Publicada | Ver, seguir la participación, cambiar solo la fecha de cierre (ampliar), cerrar antes de tiempo, duplicar | Nada: solo el recuento de participación (§7) |
| Cerrada | Ver, duplicar | Resultados en las vistas de la Fase 1 |

Reglas:

1. **Una encuesta publicada no se edita.** Para corregirla se duplica: el duplicado nace en borrador con todas sus preguntas, y la original se cierra o se mantiene. Así las respuestas recibidas siempre corresponden a un único texto.
2. Pasar a cerrada es automático al llegar `cierra_en` (lo comprueba el envío y una tarea programada) o manual.
3. Una encuesta cerrada no se reabre. Si hace falta más plazo, se amplía antes de cerrar.
4. Un borrador sin respuestas puede borrarse. Una encuesta publicada o cerrada nunca se borra desde la aplicación.
5. **Punto de partida de 2026/27:** los cuestionarios de 2025/26 ya están en la base de datos como cerrados. Se duplican al curso 2026/27 y sobre los borradores se aplican los cambios que apruebe el Colegio (propuesta de cuestionarios, `datos_locales/fase2/`). Las preguntas que se mantienen conservan su código.

---

## 5. Publicación

### 5.1 Periodo

Fecha y hora de apertura y de cierre (hora de Madrid). Antes de abrir, el enlace muestra «La encuesta abre el día ...»; después de cerrar, «La encuesta está cerrada. Gracias».

### 5.2 Enlaces por colectivo y grupo o etapa, nunca por persona

Tabla `public.enlace_respuesta`:

| Columna | Contenido |
|---|---|
| `id` | Identificador interno |
| `cuestionario_id` | Cuestionario |
| `token` | Cadena aleatoria larga (al menos 128 bits) que va en la dirección |
| `grupo_id` | Solo alumnos: un enlace por grupo |
| `etapa` | Opcional en familias, si se quiere un enlace por etapa |
| `tope` | Número máximo de respuestas (§5.4, opción D) |
| `activo` | Para retirarlo si se difunde donde no debe |

Ejemplos de dirección: `/r/k3Jq...` para alumnos del grupo «Y7 B»; un único enlace para todo el personal; un enlace por etapa para familias si se decide así.

El enlace **identifica un grupo, nunca a una persona**: todas las personas del grupo usan el mismo. No hay ningún enlace personal en ningún caso.

### 5.3 Difusión

La plataforma genera los enlaces y, para el alumnado, una hoja con un código QR por grupo para proyectar en clase. No envía correos a las familias ni al personal: el Colegio difunde los enlaces por sus canales habituales.

### 5.4 Cómo evitar respuestas duplicadas sin identificar a nadie

Con enlaces compartidos no existe forma de garantizar «una persona, una respuesta» sin identificar a la persona. Las opciones reducen el riesgo de distinta manera:

| Opción | Cómo funciona | Qué evita | Riesgo para el anonimato | Coste |
|---|---|---|---|---|
| A. Ninguna medida y depuración estadística | Se acepta todo; al cerrar se revisan patrones (muchas respuestas idénticas seguidas en un grupo) | Casi nada en el momento | Ninguno | Muy bajo |
| B. Marca en el navegador | Tras enviar, el navegador guarda «ya respondida esta encuesta» y el formulario lo avisa | Repeticiones por despiste | Ninguno: la marca no sale del dispositivo | Muy bajo; se salta con otro navegador o en privado |
| C. Códigos de un solo uso en papel | Por cada grupo se generan tantos códigos como personas; se imprimen, se recortan y se reparten **al azar** sin anotar quién recibe cuál. El código se marca como usado al enviar, en una tabla **sin relación** con la respuesta | Duplicados de verdad y respuestas de fuera del grupo | Bajo si se cumple el reparto al azar. Riesgo: que alguien anote el reparto. Se mitiga guardando el código solo como huella (resumen criptográfico), sin columna que lo una a la respuesta, insertando en orden aleatorio y borrando la tabla al cerrar | Alto: logística de papel en cada grupo; no sirve bien para familias |
| D. Tope por enlace | Cada enlace admite como máximo tantas respuestas como personas tiene el grupo (más un margen pequeño, por ejemplo 10 %) | Que un grupo se infle sin límite | Ninguno | Bajo; el tope sale del alumnado del grupo |
| E. Límite por ventana de tiempo sin IP | Contador por enlace en ventanas cortas (por ejemplo, como mucho 20 envíos por minuto por enlace), más una prueba de trabajo ligera en el navegador | Envíos masivos automáticos | Ninguno: no se procesa nada de la persona | Bajo |
| F. Límite por IP | Limitar envíos por dirección IP | Repeticiones desde el mismo equipo | **Exige procesar la IP**, aunque no se guarde, y la regla 2 la prohíbe. Además, en el Colegio todos comparten la misma IP de salida, así que bloquearía a un aula entera | Se descarta |

Sobre la opción F: incluso calcular un resumen de la IP en memoria y olvidarlo al momento es tratamiento de un dato personal, y el beneficio es pobre por la IP compartida del Colegio. **Se descarta.**

**Decisión (26/10/2026):** **B + D + E**, más **A** como revisión al cerrar, con un ajuste para los dispositivos compartidos: en los cuestionarios con `dispositivo_compartido` (por defecto, alumnos) **no hay marca B**, porque en un aparato del Colegio bloquearía al alumno siguiente. Allí protegen D y E. Pendiente de confirmar con sistemas cómo accede el alumnado.

**Recomendación original:** combinar **B + D + E** en los tres colectivos, más **A** como revisión al cerrar. Es lo que mejor equilibra protección y anonimato sin logística añadida. La opción **C** queda como alternativa solo para el alumnado si el Colegio quiere garantía fuerte y acepta repartir papel en clase (decisión 3 de §11).

---

## 6. Formulario de respuesta

### 6.1 Principios

- **Sin inicio de sesión.** Se entra con el enlace.
- **Móvil primero**: una columna, botones grandes, escala de 1 a 6 en botones táctiles, barra de progreso por bloques.
- **Estilo de la intranet** con las reglas de `CLAUDE.md`: bloques A y B de la plantilla, estilos propios con prefijo `en-`, solo los colores de `:root`, sin peticiones externas (ni fuentes, ni scripts, ni imágenes de terceros).
- **Dos idiomas** con selector visible arriba; por defecto, el idioma del navegador si está disponible. El idioma elegido se guarda en `respuesta.idioma_origen`, como hace la ETL.
- Accesible: navegable con teclado, etiquetas en cada control, contraste de la intranet.

### 6.2 Lo que nunca se recoge

Ni IP, ni identificadores de dispositivo, ni huellas del navegador, ni sexo, ni nombre, ni correo. Las respuestas abiertas, solo con las reglas de §6.3. El servidor no escribe en ningún registro la IP de quien envía: la Edge Function no la lee y los registros de Supabase se revisan para que no la conserven más allá de lo que la plataforma imponga (§10, paso 6).

### 6.3 Respuestas abiertas (preguntas de texto libre)

**Decisión del 17/12/2026** (decisión 7 de §11): se incluyen, con las mismas reglas que las respuestas abiertas de la Fase 1
(ESPECIFICACION.md §7.9), y se pueden desactivar desde el editor. Sustituye a la recomendación anterior de no incluirlas.

- **Quién las lee:** solo Dirección y administración, en «Respuestas abiertas», y solo con la encuesta cerrada. Nunca la
  coordinación ni los informes del profesorado. Cada consulta y exportación queda en el registro.
- **Sin vínculo con la respuesta cerrada:** cada texto se guarda suelto (`privado.respuesta_abierta`, sin `respuesta_id`,
  identificador aleatorio), con solo lo que piden los filtros: grupo en el alumnado, etapas en familias, docente o no y
  antigüedad en personal.
- **En el formulario:** opcionales, en un último paso «Para terminar, si quieres», con el aviso de quién las lee y de que no
  se escriban nombres. Como mucho 2000 caracteres por respuesta.
- **En el editor:** hasta 5 por encuesta. En borrador se añaden, corrigen y quitan; publicada, solo se activan o desactivan
  (el formulario deja de mostrarla y el servidor deja de aceptarla; lo recibido se conserva); cerrada, nada. Con la
  encuesta en inglés, las activas necesitan su texto en inglés para publicar. Al duplicar una encuesta se copian.
- **Riesgos que siguen (se aceptan con la decisión):** el texto puede identificar a quien escribe por su estilo o por lo que
  cuenta, puede nombrar a terceros y no se le puede aplicar el mínimo de 5. Por eso solo lo leen Dirección y administración.
- Migración 72; tests `40_fase2_texto_libre.sql`.

### 6.4 Selección del profesor

Sustituye el nombre escrito a mano de 2025/26:

1. El enlace fija el grupo. El formulario muestra las asignaturas de ese grupo según la asignación docente.
2. Si una asignatura tiene **un solo docente** en el grupo, no se pregunta nada.
3. Si tiene **varios** (desdobles, optativas), se pide elegir de una lista cerrada con los docentes de esa asignatura en ese grupo, más la opción «No lo sé».
4. Lo elegido se guarda en `privado.respuesta_docente` (respuesta, asignatura, docente), como hoy la atribución por nombre. El trigger `validar_respuesta_docente` ya comprueba que el docente da esa asignatura.
5. «No lo sé» no crea fila: la valoración queda como compartida, igual que en la Fase 1.

La lista solo muestra nombres de docentes del grupo, que el alumnado ya conoce; no añade información nueva.

### 6.5 Guardado parcial

| Opción | Ventaja | Inconveniente |
|---|---|---|
| Sin guardado: se envía todo al final | Más simple; nada queda a medias en el servidor | Si se cierra la pestaña, se pierde todo |
| Borrador **solo en el navegador** (almacenamiento local) y envío único al final | Se puede seguir más tarde en el mismo dispositivo; nada viaja hasta enviar | Si cambia de dispositivo, empieza de nuevo |
| Envío por bloques al servidor | Se aprovechan las respuestas incompletas | Obliga a un identificador de sesión en el servidor que enlaza los envíos: más superficie de riesgo |

**Recomendación:** borrador en el navegador y envío único. Permite «enviar ahora lo que llevo» en cualquier momento, lo que conserva las respuestas incompletas como hoy (se cargan las preguntas contestadas) sin identificadores en el servidor.

**Decisión (26/10/2026), configurable por cuestionario con `dispositivo_compartido`:**

| | Aparato personal (familias y personal) | Aparato compartido (alumnado, por defecto) |
|---|---|---|
| Marca «ya respondida» | Sí | No |
| Borrador | En el almacenamiento del navegador, para seguir otro día | Solo mientras la pestaña está abierta (almacenamiento de la sesión); se borra al enviar y al cerrar la pestaña |
| Tras enviar | «Gracias» | «Gracias» y botón **«Empezar de nuevo»**, que vacía el formulario para el siguiente alumno |
| Al cargar | Ofrece seguir el borrador | Empieza siempre vacío |

Así, en un aparato del Colegio nadie ve las respuestas del alumno anterior ni queda bloqueado por una marca. Se confirma con sistemas.

### 6.6 Protección contra envíos automáticos, sin servicios externos

| Medida | Cómo |
|---|---|
| Campo trampa | Campo oculto que una persona no ve ni rellena; si llega con contenido, el envío se descarta en silencio |
| Tiempo mínimo | El servidor mide el tiempo desde que se abrió el formulario (hora del reto, que no se guarda): medio segundo por valoración contestada (decisión del 26/10/2026). Si se envía antes, se rechaza sin perder nada: el formulario conserva las respuestas, muestra «Espera unos segundos y vuelve a pulsar Enviar» y se puede reintentar con el mismo reto |
| Prueba de trabajo ligera | Al cargar, el servidor da un reto; el navegador calcula una solución en uno o dos segundos y la manda con el envío. Encarece los envíos masivos sin molestar a una persona |
| Límite por enlace y ventana | `privado.envio_control` cuenta envíos por enlace y minuto; por encima del umbral, se rechaza temporalmente. No guarda nada de quien envía |
| Tope por enlace | §5.4, opción D |

Sin CAPTCHA de terceros, para no hacer peticiones externas.

### 6.7 Dónde vive el envío

**Edge Function `enviar-respuesta`** (recomendada) en lugar de abrir una RPC al rol anónimo:

1. Recibe el token del enlace, el idioma, las respuestas, la solución del reto y los campos de control.
2. Comprueba: enlace activo, cuestionario publicado y dentro del periodo, reto, campo trampa, tiempo mínimo, tope y ventana.
3. Inserta con la clave de servicio en una sola transacción: `respuesta`, `respuesta_item`, `respuesta_opcion`, `respuesta_etapa`, `respuesta_docente` y `respuesta_tramo`. Los triggers de integridad de la Fase 1 validan todo; si algo falla, no se guarda nada.
4. Devuelve solo «recibida» o un error genérico. Nunca devuelve el identificador de la respuesta.

El rol anónimo sigue sin poder leer ni escribir nada en la base de datos (regla de la Fase 1). La única función nueva accesible sin sesión es una RPC de solo lectura que, dado un token válido, devuelve la estructura del cuestionario (bloques, preguntas, opciones, asignaturas y docentes del grupo) y nada más.

### 6.8 Fechas de respuesta

La Fase 1 no carga fechas de respuesta. La Fase 2 mantiene la regla: **`privado.respuesta` no guarda fecha ni hora**. Motivo: con grupos pequeños, la hora de envío puede cruzarse con quién estaba conectado en ese momento.

Para el seguimiento de la participación por día (§7) basta con un contador agregado por enlace y día en `privado.envio_control`, que no está unido a ninguna respuesta. Además, las filas se insertan con identificadores que no siguen el orden de llegada dentro de un grupo (se barajan en lotes) para que el orden de los identificadores no revele el orden de envío.

---

## 7. Seguimiento de la participación

Durante el periodo abierto, la administración ve, por cuestionario y por grupo o etapa:

| Dato | Ejemplo inventado |
|---|---|
| Respuestas recibidas | Y7 B: 18 de 26 (69 %) |
| Evolución por día | Gráfico de barras con el total diario del cuestionario |
| Respuestas incompletas | 3 enviadas sin terminar |

**Sin resultados hasta el cierre**: ni medias, ni distribuciones, ni aspectos más destacados. Las RPC de resultados ignoran los cuestionarios que no estén cerrados.

### 7.1 ¿Necesita mínimo el recuento?

El número de respuestas de un grupo no revela qué ha contestado nadie, así que no aplica el mínimo de 5 de los resultados. Se propone **mostrar el recuento exacto** por grupo, porque es lo que necesita el Colegio para animar a participar.

Precaución: un grupo con 1 respuesta deja saber que **alguien** ha contestado, no qué ha contestado. Al cerrar, los resultados de ese grupo saldrán ocultos por el mínimo de 5 como siempre. Alternativa (decisión 6 de §11): mostrar «menos de 5» por debajo de 5 también en el seguimiento.

El recuento por día se muestra solo a nivel de cuestionario, no por grupo, para no cruzar horas con grupos pequeños.

---

## 8. Permisos y registro de actividad

| Acción | Administración | Dirección | Coordinación |
|---|---|---|---|
| Crear y editar borradores | Sí | No | No |
| Gestionar el banco de preguntas | Sí | No | No |
| Publicar, ampliar plazo, cerrar | Sí | No | No |
| Duplicar | Sí | No | No |
| Ver cuestionarios y vista previa | Sí | Sí | Solo los de su etapa |
| Seguimiento de la participación | Sí | Sí | Solo los grupos de su etapa |
| Ver resultados (tras el cierre) | Como en la Fase 1 | Como en la Fase 1 | Como en la Fase 1 |

Todas las acciones de gestión van por RPC `security definer` que exigen el perfil y el doble factor de la cuenta de administración (`permisos.exigir`), y dejan su entrada en `registro_actividad`:

| Acción nueva | Detalle registrado |
|---|---|
| `cuestionario_creado`, `cuestionario_editado`, `cuestionario_borrado` | Código y curso |
| `cuestionario_duplicado` | Origen y nuevo |
| `cuestionario_publicado` | Periodo y número de enlaces |
| `cuestionario_plazo_ampliado` | Fecha anterior y nueva |
| `cuestionario_cerrado` | Manual o automático, y número de respuestas |
| `pregunta_creada`, `pregunta_versionada` | Código y versión |
| `enlace_retirado` | Grupo o etapa |

Las respuestas recibidas **no** se registran una a una en el registro de actividad.

---

## 9. Enlace con las vistas de la Fase 1 y con la Fase 3

### 9.1 Al cerrar

1. El cuestionario pasa a `cerrada`.
2. Se actualiza `respuestas_incompletas` (envíos con alguna pregunta sin contestar).
3. Se rellena `pregunta_comun` desde el banco.
4. Desde ese momento, las vistas de la Fase 1 muestran el curso 2026/27 con las mismas RPC, el mismo mínimo de 5 y la misma supresión complementaria, con el selector de curso (§16).

### 9.2 Cambio necesario en las RPC

Un único cambio: `privado.resolver` (y las funciones que listan cuestionarios) solo consideran cuestionarios en estado `cerrada`. Con un test que lo garantiza (§10, paso 1). El selector de curso está construido (§16); la comparación entre cursos queda para la Fase 3.

### 9.3 Qué prepara para la Fase 3

- Identificadores estables de pregunta entre cursos y versiones de texto.
- Marca explícita de «pregunta nueva» cuando cambia lo que se mide.
- Mismo cálculo y mismas reglas de anonimato en todos los cursos.
- Grupos, asignaturas y docentes por curso, para comparar por etapa o departamento.

---

## 10. Plan de pasos

| Paso | Contenido | Tests previstos |
|---|---|---|
| 1. Migraciones del ciclo de vida | `cuestionario.estado`, periodo y origen; filtro de cerrados en las RPC; valor `opcion_unica` | pgTAP: los 289 tests actuales siguen en verde; un cuestionario en borrador o publicado no aparece en ninguna RPC de resultados ni en las listas; los de 2025/26 quedan como cerrados |
| 2. Banco de preguntas | `pregunta_version`, `pregunta.version_actual`, `pregunta_cuestionario.version`; RPC del banco | pgTAP: editar una pregunta publicada crea versión; no se puede cambiar la escala de una pregunta publicada; solo el administrador con doble factor escribe |
| 3. Editor | RPC de gestión (crear, editar, ordenar, duplicar, publicar, cerrar), preguntas condicionadas, matriz limitada a unas asignaturas y pantallas del editor con vista previa | pgTAP: transiciones de estado válidas y prohibidas; una publicada no se edita; validaciones de publicación; una condición solo puede apoyarse en una pregunta de uso o en un dato de clasificación; registro de cada acción. Frontend (vitest): orden de preguntas, contador de paridad, validaciones del formulario del editor |
| 4. Enlaces y publicación | `enlace_respuesta`, generación de tokens y hoja de QR por grupo | pgTAP: un enlace solo apunta a colectivo y grupo o etapa; tokens únicos y largos; enlace retirado no sirve |
| 5. Formulario de respuesta | RPC de lectura por token; formulario móvil en dos idiomas; selección de docente; borrador en el navegador | pgTAP: la RPC por token no devuelve nada fuera del cuestionario; el rol anónimo sigue sin leer ninguna tabla. Frontend: navegación por bloques, idioma, «No lo sé», borrador local |
| 6. Envío | Edge Function `enviar-respuesta`, reto, campo trampa, tiempo mínimo, tope y ventana; revisión de que nada guarda la IP | Tests de la función: envío válido entra completo; fuera de plazo, enlace retirado, tope superado, campo trampa o reto inválido se rechazan sin guardar nada; un envío con un docente que no da esa asignatura se rechaza entero; un envío con respuestas a preguntas que no debían mostrarse se rechaza; `privado.respuesta` no tiene ninguna columna de fecha, IP ni identificador |
| 7. Seguimiento | RPC de participación por grupo y por día | pgTAP: no devuelve resultados, solo recuentos; la coordinación solo ve su etapa |
| 8. Anonimato y abuso, de punta a punta | Encuesta inventada completa en local: publicar, responder con varios grupos (uno con menos de 5), cerrar y ver resultados | pgTAP y script de prueba: el grupo pequeño sale oculto; complementaria aplicada; ráfaga de envíos automáticos frenada; las vistas de la Fase 1 muestran el curso nuevo sin cambios |
| 9. Revisión y documentación | Manual de la administración para crear y publicar; actualización de README, PROGRESO y especificación | Revisión en móvil, iPad y escritorio |

Todo en local y en la rama `fase2` hasta que Rodrigo autorice subirlo.

### Estado de la construcción (26/10/2026)

| Paso | Estado |
|---|---|
| 1. Ciclo de vida | Hecho (migraciones 26 y 27): estados, periodo, origen, aparato compartido, `opcion_unica`; las funciones de resultados (`resolver`, `celdas`, `clases`, `listar_profesores`, `recuento_idiomas`) solo ven cuestionarios cerrados |
| 2. Banco de preguntas | Hecho: versiones de texto con histórico, versión 1 automática para toda pregunta nueva (también de la ETL), enlace con la pregunta anterior y tipo de cambio (`escala`, `sentido`, `fusion`) |
| 3. Editor | Hecho: lista por curso, duplicado de un curso entero y de un cuestionario, datos generales (con niveles e idiomas), bloques y preguntas con orden, textos en dos idiomas con contador, condiciones, banco con búsqueda y alta, vista previa |
| 4. Enlaces y publicación | Hecho (migración 28): un enlace por grupo de los niveles del cuestionario o uno único, con tope y retirada; publicar comprueba periodo, preguntas, inglés, enlaces y asignación docente; ampliar plazo; cierre manual y automático al pasar la fecha (con respuestas incompletas al cerrar) |
| 5. Formulario | Hecho: `#/r/<enlace>` sin sesión, un bloque por pantalla, dos idiomas, clasificación (etapas, docente, antigüedad, tramo), asignaturas del grupo con el docente elegido de la lista si hay varios, departamento en las reuniones, preguntas de uso, borrador según el aparato (§6.5), «Enviar ahora lo que llevo» y «Empezar de nuevo» |
| 6. Envío | Hecho: Edge Function `enviar-respuesta` y `recibir_respuesta` (solo la clave de servicio): campo trampa, reto firmado con prueba de trabajo, reto de un solo uso, tiempo mínimo medido en el servidor, límite por enlace y minuto, tope; todo o nada |
| 7. Seguimiento | Hecho: recuento exacto por enlace y total por día del cuestionario, sin resultados; administración y dirección todo, coordinación las del alumnado de su etapa; tarjeta «Encuestas abiertas» en Inicio |
| 8. Punta a punta | Hecho en tests (`14_fase2_publicacion.sql`) y con `supabase/scripts/probar_formulario_local.py` (formulario sin sesión, reto resuelto como en el navegador, envío por la función, reto repetido rechazado) |
| 9. Revisión | Pendiente: revisión en pantalla (móvil, iPad y escritorio), manual de la administración |

Hecho también (26/10/2026):
- **Identificador aleatorio** en las respuestas y sus valoraciones (migración 24, común con la Fase 1). Al cerrar cada encuesta, sus respuestas se reescriben en orden aleatorio en una sola transacción, para que ni el orden físico de las filas ni la transacción que escribió cada una conserven el orden de llegada.
- **Sin fecha ni hora junto a la respuesta.** El tiempo mínimo se calcula en el momento del envío con la hora del reto (emitido al abrir el formulario) y no se guarda. Los retos usados guardan solo una huella y una caducidad redondeada al día; el recuento por día es del cuestionario entero, nunca por grupo; los contadores de ráfagas por minuto se borran a los cinco minutos.
- **Hoja de códigos QR** (§5.3): una tarjeta por grupo para imprimir y recortar, o un grupo cada vez a pantalla completa para proyectar; el código se genera en el navegador (`qrcode-generator` 1.4.4), sin peticiones externas.

- **Rechazos que se pueden reintentar** (decisión del 26/10/2026): demasiado rápido, muchos envíos a la vez, reto caducado, sin conexión o error del servidor. El servidor los marca con el código P0429 (la función responde 429) y, como todo el envío es una transacción, el rechazo no gasta el reto ni cuenta en los límites. El formulario conserva las respuestas en pantalla y muestra «Espera unos segundos y vuelve a pulsar Enviar»; si el reto ha caducado, pide uno nuevo. Los rechazos definitivos (enlace no válido, encuesta cerrada, tope alcanzado, datos no válidos) muestran su motivo.

- **Nueva encuesta** (migración 29): desde cero (nombre, curso, colectivo, etapa y niveles si es del alumnado, idiomas), duplicando una existente de cualquier curso o desde una plantilla de 2025/26. El curso de destino se crea si no existe.

Pendiente:
- **Aparatos compartidos** (decisión 13): lo que confirme sistemas.
- Revisión en pantalla y manual de la administración.

En local ya están duplicados los 8 cuestionarios de 2025/26 en 2026/27, como borradores. Los cambios de la propuesta de cuestionarios esperan a la decisión del Colegio.

Migraciones de la Fase 2: 26 a 28 (van detrás de las 24 y 25 de la rama `fase1-coordinacion`). Tests: 420 pgTAP (60 en `13_fase2_editor.sql` y 59 en `14_fase2_publicacion.sql`) y 33 del frontend.

Para probar en local: `bash supabase/scripts/preparar_local.sh` y después `python3 supabase/scripts/preparar_prueba_fase2.py` (copia en 2026/27 los grupos y la asignación de 2025/26, solo en local, y deja los borradores abiertos).

---

## 11. Decisiones para Rodrigo

**26/10/2026:** Rodrigo acepta las recomendaciones de la 1 a la 12, con el ajuste de los dispositivos compartidos en la 2 (duplicados) y la 5 (guardado parcial). Queda pendiente la 13.

1. **Herramienta para 2026/27.** Opciones: la plataforma propia (esta Fase 2) o seguir un año más con Encuesta Fácil y la ETL. Recomendación: plataforma propia si la Fase 2 está revisada antes de la fecha de apertura; si no, Encuesta Fácil con la ETL actual, que ya funciona.
2. **Medidas contra duplicados.** Opciones: A a E de §5.4. Recomendación: B + D + E, con A al cerrar.
3. **Códigos en papel para el alumnado.** Opciones: sí (garantía fuerte, logística en cada clase) o no. Recomendación: no, salvo que el Colegio lo pida.
4. **Enlace de familias.** Opciones: un único enlace o uno por etapa. Recomendación: uno único con la pregunta de etapas, porque las familias con hijos en varias etapas contestan una sola vez.
5. **Guardado parcial.** Opciones: sin guardado, borrador en el navegador o envío por bloques. Recomendación: borrador en el navegador con envío único.
6. **Recuento del seguimiento.** Opciones: exacto por grupo o «menos de 5» por debajo de 5. Recomendación: exacto, porque no revela respuestas y ayuda a animar la participación.
7. **Respuestas abiertas.** Opciones: ninguna o alguna con revisión manual. Recomendación: ninguna.
8. **Quién ve el seguimiento.** Opciones: solo administración; administración y dirección; también la coordinación de su etapa. Recomendación: las tres, cada una con su ámbito.
9. **Inglés obligatorio.** Opciones: publicar siempre en los dos idiomas o permitir solo español. Recomendación: los dos idiomas en familias y personal; en el alumnado, según el programa de cada etapa.
10. **Cierre automático.** Opciones: cierre a la hora fijada o cierre solo manual. Recomendación: automático a la hora fijada, con posibilidad de ampliar antes.
11. **Docentes en la matriz.** Opciones: preguntar siempre el docente o solo cuando la asignatura tiene varios en el grupo. Recomendación: solo cuando hay varios.
12. **Preguntas de uso.** Opciones: pregunta previa de uso que no se guarda o pregunta de uso que sí se guarda como dato de clasificación. Recomendación: no guardarla, para no crear dimensiones nuevas.
13. **Dispositivos compartidos (alumnado).** Opciones: aparato personal o compartido por colectivo (§6.5). Propuesta: alumnado como compartido, familias y personal como personal. **Pendiente de confirmar con sistemas** cómo accede el alumnado.

## 12. Resultados de otras encuestas (aprobada el 26/10/2026 y construida: migración 30)

### 12.1 Qué pasa hoy con una encuesta que no es una de las 8
Las vistas de la Fase 1 están hechas para los cuestionarios de satisfacción de 2025/26:
- **Familias y personal** juntan todos los cuestionarios cerrados del colectivo en el curso: el servidor no admite filtrar por cuestionario. Una segunda encuesta de familias (por ejemplo, de comedor) se mezclaría con la de satisfacción y contaría dos veces a quien contestara las dos.
- **Alumnado** sí separa por cuestionario, y una encuesta nueva aparecería en su selector. Pero la vista pide bloques concretos (satisfacción general, profesorado, recomendación); si no existen, hoy salen como «menos de 5», lo que confunde.
- Una autoevaluación del IB aparte (alumnado de Y12, escala de 1 a 3) aparecería en Alumnado con los indicadores vacíos y sin poder ver sus preguntas.

### 12.2 Propuesta
1. **Tipo de encuesta.** Nueva marca `cuestionario.tipo`: `satisfaccion` (las de las vistas de la Fase 1: las 8 actuales y sus duplicados) u `otra` (todas las demás). El editor la pide al crear desde cero (por defecto `otra`); duplicar y plantilla la heredan.
2. **Servidor.** Las vistas de la Fase 1 solo cuentan las de tipo `satisfaccion`. Se admite el filtro por cuestionario en los tres colectivos, para que una encuesta de tipo `otra` se consulte sola. Mismo motor: mínimo de 5, supresión complementaria y permisos.
3. **Vista genérica «Otras encuestas»** (entrada en el menú cuando haya alguna cerrada):
   - Selector de curso y encuesta.
   - Por bloque: media, personas y valoraciones.
   - Por pregunta: distribución, media y NS/NC, con las etiquetas de su escala (escalas distintas de 1 a 6, como la de 1 a 3 del IB, con sus propias etiquetas).
   - Recomendación con su reparto y «elige hasta 3» con sus porcentajes.
   - Filtros de uno en uno, según el colectivo: grupo y etapa en el alumnado, etapa en familias, docente o antigüedad en personal.
   - Celdas ocultas con «menos de 5» u «oculto» y su mensaje, como en la Fase 1.
   - Exportación CSV y PDF con el modelo de la Fase 1 (cabecera, filtros, fecha, franja de validación) y registro de actividad.
4. **Etiquetas de escala** en la pregunta (`pregunta.etiquetas`, en español e inglés), que el editor pide para escalas que no sean de 1 a 6. Las usan el formulario, la vista y los PDF.
5. **Permisos.** Administración y dirección ven todas. La coordinación, las del alumnado y las familias de su etapa, como en la Fase 1. Personal, nunca la coordinación.

### 12.3 Plan y tests
| Paso | Contenido | Tests |
|---|---|---|
| 1 | `cuestionario.tipo`, filtro por cuestionario en los tres colectivos, vistas de la Fase 1 solo con `satisfaccion` | Las 8 actuales dan exactamente lo mismo que hoy (validación de 2025/26); una encuesta `otra` no cambia ningún resultado de la Fase 1; mínimo de 5 y complementaria con el filtro por cuestionario |
| 2 | `pregunta.etiquetas` y su edición | Etiquetas obligatorias en escalas que no sean de 1 a 6 |
| 3 | Vista genérica y exportación | Frontend: filtros de uno en uno, celdas ocultas, CSV; pgTAP: permisos de la coordinación |

### 12.4 Decisiones (26/10/2026)
1. Entrada del menú «Otras encuestas», visible solo si la cuenta puede ver alguna.
2. La coordinación ve las del alumnado y las familias de su etapa (familias, solo con las de su etapa), nunca las de personal.
3. El panel de Inicio compara solo las encuestas de satisfacción.
4. **Una sola encuesta de satisfacción publicada por colectivo y curso; en el alumnado, por conjunto de niveles.** En el alumnado solo se impide otra de satisfacción con exactamente los mismos niveles de la misma etapa (sin niveles equivale a toda la etapa); conjuntos que se solapan sin ser iguales sí se pueden publicar. El editor explica por qué cuando no se permite. Al duplicar una de satisfacción se elige si la copia es de satisfacción u «otra».
5. **Informes por profesor/a y por responsable solo de las encuestas de satisfacción.** En una encuesta «otra», las preguntas por asignatura se ven agregadas: el servidor rechaza repartirlas o filtrarlas por asignatura y por docente.

### 12.5 Construido
- `cuestionario.tipo`, filtro por cuestionario en los tres colectivos, «otra» sin asignatura ni docente, regla de una de satisfacción por colectivo y curso (`privado.conflicto_satisfaccion`), `pregunta.etiquetas` con escalas de 1 a 2 hasta 1 a 10, y opción única en el cálculo de selecciones.
- Vista «Otras encuestas»: selector de encuesta, filtros de uno en uno, media por bloque, cada pregunta con su reparto según su escala y sus etiquetas, recomendación, selecciones, mensajes de partes ocultas y exportación CSV y PDF.
- Editor: tipo de encuesta en los datos y en la lista, pregunta del tipo al duplicar una de satisfacción, escalas de 1 a N con etiquetas.
- Comprobado: la validación de 2025/26 es idéntica; 459 tests pgTAP (25 en `15_fase2_otras.sql`) y 45 del frontend.

**Alumnado de PAI (decidido el 26/10/2026, opción 2):** en 2025/26 había tres encuestas de satisfacción que se solapan (asignaturas de Y6 a Y9, competencias de Y6 a Y10 y asignaturas de Y10). La regla del alumnado se aplica solo a conjuntos de niveles iguales (migración 31), así que las tres se pueden volver a publicar. Corrección (27/10/2026): no se solapan para ningún alumno, porque cada grupo contesta una sola (los grupos del programa de competencias, «.Comp» en Alexia, la de competencias; el resto, la de asignaturas). La propuesta recomienda mantener una por programa, con las mismas preguntas comunes y de profesorado.

## 13. Asignación docente (aprobada el 27/10/2026 y construida: migración 32)

Pantalla por curso en Encuestas (botón «Asignación docente 2026/27», `#/asignacion/2026-27`), solo administración.

- **Entrada:** la plantilla del curso (se descarga rellena con lo que hay, con listas de grupos, asignaturas y departamentos, y hoja «Alumnado») o el listado de Alexia (hojas «Detalle docente», «Docentes» y «Tutores»). El Excel se lee en el navegador; el fichero no se sube ni se guarda. El formato de Alexia se validará con el libro de 2026/27 (pendiente de que el Colegio confirme si es la exportación tal cual).
- **Correspondencia de Alexia:** materia de Alexia a pregunta de cada encuesta, por código de cuestionario (`correspondencia_materia`, copiada de 2025/26). Cada materia va a las preguntas de **todas** las encuestas del alumnado del grupo. Las materias nuevas se deciden en la vista previa («va a la pregunta…» o «no se pregunta») y la elección se guarda.
- **Vista previa (no escribe nada):** docentes nuevos, que dejan de tener clases o cambian (nombre, departamento, situación), docentes sin departamento (se eligen ahí), grupos y asignaturas sin docente, codocencias, materias, grupos en los que cambia el alumnado, y errores fila a fila. Los errores, las materias sin decidir y los docentes sin departamento bloquean «Aplicar»; codocencias y materias «no se pregunta» solo informan.
- **Aplicar:** sustituye toda la asignación del curso en una operación y queda en el registro (formato y recuentos; no el nombre del fichero). Con alguna encuesta del curso publicada o cerrada, la web no aplica: solo Niage con `etl/cargar_asignaciones.py --aplicar --motivo "…"`, que usa la misma comprobación del servidor y deja el motivo en el registro.
- **Departamento por curso** (`docente_curso`): los informes de 2025/26 siguen leyendo el de la ficha de la persona, que solo se actualiza cuando apunta al mismo curso. Pendiente: que los informes de 2026/27 lean el departamento por curso.
- **Alumnado por grupo** (`grupo.alumnos`): tope de cada enlace = alumnos más un 10 %, mínimo 2. Se editan en la misma pantalla o llegan con el fichero; al cambiar, se recalculan los topes de los enlaces de encuestas en borrador, y los enlaces nuevos nacen con su tope. La vista previa avisa de grupos con 0 alumnos o con menos de la mitad que antes.
- **Prueba con el listado real de 2025/26 (27/10/2026):** la vía nueva carga la misma asignación que la antigua (799 filas, misma huella). Al subir el listado de Alexia salen 1.114: 315 más, porque la pantalla lleva cada materia a todas las encuestas del **nivel** del grupo, y en PAI cada grupo contesta una sola (competencias los grupos «.Comp»). Impacto en 2025/26: ninguno (las 315 caen en clases sin valoraciones; informe en `datos_locales/informes/impacto_correspondencia_2526.*`).
- **Departamento por curso en los informes** (migración 33): la lista de profesores, la media de alumnos por departamento y la situación del informe del profesor/a leen el departamento y la situación del curso (`docente_curso`, con la ficha como respaldo cuando es del mismo curso). En 2025/26 dan lo mismo (comprobado con los 97 profesores).
- **Grupos concretos:** ver §14 (migración 34). Con las encuestas de PAI dirigidas por grupos, el listado de Alexia de 2025/26 da exactamente la asignación de 2025/26.

## 14. Grupos en las encuestas del alumnado y grupos del curso (aprobada el 27/10/2026 y construida: migración 34)

- **Elección:** cada encuesta del alumnado elige niveles y, en Contenido, «Todos los grupos de estos niveles» (por defecto) o «Solo algunos grupos». La lista se guarda por nombre (`cuestionario.grupos`), así que se puede proponer antes de que los grupos existan; un grupo de la lista que no existe en el curso bloquea la publicación. Solo se cambia en borrador.
- **Lo que sigue a la elección** (`privado.en_cuestionario`): un enlace por grupo elegido (al quitar un grupo se retira su enlace, que en borrador no tiene respuestas) y la asignación docente (cada materia va solo a las preguntas de las encuestas en las que entra el grupo; también «no se pregunta», grupos sin profesor y topes). Resultados e informes, sin cambios.
- **Al duplicar:** la copia propone los grupos que contestaron la original si no fueron todos los de sus niveles (en 2025/26, cada programa de PAI); si contestaron todos, «todos». Solo se mira qué grupos contestaron. Los grupos propuestos quedan **sin confirmar** y bloquean la publicación hasta pulsar «Confirmar grupos» (guardar otra lista también los confirma). Queda en el registro.
- **Avisos que no bloquean:** un grupo en dos encuestas de satisfacción del alumnado o en ninguna (solo grupos de niveles que alguna encuesta incluye). Se ven en lo que falta para publicar y en Publicación, en una línea por curso en la lista de encuestas (solo cursos con encuestas del alumnado en borrador) y en «Grupos del curso» de Asignación docente.
- **Solape:** bloquea solo una segunda encuesta de satisfacción con exactamente los mismos grupos; si ninguna de las dos tiene lista, como antes (mismos niveles).
- **Grupos del curso:** los que no existen y son de un nivel con encuesta del alumnado salen como «Grupos nuevos» en la vista previa de la asignación (plantilla o Alexia) y se crean al pulsar «Aplicar», nunca antes; queda en el registro. En la plantilla, un grupo que no se puede crear es un error; en Alexia esas filas se ignoran. A mano, en «Grupos del curso»: crear (nivel y letra, con alumnado opcional) y retirar (se van su asignación y sus enlaces, y sale de las listas de grupos de las encuestas). Un grupo con respuestas nunca se retira, y con encuestas del curso publicadas o cerradas los grupos no se cambian.
- **Prueba con 2025/26 (27/10/2026):** 2026/27 sin grupos (`preparar_prueba_fase2.py --sin-grupos`); al subir el listado de Alexia de 2025/26 salen 35 grupos nuevos y 799 asignaciones de 97 profesores, idénticas fila a fila a las de 2025/26. Las tres encuestas de PAI, con los grupos propuestos y confirmados, dan 8, 8 y 3 enlaces, sin avisos. Capturas en `datos_locales/capturas_grupos/`.
- Asignaturas, departamentos y responsables de un curso nuevo: §15 (migración 35).

## 15. Curso nuevo: asignaturas, departamentos y responsables (aprobada el 27/10/2026 y construida: migración 35)

- **Al duplicar a otro curso** (`privado.duplicar`): se copian las asignaturas que usa cada encuesta (respuestas, correspondencia de Alexia de su código, lista de la matriz y asignación de sus grupos), con la del curso anterior de la que vienen (`asignatura_origen`, para comparar entre cursos aunque cambie el nombre). Si el curso aún no los tiene, también los departamentos (con su correspondencia con la encuesta de personal) y los responsables (jefaturas de departamento y Equipo de Individuación). Duplicar 2025/26 da 62 asignaturas, 13 departamentos y 13 responsables.
- **Materia nueva de Alexia** en la vista previa: a una asignatura existente, a «Asignatura nueva…» (nombre propuesto sin el sufijo de nivel; se crea al aplicar, nunca antes; si ya hay una igual, se usa esa) o a «no se pregunta». La elección se guarda en la correspondencia. En la plantilla, una asignatura que no existe sigue siendo un error.
- **Asignaturas del curso** (Asignación docente): crear, renombrar (si el nombre ya es otra asignatura, se unen: asignaciones, origen y correspondencias) y borrar (se van sus asignaciones; sus materias de Alexia vuelven a «sin decidir»). Con respuestas no se renombran ni se borran. Los nombres compuestos de 2025/26 se copian tal cual; la propuesta de nombres para el Colegio está en `datos_locales/fase2/` (hoja «Nombres de asignaturas»).
- **Departamentos del curso:** crear (oficial o no) y retirar; no se retira uno con respuestas, docentes o jefatura.
- **Responsables del curso** (`#/responsables/2026-27`): un responsable por departamento oficial y por tramo del Equipo de Individuación; elegir entre los profesores del curso y quien ya tenga cargo, u otra persona (se crea con su nombre). «Revisar los cambios» muestra qué cambia, quién es nuevo y qué queda sin responsable; «Aplicar» sustituye los del curso y queda en el registro.
- Todo solo con administración y bloqueado con encuestas del curso publicadas o cerradas.
- **Simulacro de campaña completo en local (27/10/2026):** informe en `datos_locales/informes/simulacro_campana_2026-27.md` y capturas en `datos_locales/capturas_simulacro/`. Lo más importante: las vistas y los informes tienen el curso fijo en 2025/26 (`src/data/cliente.ts`).

## 16. Selector de curso en vistas e informes (aprobado el 27/10/2026 y construido: migración 37)

- **Cursos que aparecen:** `public.cursos_con_resultados()` devuelve los cursos con alguna encuesta de satisfacción cerrada que ve el perfil (la coordinación, las del alumnado de su etapa y la de familias), con cuántas están cerradas y cuántas siguen abiertas. Antes cierra las que tienen el plazo vencido.
- **Curso por defecto:** el de la dirección (`#/alumnos?curso=2026-27`), si no el último elegido en ese navegador y si no el último curso con alguna encuesta cerrada (`elegirCurso`, `src/navegacion.ts`).
- **Dónde:** en la cabecera de Inicio, Alumnado, Familias, Personal e Informes por persona («Encuestas de satisfacción · 2026/27»), como desplegable si hay más de un curso. Los enlaces del menú llevan el curso. La lista se vuelve a pedir al entrar en las vistas de resultados desde otra sección (por ejemplo, después de cerrar una encuesta en Encuestas).
- **Curso a medio cerrar:** aviso «Faltan por cerrar N encuestas de este curso; sus resultados aparecerán al cerrarlas». Inicio solo pide los colectivos con encuestas cerradas.
- **Textos con el año:** pie, títulos, PDF, CSV y nombres de archivo (`Encuestas_2627_…`, `Informe_2627_…`) toman el curso elegido. La nota de quién contestó el bloque «Superiores» solo sale en 2025/26.
- **Al cerrar:** «Sus resultados ya se ven en la plataforma, en el curso 2026/27» (en «Otras encuestas», si no es de satisfacción).
- Fuera de alcance: la comparación entre cursos (Fase 3). Tests: `supabase/tests/21_fase2_selector_curso.sql` y `src/navegacion.test.ts`.

## 17. Página «Campaña» por curso (aprobada el 27/10/2026 con ajustes y construida: migración 38)

En `#/campana/2026-27`, con el botón «Campaña» de cada curso en Encuestas y el enlace «Ver la participación de toda la campaña» en las encuestas abiertas de Inicio. Al duplicar un curso, Encuestas lleva a esta página.

- **Participación** (`campana_participacion`): la ven administración y dirección; la coordinación, solo las encuestas del alumnado de su etapa. Todo en lectura y solo recuentos: totales por colectivo, por encuesta, por grupo (respuestas, alumnado y porcentaje, de menor a mayor participación, sin umbral) y por día de toda la campaña (nunca por grupo). Los grupos con menos de 5 respuestas van marcados, con el aviso de que sus resultados saldrán ocultos si no llegan.
- **Preparación** (`admin_campana`, solo administración): lo copiado del curso anterior y los siguientes pasos (mientras no hay nada publicado); pasos del curso (asignación, responsables, alumnado de los grupos y encuestas); avisos (grupos de una encuesta de satisfacción cuyo alumnado no llega a 5, grupos en dos encuestas o en ninguna, grupos sin enlace en su encuesta, periodos distintos); y una fila por encuesta con grupos, periodo, enlaces, lo que le falta para publicarse (cada cosa enlazada a su pestaña), estado y respuestas.
- **Acciones en bloque** (solo administración), sobre las encuestas marcadas y con confirmación que dice a cuáles afecta y a cuáles no, y por qué: mismo periodo (solo borradores, todas o ninguna), generar enlaces (los de los borradores) y publicar las que estén listas (las demás, con su motivo). Llaman a las mismas funciones que el editor y dejan una entrada del registro por encuesta. Cerrar no se hace en bloque.
- Las materias de Alexia sin decidir no se guardan (solo existen en la vista previa), así que no salen como aviso: la asignación no se aplica mientras queden.
- Tests: `supabase/tests/22_fase2_campana.sql` y `src/periodos.test.ts`.
- **Enlace fijo para Dirección (28/10/2026, migración 41):** Inicio enlaza a «Participación de la campaña» del curso elegido también después del cierre, en solo lectura, cuando su campaña se hizo en la plataforma (tiene enlaces de respuesta; 2025/26 vino de Encuesta Fácil y no lo lleva). La página tiene «← Inicio» para quien no es administración.
- **Guía:** el primer paso recuerda sacar el listado de Alexia al empezar el curso, no antes (uno de final de curso trae grupos con muy poco alumnado o sin él); lo repiten el paso «Asignación docente» y el aviso de grupos con poco alumnado.
- **Segundo simulacro de campaña (27/10/2026):** informe en `datos_locales/informes/simulacro_campana_2026-27_v2.md` y capturas en `datos_locales/capturas_campana/`.


## 18. Mismas etiquetas para todo el bloque (aprobada el 27/10/2026 y construida: migración 40)

- En el editor (pestaña Contenido), cada bloque con preguntas de escala distinta de 1 a 6 tiene «Mismas etiquetas para todo el bloque (N preguntas de 1 a 3)»: una etiqueta por línea, el inglés detrás de «|», y «Poner a las N preguntas». Se abre solo si alguna aún no tiene etiquetas.
- `admin_bloque_etiquetas`: solo administración y solo en borradores; las pone a las preguntas de escala del bloque con ese número de valores y escala distinta de 1 a 6 (las de 1 a 6 usan las de acuerdo). Como las etiquetas son de presentación, no crean versión nueva de la pregunta. Una entrada del registro con el bloque y cuántas preguntas.
- Resuelve el paso pesado del simulacro: las 30 preguntas de la autoevaluación del IB de Y12, en una sola acción.
- Tests: `supabase/tests/24_fase2_etiquetas_bloque.sql`.
- Para probar o enseñar una campaña en local: `python3 supabase/scripts/simular_respuestas_local.py [--rapido]` (respuestas inventadas por el camino del navegador; con `--rapido`, en segundos).

## 19. Avisos por correo a administración (decisión del 21/12/2026; migración 73)

- **Qué avisa:** accesos activos sin entrar en más de 90 días, informes que no se han podido enviar (uno por envío), el límite
  de intentos en los enlaces de informe y las claves de la lista a 30 días, a 7 y al caducar. El fallo de SharePoint se
  añadirá con la escritura en SharePoint.
- **Cómo:** un resumen diario a las cuentas de administración activas (Edge Function `avisos-administracion`, programada con
  pg_cron). Cada aviso llega una sola vez; si el correo falla, se reintenta al día siguiente, hasta 5 veces. Cada envío y cada
  fallo quedan en el registro.
- **Lista de claves:** en Accesos › Avisos, solo el nombre, para qué sirve y la fecha de caducidad. Nunca el valor.
- **Datos personales:** el correo lleva el nombre y el correo de las cuentas sin uso, solo a administración. Ninguna respuesta.

## 20. Textos editables (orden del 21/12/2026; migración 74)

- **Por encuesta:** bienvenida (opcional, primer paso), aviso de privacidad (si no tiene, el común) y texto de difusión de
  los enlaces de familias y personal ({enlace} se cambia por cada dirección; el alumnado usa la hoja de QR). En español y,
  si la encuesta va en inglés, en inglés: publicar lo exige para los textos propios. Se cambian en borrador y publicada; no
  cerrada. Duplicar los copia. Cada cambio, en el registro.
- **Comunes:** el aviso de privacidad por defecto y, del correo de informes, un párrafo adicional y la firma. El resto del
  correo no se puede cambiar: el enlace personal, su caducidad, no reenviarlo y entrar con la cuenta de Microsoft.
- **Aviso de privacidad:** el texto inicial es un borrador que describe lo que hace la plataforma. **Pendiente de revisión
  por el Colegio** (y su delegado de protección de datos, si lo tiene) antes de publicar ninguna encuesta.
- Límites: 1500 caracteres (bienvenida, difusión, párrafo), 4000 (aviso), 300 (firma).

## 21. Borrado automático por plazos (decisión del inventario: configurable, por defecto respuestas 5 cursos y descargas 2 años; migración 75)

- **Respuestas:** se conservan N cursos escolares desde el suyo (con 5, las de 2025/26 hasta el 31 de agosto de 2030). Al
  vencer, aviso por correo a administración; 30 días después se borran las respuestas del curso (también las abiertas) y los
  enlaces y envíos de informes, que llevan correos. Queda la estructura (encuestas, preguntas, grupos, profesorado) y los
  archivos ya descargados. Si en esos 30 días se amplía el plazo, no se borra nada; si vuelve a vencer, otros 30 días de aviso.
- **Registro de descargas:** cada entrada se borra a los N años. Es la única vía de borrado que permite su disparador.
- **Configuración:** Accesos › Avisos › Plazos de conservación, de 1 a 10 en los dos casos, solo administración, en el
  registro. Cambiar el plazo de las respuestas obliga a revisar el aviso de privacidad (dice «cinco cursos»).
- **Ejecución:** pg_cron, cada día a las 05:30 UTC, antes del correo de avisos. Cada borrado queda en el registro con sus cifras.

