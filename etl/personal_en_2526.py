"""Cuestionario de personal en inglés de 2025/26 (Employee_2526.csv): correspondencia de sus textos con el cuestionario
en español (Empleado_2526.csv), para que pase por las mismas reglas y sus preguntas caigan en los mismos códigos del
diccionario (decisión del 23/12/2026).

- Las respuestas se unen al cuestionario «PER» con idioma «en» (privado.respuesta.idioma_origen).
- Cada texto se ha emparejado por posición dentro de su bloque y revisado uno a uno: los bloques, el orden y el número de
  ítems son los del español. Las claves están normalizadas con encuesta_facil.normalizar_texto.
- Matriz de reuniones de departamento: dos afirmaciones solo están en inglés (SOLO_EN). No se cargan (decisión de
  Rodrigo del 23/12/2026): sus resultados serían solo de quienes responden en inglés, un desglose por idioma que la
  especificación no permite (§5.11) y que puede identificar a una persona. Salen en el informe de carga como descarte.
- Mismos descartes que en español: sexo, Plan de Igualdad y niveles en los que imparte clase. Las respuestas abiertas
  (las tres del Plan de Igualdad y las dos finales) se cargan con las españolas (etl/abiertas_2526.py), con sus mismas
  reglas: solo Dirección y administración.
- Un texto que no esté aquí detiene la carga con un error que lo nombra.
"""

from __future__ import annotations

import re
from dataclasses import replace
from typing import Dict, Optional

from encuesta_facil import Tabla, normalizar_texto

# Etiqueta de «no sabe / no contesta» en la exportación en inglés.
NS_NC_EN = "N/A"
# Respuestas de «¿Es personal docente?» y «¿Es este su primer año…?».
VALORES: Dict[str, str] = {"Yes": "Sí", "No": "No"}
# Opción «Ninguno» del nivel de tutoría (Créche y Daycare, que el español no tiene, son Infantil: tramo_de_nivel).
OPCIONES_TUTORIA: Dict[str, str] = {"None": "Ninguno"}

CABECERAS: Dict[str, str] = {
    'Please, indicate your sex:':
        'Por favor, indique su sexo:',
    'The following questions are a legal requirement previous to the implementation of an Equality Plan in the company. Please answer according to your knowledge, yoiu can also mark N/A:':
        'La siguientes preguntas son un requisito previo legal a la realización del Plan de Igualdad de la empresa. Responda según su conocimiento, en caso de no tenerlo, responda NS/NC:',
    'Next questions are open ones and they are not mandatory:':
        'Las siguientes preguntas son de respuesta libre y no hay obligación de responderlas:',
    'Are you a teacher?':
        '¿Es personal docente?',
    'Is this your first year at School?':
        '¿Es este su primer año trabajando en el Colegio?',
    'If you are a Tutor, please indicate your level:':
        'Si es Tutor, por favor, indique el nivel, en caso contrario, marque "Ninguno":',
    'Please, mark all the years you teach any class:':
        'Indique todos los niveles en los que imparta clase:',
    'Please, indicate how far you agree with the following statements:':
        'Por favor, indique su grado de acuerdo con las siguientes afirmaciones:',
    'Please fulfill the columns according to the Departments you belong to, and choose the expression that better suits to your degree of agreement with the left statement:':
        'Cumplimente las columnas que le correspondan en función de su pertenencia a los diferentes Dptos.:',
    'Please, indicate how far you agree with the following statements related to PYP:':
        'Por favor, indique su grado de acuerdo con las siguientes afirmaciones relacionadas con el PEP:',
    'Please, indicate how far you agree with the following statements related to Subjects based in MYP:':
        'Por favor, indique su grado de acuerdo con las siguientes afirmaciones relacionadas con el PAI Asignaturas:',
    'Please, indicate how far you think the School has achieved to develop during this year the different aspects of the IBO learning community profile:':
        'Por favor, indique en qué medida cree que el Colegio ha logrado desarrollar durante este curso en los alumnos los rasgos del perfil de la comunidad de aprendizaje de la OBI:',
    'Please indicate your degree of agreement with the following statements about the School:':
        'Por favor valore su grado de acuerdo con las siguientes afirmaciones:',
    'Working conditions: Please indicate your degree of agreement with the following statements:':
        'Condiciones de trabajo:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC:',
    'Personal relationships: Please indicate your degree of agreement with the following statements:':
        'Relaciones interpersonales:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC:',
    'Personal relationships: Please indicate your degree of agreement with the following statements about the School:':
        'Relaciones interpersonales:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC:',
    'Heads: Please indicate your degree of agreement with the following statements about the School. In this context "Heads" refers to the middle manager':
        'Superiores:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC. Tenga en cuenta que aquí se entiende como superior al Mando Medio directo del que dependen, por ejemplo: para el personal de Administración y Papelería, el Administrador; para el personal de Servicios Generales (limpieza, mantenimiento), la Responsable de Servicios Generales:',
    'My Job Please indicate your degree of agreement with the following statements about the School':
        'Puesto de trabajo:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC:',
    'Satisfaction with the School: Please indicate your degree of agreement with the following statements about the School':
        'Satisfacción con el Colegio:  Elija la respuesta que más se acerque a su opinión sobre la frase de la izquierda; si no sabe qué contestar o no dispone de información, marque por favor NS/NC:',
    'From 1 to 10, to what grade would you recommend the School?':
        'De 1 a 10, ¿En qué grado recomendaría el Colegio como centro de trabajo?',
    'Please, choose the most relevant aspect so far for you and if you cannot find it in the list, please let us know':
        'Por favor, elija los aspectos más importante para usted de los anteriores, en relación con su satisfacción como empleado del Colegio:',
    'What are three aspects you value most about School?':
        '¿Cuáles son los tres aspectos que más valora del Colegio?',
    'What do you miss at School?':
        '¿Qué es lo que echa en falta en el Colegio?',
    'If you wish to make us a comment, please write it in the following space:':
        'Si desea añadir algún comentario, hágalo aquí por favor:',
}


