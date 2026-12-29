-- ============================================================================
-- 00040 · Novedad "Un solo deudor" (autorización del Rector)
-- ----------------------------------------------------------------------------
-- Algunas solicitudes se autorizan solo con el deudor principal (estudiante).
-- El formulario público exige deudor solidario, así que en esos casos el
-- estudiante repite sus datos. Esta novedad deja constancia de la autorización
-- y hace que los documentos de garantía salgan con una sola firma.
--
-- 1. Columnas single_debtor_* (quién la pidió, justificación, decisión).
-- 2. Funciones seguras:
--      request_single_debtor() → personal interno la solicita (queda pendiente);
--                                si lo hace el Rector queda aprobada.
--      review_single_debtor()  → solo el Rector aprueba o rechaza.
--      remove_single_debtor()  → Administrador/Rector la retiran.
-- 3. Trigger de protección: los campos solo cambian por esas funciones; con la
--    novedad pendiente la solicitud no avanza, y no se aprueba una solicitud
--    cuyo deudor solidario es el mismo estudiante sin autorización del Rector.
-- 4. La auditoría ignora estos campos (tienen su propio historial).
-- 5. La consulta pública indica si la solicitud tiene un solo deudor.
-- ============================================================================

-- ── 1. Columnas ──────────────────────────────────────────────────────────────
ALTER TABLE applications
  ADD COLUMN IF NOT EXISTS single_debtor_status text
    CHECK (single_debtor_status IN ('pendiente_rector', 'aprobado_rector', 'rechazado_rector')),
  ADD COLUMN IF NOT EXISTS single_debtor_justification text,
  ADD COLUMN IF NOT EXISTS single_debtor_requested_by text,
  ADD COLUMN IF NOT EXISTS single_debtor_requested_at timestamptz,
  ADD COLUMN IF NOT EXISTS single_debtor_reviewed_by text,
  ADD COLUMN IF NOT EXISTS single_debtor_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS single_debtor_review_notes text;

COMMENT ON COLUMN applications.single_debtor_status IS
  'Novedad "un solo deudor": pendiente_rector | aprobado_rector | rechazado_rector. NULL = con deudor solidario';

-- ── 2. Funciones ─────────────────────────────────────────────────────────────

-- Auxiliar: deja la Sección B (deudor solidario) con el resultado de la decisión
CREATE OR REPLACE FUNCTION public.set_cosigner_verification(
  p_application_id uuid,
  p_status         text,
  p_notes          text
)
  RETURNS void
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path = public
AS $$
  INSERT INTO application_verifications
    (application_id, section_name, verification_status, notes, verified_by, verified_at, updated_at)
  VALUES (p_application_id, 'cosigner', p_status, p_notes, auth.uid(), now(), now())
  ON CONFLICT (application_id, section_name) DO UPDATE SET
    verification_status = EXCLUDED.verification_status,
    notes               = EXCLUDED.notes,
    verified_by         = EXCLUDED.verified_by,
    verified_at         = EXCLUDED.verified_at,
    updated_at          = EXCLUDED.updated_at;
$$;

-- Auxiliar: ¿queda algo más por decidir para el Rector?
CREATE OR REPLACE FUNCTION public.has_other_rector_pending(p_application_id uuid)
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM application_verifications
    WHERE application_id = p_application_id
      AND verification_status = 'requiere_aprobacion_rector'
  ) OR EXISTS (
    SELECT 1 FROM applications
    WHERE id = p_application_id
      AND credit_plan = 'especial'
      AND special_plan_status = 'pendiente_rector'
  );
$$;

CREATE OR REPLACE FUNCTION public.request_single_debtor(
  p_application_id uuid,
  p_justification  text
)
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_role   text := public.current_internal_role();
  v_email  text;
  v_app    applications%ROWTYPE;
  v_reason text := trim(COALESCE(p_justification, ''));
  v_status text;
