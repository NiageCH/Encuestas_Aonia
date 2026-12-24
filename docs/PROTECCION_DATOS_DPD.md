# Para el delegado de protección de datos del Colegio

Textos y plazos de la plataforma de encuestas de satisfacción para revisarlos junto con el encargo de tratamiento.
Borrador de Niage del 23/12/2026. **No se ha enviado al Colegio**; lo enviará Rodrigo cuando lo decida.

Todo lo que sigue se puede cambiar sin programar:
- los textos, desde la plataforma (Encuestas › Textos comunes y, en cada encuesta, «Textos del formulario»);
- los plazos, desde Accesos › Avisos.

Lo que el delegado decida se pone ahí, y la decisión se anota en el encargo de tratamiento.

## 1. Contexto en pocas líneas

- **Qué es:** la plataforma recoge y muestra las encuestas anuales de satisfacción de alumnado, familias y personal. Responsable del tratamiento: el Colegio. Niage es encargado, por Aonia.
- **Qué no se guarda:** nombre, correo, dirección IP, fecha de la respuesta ni sexo de quien responde. Los enlaces de las encuestas son comunes, sin un enlace por persona.
- **Respuestas libres:**
  - solo las leen Dirección y administración, y solo con la encuesta cerrada;
  - cada texto se guarda suelto, sin enlace con el resto de las respuestas de esa persona;
  - cada consulta y descarga queda en el registro;
  - el formulario pide no escribir nombres.
- **Resultados:**
  - Coordinación y el informe de cada docente: nunca un grupo de menos de 5 respuestas, con supresión complementaria.
  - Dirección y administración: también los de menos de 5, con la marca «menos de 5».
- **Datos del personal que usa la plataforma:** nombre, correo, rol y etapa de cada cuenta, y el registro de actividad (qué consulta, cambia o descarga cada cuenta). El informe de cada docente se envía por correo con un enlace personal que se abre con su cuenta.
- **Dónde está:**
  - base de datos y funciones en Supabase (Irlanda, UE);
  - web en Clever Cloud (París);
  - correo de cuentas por Brevo, hasta que el Colegio ponga su propio servicio o Microsoft 365.
  - Con el traspaso, el Colegio aloja la plataforma (`docs/TRASPASO.md`).

## 2. Aviso de privacidad

Sale al principio de cada encuesta, antes de la primera pregunta, en el idioma de la encuesta. Hay un aviso común. Cada encuesta puede llevar el suyo; si se deja vacío, usa el común. Máximo 4.000 caracteres.

**Español (borrador actual):**

> Responsable: Colegio Internacional de Sevilla, San Francisco de Paula. Finalidad: conocer la opinión de la comunidad educativa para mejorar el Colegio. La encuesta es anónima: no se pide tu nombre, tu correo ni ningún dato que te identifique, y no se guardan la dirección IP ni la fecha de tu respuesta. Los resultados se consultan siempre agrupados. Las respuestas libres solo las leen Dirección y administración, separadas del resto de tus respuestas; si escribes en ellas algún dato personal, se trata con la misma confidencialidad. Las respuestas se conservan cinco cursos escolares y después se borran. Para cualquier consulta sobre protección de datos, dirígete al Colegio.

**Inglés (borrador actual):**

> Controller: Colegio Internacional de Sevilla, San Francisco de Paula. Purpose: to learn the views of the school community in order to improve the School. The survey is anonymous: we do not ask for your name, your email or anything that identifies you, and neither your IP address nor the date of your answer is stored. Results are always viewed in aggregate. Free-text answers are read only by the School's Management and administration, separately from the rest of your answers; if you write any personal data in them, it is treated with the same confidentiality. Answers are kept for five school years and then deleted. For any data protection query, please contact the School.