# Matriz de reuniones de departamento: departamento y afirmación, con el texto exacto del español.
DEPARTAMENTOS: Dict[str, str] = {
    "Performing Arts Dpt.": "Dpto. Artes Escénicas",
    "Visual Arts, Design Dpt.": "Dpto. Artes Visuales y Diseño",
    "Sciences Dpt.": "Dpto. Ciencias",
    "Physical Education Dpt.": "Dpto. Educación Física",
    "Individuals and Societies Dpt.": "Dpto. Individuos y Sociedades",
    "English and Language Acquisition Dpt.": "Dpto. Inglés y Adquisición de Lenguas",
    "Spanish Language and Literature Dpt.": "Dpto. Lengua Española y Literatura",
    "Mathematics Dpt.": "Dpto. Matemáticas",
}

# Solo en inglés: no se cargan (arriba). La cabecera de su columna pasa a MARCA_SOLO_EN, que la regla de descarte de
# personal reconoce (cuestionarios_2526.REGLAS_PERSONAL).
SOLO_EN = {
    "In my opinion, the Head of Dpt. is treated with kindness and respect by the members of the team",
    "Minutes are published and ready to be signed within two weeks after the meeting",
}
MARCA_SOLO_EN = "Solo en el cuestionario en inglés"

TEXTOS_DEPARTAMENTO: Dict[str, str] = {
    "The agendas are published within the previous 24 hours": "Los órdenes del día se publican con las 24 h de antelación previstas",
    "The Agenda meets the Department´s Teacher´s needs including their petitions":
        "El orden del día responde a las necesidades de los Profesores del Dpto., incluyendo las peticiones de estos, cuando las hay",
    "Clear information is given": "Se proporciona información clara",
    "Deadlines for the performance and delivery of tasks are adequate": "Los plazos de realización y entrega de tareas son adecuados",
    "Teachers participate actively in the discussions": "Los Profesores participan activamente en las discusiones",
    "Teachers ´opinions and contributions are taken into account": "Se tienen en cuenta las opiniones y aportaciones de los Profesores",
    "When a subject is voted the decisions are taken by consensus or by large majority":
        "Cuando un tema se somete a votación las decisiones se toman por consenso o por amplia mayoría",
    "The Head of Department promotes teamwork": "El Jefe de Dpto. fomenta el trabajo en equipo",
    "There is good vertical communication from the bottom up, between department heads and teachers":
        "Existe buena comunicación de abajo a arriba entre Profesores y Jefe de Dpto.",
    "There is good vertical communication from the up bottom, between department heads and teachers":
        "Existe buena comunicación de arriba a abajo entre Jefe de Dpto. y Profesores",
    "The assessment is homogenized and adapted (exams, templates, correction revision, cross corrections, requirement level)":
        "Se homogeneíza y adecúa la evaluación (exámenes, plantillas, revisión de la corrección, correcciones cruzadas, nivel de exigencia)",
    "When it is necessary adjustments on previous points are made at the Department meetings":
        "En las reuniones de Dpto. se hacen ajustes sobre temas anteriores cuando es necesario",
    # Dos redacciones según el departamento, la misma afirmación (como TEXTOS_EQUIVALENTES en español).
    "The Head of Department treats well the team members, with kindness and respect":
        "El Jefe de Dpto. trata bien a los miembros del equipo, con amabilidad y respeto",
    "The Head of Department treats well the team members": "El Jefe de Dpto. trata bien a los miembros del equipo, con amabilidad y respeto",
    "The Head of Department directs me and helps me": "El Jefe de Dpto. me dirige, apoya y ayuda en mi labor",
    "The Head of Department directs me and helps me, with kindness and respect": "El Jefe de Dpto. me dirige, apoya y ayuda en mi labor",
    "The Head of Department directs the team in an efficient way": "El Jefe de Dpto. dirige el equipo con eficacia",
    "My work is sufficiently recognized and considered by my Head of Department":
        "Mi trabajo está suficientemente reconocido y considerado por mi Jefe de Dpto.",
    "Minutes are published following the meetings": "Se publican las actas tras las reuniones",
    "Minutes show adequately the development and agreements reached at the meeting":
        "Las actas reflejan adecuadamente el desarrollo y los acuerdos de la reunión",
    "Proposals, suggestions, questions, included in the minutes are correctly attended":
        "Las propuestas, sugerencias, preguntas, etc. recogidas en acta reciben cumplida respuesta",
    "The department´s meetings are useful for the Teachers and help them improve the performance of the different tasks":
        "Las reuniones de Dpto. son útiles para el Profesor y le ayuda a mejorar en el desempeño de sus funciones",
    "The positive environment at the Department´s meetings promote the performance of an efficient work":
        "El ambiente de las reuniones de Dpto. propicia la realización de un trabajo eficiente",
}