BEGIN
  IF v_role IS NULL OR v_role NOT IN ('admin', 'gestor', 'rector') THEN
    RAISE EXCEPTION 'Solo el personal interno puede solicitar la novedad de un solo deudor';
  END IF;

  SELECT email INTO v_email FROM internal_users WHERE id = auth.uid();

  SELECT * INTO v_app FROM applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solicitud no encontrada';
  END IF;

  -- También en "aprobado": los documentos aún no se han enviado a firma
  IF v_app.status NOT IN ('en_revision', 'requiere_ajustes', 'aprobado') THEN
    RAISE EXCEPTION 'La novedad de un solo deudor solo se puede solicitar antes de enviar los documentos a firma';
  END IF;

  IF v_app.single_debtor_status IN ('pendiente_rector', 'aprobado_rector') THEN
    RAISE EXCEPTION 'La solicitud ya tiene registrada la novedad de un solo deudor';
  END IF;

  IF v_reason = '' THEN
    RAISE EXCEPTION 'La justificación es obligatoria';
  END IF;

  v_status := CASE WHEN v_role = 'rector' THEN 'aprobado_rector' ELSE 'pendiente_rector' END;

  PERFORM set_config('credinova.via_rpc', 'on', true);

  IF v_role = 'rector' THEN
    PERFORM set_cosigner_verification(p_application_id, 'autorizado_rector',
      'Un solo deudor autorizado por el Rector. ' || v_reason);
  END IF;

  UPDATE applications SET
    single_debtor_status        = v_status,
    single_debtor_justification = v_reason,
    single_debtor_requested_by  = v_email,
    single_debtor_requested_at  = now(),
    single_debtor_reviewed_by   = CASE WHEN v_role = 'rector' THEN v_email END,
    single_debtor_reviewed_at   = CASE WHEN v_role = 'rector' THEN now() END,
    single_debtor_review_notes  = CASE WHEN v_role = 'rector' THEN 'Autorizado directamente por el Rector' END,
    has_rector_pending          = v_status = 'pendiente_rector' OR has_other_rector_pending(p_application_id),
    updated_at                  = now()
  WHERE id = p_application_id;

  INSERT INTO application_status_history (application_id, previous_status, new_status, changed_by, notes)
  VALUES (p_application_id, v_app.status, v_app.status, auth.uid(),
    CASE WHEN v_role = 'rector'
      THEN 'Un solo deudor AUTORIZADO por el Rector. Justificación: '
      ELSE 'Novedad "un solo deudor" — pendiente autorización del Rector. Justificación: '
    END || v_reason);

  PERFORM set_config('credinova.via_rpc', 'off', true);
  RETURN v_status;
END;
$$;

CREATE OR REPLACE FUNCTION public.review_single_debtor(
  p_application_id uuid,
  p_approve        boolean,
  p_notes          text DEFAULT NULL
)
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_email  text;
  v_app    applications%ROWTYPE;
  v_notes  text := NULLIF(trim(COALESCE(p_notes, '')), '');
  v_status text;
  v_new    text;
BEGIN
  IF public.current_internal_role() IS DISTINCT FROM 'rector' THEN
    RAISE EXCEPTION 'Solo el Rector puede autorizar o rechazar la novedad de un solo deudor';
  END IF;

  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Indique si autoriza o rechaza la novedad';
  END IF;

  SELECT email INTO v_email FROM internal_users WHERE id = auth.uid();

  SELECT * INTO v_app FROM applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solicitud no encontrada';
  END IF;

  IF v_app.single_debtor_status IS DISTINCT FROM 'pendiente_rector'
     OR v_app.status NOT IN ('en_revision', 'requiere_ajustes', 'aprobado') THEN
    RAISE EXCEPTION 'Esta solicitud no tiene una novedad de un solo deudor pendiente de autorización';
  END IF;

  IF NOT p_approve AND v_notes IS NULL THEN
    RAISE EXCEPTION 'Indique el motivo del rechazo';
  END IF;

  v_status := CASE WHEN p_approve THEN 'aprobado_rector' ELSE 'rechazado_rector' END;
  -- Al rechazar se necesita un deudor solidario: la solicitud vuelve a ajustes
  v_new := CASE WHEN p_approve THEN v_app.status ELSE 'requiere_ajustes' END;

  PERFORM set_config('credinova.via_rpc', 'on', true);

  PERFORM set_cosigner_verification(
    p_application_id,
    CASE WHEN p_approve THEN 'autorizado_rector' ELSE 'no_cumple' END,
    CASE WHEN p_approve
      THEN 'Un solo deudor autorizado por el Rector.' || COALESCE(' ' || v_notes, '')
      ELSE 'El Rector no autorizó un solo deudor; se requiere deudor solidario. ' || v_notes
    END
  );

  UPDATE applications SET
    status                     = v_new,
    single_debtor_status       = v_status,
    single_debtor_reviewed_by  = v_email,
    single_debtor_reviewed_at  = now(),
    single_debtor_review_notes = v_notes,
    has_rector_pending         = has_other_rector_pending(p_application_id),
    updated_at                 = now()
  WHERE id = p_application_id;

  INSERT INTO application_status_history (application_id, previous_status, new_status, changed_by, notes)
  VALUES (p_application_id, v_app.status, v_new, auth.uid(),
    CASE WHEN p_approve
      THEN 'Un solo deudor AUTORIZADO por el Rector' || COALESCE('. Observaciones: ' || v_notes, '')
      ELSE 'Un solo deudor RECHAZADO por el Rector — se requiere deudor solidario. Motivo: ' || v_notes
    END);

  PERFORM set_config('credinova.via_rpc', 'off', true);
  RETURN v_status;
