# Paso del envío de informes al modo real (entorno actual)

Preparado el 11/11/2026 y **sin activar**. Se activa solo con la confirmación del Colegio por escrito.

«Entorno actual»: la web `encuestas-sfp.niage.eu` y el proyecto de Supabase `osxjfmnhcyybgffanlqo`, con los datos reales de 2025/26. No es el paso a producción en las cuentas del Colegio (DESPLIEGUE §11).

## 1. Cómo está hoy

Hay dos cerrojos. Si falta uno, no sale nada a nadie del Colegio:

| Cerrojo | Dónde | Hoy |
|---|---|---|
| Modo de envío | Base de datos: `privado.configuracion_envio.modo` | `pruebas`: no se crea ningún envío sin un correo de prueba, y el correo de prueba solo puede ser `rodrigo@niage.es` o `mark.polko@sfpaula.com` |
| Envío activado en la función | Secretos de la Edge Function `enviar-informes`: `ENVIO_PROFESORADO=activo` **y** `REMITENTE=encuestas@sfpaula.com` | Sin `ENVIO_PROFESORADO` y con `REMITENTE=encuestas@niage.eu`: todo enlace que no sea de prueba se marca «Bloqueado» y no sale |

Ninguno de los dos se puede cambiar desde la aplicación: los cambia Niage.

Preparado en la rama `servicio-administracion-unido`:
- **Pantalla de Envío:**
  - con el modo `pruebas`, igual que hasta ahora;
  - con el modo `activo`, aparece «Cómo se envía», con dos opciones: «Prueba: todo a un correo de prueba» (la elegida por defecto) y «A cada destinatario (envío real)»;
  - la confirmación dice «Es un envío real» y el número exacto de correos;
  - mientras envía, cuenta cuántos lleva.
- **Envío por tandas:**
  - cada llamada a la función envía durante 90 segundos como mucho, y la pantalla vuelve a llamar hasta que no queda ningún correo;
  - Supabase corta la función a los 150 segundos, y un envío a todos son unos 144 correos;
  - antes, un envío grande podía quedarse a medias.
- **`etl/comprobar_envio_real.py`:** la comprobación previa del apartado 3. Solo lee.
- **Test** `supabase/tests/36_envio_real_preparado.sql`.

## 2. Lo que tiene que confirmar el Colegio por escrito

1. **Qué se envía, a quién y cuándo:**
   - qué informes: profesorado, jefaturas, Equipo de Individuación, tutoría o servicios;
   - si van todos o primero un piloto con pocas personas;
   - qué fechas.
2. **Que los resultados están validados.**
   - Hoy la web y los PDF llevan la franja «Resultados en validación. Pendientes de revisión final con el Colegio».
   - Si el Colegio lo confirma, se quita con `VITE_AVISO_VALIDACION=no` en Clever Cloud y se vuelve a desplegar la web.
   - Si no se quita, cada persona recibe el informe con esa franja.
3. **Que acepta que, en este entorno, el enlace se abre sin cuenta de Microsoft.**
   - La regla es que el informe se abra con la cuenta de Microsoft del destinatario.
   - Eso llega con el paso a producción, que sigue bloqueado.
   - Hoy el enlace es personal, secreto, caduca a los 7 días y queda registrado en cada apertura. Aun así, quien tenga el enlace puede abrir el informe.
   - Si el Colegio no lo acepta, el envío real espera al paso a producción.
4. **El remitente `encuestas@sfpaula.com`.** Hace falta:
   - que exista el buzón o el alias;
   - que sistemas del Colegio autorice a Brevo a enviar en nombre de `sfpaula.com`, con los registros DNS que da Brevo (DKIM y el código de verificación, y revisar el SPF y el DMARC del dominio).
   - El servidor de Microsoft 365 del Colegio no sirve desde aquí: solo admite el puerto 587, y Supabase no deja salir correo por ese puerto ni por el 25.
5. **Los responsables de servicio.**
   - Hoy no hay ninguno (0 de 14), así que el envío de servicios no llegaría a nadie.
   - Los pone administración en Informes por persona › Servicios.
6. **El encargo de tratamiento** (DESPLIEGUE §1) firmado, con el envío de enlaces personales y su registro.

## 3. Qué comprobamos antes de activar