TEXTOS: Dict[str, str] = {
    'Agendas are published on time': 'Los órdenes del día se publican con la antelación prevista',
    'The agendas meet the needs of the Tutors, including their petitions': 'El orden del día responde a las necesidades de los Tutores, incluyendo las peticiones de estos, cuando las hay',
    'Clear information is provided': 'Se proporciona información clara',
    'Deadlines for the performance and delivery of tasks are adequate': 'Los plazos en la realización y entrega de tareas son adecuados',
    'Tutors participate actively in the discussions': 'Los Tutores participan de forma constructiva en las discusiones',
    'Tutor´s opinions and contributions are taken into account': 'Se tienen en cuenta las opiniones y aportaciones de los Tutores',
    'When a topic is voted, decisions are made by consensus or by large majority': 'Cuando un tema se somete a votación las decisiones se toman por consenso o por amplia mayoría',
    'Tutorial actions are homogenized': 'Se homogeneizan las actuaciones tutoriales',
    'During the meetings adjustments are made on the previous subjects when necessary': 'En las reuniones se hacen ajustes sobre los temas citados en los puntos anteriores cuando es necesario',
    'The Head of Individualization Team (HIT) promotes teamwork': 'El Jefe de Equipo de Individualización fomenta el trabajo en equipo',
    'The HIT directs the team efficiently': 'El Jefe de Equipo de Individualización dirige el equipo con eficacia',
    'The HIT treats well the team members, with kindness and respect': 'El Jefe de Equipo de Individualización trata bien a los miembros del equipo, con amabilidad y respeto',
    'In my opinion, the HIT is treated with kindness and respect by the members of the team': 'Mi percepción es que el Jefe de Equipo de Individualización es tratado con amabilidad y respeto por los miembros del equipo',
    'The HIT directs and supports me with my tasks at School': 'El Jefe de Equipo de Individualización me dirige, apoya y ayuda en mi labor en el Colegio',
    'My work is sufficiently recognized and well considered by the HIT': 'Mi trabajo está suficientemente reconocido y considerado por el Jefe de Equipo de Individualización',
    'There is good vertical communication between HIT and Tutors': 'Existe buena comunicación de arriba a abajo entre el Jefe de Equipo de Individualización y Tutores',
    'There is good vertical communication between Tutors and HIT': 'Existe buena comunicación de abajo a arriba entre Tutores y el Jefe de Equipo de Individualización',
    'Minutes suitably show the development and agreements resulting from the meeting': 'Las actas reflejan adecuadamente el desarrollo y los acuerdos de la reunión',
    'The proposals, suggestions, questions, included in the minutes are correctly attended': 'Las propuestas, sugerencias, preguntas, etc. recogidas en acta reciben cumplida respuesta',
    'Cycle meetings are useful instruments for the Tutor and help to improve the way the Tutor performs his tasks': 'Las reuniones  son un instrumento útil para el Tutor y le ayuda a mejorar en el desempeño de sus funciones',
    'The positive environment at the Cycle promotes the performance of an efficient work': 'El ambiente de las reuniones propicia la realización de un trabajo eficiente',
    'Minutes are published following the meetings': 'Se publican las actas tras las reuniones',
    'The inquiry units are focused through the central idea, a key concept and one or more related concepts': 'Las UdI se enfocan desde la idea central, un concepto clave y uno o varios conceptos relacionados',
    'The subjects have an active role within the process of inquiry of each unit (when needed)': 'Las disciplinas tienen un papel activo dentro del proceso de indagación de cada Unidad (cuando así corresponde)',
    'The didactic units are focused through one key concept, one or more related concepts within a global context': 'Las UUDD se enfocan desde el punto de vista de un concepto clave y uno o varios conceptos relacionados, en el marco de un contexto global',
    'The didactic units have a statement of enquiry that guide its development': 'Las UUDD tienen un enunciado de indagación que guía el desarrollo de la misma',
    'The didactic units address several different skills among the approaches to learning': 'Las UUDD contemplan varias habilidades dentro de los enfoques de aprendizaje',
    'Inquirers': 'Indagadores',
    'Knowledgeable': 'Informados e instruidos',
    'Thinkers': 'Pensadores',
    'Communicators': 'Buenos comunicadores',
    'Principled': 'Íntegros',
    'Open-minded': 'De mentalidad abierta',
    'Caring': 'Solidarios',
    'Risk-takers': 'Audaces',
    'Balanced': 'Equilibrados',
    'Reflective': 'Reflexivos',
    'The School meets the expectations regarding language teaching': 'El Centro cumple las expectativas en cuanto a la enseñanza de los idiomas.',
    'The School Library is an important support for student learning': 'La Biblioteca del Centro es un importante apoyo al aprendizaje de los alumnos.',
    'Teachers demonstrate high professional competence in teaching': 'El Profesorado demuestra una alta competencia profesional en la docencia.',
    'The Faculty provides sufficient personal and academic support to the students': 'El Profesorado presta apoyo personal y académico suficiente a los alumnos.',
    'The tutorial work is very satisfactory': 'La labor tutorial es muy satisfactoria',
    'I am satisfied with the attention to the individualized needs of kids': 'Estoy satisfecho con la atención a las necesidades individualizadas de mi hijo.',
    'I believe that the School promotes ethical values \u200b\u200bin students': 'Considero que el Centro fomenta valores éticos en los alumnos.',
    'The Guidance Service provides great support to teachers in their functions': 'El Servicio de Orientación presta un gran apoyo a los docentes en sus funciones',
    'Our educational model prepares students for their professional and personal future': 'Nuestro modelo educativo prepara a los estudiantes para su futuro profesional y personal.',
    'The International Baccalaureate programs are an added value for the School': 'Los programas del Bachillerato Internacional son un valor añadido para el Colegio',
    'The Foreign School status is a competitive advantage': 'El estatuto de Centro Extranjero supone una ventaja competitiva',
    'The School fosters an international and multicultural mindset': 'El Colegio fomenta una mentalidad internacional y multicultural.',
    'The student participates in projects and international exchanges in collaboration with other schools': 'El alumno participa en proyectos e intercambios internacionales en colaboración con otros colegios.',
    'The School is innovative and encourages innovation in students': 'El Colegio es innovador y fomenta la innovación en los alumnos.',
    'Laboratories are a distinctive feature of science teaching at the School': 'Los laboratorios son un carácter distintivo de la enseñanza de las Ciencias en el Colegio',
    'The School encourages students to acquire and enjoy the value of culture': 'El Colegio favorece que los alumnos adquieran y disfruten el valor de la cultura.',
    'The School promotes reading in its students': 'El Colegio promueve la lectura en sus alumnos.',
    'The School encourages the arts in its students': 'El Colegio fomenta las artes en sus alumnos.',
    'The School promotes musical knowledge and practice in its students': 'El Colegio impulsa el conocimiento y la práctica musical en sus alumnos.',
    'The School encourages digital skills in its students': 'El Colegio favorece las competencias digitales en sus alumnos.',
    'The School promotes skills and abilities in its students': 'El Colegio promueve las competencias y habilidades en sus alumnos',
    'The School promotes the formation of healthy habits for the personal life of the student': 'El Colegio promueve la formación en hábitos saludables para la vida personal del alumno.',
    'The School encourages environmental awareness in its students': 'El Colegio fomenta la consciencia Medioambiental en sus alumnos.',
    'The School prepares students for access to the first career option': 'El Colegio prepara para el acceso a la primera opción de carrera de los alumnos.',
    'The work of Individualization Team Leaders os greatly appreciated by the whole school community': 'La labora de los Jefes de Equipo de Individualización es muy valorada por alumnos, familias y docentes',
    'The School vivifies the academic excellence of its students': 'El Colegio vivifica la excelencia académica de sus alumnos.',
    'The School takes care of the relationship with families through internal and external communication, group meetings, events, associations, activities': 'El Colegio cuida la relación con las familias a través de comunicación interna y externa, reuniones en grupo, eventos, asociaciones, actividades…',
    'The equipment and furniture at the different service areas of the School is appropriate': 'El mobiliario de los diferentes servicios del Colegio es adecuado',
    'The School has provided me with the resources and materials (electronic devices, books, etc.) needed to develop properly my work': 'El Colegio me ha proporcionado los materiales y recursos necesarios (dispositivos electrónicos, libros, etc.) para realizar correctamente mi trabajo',
    'There is enough light in my dairy working place': 'Dispongo de suficiente luz en mi lugar de trabajo habitual',
    'Working facilities are clean enough': 'Las instalaciones que uso están razonablemente limpias',
    'I have received satisfactory answers to requests directed at improving the workspace': 'He recibido respuesta satisfactoria a peticiones dirigidas a mejorar el espacio de trabajo',
    'The devices I normally use run at a suitable speed': 'Los dispositivos que uso habitualmente funcionan a una velocidad adecuada',
    'The speed of internet navigation is suitable': 'La velocidad de navegación por Internet es adecuada',
    'The WiFi network works properly': 'La red wifi funciona sin problemas',
    'I have received satisfactory answers from Computer Service to incidents reported': 'He recibido respuesta satisfactoria del Servicio de Informática a las incidencias reportadas',
    'The shared folders in Office 365 for collaborative working are a useful tool': 'Los directorios compartidos en Office 365 para trabajo colaborativo son una herramienta útil',
    'My boss treats me well, he is kind and respectful to me': 'Mi jefe o superior me trata bien, con amabilidad y respeto',
    'My boss directs the teamwork with efficiency': 'Mi jefe o superior dirige el equipo con eficacia',
    'My boss promotes teamwork': 'Mi jefe fomenta el trabajo en equipo',
    'The opinions and suggestions of the collaborators are listened by the boss': 'Las opiniones y sugerencias de los colaboradores son escuchadas por el jefe',
    'My work is sufficiently recognized and considered by my boss': 'Mi trabajo está suficientemente reconocido y considerado por mi jefe o superior',
    'There is good vertical communication between the boss and the employees': 'Existe buena comunicación de arriba a abajo entre jefe y personal',
    'There is good communication from the bottom up between the employees and the boss': 'Existe buena comunicación de abajo a arriba entre personal y jefe',
    'My job responsibilities are clear enough': 'Las funciones de mi puesto de trabajo están suficientemente claras',
    "It's clear what the school expects of me": 'Tengo claro lo que el Colegio espera de mí',
    'I know whom to address should I have any particular needs': 'Si tengo alguna necesidad, sé a quién tengo que acudir en cada caso',
    'Working at the School means work continuity': 'Pertenecer al Colegio me asegura continuidad laboral',
    'I have enough autonomy at work': 'Dispongo de suficiente autonomía en mi trabajo',
    'I have enough initiative at my work': 'Me siento con suficiente capacidad de iniciativa en mi trabajo',
    'School promotes continuous training for the employees': 'El Colegio fomenta la formación continua de sus empleados orientada al crecimiento personal y mejora en el desempeño de sus funciones',
    'School encourages, as far as possible, professional development': 'El Colegio fomenta, en la medida de lo posible, el desarrollo profesional',
    'In the School, the work of employees is generally acknowledged': 'En el Colegio se suele reconocer la labor realizada por los empleados',
    'I am satisfied with the social benefits that the School gives to the employees (free education for their children, free School Books, discounts on School material, free meals at the dining hall, Asisa, ...)': 'Estoy satisfecho con los beneficios sociales que ofrece el Colegio a sus empleados (gratuidad de la enseñanza para los hijos, gratuidad de los libros, descuentos en el material escolar, gratuidad/descuentos del comedor, Asisa, …)',
    'I am satisfied with the School board performance': 'Me siento satisfecho con el funcionamiento del Consejo de Dirección del Colegio',
    'I consider that the vision, mission and strategy of the organization is appropriate': 'Considero que el despliegue de la Visión, Misión y estrategia de la organización es la adecuada',
    'I am satisfied with my career at the School': 'Estoy satisfecho con mi trayectoria en el Colegio',
    'I feel proud to be a member of the School': 'Me siento orgulloso de formar parte de él',
    'The School´s general orientation seems appropriate to me': 'La orientación general del Colegio me parece adecuada',
    'Even if I found a job with the same salary and conditions, I would continue working at the College': 'Aunque encontrase un trabajo con el mismo sueldo y condiciones, seguiría trabajando en el Colegio',
    "I am satisfied with the School's Professional Development Programme": 'Estoy satisfecho con el Programa de Desarrollo Profesional del Colegio',
    "Tutors' meetings": 'Funcionamiento de las reuniones de Tutores',
    'Department meetings': 'Funcionamiento del Dpto.',
    'Team meetings (only for non-teachers)': 'Funcionamiento del equipo (sólo para personal no docente)',
    'Fellowship': 'Compañerismo',
    'Higher relationships': 'Relaciones con los superiores',
    'Communication': 'Comunicación',
    'Professional recognition': 'Reconocimiento profesional',
    'Job security': 'Seguridad laboral',
    'Social benefits': 'Beneficios sociales',
    'Training': 'Formación',
    'Other (please, specify):': 'Otro (Por favor especifique)',
    'Bilingualism': 'Bilingüismo',
    'Introduction to multilingualism': 'Introducción al plurilingüismo',
    'Internationality': 'Internacionalidad',
    'Competence-based program': 'Programa por competencias',
    'Integrated Music Programme': 'Plan Integrado de Música',
    'Library and promotion of reading': 'Biblioteca y fomento de la lectura',
    'Information Users Program': 'Programa de Usuarios de la Información',
    'Attention to the arts': 'Atención a las artes',
    'Technology applied to education': 'Tecnología aplicada a la educación',
    'Entrepreneurship programs': 'Programas de emprendimiento',
    'Individualized attention': 'Atención individualizada',
    'Education in values': 'Educación en valores',
    'Vocational Guidance Program': 'Programa de Orientación Vocacional',
    'Labor practices': 'Prácticas laborales',
    'International Baccalaureate': 'Bachillerato Internacional',
    'Staff experience': 'Experiencia del personal',
    'Educational innovation': 'Innovación educativa',
    'Commitment to academic excellence': 'Compromiso con la excelencia académica',
    'Comprehensive curriculum': 'Currículo integral',
    'Alumni Network': 'Red de antiguos alumnos',
    'Experimental scientific activities': 'Actividades científicas experimentales',
    'Extracurricular activities': 'Actividades extralectivas',
    'Complementary activities': 'Actividades complementarias',
    'Promotion of critical and creative thinking': 'Fomento del pensamiento crítico y creativo',
    'Leadership development': 'Desarrollo de liderazgo',
    'Research and scientific projects': 'Investigación y proyectos científicos',
    'Development of personal responsibility': 'Desarrollo de la responsabilidad personal',
    'Cultural development': 'Desarrollo cultural',
    'Connection with the community': 'Conexión con la comunidad',
    'Community service projects': 'Proyectos de servicio comunitario',
    'Development of interpersonal skills': 'Desarrollo habilidades interpersonales',
    'Wellness and health programs': 'Programas de bienestar y salud',
    'Workshops and conferences': 'Talleres y conferencias',
    'International collaboration network': 'Red de colaboración internacional',
    'Exchange programs and cultural trips': 'Programas de intercambio y viajes culturales',
    'University access': 'Acceso a la universidad',
    # Abiertas del Plan de Igualdad (se cargan con las españolas, etl/abiertas_2526.py).
    'What needs do you identify in your company that the Plan should contain?':
        '¿Qué necesidades identifica en el Colegio que el Plan debiera contener?',
    'What measures could the company take to promote equal opportunities between women and men?':
        '¿Qué medidas podría adoptar el Colegio para promover la igualdad de oportunidades entre mujeres y hombres?',
    'Other suggestions': 'Otras sugerencias:',
    'The environment of the Center is of respect and coexistence': 'El ambiente del Centro es de respeto y convivencia',
    'I get on well with other members of my teamwork': 'Me llevo bien con los demás miembros de mi equipo de trabajo',
    'I feel myself integrated': 'Me siento integrado',
    'If I left the School I would feel sorry for them': 'Si dejase el Colegio, lo sentiría por ellos',
    'When I started to work at the School I was helped and kindly supported': 'Cuando entré en el Colegio, me ayudaron y apoyaron',
    'My work corresponds to my expectations': 'El trabajo que realizo se corresponde con mis expectativas',
}


