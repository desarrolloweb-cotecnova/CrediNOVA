-- ============================================================================
-- 00037 · Cierra el acceso anónimo directo a las tablas y endurece la RLS
-- ----------------------------------------------------------------------------
-- PROBLEMAS QUE RESUELVE
--  1. `applications`: la política "consultar con código y documento" solo
--     exigía que esas columnas no fueran nulas, así que cualquier visitante sin
--     sesión podía leer TODAS las solicitudes (datos personales y financieros
--     del estudiante y del deudor). Los borradores se podían leer y modificar
--     sin conocer su código, y el INSERT anónimo aceptaba cualquier columna
--     (p. ej. status = 'aprobado').
--  2. `otps`: anon podía leer, crear y modificar todos los códigos OTP.
--  3. `internal_users`: cualquier autenticado podía insertar su propia fila
--     (con rol y estado a su elección) si el trigger de alta no la creaba.
--  4. Catálogos (`academic_programs`, `credit_study_costs`), tablas heredadas
--     (`payment_plans`, `phone_validations`, `audit_logs`,
--     `application_history`) y el bucket `public-documents` eran escribibles
--     por cualquier autenticado, incluso con la cuenta inactiva.
--  5. La política DELETE de `applications` usaba el rol inexistente
--     'administrador' (el borrado se hace por la Edge Function delete-application).
--
-- DECISIÓN
--  El formulario público ya no toca la tabla `applications` directamente: lo
--  hace por funciones SECURITY DEFINER que exigen el código (y el documento
--  del estudiante para consultar), generan los códigos en el servidor y solo
--  escriben las columnas que diligencia el solicitante. anon se queda sin
--  ninguna política sobre `applications`.
--  Los catálogos los sigue gestionando cualquier usuario interno ACTIVO (el
--  menú se los muestra también al gestor); el bucket, solo admin/rector.
--
-- CÓMO EJECUTARLA
--  Supabase → SQL Editor (o MCP), DESPUÉS de desplegar el frontend que usa
--  las nuevas RPC (o a la vez): el frontend anterior deja de poder crear y
--  consultar solicitudes en cuanto se aplica. Es idempotente.
-- ============================================================================

-- ── Helper: usuario interno activo (cualquier rol) ───────────────────────────
CREATE OR REPLACE FUNCTION public.is_internal_user()
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.internal_users
    WHERE id = auth.uid() AND is_active = true
  );
$$;

COMMENT ON FUNCTION public.is_internal_user() IS
  'true si el usuario autenticado tiene fila activa en internal_users (admin, gestor o rector).';

-- ── Helper: columnas que puede escribir el solicitante ───────────────────────
-- Lista explícita a propósito: una columna nueva NO queda escribible desde el
-- formulario público hasta que se añada aquí.
CREATE OR REPLACE FUNCTION public.applicant_editable_columns()
  RETURNS text[]
  LANGUAGE sql
  IMMUTABLE
AS $$
  SELECT ARRAY[
    -- Deudor solidario
    'cosigner_full_name', 'cosigner_document_type', 'cosigner_document_number',
    'cosigner_document_expedition_date', 'cosigner_birth_date', 'cosigner_gender',
    'cosigner_marital_status', 'cosigner_dependents', 'cosigner_address',
    'cosigner_neighborhood', 'cosigner_city', 'cosigner_department',
    'cosigner_education_level', 'cosigner_phone', 'cosigner_email',
    'cosigner_occupation', 'cosigner_spouse_name', 'cosigner_spouse_company',
    'cosigner_spouse_company_address', 'cosigner_spouse_company_phone',
    'cosigner_company', 'cosigner_company_address', 'cosigner_company_city',
    'cosigner_company_phone', 'cosigner_position', 'cosigner_company_extension',
    'cosigner_contract_type', 'cosigner_hire_date', 'cosigner_income',
    'cosigner_monthly_expenses', 'cosigner_family_reference_name',
    'cosigner_family_reference_phone', 'cosigner_personal_reference_name',
    'cosigner_personal_reference_phone', 'cosigner_commercial_reference_name',
    'cosigner_commercial_reference_phone', 'cosigner_main_supplier_name',
    'cosigner_main_supplier_phone', 'cosigner_main_client_name',
    'cosigner_main_client_phone',
    -- Estudiante
    'student_full_name', 'student_document_type', 'student_document_number',
    'student_document_expedition_date', 'student_birth_date', 'student_phone',
    'student_email', 'student_address', 'student_neighborhood', 'student_city',
    'student_department', 'student_program', 'student_semester', 'student_shift',
    'student_works', 'student_company_name', 'student_salary',
    'student_company_address', 'student_company_phone',
    'student_relationship_to_cosigner',
    -- Pago del estudio de crédito
    'credit_study_receipt_number', 'credit_study_payment_date', 'credit_study_amount',
    -- Plan de crédito (el trigger guard_special_plan impide 'especial')
    'credit_plan', 'semester_value', 'initial_payment', 'number_of_installments',
    'payment_day_of_month',
    -- Pago de la cuota inicial
    'initial_payment_receipt_number', 'initial_payment_date', 'initial_payment_amount',
    -- Autorizaciones
    'student_authorization_accepted', 'cosigner_authorization_accepted'
  ]::text[];
