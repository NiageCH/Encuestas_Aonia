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

| Qué | Plazo propuesto | Qué pasa al vencer |
|---|---|---|
| **Respuestas de un curso** (valoraciones y respuestas libres) | **5 cursos escolares** desde el suyo. Con 5, 2025/26 se conserva hasta 2029/30 y vence el 1 de septiembre de 2030 | Administración recibe un correo y un aviso en la plataforma. **30 días después** se borran sus respuestas, las libres, los enlaces personales de los informes y el registro de envíos (llevan correos). Si en esos 30 días se amplía el plazo, no se borra nada |
| **Registro de descargas** (quién descargó qué y cuándo) | **2 años** | Se borran las entradas de más de 2 años. Es la única forma de borrarlas: el registro no se puede modificar a mano |

- **Qué queda al vencer:** la estructura del curso (encuestas, preguntas, grupos, profesorado asignado) y lo que cada persona descargó en su momento: informes PDF y CSV ya en su equipo.
- **Cuándo se ejecuta:** cada día a las 05:30 (hora UTC), automáticamente. Se programa al subir la versión, con el visto bueno de Rodrigo.

**Puntos para el delegado:**
1. ¿5 cursos para las respuestas y 2 años para las descargas? El aviso de privacidad dice «cinco cursos». Si cambia el plazo, hay que cambiar también el texto.
2. **Resto del registro de actividad** (entradas, cambios de permisos, envíos, consultas de respuestas libres): hoy no tiene plazo. ¿Cuánto?
3. **Cuentas de usuario:** se desactivan cuando alguien deja el Colegio, pero no se borran solas. ¿Plazo para borrar las desactivadas?
4. **Histórico 2011/12 a 2023/24.** El Colegio tiene los ficheros de esos cursos y está previsto cargarlos para ver la evolución. **Con el plazo de 5 cursos, el borrado automático eliminaría de 2011/12 a 2021/22 a los 30 días de cargarlos.** Con el máximo de 10, eliminaría de 2011/12 a 2016/17. Hay que decidir una de estas opciones antes de cargar:
   - a) cargar solo los cursos dentro del plazo (desde 2022/23 con 5);
   - b) un plazo propio para el histórico, que hoy no existe y habría que programar;
   - c) conservar del histórico solo los resultados agregados, sin respuestas individuales: también habría que programarlo.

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

Para cada punto: el texto o el plazo decidido. Niage lo pone en la plataforma (o lo pone administración) y lo anota en el encargo de tratamiento. El punto 4 del apartado 3 (histórico) hay que decidirlo antes de cargar el histórico.
