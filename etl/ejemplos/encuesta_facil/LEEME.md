# Ficheros de ejemplo de Encuesta Fácil (inventados)

Nueve ficheros con el **formato exacto** de las exportaciones de Encuesta Fácil de 2025/26, para probar la carga sin datos reales:

| Fichero | Cuestionario | Formato |
|---|---|---|
| `2526_Y2Y5.csv` | Alumnado, Primaria (Y2 a Y5) | CSV |
| `2526_Y6Y9.csv` | Alumnado, PAI asignaturas (Y6 a Y9) | CSV |
| `2526_Y6Y10.csv` | Alumnado, PAI competencias (Y6 a Y10) | CSV |
| `2526_Y10.csv` | Alumnado, PAI asignaturas (Y10) | CSV |
| `2526_Y11.csv` | Alumnado, Bachillerato (Y11) | CSV |
| `2526_Y12.csv` | Alumnado, Bachillerato (Y12) | CSV |
| `Cliente_2526.xlsx` | Familias | Excel, una hoja |
| `Empleado_2526.csv` | Personal | CSV |
| `Employee_2526.csv` | Personal, cuestionario en inglés | CSV |

El cuestionario de personal en inglés (`Employee_2526.csv`, añadido el 23/12/2026) tiene las cinco primeras filas del real y 8 respuestas inventadas; una no indica si es personal docente y se descarta. Sus textos se pasan al español con `etl/personal_en_2526.py`.

## Formato

- CSV en UTF-8 con BOM, separado por comas, saltos de línea CRLF.
- Tres filas de metadatos (título de la encuesta, vacía, filtros), la fila de preguntas que empieza por `IDCuestionario`, la fila de subtítulos (`Valor` y su etiqueta en las escalas, `Respuesta`, `Respuesta abierta` o el texto de cada opción) y una fila por respuesta.
- Las 13 primeras columnas son de Encuesta Fácil (identificador, fechas, abandonado, IP, correo, nombre...). La carga no guarda ninguna.

## Qué es real y qué inventado

- **Del cuestionario real:** las cinco primeras filas (títulos, preguntas, subtítulos), idénticas byte a byte, y los valores cerrados de cada pregunta (puntos de la escala con su etiqueta, grupos, sí/no, optativas).
- **Inventado:** las 14 respuestas de cada fichero (8 en `Employee_2526.csv`) (combinaciones al azar), identificadores, fechas, IPs del rango de documentación `192.0.2.x`, los nombres de docente que escribe el alumnado (`Laura Ejemplo`, `Pablo Inventado`...) y las respuestas abiertas.
- Comprobado el 14/12/2026: ningún nombre ni correo del listado de Alexia, ninguna IP real y ninguna respuesta abierta real.

## Uso

```sh
.venv/bin/python etl/cargar_2526.py --ensayo --fuentes etl/ejemplos/encuesta_facil
```

Convierte los nueve ficheros (mismo diccionario de 340 preguntas que con los ficheros reales) y deja el resumen en `datos_locales/informes/carga_ejemplo.md`. Con `--fuentes` solo se admite el ensayo: los ejemplos no se cargan en la base de datos. En personal, 2 de las 14 respuestas se descartan por no indicar si es personal docente, como pasa con las reales.
