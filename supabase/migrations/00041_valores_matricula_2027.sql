-- Valores de matrícula 2027 y nuevos conceptos por financiar.
-- Fuente: Acuerdo del Consejo Directivo "por el cual se fijan los
-- valores de matrícula y otros derechos pecuniarios para el año 2027".
--
-- Solo cambia el catálogo: las solicitudes existentes conservan el valor con el
-- que se registraron. Se puede ejecutar más de una vez sin duplicar nada.
-- No cambia los convenios (ESCOLME y UPTC): esas instituciones fijan su valor y,
-- por ahora, siguen con el de 2026.

BEGIN;

-- ── 1. Corrige el nombre "Tencologia Agropecuaria" ───────────────────────────
UPDATE public.academic_programs
SET name = 'Tecnología Agropecuaria', updated_at = now()
WHERE btrim(name) = 'Tencologia Agropecuaria'
  AND NOT EXISTS (
    SELECT 1 FROM public.academic_programs WHERE name = 'Tecnología Agropecuaria'
  );

-- ── 2. Actualiza los valores de los programas existentes ─────────────────────
UPDATE public.academic_programs AS p
SET tuition_amount = v.amount, updated_at = now()
FROM (VALUES
  -- Artículo primero: técnicos profesionales y tecnológicos
  ('Técnico Profesional Programación de Aplicaciones Informáticas', 2536906),
  ('Técnico Profesional Producción Agrícola',                       2536906),
  ('Tecnología Gestión Empresarial',                                2536906),
  ('Tecnología Gestión Contable',                                   2536906),
  ('Tecnología Gestión Sistemas de Información',                    2536906),
  ('Tecnología Agropecuaria',                                       2536906),
  ('Tecnología Producción de Contenidos Digitales',                 2870100),
  -- Artículo primero: profesionales universitarios
  ('Administración de Empresas',                                    3103509),
  ('Administración Agropecuaria',                                   3103509),
  ('Ingeniería de Sistemas',                                        3103509),
  ('Contaduría Pública',                                            3103509),
  -- Artículo primero: especialización
  ('Especialización Seguridad de la Información',                   4789671),
  -- Artículo quinto
  ('Dos Asignaturas Unicamente',                                     930533)
) AS v(name, amount)
WHERE btrim(p.name) = v.name
  AND p.tuition_amount IS DISTINCT FROM v.amount;

-- ── 3. Programas nuevos (oferta desde 2027-1), opciones y derechos de grado ──
INSERT INTO public.academic_programs (name, tuition_amount, is_active) VALUES
  ('Tecnología Gestión de Datos', 2536906, true),
  ('Ingeniería de Datos',         3103509, true),
  -- Artículo tercero: técnico profesional y tecnológico
  ('Opción de grado: Trabajo de grado (Técnico y Tecnológico)',  1268000, true),
  ('Opción de grado: Plan de negocios (Técnico y Tecnológico)',  1268000, true),
  ('Opción de grado: Pasantía (Técnico y Tecnológico)',          1522000, true),
  ('Opción de grado: Seminario (Técnico y Tecnológico)',         1775000, true),
  -- Artículo tercero: profesional universitario
  ('Opción de grado: Trabajo de grado (Profesional)',            1551000, true),
  ('Opción de grado: Plan de negocios (Profesional)',            1551000, true),
  ('Opción de grado: Pasantía (Profesional)',                    1862000, true),
  ('Opción de grado: Seminario (Profesional)',                   2172000, true),
  -- Artículo cuarto: derechos de grado
  ('Derechos de grado: Técnico Profesional',                      700000, true),
  ('Derechos de grado: Tecnológico',                              750000, true),
  ('Derechos de grado: Profesional Universitario',                800000, true),
  ('Derechos de grado: Especialización',                          950000, true)
ON CONFLICT (name) DO UPDATE
SET tuition_amount = EXCLUDED.tuition_amount, updated_at = now();

-- ── 4. "Seminario de Grado" queda reemplazado por los dos seminarios por nivel
UPDATE public.academic_programs
SET is_active = false, updated_at = now()
WHERE btrim(name) = 'Seminario de Grado' AND is_active;

COMMIT;

-- Resultado, para comparar con el acuerdo
SELECT name AS programa, tuition_amount AS valor, is_active AS activo
FROM public.academic_programs
ORDER BY name;