1. **La comprobación previa**, en la nube: `.venv/bin/python etl/comprobar_envio_real.py --remoto`.
   - En pantalla da solo cifras: correos por tipo de informe, quién se queda fuera (sin correo o sin destinatario), servicios sin responsable, enlaces pendientes y si el total cabe en el límite diario de Brevo (300 en el plan gratuito).
   - Los nombres van a `datos_locales/envio_real/comprobacion_nube.md`, para revisarlos con el Colegio: quién no tiene correo y qué direcciones no son de `@sfpaula.com` o tienen un formato raro.
   - En local, el 11/11/2026, salen:
     - 144 correos a 99 direcciones: 98 de profesorado, 7 de jefaturas, 4 del Equipo y 35 de tutoría;
     - 0 de servicios, porque aún no hay responsables;
     - ningún correo fuera de `@sfpaula.com`.
2. **Las pruebas de siempre en la nube:** tests de la base y verificación independiente de los informes (`etl/verificar_informes_2526.py --remoto`), con 0 diferencias.
3. **Un envío de prueba desde el remitente nuevo, todavía en modo `pruebas`.**
   - A los dos correos de prueba, para ver que llega a la bandeja de entrada y no al correo no deseado.
   - Mirar en la cabecera del correo que SPF, DKIM y DMARC salen como «pass».
4. **En la vista previa de cada tipo de informe:**
   - quién se queda fuera y por qué;
   - quién queda desmarcado por no tener ningún resultado visible en su versión;
   - «Ver como lo recibe» de dos o tres personas.

## 4. Qué se cambia para activar (en este orden)

Con la confirmación escrita del Colegio guardada en `datos_locales/` y el apartado 3 hecho:

1. **Secretos de la función.** Todavía no sale nada real: la base sigue en `pruebas`.
   ```sh
   npx supabase secrets set REMITENTE=encuestas@sfpaula.com ENVIO_PROFESORADO=activo
   ```
   Si Brevo pide otra cuenta o clave para el dominio nuevo, también `SMTP_USER` y `SMTP_PASS`.
2. **Envío de prueba** a los dos correos de prueba (apartado 3, punto 3), ya con el remitente nuevo.
3. **Modo de la base de datos**, en la nube, con la cuenta de Niage:
   ```sql
   update privado.configuracion_envio set modo = 'activo';
   ```
   Apuntar la fecha, la hora y quién lo ha hecho en `docs/PROGRESO.md`.
4. **Piloto:** «A cada destinatario», acotado a una o dos personas que haya elegido el Colegio. Comprobar que:
   - les llega el correo, desde `encuestas@sfpaula.com`;
   - el enlace abre su informe, y solo el suyo;
   - el PDF se descarga;
   - la apertura y la descarga aparecen en «Enlaces enviados».
5. **El resto**, por tipo de informe y en las fechas que diga el Colegio. Si el total del día pasa de 300 correos, se reparte en varios días.

## 5. Cómo se vuelve atrás

De más rápido a más completo. Cada paso basta para que no salga nada nuevo:

1. **Base de datos a `pruebas`.** No se puede crear ningún envío real nuevo: la pantalla vuelve a ser la de pruebas.
   ```sql
   update privado.configuracion_envio set modo = 'pruebas';
   ```
2. **Quitar el envío activado de la función.** Si hubiera un envío real a medias, sus correos pendientes se marcan «Bloqueado» y no salen. Las pruebas siguen funcionando.
   ```sh
   npx supabase secrets unset ENVIO_PROFESORADO
   ```
   Para volver al remitente de pruebas: `npx supabase secrets set REMITENTE=encuestas@niage.eu`.
3. **Anular los enlaces ya enviados**, si hiciera falta que dejen de abrirse.
   - Uno a uno, desde «Enlaces enviados» (Anular).
   - Un envío entero, en la base de datos, con su número de envío:
   ```sql
   update privado.enlace_informe set anulado = now(), token = null where envio_id = <envío> and anulado is null;
   ```
   Un correo que ya ha salido no se puede recuperar. Lo que sí se puede es que su enlace deje de abrir el informe.

Después de volver atrás, apuntarlo en `docs/PROGRESO.md` con el motivo.

## 6. Probado en local (11/11/2026)

- **Modo `pruebas`:** la pantalla queda igual. Un envío de tutoría a todos (32 correos) en 7 tandas, con el límite de la función bajado a propósito: sin errores.
- **Base en `activo` y función sin activar:** el envío real se crea, pero el correo queda «Bloqueado» y no sale.
- **Los dos cerrojos abiertos:** el correo de un tutor/a sale desde `encuestas@sfpaula.com`. Solo llegó al buzón local de pruebas, sin salir del ordenador.
- **Vuelta a `pruebas`:** nada sale sin correo de prueba.
- **Tests:** 675 de la base (14 nuevos, en el 36) y 290 de la web.