$$;

-- ── Helper: escribe en una fila solo las columnas permitidas presentes ───────
CREATE OR REPLACE FUNCTION public.write_applicant_data(p_id uuid, p_data jsonb)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_set text;
BEGIN
  IF p_data IS NULL OR jsonb_typeof(p_data) <> 'object' THEN
    RETURN;
  END IF;

  SELECT string_agg(format('%I = r.%I', k, k), ', ')
    INTO v_set
    FROM jsonb_object_keys(p_data) AS k
   WHERE k = ANY (public.applicant_editable_columns());

  IF v_set IS NULL THEN
    RETURN;
  END IF;

  EXECUTE format(
    'UPDATE public.applications a SET %s, updated_at = now()
       FROM jsonb_populate_record(NULL::public.applications, $1) r
      WHERE a.id = $2',
    v_set
  ) USING p_data, p_id;
END;
$$;

-- ── Helper: código único de 6 caracteres (sin 0/O/1/I) ───────────────────────
-- Usa los bytes de gen_random_uuid() (aleatorio criptográfico): el código de
-- borrador es lo único que protege un borrador.
CREATE OR REPLACE FUNCTION public.new_application_code()
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_code  text;
  i       int;
BEGIN
  FOR attempt IN 1..20 LOOP
    v_bytes := uuid_send(gen_random_uuid());
    v_code := '';
    FOR i IN 0..5 LOOP
      v_code := v_code || substr(v_chars, 1 + (get_byte(v_bytes, i) % 32), 1);
    END LOOP;
    IF NOT EXISTS (
      SELECT 1 FROM applications
      WHERE application_code = v_code OR draft_code = v_code
    ) THEN
      RETURN v_code;
    END IF;
  END LOOP;
  RAISE EXCEPTION 'No se pudo generar un código único';
END;
$$;

