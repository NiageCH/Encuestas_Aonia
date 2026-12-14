-- Fase 2 (§3.3): tipo de pregunta «opción única», para las preguntas de clasificación del editor.
-- Va en su propia migración: un valor nuevo de un tipo enumerado no se puede usar en la misma transacción.

alter type public.tipo_pregunta add value if not exists 'opcion_unica';