END;
$$;

-- Retira la novedad (p. ej. apareció un deudor solidario). La Sección B debe
-- verificarse de nuevo, así que una solicitud aprobada regresa a revisión.
CREATE OR REPLACE FUNCTION public.remove_single_debtor(p_application_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_role text := public.current_internal_role();
  v_app  applications%ROWTYPE;
  v_new  text;
BEGIN
  IF v_role IS NULL OR v_role NOT IN ('admin', 'rector') THEN
    RAISE EXCEPTION 'Solo el Administrador o el Rector pueden retirar la novedad de un solo deudor';
  END IF;

  SELECT * INTO v_app FROM applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solicitud no encontrada';
  END IF;

  IF v_app.single_debtor_status IS NULL
     OR v_app.single_debtor_status = 'rechazado_rector'
     OR v_app.status NOT IN ('en_revision', 'requiere_ajustes', 'aprobado') THEN
    RAISE EXCEPTION 'No hay una novedad de un solo deudor que se pueda retirar';
  END IF;

  v_new := CASE WHEN v_app.status = 'aprobado' THEN 'en_revision' ELSE v_app.status END;

  PERFORM set_config('credinova.via_rpc', 'on', true);

  DELETE FROM application_verifications
  WHERE application_id = p_application_id AND section_name = 'cosigner';

  UPDATE applications SET
    status                      = v_new,
    single_debtor_status        = NULL,
    single_debtor_justification = NULL,
    single_debtor_requested_by  = NULL,
    single_debtor_requested_at  = NULL,
    single_debtor_reviewed_by   = NULL,
    single_debtor_reviewed_at   = NULL,
    single_debtor_review_notes  = NULL,
    has_rector_pending          = has_other_rector_pending(p_application_id),
    updated_at                  = now()
  WHERE id = p_application_id;

  INSERT INTO application_status_history (application_id, previous_status, new_status, changed_by, notes)
  VALUES (p_application_id, v_app.status, v_new, auth.uid(),
    'Se retiró la novedad "un solo deudor" — la solicitud requiere deudor solidario');

  PERFORM set_config('credinova.via_rpc', 'off', true);
END;
$$;

REVOKE ALL ON FUNCTION public.set_cosigner_verification(uuid, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.has_other_rector_pending(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.request_single_debtor(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.review_single_debtor(uuid, boolean, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.remove_single_debtor(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_single_debtor(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_single_debtor(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.remove_single_debtor(uuid) TO authenticated;

-- ── 3. Trigger de protección ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.guard_single_debtor()
  RETURNS trigger
  LANGUAGE plpgsql
  SET search_path = public
AS $$
DECLARE
  v_via_rpc boolean := COALESCE(current_setting('credinova.via_rpc', true), '') = 'on';
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.single_debtor_status IS NOT NULL THEN
      RAISE EXCEPTION 'La novedad de un solo deudor solo puede asignarse internamente';
    END IF;
    RETURN NEW;
  END IF;

  IF NOT v_via_rpc AND (
       NEW.single_debtor_status        IS DISTINCT FROM OLD.single_debtor_status
    OR NEW.single_debtor_justification IS DISTINCT FROM OLD.single_debtor_justification
    OR NEW.single_debtor_requested_by  IS DISTINCT FROM OLD.single_debtor_requested_by
    OR NEW.single_debtor_requested_at  IS DISTINCT FROM OLD.single_debtor_requested_at
    OR NEW.single_debtor_reviewed_by   IS DISTINCT FROM OLD.single_debtor_reviewed_by
    OR NEW.single_debtor_reviewed_at   IS DISTINCT FROM OLD.single_debtor_reviewed_at
    OR NEW.single_debtor_review_notes  IS DISTINCT FROM OLD.single_debtor_review_notes
  ) THEN
    RAISE EXCEPTION 'La novedad de un solo deudor solo se modifica desde la Sección B de la solicitud';
  END IF;

  -- Pendiente: siempre visible para el Rector y sin avanzar hasta que decida
  IF NEW.single_debtor_status = 'pendiente_rector' THEN
    NEW.has_rector_pending := true;
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('aprobado', 'pendiente_firma') THEN
      RAISE EXCEPTION 'La novedad de un solo deudor está pendiente de autorización del Rector';
    END IF;
  END IF;

  -- El estudiante no puede ser su propio deudor solidario sin autorización
  IF NEW.status = 'aprobado' AND OLD.status IS DISTINCT FROM 'aprobado'
     AND NEW.single_debtor_status IS DISTINCT FROM 'aprobado_rector'
     AND regexp_replace(COALESCE(NEW.student_document_number, ''), '\W', '', 'g') <> ''
     AND regexp_replace(NEW.student_document_number, '\W', '', 'g')
       = regexp_replace(COALESCE(NEW.cosigner_document_number, ''), '\W', '', 'g') THEN
    RAISE EXCEPTION 'El deudor solidario es el mismo estudiante: solicite la novedad de un solo deudor en la Sección B';
  END IF;

  RETURN NEW;
END;
$$;

-- El nombre va después de trg_guard_special_plan en orden alfabético (así se
-- ejecutan): aquel puede recalcular has_rector_pending sin conocer esta novedad.
DROP TRIGGER IF EXISTS trg_guard_un_solo_deudor ON applications;
CREATE TRIGGER trg_guard_un_solo_deudor
  BEFORE INSERT OR UPDATE ON applications
  FOR EACH ROW EXECUTE FUNCTION public.guard_single_debtor();

-- ── 4. Auditoría (igual a la 00035, sin los campos single_debtor_*) ──────────
CREATE OR REPLACE FUNCTION public.log_application_changes()
  RETURNS trigger
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path = public
AS $$
DECLARE
  v_user  internal_users%ROWTYPE;
  v_old   jsonb := to_jsonb(OLD);
  v_new   jsonb := to_jsonb(NEW);
  v_key   text;
BEGIN
  -- Solo se auditan los cambios hechos por usuarios internos autenticados
  SELECT * INTO v_user FROM internal_users WHERE id = auth.uid();
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  FOR v_key IN SELECT jsonb_object_keys(v_new) LOOP
    -- Campos técnicos o que ya tienen su propio historial
    CONTINUE WHEN starts_with(v_key, 'single_debtor_') OR v_key IN (
      'updated_at', 'status', 'has_rector_pending',
      'special_plan_status', 'special_plan_justification',
      'special_plan_requested_by', 'special_plan_requested_at',
      'special_plan_reviewed_by', 'special_plan_reviewed_at',
      'special_plan_review_notes', 'special_plan_previous'
    );
    IF (v_old -> v_key) IS DISTINCT FROM (v_new -> v_key) THEN
      INSERT INTO application_change_log
        (application_id, field_name, old_value, new_value, changed_by, changed_by_email, changed_by_role)
      VALUES
        (NEW.id, v_key, v_old ->> v_key, v_new ->> v_key, v_user.id, v_user.email, v_user.role);
    END IF;
  END LOOP;

  RETURN NEW;
END;
$$;

-- ── 5. Consulta pública: solo indica si hay un único deudor autorizado ───────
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
      || jsonb_build_object('single_debtor',
           COALESCE(bool_or(a.single_debtor_status = 'aprobado_rector'), false))
  FROM applications a, jsonb_each(to_jsonb(a)) AS f
  WHERE a.application_code = p_application_code
    AND a.student_document_number = p_student_document
    AND f.key = ANY (public_form_columns() || ARRAY[
      'application_code', 'status', 'rejection_reason', 'financed_amount',
      'amortization_schedule', 'created_at', 'updated_at'
    ]);
$$;
