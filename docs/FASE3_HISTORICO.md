# Fase 3: cursos anteriores y evolución

Preparada el 17/12/2026 sin ficheros reales de cursos anteriores (pedidos a Sistemas). Cuando lleguen, solo falta casarlos
con el diccionario y verificarlos (apartado «Cuando lleguen los ficheros»).

## Qué hay

- **Carga de un curso cualquiera:** `etl/cargar_curso.py --curso 2024/25 --fuentes CARPETA [--correspondencias JSON] [--ensayo]`.
  Usa las mismas reglas de conversión que 2025/26: los mismos bloques y los mismos descartes (sin IP, fechas, identificadores ni sexo).
  También excluye a quien no indica su segmento en personal. Ficheros con los nombres de 2025/26 y el curso cambiado
  (`2425_Y2Y5.csv`, `Cliente_2425.xlsx`, `Empleado_2425.csv`...); los que falten se saltan y se dice.
- **Casar con el diccionario:** cada pregunta se busca por su código (bloque y texto).
  - **Texto distinto, misma pregunta:** va en el fichero de correspondencias (`"preguntas": {"código del fichero": "código actual"}`).
    El texto actual no se toca; el de ese curso queda como versión (`pregunta_version`, «Texto de 2024/25») y los cuestionarios de ese curso apuntan a ella.
  - **Escala distinta:** entra como otra pregunta (`código_e0_10`) y la actual queda enlazada como cambio de escala (`anterior_id`, `escala`).
    Para la recomendación, si un cuestionario tenía otra escala: `"escalas_recomendacion": {"FAM": [0, 10]}`.
  - **Lo que no casa:** se lista en `datos_locales/informes/carga_AAAA.md` y la carga se detiene (con `--nuevas`, entra como pregunta nueva).
- **Repetible y segura:**
  - borra antes solo los cuestionarios de la ETL de ese curso, nunca encuestas creadas en la plataforma;
  - no cambia textos del diccionario;
  - `--remoto` es obligatorio fuera de local.
- **Sin informes por profesor de cursos anteriores:** la atribución por el nombre escrito necesita el listado de Alexia de ese curso. Si llega, se añade.
- **Evolución (`public.evolucion`, pantalla «Evolución»):** un indicador de un colectivo, curso a curso:
  - Satisfacción general, recomendación, respuestas o un bloque.
  - Cada curso se calcula con `public.resultados`: mismos permisos y mismo anonimato que su vista:
    - coordinación: mínimo de 5 con supresión complementaria, solo su etapa;
    - Dirección y administración: también lo de menos de 5, con la marca.
  - Solo cursos con la encuesta de satisfacción cerrada.
  - Un curso con otra escala sale aparte con el aviso «La escala cambió»: la serie no se une por encima del cambio.
  - Los cambios de sentido y las fusiones no se siguen (ese curso sale sin datos de esa pregunta).
  - Solo con sesión: nunca desde un enlace personal.
- **Tests:** `supabase/tests/37_fase3_evolucion.sql` (anonimato por rol y curso, cursos abiertos fuera, cambio de escala, acceso) y `src/evolucionSerie.test.ts`.

## Prueba sin datos reales

```sh
.venv/bin/python etl/ejemplos/generar_curso.py --curso 2024/25 --salida datos_locales/historico/2425_inventado \
  --cambiar-texto "… el Profesor explica con claridad=>… el Profesor explica los contenidos con claridad"
.venv/bin/python etl/cargar_curso.py --curso 2024/25 --fuentes datos_locales/historico/2425_inventado \
  --correspondencias etl/ejemplos/correspondencias_2425_inventado.json
```

El curso inventado se construye con los ficheros de ejemplo: 40 respuestas por cuestionario, una pregunta redactada de otra forma
y la recomendación de las familias de 0 a 10. Resultado del 17/12 en local:
- carga: 338 preguntas iguales, 2 por correspondencia, 1 con otro texto (versión 2), 1 con otra escala, 0 sin casar;
- evolución de 2024/25 a 2025/26 en la pantalla, con el aviso de escala en la recomendación de familias.

