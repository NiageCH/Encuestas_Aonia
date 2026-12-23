"""Cuestionario de personal en inglés (etl/personal_en_2526.py) con los ficheros de ejemplo: sin base de datos."""

import sys
import unittest
from dataclasses import replace
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / "etl"))

import personal_en_2526 as personal_en  # noqa: E402
from cuestionarios_2526 import convertir_todo  # noqa: E402
from encuesta_facil import leer  # noqa: E402

EJEMPLOS = RAIZ / "etl" / "ejemplos" / "encuesta_facil"


class PersonalIngles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dic, cuestionarios = convertir_todo(EJEMPLOS)
        cls.es = next(c for c in cuestionarios if c.codigo == "PER" and c.idioma == "es")
        cls.en = next(c for c in cuestionarios if c.codigo == "PER" and c.idioma == "en")

    def test_mismas_preguntas_que_el_espanol_y_sin_las_propias(self):
        # Las dos afirmaciones solo en inglés no se cargan (§5.11): mismas preguntas exactamente que el español.
        self.assertEqual(set(self.en.preguntas_cuest), set(self.es.preguntas_cuest))
        motivo = next(m for m in self.en.descartes if m.startswith("afirmaciones solo del cuestionario en inglés"))
        self.assertEqual(self.en.descartes[motivo], 12)   # 8 departamentos + 4

    def test_mismos_descartes_y_segmento(self):
        self.assertEqual(set(self.en.descartes) - set(self.es.descartes),
                         {m for m in self.en.descartes if m.startswith("afirmaciones solo del cuestionario en inglés")})
        self.assertEqual(self.en.excluidas_sin_segmento, 1)   # el ejemplo tiene una respuesta sin «Are you a teacher?»
        self.assertEqual(len(self.en.respuestas), 7)
        self.assertTrue(all(r.docente is not None and r.antiguedad is not None for r in self.en.respuestas))

    def test_bloques_de_texto_con_valor(self):
        # PEP, PAI y perfil IB: en inglés traen «Valor»; caen en los mismos códigos que en español.
        perfil = {i.pregunta for r in self.en.respuestas for i in r.items if i.pregunta.startswith("per.perfil_ib.")}
        self.assertTrue(perfil)
        self.assertTrue(perfil <= {p for (p, _) in self.es.preguntas_cuest})

    def test_texto_sin_correspondencia_detiene_la_carga(self):
        t = leer(EJEMPLOS / "Employee_2526.csv")
        cols = list(t.columnas)
        i = next(k for k, c in enumerate(cols) if c.tipo == "valor")
        cols[i] = replace(cols[i], texto="A statement nobody has translated")
        with self.assertRaisesRegex(ValueError, "sin correspondencia"):
            personal_en.traducir(replace(t, columnas=cols))


class AbiertasIngles(unittest.TestCase):
    def test_se_unen_a_las_del_espanol(self):
        from abiertas_2526 import extraer
        preguntas, _ = extraer(EJEMPLOS)
        per = [p for p in preguntas if p.cuestionario == "PER"]
        self.assertEqual(len({p.codigo for p in per}), len(per))   # una sola pregunta por código, sin duplicar por idioma


if __name__ == "__main__":
    unittest.main()