**Puntos para el delegado:**
1. **Base jurídica:** el borrador no la cita. ¿Interés legítimo, misión educativa u otra?
2. **Contacto:** ¿el correo del delegado o del Colegio en lugar de «dirígete al Colegio»? ¿Enlace a la política de privacidad del Colegio?
3. **Derechos:** al ser anónima, no se puede localizar una respuesta para acceder a ella o borrarla. ¿Basta con decirlo así, o se añade una frase?
4. **Alumnado menor de 14 años** (PEP y PAI hasta Y8): ¿hace falta otro texto, más sencillo, o información a las familias?
5. **«Separadas del resto de tus respuestas»:** es exacto. El texto libre no se puede unir con las valoraciones de la misma persona.
6. **Encargados y lugar del tratamiento** (UE): el borrador no los nombra. ¿Se añaden aquí o basta con la política del Colegio?

## 3. Plazos de conservación

Configurables por administración, de 1 a 10. Cada cambio queda en el registro.

**Propuesta de Niage:** 10 cursos escolares para las respuestas y 2 años para el registro de descargas. **El borrado automático no está programado** y no se programa hasta que el delegado confirme los plazos por escrito.

| Qué | Plazo propuesto | Qué pasa al vencer |
|---|---|---|
| **Respuestas de un curso** (valoraciones y respuestas libres) | **10 cursos escolares** desde el suyo. 2025/26 se conserva hasta 2034/35 y vence el 1 de septiembre de 2035 | Administración recibe un correo y un aviso en la plataforma. **30 días después** se borran sus respuestas, las libres, los enlaces personales de los informes y el registro de envíos (llevan correos). Si en esos 30 días se amplía el plazo, no se borra nada |
| **Registro de descargas** (quién descargó qué y cuándo) | **2 años** | Se borran las entradas de más de 2 años. Es la única forma de borrarlas: el registro no se puede modificar a mano |

- **Qué queda al vencer:** la estructura del curso (encuestas, preguntas, grupos, profesorado asignado) y lo que cada persona descargó en su momento: informes PDF y CSV ya en su equipo.
- **Cuándo se ejecuta:** cada día a las 05:30 (hora UTC), automáticamente, una vez programado.

### Por qué 10 cursos

- **Para qué sirve conservar:** la plataforma muestra la evolución de cada indicador curso a curso (pantalla «Evolución»). Está previsto cargar los cursos anteriores desde 2018/19, el primero con el cuestionario actual, porque es lo que da sentido a esa comparación. El Colegio tiene ficheros desde 2011/12; los anteriores a 2018/19 no se cargan.
- **Por qué no menos:** la evolución se calcula con las respuestas guardadas. Un curso borrado desaparece de la serie: no queda un resultado agregado aparte.
- **Riesgo para las personas:** las respuestas no llevan nombre, correo, dirección IP, fecha ni sexo. El texto libre solo lo leen Dirección y administración y no se puede unir con las valoraciones de la misma persona. Los cursos anteriores se cargan sin respuestas libres, sin sexo y sin los nombres de docentes que escribía el alumnado. Diez cursos no añaden datos que identifiquen a nadie; solo alargan la serie.
- **Es una ventana que avanza:** con 10, cada septiembre vence el curso más antiguo de los guardados. 2018/19 vencería el 1 de septiembre de 2028 y se borraría 30 días después; 2019/20, en 2029; y así sucesivamente. La serie cubre siempre los últimos 10 cursos.
- **10 es el máximo que admite la plataforma.**

### Qué borraría el sistema con 5 cursos

Con 5, un curso vence cuando han pasado 5 cursos desde el suyo. Hoy, con 2026/27 en marcha, y con el histórico cargado desde 2018/19:

| Curso | Con 5 cursos | Con 10 cursos |
|---|---|---|
| 2018/19, 2019/20, 2020/21 y 2021/22 | **Vencidos ya: se borrarían 30 días después de programar el borrado** | Septiembre de 2028, 2029, 2030 y 2031 |
| 2022/23 | Septiembre de 2027 | Septiembre de 2032 |
| 2023/24 | Septiembre de 2028 | Septiembre de 2033 |
| 2024/25 | (no hay encuesta) | (no hay encuesta) |
| 2025/26 | Septiembre de 2030 | Septiembre de 2035 |

