-- ============================================================================
-- 00037 · Funciones para los flujos públicos de solicitudes  (PASO 1 de 2)
-- ----------------------------------------------------------------------------
-- El formulario y la consulta pública dejan de leer y escribir `applications`
-- directamente: usan estas funciones, que exigen el código (y el documento).
--
-- Esta migración solo AGREGA funciones; el sitio anterior sigue funcionando.
-- El acceso directo se cierra en la 00038, que se aplica DESPUÉS de publicar el
-- frontend que usa estas funciones.
-- ============================================================================

-- ── Auxiliares (no se exponen en la API) ─────────────────────────────────────

-- Columnas que el público puede diligenciar. Nunca estado, códigos ni campos internos.
CREATE OR REPLACE FUNCTION public.public_form_columns()
  RETURNS text[]
  LANGUAGE sql
  STABLE
  SET search_path = public
AS $$
  SELECT array_agg(column_name::text ORDER BY ordinal_position)
  FROM information_schema.columns
  WHERE table_schema = 'public'
    AND table_name = 'applications'
    AND (
      starts_with(column_name, 'student_')
      OR starts_with(column_name, 'cosigner_')
      OR column_name IN (
        'credit_study_receipt_number', 'credit_study_payment_date', 'credit_study_amount',
        'credit_plan', 'semester_value', 'initial_payment', 'number_of_installments',
        'payment_day_of_month',
        'initial_payment_receipt_number', 'initial_payment_date', 'initial_payment_amount'
      )
    );
$$;

-- Código de 6 caracteres sin 0/O/1/I, único frente a solicitudes y borradores.
CREATE OR REPLACE FUNCTION public.generate_application_code()
  RETURNS text
  LANGUAGE plpgsql
  VOLATILE
  SET search_path = public
AS $$
DECLARE
  v_chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_code  text;
BEGIN
  FOR attempt IN 1..20 LOOP
    -- Los primeros 6 bytes de un UUID v4 son aleatorios (generador criptográfico)
    v_bytes := uuid_send(gen_random_uuid());
    SELECT string_agg(substr(v_chars, (get_byte(v_bytes, i) & 31) + 1, 1), '')
      INTO v_code
      FROM generate_series(0, 5) AS i;

    IF NOT EXISTS (
      SELECT 1 FROM applications WHERE application_code = v_code OR draft_code = v_code
    ) THEN
      RETURN v_code;
    END IF;
  END LOOP;
  RAISE EXCEPTION 'No se pudo generar un código único';
END;
$$;

-- Crea (p_draft_code NULL) o actualiza un borrador con los datos del formulario.
-- Devuelve el código resultante, o NULL si el borrador no existe o ya no es editable.
CREATE OR REPLACE FUNCTION public.write_public_application(
  p_data       jsonb,
  p_draft_code text,
  p_submit     boolean,
  p_step       integer
)
  RETURNS text
  LANGUAGE plpgsql
  SET search_path = public
AS $$
DECLARE
  v_cols   text;
  v_code   text;
  v_result text;
BEGIN
  SELECT string_agg(quote_ident(c), ', ') INTO v_cols
  FROM unnest(public_form_columns()) AS c
  WHERE p_data ? c;

  IF v_cols IS NULL THEN
    RAISE EXCEPTION 'La solicitud no contiene datos';
  END IF;

  -- Al guardar un borrador existente se conserva su código; al enviar se genera otro
  v_code := CASE
    WHEN p_draft_code IS NOT NULL AND NOT p_submit THEN p_draft_code
    ELSE generate_application_code()
  END;

  IF p_draft_code IS NULL THEN
    EXECUTE format(
      'INSERT INTO applications (application_code, is_draft, draft_code, draft_current_step, status, %1$s)
       SELECT $2, NOT $3, CASE WHEN $3 THEN NULL ELSE $2 END, CASE WHEN $3 THEN NULL ELSE $4 END,
              CASE WHEN $3 THEN ''en_revision'' ELSE ''borrador'' END, %1$s
       FROM jsonb_populate_record(NULL::applications, $1)
       RETURNING application_code', v_cols)
    INTO v_result USING p_data, v_code, p_submit, p_step;
  ELSE
    EXECUTE format(
      'UPDATE applications SET
         application_code = $2, is_draft = NOT $3,
         draft_code = CASE WHEN $3 THEN NULL ELSE $2 END,
         draft_current_step = CASE WHEN $3 THEN NULL ELSE $4 END,
         status = CASE WHEN $3 THEN ''en_revision'' ELSE ''borrador'' END,
         (%1$s) = (SELECT %1$s FROM jsonb_populate_record(NULL::applications, $1))
       WHERE draft_code = $5 AND is_draft AND status = ''borrador''
       RETURNING application_code', v_cols)
    INTO v_result USING p_data, v_code, p_submit, p_step, p_draft_code;
  END IF;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.public_form_columns() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.generate_application_code() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.write_public_application(jsonb, text, boolean, integer) FROM PUBLIC, anon, authenticated;

-- ── Funciones públicas ───────────────────────────────────────────────────────

-- Guarda un borrador nuevo o existente. Devuelve su código (NULL si no es editable).
CREATE OR REPLACE FUNCTION public.save_application_draft(
  p_data         jsonb,
  p_draft_code   text DEFAULT NULL,
  p_current_step integer DEFAULT NULL
)
  RETURNS text
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT write_public_application(p_data, p_draft_code, false, p_current_step);
$$;

-- Envía una solicitud, nueva o a partir de un borrador. Devuelve el código de
-- la solicitud (NULL si el borrador no existe o ya fue enviado).
CREATE OR REPLACE FUNCTION public.submit_application(
  p_data       jsonb,
  p_draft_code text DEFAULT NULL
)
  RETURNS text
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT write_public_application(p_data, p_draft_code, true, NULL);
$$;

-- Recupera un borrador por su código. De uno cancelado solo informa el estado.
CREATE OR REPLACE FUNCTION public.get_application_draft(p_draft_code text)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT CASE
    WHEN a.status = 'cancelado' THEN jsonb_build_object('status', a.status)
    ELSE (
      SELECT jsonb_object_agg(f.key, f.value)
      FROM jsonb_each(to_jsonb(a)) AS f
      WHERE f.key = ANY (public_form_columns() || ARRAY['status', 'draft_current_step'])
    )
  END
  FROM applications a
  WHERE a.draft_code = p_draft_code
    AND a.is_draft
    AND a.status IN ('borrador', 'cancelado');
$$;

-- Consulta pública: exige código Y documento del estudiante. No devuelve campos
-- internos (asignación, notas, Plan Especial, eliminación, enlaces de firma).
CREATE OR REPLACE FUNCTION public.get_application_status(
  p_application_code text,
  p_student_document text
)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT jsonb_object_agg(f.key, f.value)
  FROM applications a, jsonb_each(to_jsonb(a)) AS f
  WHERE a.application_code = p_application_code
    AND a.student_document_number = p_student_document
    AND f.key = ANY (public_form_columns() || ARRAY[
      'application_code', 'status', 'rejection_reason', 'financed_amount',
      'amortization_schedule', 'created_at', 'updated_at'
    ]);
$$;

REVOKE ALL ON FUNCTION public.save_application_draft(jsonb, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.submit_application(jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_application_draft(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_application_status(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_application_draft(jsonb, text, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_application(jsonb, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_application_draft(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_application_status(text, text) TO anon, authenticated;