REVOKE ALL ON FUNCTION public.applicant_editable_columns() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.write_applicant_data(uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.new_application_code() FROM PUBLIC, anon, authenticated;

-- ── RPC públicas del formulario ──────────────────────────────────────────────

-- Envía una solicitud nueva (sin borrador previo).
CREATE OR REPLACE FUNCTION public.submit_application(p_data jsonb)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_code text := public.new_application_code();
  v_id   uuid;
BEGIN
  INSERT INTO applications (application_code, status, is_draft)
  VALUES (v_code, 'en_revision', false)
  RETURNING id INTO v_id;

  PERFORM public.write_applicant_data(v_id, p_data);

  RETURN jsonb_build_object('id', v_id, 'application_code', v_code);
END;
$$;

-- Crea (p_draft_code NULL) o actualiza un borrador. Devuelve el código.
CREATE OR REPLACE FUNCTION public.save_application_draft(
  p_draft_code text,
  p_data       jsonb,
  p_step       integer DEFAULT NULL
)
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_code text;
  v_id   uuid;
BEGIN
  IF p_draft_code IS NULL OR btrim(p_draft_code) = '' THEN
    v_code := public.new_application_code();
    INSERT INTO applications (application_code, draft_code, status, is_draft, draft_current_step)
    VALUES (v_code, v_code, 'borrador', true, p_step)
    RETURNING id INTO v_id;
  ELSE
    v_code := upper(btrim(p_draft_code));
    UPDATE applications
       SET draft_current_step = p_step
     WHERE draft_code = v_code AND is_draft = true
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'Borrador no encontrado o ya enviado';
    END IF;
  END IF;

  PERFORM public.write_applicant_data(v_id, p_data);
  RETURN v_code;
END;
$$;

-- Recupera un borrador por su código.
CREATE OR REPLACE FUNCTION public.get_application_draft(p_draft_code text)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT to_jsonb(a)
    FROM applications a
   WHERE a.draft_code = upper(btrim(p_draft_code))
     AND a.is_draft = true;
$$;

-- Convierte un borrador en solicitud (estado en_revision, código nuevo).
CREATE OR REPLACE FUNCTION public.finalize_application_draft(p_draft_code text, p_data jsonb)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_id   uuid;
  v_code text;
BEGIN
  SELECT id INTO v_id
    FROM applications
   WHERE draft_code = upper(btrim(p_draft_code)) AND is_draft = true
   FOR UPDATE;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'No se encontró el borrador o ya fue finalizado anteriormente';
  END IF;

  PERFORM public.write_applicant_data(v_id, p_data);

  v_code := public.new_application_code();
  UPDATE applications SET
    application_code   = v_code,
    is_draft           = false,
    draft_code         = NULL,
    draft_current_step = NULL,
    status             = 'en_revision',
    updated_at         = now()
  WHERE id = v_id;

  RETURN jsonb_build_object('id', v_id, 'application_code', v_code);
END;
$$;

-- Consulta pública: exige código de solicitud Y documento del estudiante.
-- Se omiten los campos internos (quién pidió/revisó, solicitud de eliminación).
CREATE OR REPLACE FUNCTION public.get_application_public(p_code text, p_document text)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT to_jsonb(a) - ARRAY[
           'assigned_to', 'deletion_requested_at', 'deletion_requested_by',
           'special_plan_requested_by', 'special_plan_reviewed_by',
           'special_plan_previous'
         ]
    FROM applications a
   WHERE a.application_code = upper(btrim(p_code))
     AND a.student_document_number = btrim(p_document)
     AND a.is_draft = false
     AND btrim(coalesce(p_document, '')) <> '';
$$;

REVOKE ALL ON FUNCTION public.submit_application(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.save_application_draft(text, jsonb, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_application_draft(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finalize_application_draft(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_application_public(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_application(jsonb) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_application_draft(text, jsonb, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_application_draft(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_application_draft(text, jsonb) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_application_public(text, text) TO anon, authenticated;

-- ── applications: sin acceso anónimo directo ─────────────────────────────────
DROP POLICY IF EXISTS "Cualquiera puede crear solicitudes" ON applications;
DROP POLICY IF EXISTS "Usuarios pueden consultar sus solicitudes con código y documento" ON applications;
DROP POLICY IF EXISTS "Usuarios pueden recuperar borradores con código" ON applications;
DROP POLICY IF EXISTS "Usuarios pueden finalizar borradores con código" ON applications;
DROP POLICY IF EXISTS "Solo administradores pueden eliminar solicitudes" ON applications;
-- Quedan: SELECT y UPDATE para usuarios internos activos (00005).

-- ── otps: solo las Edge Functions (service_role) ─────────────────────────────
DROP POLICY IF EXISTS "Cualquiera puede insertar OTPs" ON otps;
DROP POLICY IF EXISTS "Cualquiera puede leer OTPs" ON otps;
DROP POLICY IF EXISTS "Cualquiera puede actualizar OTPs" ON otps;

-- ── internal_users: las filas las crea el trigger o la Edge Function ─────────
DROP POLICY IF EXISTS "Usuarios autenticados pueden crear su propio perfil" ON internal_users;

-- ── academic_programs: lectura pública de activos; escritura personal interno
DROP POLICY IF EXISTS "Solo usuarios autenticados pueden insertar programas" ON academic_programs;
DROP POLICY IF EXISTS "Solo usuarios autenticados pueden actualizar programas" ON academic_programs;
DROP POLICY IF EXISTS "Solo usuarios autenticados pueden eliminar programas" ON academic_programs;
DROP POLICY IF EXISTS "Usuarios internos activos pueden crear programas" ON academic_programs;
DROP POLICY IF EXISTS "Usuarios internos activos pueden actualizar programas" ON academic_programs;
DROP POLICY IF EXISTS "Cualquiera puede ver programas académicos activos" ON academic_programs; -- duplicada
DROP POLICY IF EXISTS "Personal interno crea programas" ON academic_programs;
DROP POLICY IF EXISTS "Personal interno actualiza programas" ON academic_programs;
DROP POLICY IF EXISTS "Personal interno elimina programas" ON academic_programs;
CREATE POLICY "Personal interno crea programas" ON academic_programs
  FOR INSERT TO authenticated WITH CHECK (public.is_internal_user());
CREATE POLICY "Personal interno actualiza programas" ON academic_programs
  FOR UPDATE TO authenticated USING (public.is_internal_user()) WITH CHECK (public.is_internal_user());
CREATE POLICY "Personal interno elimina programas" ON academic_programs
  FOR DELETE TO authenticated USING (public.is_internal_user());
-- Quedan: "Cualquiera puede ver programas activos" (public) y
-- "Usuarios autenticados pueden ver todos los programas".

-- ── credit_study_costs: lectura pública; escritura personal interno ──────────
DROP POLICY IF EXISTS "Solo usuarios autenticados pueden gestionar costos" ON credit_study_costs;
DROP POLICY IF EXISTS "Usuarios internos activos pueden crear costos" ON credit_study_costs;
DROP POLICY IF EXISTS "Usuarios internos activos pueden actualizar costos" ON credit_study_costs;
DROP POLICY IF EXISTS "Cualquiera puede ver costos de estudio activos" ON credit_study_costs; -- duplicada
DROP POLICY IF EXISTS "Personal interno crea costos" ON credit_study_costs;
DROP POLICY IF EXISTS "Personal interno actualiza costos" ON credit_study_costs;
DROP POLICY IF EXISTS "Personal interno elimina costos" ON credit_study_costs;
CREATE POLICY "Personal interno crea costos" ON credit_study_costs
  FOR INSERT TO authenticated WITH CHECK (public.is_internal_user());
CREATE POLICY "Personal interno actualiza costos" ON credit_study_costs
  FOR UPDATE TO authenticated USING (public.is_internal_user()) WITH CHECK (public.is_internal_user());
CREATE POLICY "Personal interno elimina costos" ON credit_study_costs
  FOR DELETE TO authenticated USING (public.is_internal_user());
-- Queda: "Cualquiera puede ver costos de estudio" (public).

-- ── Tablas heredadas sin uso en la UI: solo personal interno ─────────────────
DROP POLICY IF EXISTS "Cualquiera puede ver planes de pago" ON payment_plans;
DROP POLICY IF EXISTS "Usuarios internos pueden ver planes de pago" ON payment_plans;
DROP POLICY IF EXISTS "Usuarios internos pueden insertar planes de pago" ON payment_plans;
DROP POLICY IF EXISTS "Usuarios internos pueden actualizar planes de pago" ON payment_plans;
DROP POLICY IF EXISTS "Personal interno ve planes de pago" ON payment_plans;
CREATE POLICY "Personal interno ve planes de pago" ON payment_plans
  FOR SELECT TO authenticated USING (public.is_internal_user());
-- Quedan: INSERT/UPDATE "Usuarios internos activos pueden crear/actualizar planes" (00005).

DROP POLICY IF EXISTS "Cualquiera puede crear validaciones de teléfono" ON phone_validations;
DROP POLICY IF EXISTS "Cualquiera puede leer validaciones de teléfono" ON phone_validations;
DROP POLICY IF EXISTS "Usuarios internos pueden ver validaciones" ON phone_validations;
DROP POLICY IF EXISTS "Usuarios internos pueden insertar validaciones" ON phone_validations;
DROP POLICY IF EXISTS "Usuarios internos pueden actualizar validaciones" ON phone_validations;
DROP POLICY IF EXISTS "Personal interno gestiona validaciones" ON phone_validations;
CREATE POLICY "Personal interno gestiona validaciones" ON phone_validations
  FOR ALL TO authenticated USING (public.is_internal_user()) WITH CHECK (public.is_internal_user());

DROP POLICY IF EXISTS "Sistema puede crear logs de auditoría" ON audit_logs;
DROP POLICY IF EXISTS "Usuarios internos pueden insertar logs" ON audit_logs;
DROP POLICY IF EXISTS "Personal interno registra logs" ON audit_logs;
CREATE POLICY "Personal interno registra logs" ON audit_logs
  FOR INSERT TO authenticated WITH CHECK (public.is_internal_user());

DROP POLICY IF EXISTS "Usuarios internos pueden insertar historial" ON application_history;
-- Quedan: SELECT/INSERT "Usuarios internos activos … historial" (00005).

-- ── Storage: bucket public-documents, escritura solo admin/rector ────────────
DROP POLICY IF EXISTS "Authenticated users can upload public documents" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can update public documents" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can delete public documents" ON storage.objects;
DROP POLICY IF EXISTS "Admin sube documentos públicos" ON storage.objects;
DROP POLICY IF EXISTS "Admin actualiza documentos públicos" ON storage.objects;
DROP POLICY IF EXISTS "Admin elimina documentos públicos" ON storage.objects;
CREATE POLICY "Admin sube documentos públicos" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'public-documents' AND public.is_admin());
CREATE POLICY "Admin actualiza documentos públicos" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'public-documents' AND public.is_admin())
  WITH CHECK (bucket_id = 'public-documents' AND public.is_admin());
CREATE POLICY "Admin elimina documentos públicos" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'public-documents' AND public.is_admin());
-- Queda: lectura pública "Public documents are publicly accessible".