Con 5, cuatro de los seis cursos anteriores, la mayor parte de sus respuestas, se borrarían al mes de programar el borrado. Dentro de un año, la evolución tendría dos cursos anteriores y, desde 2028, solo uno. Cargarlos no tendría sentido.

**Puntos para el delegado:**
1. ¿10 cursos para las respuestas y 2 años para las descargas? El aviso de privacidad dice hoy «cinco cursos escolares». Si se aprueba 10, pasa a «diez cursos escolares», en español y en inglés (Encuestas › Textos comunes).
2. **Resto del registro de actividad** (entradas, cambios de permisos, envíos, consultas de respuestas libres): hoy no tiene plazo. ¿Cuánto?
3. **Cuentas de usuario:** se desactivan cuando alguien deja el Colegio, pero no se borran solas. ¿Plazo para borrar las desactivadas?
4. **Cursos anteriores (2018/19 a 2023/24):** ¿se pueden cargar para la evolución con el plazo aprobado? Con 10 caben todos; con 5 se borrarían casi todos al mes.

**Lo que los cursos anteriores no traen completo** (para saber qué cubre la serie): Niage los ha preparado y comprobado en sus
equipos, y no se suben a la plataforma hasta que se firme el encargo y se fije el plazo.
- **Familias de 2018/19:** quedan fuera 11 de los 26 ítems principales. El fichero de ese año no conserva su texto y no se
  puede saber con seguridad cómo estaban redactados; los otros 15, entre ellos la recomendación, y los servicios sí entran.
- **Personal de 2022/23:** falta la encuesta. Los ficheros que lo parecían son copias de los de 2021/22, y ese curso queda
  sin datos de personal salvo que el Colegio la encuentre.

## 4. Textos de difusión

Los usa administración para invitar a responder: el botón «Copiar texto» de cada enlace los copia con el enlace de la encuesta ya puesto. Cada encuesta puede tener el suyo (en español y en inglés); si se deja vacío, se usa el de abajo. La plataforma no envía estas invitaciones: las envía el Colegio por sus canales.

**Familias:**

> Estimadas familias:
>
> Como cada curso, el Colegio os invita a responder la encuesta de satisfacción. Es anónima y se responde en unos minutos:
> {enlace}
>
> Gracias por vuestra colaboración.

**Personal:**

> Hola:
>
> Ya está abierta la encuesta de satisfacción del personal. Es anónima y se responde en unos minutos:
> {enlace}
>
> Gracias por tu colaboración.

**Alumnado:** solo el enlace, porque se responde en clase con el profesorado. Para clase hay también una hoja de códigos QR.

**Puntos para el delegado:**
1. ¿Hace falta un enlace a la información de privacidad en la invitación, o basta con el aviso al principio de la encuesta?
2. **Alumnado:** ¿se informa antes a las familias de que el alumnado responde en clase? Hay un texto propuesto en el anexo.
3. Las versiones en inglés de familias y personal se escriben en cada encuesta; no hay un texto común en inglés. ¿Se prepara uno?

## Anexo: aviso a las familias sobre la encuesta del alumnado (propuesta)

> Estimadas familias:
>
> Durante las próximas semanas, el alumnado de Y2 a Y12 responderá en clase la encuesta de satisfacción del Colegio. Es anónima: no se pide el nombre ni ningún dato que identifique a quien responde. Los resultados se consultan siempre agrupados y sirven para mejorar el Colegio. Para cualquier consulta, podéis dirigiros al Colegio.

## Qué devuelve el delegado

Para cada punto: el texto o el plazo decidido. Niage lo pone en la plataforma (o lo pone administración) y lo anota en el encargo de tratamiento. Los puntos 1 y 4 del apartado 3 (plazo y cursos anteriores) hay que decidirlos antes de cargar los cursos anteriores y de programar el borrado.