# Bloques cuyas opciones no se traducen: se descartan enteros (o, en tutoría, solo cuenta el nivel).
_SIN_TRADUCIR = re.compile(r"^(Please, indicate your sex|The following questions are a legal requirement|"
                           r"Please, mark all the years|What do you miss|If you wish to make us a comment)")
# Bloques de selección múltiple: la celda marcada lleva el texto de la opción, que también se traduce.
_SELECCION = re.compile(r"^(Please, choose the most relevant aspect|What are three aspects you value)")


def _clave(s: str) -> str:
    return normalizar_texto(s)


def traducir(t: Tabla, extra: Optional[Dict[str, Dict[str, str]]] = None, pasan: frozenset = frozenset()) -> Tabla:
    """La exportación en inglés con los textos del español: cabeceras, ítems, departamentos, opciones, «Yes»/«No» y la
    etiqueta de NS/NC. Los valores numéricos no se tocan.

    extra (cursos anteriores, etl/cursos/AAAA.json «ingles»): textos de ese año que no están en 2025/26, con las mismas
    claves que aquí: «cabeceras», «textos», «departamento» (afirmaciones de la matriz), «departamentos» (nombres) y
    «solo_en» (lista).

    pasan: cabeceras que no se traducen y siguen tal cual (las columnas que la carga de cursos anteriores ya ha
    marcado para descartar)."""
    extra = extra or {}
    CABECERAS = {**globals()["CABECERAS"], **{_clave(k): v for k, v in extra.get("cabeceras", {}).items()}}
    TEXTOS = {**globals()["TEXTOS"], **{_clave(k): v for k, v in extra.get("textos", {}).items()}}
    TEXTOS_DEPARTAMENTO = {**globals()["TEXTOS_DEPARTAMENTO"],
                           **{_clave(k): v for k, v in extra.get("departamento", {}).items()}}
    # Una afirmación que en 2025/26 solo estaba en inglés pero ese año también estaba en español sale de SOLO_EN.
    SOLO_EN = (globals()["SOLO_EN"] | {_clave(k) for k in extra.get("solo_en", [])}) - set(TEXTOS_DEPARTAMENTO)
    DEPARTAMENTOS = {**globals()["DEPARTAMENTOS"], **extra.get("departamentos", {})}
    def falta(que: str, texto: str) -> ValueError:
        return ValueError(f"{t.origen}: {que} en inglés sin correspondencia: {texto[:100]!r}")

    columnas, docente_antiguedad, etiquetas, opciones = [], [], [], []
    for c in t.columnas:
        if c.cabecera in pasan:
            columnas.append(c)
            continue
        cab_en = _clave(c.cabecera)
        if cab_en not in CABECERAS:
            raise falta("cabecera", c.cabecera)
        cab = CABECERAS[cab_en]
        texto = c.texto
        if _SIN_TRADUCIR.match(cab_en) or not texto:
            pass
        elif cab_en.startswith("Please fulfill the columns according to the Departments"):
            m = re.match(r"^(?P<texto>.+?)\s+-\s+(?P<dep>.+)$", texto)
            if m and _clave(m.group("texto")) in SOLO_EN:
                columnas.append(replace(c, cabecera=MARCA_SOLO_EN))
                continue
            if not m or _clave(m.group("texto")) not in TEXTOS_DEPARTAMENTO or m.group("dep").strip() not in DEPARTAMENTOS:
                raise falta("afirmación o departamento", texto)
            texto = f"{TEXTOS_DEPARTAMENTO[_clave(m.group('texto'))]} - {DEPARTAMENTOS[m.group('dep').strip()]}"
            etiquetas.append(c.col)
        elif cab_en.startswith("If you are a Tutor"):
            texto = OPCIONES_TUTORIA.get(texto, texto)
        elif _clave(texto) in TEXTOS:
            texto = TEXTOS[_clave(texto)]
            if c.tipo == "opcion" and _SELECCION.match(cab_en) and texto != "Otro (Por favor especifique)":   # la celda marcada lleva el texto de la opción («Otro»
                # lleva lo que se escribió: se descarta sin leerla, como en español)
                opciones.append((c.col, _clave(c.texto), texto))
        else:
            raise falta("texto", texto)
        if c.tipo == "respuesta" and cab_en in ("Are you a teacher?", "Is this your first year at School?"):
            docente_antiguedad.append(c.col)
        if c.tipo == "valor" and c.col_etiqueta is not None:
            etiquetas.append(c.col_etiqueta)
        columnas.append(replace(c, cabecera=cab, texto=texto))

    filas = []
    for f in t.filas:
        f = list(f)
        for j in docente_antiguedad:
            v = f[j].strip() if j < len(f) else ""
            if v and v not in VALORES:
                raise ValueError(f"{t.origen}: respuesta inesperada en la columna {j}")
            if v:
                f[j] = VALORES[v]
        for j, en, es in opciones:
            if j < len(f) and f[j].strip():
                if _clave(f[j]) != en:
                    raise ValueError(f"{t.origen}: opción con texto inesperado en la columna {j}")
                f[j] = es
        for j in etiquetas:
            if j < len(f) and f[j].strip() == NS_NC_EN:
                f[j] = "NS/NC"
        filas.append(f)
    return replace(t, filas=filas, columnas=columnas)