## Carga real de 2018/19 a 2023/24 (23/12/2026, en local)

Los seis cursos están cargados en local y verificados con 0 diferencias. Las cifras van en
`datos_locales/informes/historico/INFORME_HISTORICO.md` §8, fuera de git. La nube espera al visto bueno de Rodrigo.

- **Manifiesto por curso:** `etl/cursos/AAAA.json`, más las reglas comunes de `etl/cursos/comun.json`. Contiene:
  - qué fichero es qué cuestionario, con su nivel o grupo;
  - las reglas propias del año;
  - los textos de ese año que se cambian por los de 2025/26 antes de convertir;
  - la traducción del inglés de ese año;
  - las correspondencias;
  - los textos por posición;
  - una nota (`_nota`) que sale en el informe de carga.
- **Orden de carga, del curso más reciente al más antiguo** (2023/24, 2022/23... 2018/19), con `--nuevas`. Algunas
  correspondencias de un curso apuntan a preguntas que crea un curso posterior. Por ejemplo, las actas del Equipo de
  Individualización de 2018/19 apuntan a la pregunta que crea 2019/20. En otro orden, la carga se detiene sin escribir
  nada.
- **Verificación:** `etl/verificar_curso.py --curso AAAA/BB --fuentes ... --correspondencias etl/cursos/AAAA.json`. Recuenta
  cada fichero con su propio recorrido, sin el conversor de la carga:
  - las formas que cuenta: pareja valor y etiqueta, bloques de solo etiqueta, matriz de departamentos en español y en
    inglés, recomendación, satisfacción general y valoraciones sin texto con su texto por posición;
  - compara con la base pregunta a pregunta, aceptando todos sus textos y versiones;
  - descuenta lo que la carga deja fuera por acuerdo y lo lista: valores sueltos fuera de escala, respuestas con solo
    NS/NC, afirmaciones solo en inglés, ítems de redacción desconocida y columnas repetidas;
  - termina con error si hay diferencias. Pasarla tras cada carga.
- **Tablas de análisis** (personal de 2021/22, familias de 2018/19): `etl/tabla_analisis.py` las pasa al formato de
  exportación en `datos_locales/.../derivados/`.
  - Quita las filas de totales, de fórmulas y de medias, y las columnas de cálculo.
  - Los textos de los ítems van por posición, y solo donde se sabe la redacción de ese año: bloques o ítems iguales en
    los dos cursos vecinos, comprobado el orden con el propio fichero cuando se puede.
  - Lo demás queda fuera (null en `textos_por_posicion`).
- **Criterios (decisiones de Rodrigo del 23/12/2026):**
  - «Very little» = 2 y «Nothing» = 1 en el inglés antiguo del personal son una suposición, anotada en el informe en cada uso.
  - «Plan integrado de música» se carga como PIM.
  - Siguen como preguntas distintas hasta que confirme el Colegio: Secretaría y Secretaría Académica; Monitores del
    patio y Vigilantes Educativos; «He aprendido muchas cosas nuevas» y «He ampliado mis conocimientos».
  - La autoevaluación IB de 2022/23 se casa por el número de la norma en alumnos; en familias, preguntas propias del curso.
- **Falta:**
  - el personal de 2022/23: los ficheros de 2023 son copias de los de 2022, hay que pedirlo al Colegio;
  - la subida a la nube.

## Cuando lleguen los ficheros

1. Copiarlos a `datos_locales/historico/AAAA/` (nunca a git).
2. `cargar_curso.py --curso ... --fuentes ... --ensayo`: leer el informe. Cada columna sin regla para la conversión con un error que la nombra; ver si es una pregunta nueva de ese año o un texto distinto.
3. Escribir `etl/cursos/AAAA.json` con las correspondencias (textos distintos y escalas de la recomendación). Sin datos: solo códigos.
4. Repetir el ensayo hasta 0 sin casar; cargar en local y revisar la evolución con Dirección y con una coordinación.
5. Comprobar las cifras de cada curso contra los informes que el Colegio tuviera de ese año (si los hay) y anotar las diferencias.
6. Subir a la nube solo con el visto bueno de Rodrigo (`--remoto`).
