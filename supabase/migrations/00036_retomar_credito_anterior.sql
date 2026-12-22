-- ============================================================================
-- 00036 · Retomar los datos de un crédito aprobado del semestre anterior
-- ----------------------------------------------------------------------------
-- El estudiante inicia una solicitud nueva con las secciones A (estudiante) y
-- B (deudor solidario) de su último crédito aprobado. Para obtenerlas debe
-- indicar tipo, número y fecha de expedición del documento de AMBAS personas.
--
-- - Solo devuelve columnas student_* y cosigner_* (nunca pagos, plan,
--   autorizaciones, estado ni código de la solicitud).
-- - Devuelve NULL si no hay coincidencia, sin decir qué dato falló.
-- - No modifica ninguna solicitud.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_previous_credit_data(
  p_student_document_type             text,
  p_student_document_number           text,
  p_student_document_expedition_date  date,
  p_cosigner_document_type            text,
  p_cosigner_document_number          text,
  p_cosigner_document_expedition_date date
)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  WITH previous_credit AS (
    SELECT a.*
    FROM applications a
    WHERE a.is_draft IS NOT TRUE
      -- "Aprobado" y los estados posteriores a la aprobación
      AND a.status IN ('aprobado', 'pendiente_firma', 'matricula_autorizada')
      -- Semestre anterior: ventana de 10 meses. No se usa el semestre calendario
      -- porque las solicitudes se radican antes de que empiece el semestre
      -- (p. ej. en diciembre para el primer semestre del año siguiente).
      AND a.created_at >= now() - interval '10 months'
      AND a.student_document_type = p_student_document_type
      AND a.student_document_expedition_date = p_student_document_expedition_date
      AND a.cosigner_document_type = p_cosigner_document_type
      AND a.cosigner_document_expedition_date = p_cosigner_document_expedition_date
      -- Se ignoran puntos, espacios y guiones en los números de documento
      AND regexp_replace(a.student_document_number, '[^0-9A-Za-z]', '', 'g')
        = regexp_replace(p_student_document_number, '[^0-9A-Za-z]', '', 'g')
      AND regexp_replace(a.cosigner_document_number, '[^0-9A-Za-z]', '', 'g')
        = regexp_replace(p_cosigner_document_number, '[^0-9A-Za-z]', '', 'g')
    ORDER BY a.created_at DESC
    LIMIT 1
  )
  SELECT jsonb_object_agg(f.key, f.value)
  FROM previous_credit c, jsonb_each(to_jsonb(c)) AS f
  WHERE (starts_with(f.key, 'student_') OR starts_with(f.key, 'cosigner_'))
    AND f.key NOT IN ('student_authorization_accepted', 'cosigner_authorization_accepted');
$$;

REVOKE ALL ON FUNCTION public.get_previous_credit_data(text, text, date, text, text, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_previous_credit_data(text, text, date, text, text, date) TO anon, authenticated;
