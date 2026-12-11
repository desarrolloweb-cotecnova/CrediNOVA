-- ============================================================================
-- 00035 · Plan Especial (uso interno) + auditoría de cambios en solicitudes
-- ----------------------------------------------------------------------------
-- 1. Nuevo valor de plan 'especial' (solo asignable por Administrador/Rector,
--    nunca desde el formulario público).
-- 2. Columnas de trazabilidad del Plan Especial (quién lo pidió, justificación,
--    aprobación del Rector y plan anterior para poder revertirlo).
-- 3. Funciones seguras:
--      apply_special_plan()   → Administrador/Rector cambian a Plan Especial.
--                               Si lo hace el Administrador queda
--                               "pendiente aprobación Rector"; si lo hace el
--                               Rector queda aprobado de inmediato.
--      review_special_plan()  → solo el Rector aprueba o rechaza (al rechazar
--                               se restaura el plan anterior).
-- 4. Trigger de protección: el Plan Especial solo se puede asignar o cambiar
--    por medio de esas funciones, y una solicitud con Plan Especial pendiente
--    no puede pasar a "aprobado".
-- 5. Tabla application_change_log + trigger que registra cada campo que un
--    usuario interno modifica (quién, cuándo, valor anterior y nuevo).
-- ============================================================================

-- ── 1. Nuevo valor de plan ────────────────────────────────────────────────────
ALTER TABLE applications DROP CONSTRAINT IF EXISTS applications_credit_plan_check;
ALTER TABLE applications
  ADD CONSTRAINT applications_credit_plan_check
  CHECK (credit_plan IN ('50/50', '20/80', 'especial'));

-- ── 2. Columnas de trazabilidad del Plan Especial ────────────────────────────
ALTER TABLE applications
  ADD COLUMN IF NOT EXISTS special_plan_status text
    CHECK (special_plan_status IN ('pendiente_rector', 'aprobado_rector', 'rechazado_rector')),
  ADD COLUMN IF NOT EXISTS special_plan_justification text,
  ADD COLUMN IF NOT EXISTS special_plan_requested_by text,
  ADD COLUMN IF NOT EXISTS special_plan_requested_at timestamptz,
  ADD COLUMN IF NOT EXISTS special_plan_reviewed_by text,
  ADD COLUMN IF NOT EXISTS special_plan_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS special_plan_review_notes text,
  ADD COLUMN IF NOT EXISTS special_plan_previous jsonb;

COMMENT ON COLUMN applications.special_plan_status IS
  'Estado de aprobación del Plan Especial: pendiente_rector | aprobado_rector | rechazado_rector';
COMMENT ON COLUMN applications.special_plan_previous IS
  'Plan anterior (plan, cuota inicial, cuotas, saldo, amortización) para restaurarlo si el Rector rechaza';

-- ── Helper: rol del usuario autenticado ──────────────────────────────────────
CREATE OR REPLACE FUNCTION public.current_internal_role()
  RETURNS text
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path = public
AS $$
  SELECT role FROM public.internal_users
  WHERE id = auth.uid() AND is_active = true;
$$;

-- ── 3a. Aplicar / modificar el Plan Especial ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.apply_special_plan(
  p_application_id         uuid,
  p_semester_value         numeric,
  p_initial_payment        numeric,
  p_number_of_installments integer,
  p_financed_amount        numeric,
  p_payment_day_of_month   smallint,
  p_justification          text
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
  v_status text;
  v_note   text;
BEGIN
  IF v_role IS NULL OR v_role NOT IN ('admin', 'rector') THEN
    RAISE EXCEPTION 'Solo el Administrador o el Rector pueden asignar el Plan Especial';
  END IF;

  SELECT email INTO v_email FROM internal_users WHERE id = auth.uid();

  SELECT * INTO v_app FROM applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solicitud no encontrada';
  END IF;

  IF v_app.status NOT IN ('en_revision', 'requiere_ajustes') THEN
    RAISE EXCEPTION 'El plan solo se puede modificar con la solicitud En revisión o Requiere ajustes';
  END IF;

  IF p_justification IS NULL OR length(trim(p_justification)) = 0 THEN
    RAISE EXCEPTION 'La justificación del Plan Especial es obligatoria';
  END IF;

  IF p_number_of_installments IS NULL OR p_number_of_installments < 1 OR p_number_of_installments > 3 THEN
    RAISE EXCEPTION 'El Plan Especial admite entre 1 y 3 cuotas';
  END IF;

  IF p_payment_day_of_month IS NOT NULL AND p_payment_day_of_month NOT IN (1, 15) THEN
    RAISE EXCEPTION 'El día de pago debe ser 1 o 15';
  END IF;

  IF p_semester_value IS NULL OR p_semester_value <= 0 THEN
    RAISE EXCEPTION 'El valor del semestre debe ser mayor que cero';
  END IF;

  IF p_initial_payment IS NULL OR p_initial_payment < 0 THEN
    RAISE EXCEPTION 'La cuota inicial no puede ser negativa';
  END IF;

  IF p_financed_amount IS NULL OR p_financed_amount <= 0 THEN
    RAISE EXCEPTION 'El saldo financiado debe ser mayor que cero';
  END IF;

  IF p_initial_payment + p_financed_amount > p_semester_value THEN
    RAISE EXCEPTION 'La cuota inicial más el saldo financiado no puede superar el valor del semestre';
  END IF;

  v_status := CASE WHEN v_role = 'rector' THEN 'aprobado_rector' ELSE 'pendiente_rector' END;

  PERFORM set_config('credinova.via_rpc', 'on', true);

  UPDATE applications SET
    -- Guardar el plan anterior solo la primera vez que se pasa a Plan Especial
    special_plan_previous = CASE
      WHEN v_app.credit_plan <> 'especial' THEN jsonb_build_object(
        'credit_plan',            v_app.credit_plan,
        'semester_value',         v_app.semester_value,
        'initial_payment',        v_app.initial_payment,
        'number_of_installments', v_app.number_of_installments,
        'financed_amount',        v_app.financed_amount,
        'payment_day_of_month',   v_app.payment_day_of_month,
        'amortization_schedule',  v_app.amortization_schedule
      )
      ELSE v_app.special_plan_previous
    END,
    credit_plan                = 'especial',
    semester_value             = p_semester_value,
    initial_payment            = p_initial_payment,
    number_of_installments     = p_number_of_installments,
    financed_amount            = p_financed_amount,
    payment_day_of_month       = COALESCE(p_payment_day_of_month, v_app.payment_day_of_month),
    -- La tabla de amortización se borra para diligenciarla de nuevo a mano
    amortization_schedule      = NULL,
    special_plan_status        = v_status,
    special_plan_justification = trim(p_justification),
    special_plan_requested_by  = v_email,
    special_plan_requested_at  = now(),
    special_plan_reviewed_by   = CASE WHEN v_role = 'rector' THEN v_email ELSE NULL END,
    special_plan_reviewed_at   = CASE WHEN v_role = 'rector' THEN now() ELSE NULL END,
    special_plan_review_notes  = CASE WHEN v_role = 'rector' THEN 'Asignado directamente por el Rector' ELSE NULL END,
    has_rector_pending         = CASE WHEN v_status = 'pendiente_rector' THEN true ELSE has_rector_pending END,
    updated_at                 = now()
  WHERE id = p_application_id;

  v_note := CASE
    WHEN v_role = 'rector'
      THEN 'Plan Especial asignado por el Rector (aprobado). Justificación: ' || trim(p_justification)
    ELSE 'Plan Especial asignado por el Administrador — pendiente aprobación Rector. Justificación: ' || trim(p_justification)
  END;

  INSERT INTO application_status_history (application_id, previous_status, new_status, changed_by, notes)
  VALUES (p_application_id, v_app.status, v_app.status, auth.uid(), v_note);

  PERFORM set_config('credinova.via_rpc', 'off', true);
  RETURN v_status;
END;
$$;

-- ── 3b. Revisión del Rector ──────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.review_special_plan(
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
  v_role   text := public.current_internal_role();
  v_email  text;
  v_app    applications%ROWTYPE;
  v_prev   jsonb;
  v_rector_verif boolean;
  v_note   text;
BEGIN
  IF v_role IS DISTINCT FROM 'rector' THEN
    RAISE EXCEPTION 'Solo el Rector puede aprobar o rechazar el Plan Especial';
  END IF;

  SELECT email INTO v_email FROM internal_users WHERE id = auth.uid();

  SELECT * INTO v_app FROM applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solicitud no encontrada';
  END IF;

  IF v_app.credit_plan <> 'especial' OR v_app.special_plan_status IS DISTINCT FROM 'pendiente_rector' THEN
    RAISE EXCEPTION 'Esta solicitud no tiene un Plan Especial pendiente de aprobación';
  END IF;

  IF NOT p_approve AND (p_notes IS NULL OR length(trim(p_notes)) = 0) THEN
    RAISE EXCEPTION 'Indique el motivo del rechazo';
  END IF;

  -- ¿Quedan otras secciones pendientes del Rector?
  SELECT EXISTS (
    SELECT 1 FROM application_verifications
    WHERE application_id = p_application_id
      AND verification_status = 'requiere_aprobacion_rector'
  ) INTO v_rector_verif;

  PERFORM set_config('credinova.via_rpc', 'on', true);

  IF p_approve THEN
    UPDATE applications SET
      special_plan_status       = 'aprobado_rector',
      special_plan_reviewed_by  = v_email,
      special_plan_reviewed_at  = now(),
      special_plan_review_notes = NULLIF(trim(COALESCE(p_notes, '')), ''),
      has_rector_pending        = v_rector_verif,
      updated_at                = now()
    WHERE id = p_application_id;

    v_note := 'Plan Especial APROBADO por el Rector'
      || COALESCE('. Observaciones: ' || NULLIF(trim(COALESCE(p_notes, '')), ''), '');
  ELSE
    v_prev := v_app.special_plan_previous;
    UPDATE applications SET
      credit_plan            = COALESCE(v_prev->>'credit_plan', '50/50'),
      semester_value         = COALESCE((v_prev->>'semester_value')::numeric, semester_value),
      initial_payment        = (v_prev->>'initial_payment')::numeric,
      number_of_installments = (v_prev->>'number_of_installments')::integer,
      financed_amount        = (v_prev->>'financed_amount')::numeric,
      payment_day_of_month   = COALESCE((v_prev->>'payment_day_of_month')::smallint, payment_day_of_month),
      amortization_schedule  = CASE
                                 WHEN v_prev ? 'amortization_schedule'
                                      AND jsonb_typeof(v_prev->'amortization_schedule') = 'array'
                                 THEN v_prev->'amortization_schedule'
                                 ELSE NULL
                               END,
      special_plan_status       = 'rechazado_rector',
      special_plan_reviewed_by  = v_email,
      special_plan_reviewed_at  = now(),
      special_plan_review_notes = trim(p_notes),
      special_plan_previous     = NULL,
      has_rector_pending        = v_rector_verif,
      updated_at                = now()
    WHERE id = p_application_id;

    v_note := 'Plan Especial RECHAZADO por el Rector — se restauró el plan '
      || COALESCE(v_prev->>'credit_plan', '50/50') || '. Motivo: ' || trim(p_notes);
  END IF;

  INSERT INTO application_status_history (application_id, previous_status, new_status, changed_by, notes)
  VALUES (p_application_id, v_app.status, v_app.status, auth.uid(), v_note);

  PERFORM set_config('credinova.via_rpc', 'off', true);
  RETURN CASE WHEN p_approve THEN 'aprobado_rector' ELSE 'rechazado_rector' END;
END;
$$;

REVOKE ALL ON FUNCTION public.apply_special_plan(uuid, numeric, numeric, integer, numeric, smallint, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.review_special_plan(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apply_special_plan(uuid, numeric, numeric, integer, numeric, smallint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_special_plan(uuid, boolean, text) TO authenticated;

-- ── 4. Trigger de protección del Plan Especial ───────────────────────────────
CREATE OR REPLACE FUNCTION public.guard_special_plan()
  RETURNS trigger
  LANGUAGE plpgsql
  SET search_path = public
AS $$
DECLARE
  v_via_rpc boolean := current_setting('credinova.via_rpc', true) = 'on';
BEGIN
  IF v_via_rpc THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.credit_plan = 'especial'
       OR NEW.special_plan_status IS NOT NULL
       OR NEW.special_plan_previous IS NOT NULL THEN
      RAISE EXCEPTION 'El Plan Especial solo puede asignarse internamente';
    END IF;
    RETURN NEW;
  END IF;

  -- Los campos de trazabilidad solo cambian por medio de las funciones
  IF NEW.special_plan_status        IS DISTINCT FROM OLD.special_plan_status
     OR NEW.special_plan_justification IS DISTINCT FROM OLD.special_plan_justification
     OR NEW.special_plan_requested_by  IS DISTINCT FROM OLD.special_plan_requested_by
     OR NEW.special_plan_requested_at  IS DISTINCT FROM OLD.special_plan_requested_at
     OR NEW.special_plan_reviewed_by   IS DISTINCT FROM OLD.special_plan_reviewed_by
     OR NEW.special_plan_reviewed_at   IS DISTINCT FROM OLD.special_plan_reviewed_at
     OR NEW.special_plan_review_notes  IS DISTINCT FROM OLD.special_plan_review_notes
     OR NEW.special_plan_previous      IS DISTINCT FROM OLD.special_plan_previous THEN
    RAISE EXCEPTION 'Los datos del Plan Especial solo se modifican desde la revisión del plan';
  END IF;

  -- Pasar a Plan Especial solo por medio de apply_special_plan()
  IF NEW.credit_plan = 'especial' AND OLD.credit_plan IS DISTINCT FROM 'especial' THEN
    RAISE EXCEPTION 'El Plan Especial solo puede asignarse desde el editor del plan';
  END IF;

  -- Con Plan Especial vigente, sus condiciones solo cambian por apply_special_plan()
  IF NEW.credit_plan = 'especial' AND OLD.credit_plan = 'especial' AND (
       NEW.semester_value         IS DISTINCT FROM OLD.semester_value
    OR NEW.initial_payment        IS DISTINCT FROM OLD.initial_payment
    OR NEW.number_of_installments IS DISTINCT FROM OLD.number_of_installments
    OR NEW.financed_amount        IS DISTINCT FROM OLD.financed_amount
  ) THEN
    RAISE EXCEPTION 'Las condiciones del Plan Especial solo se modifican desde el editor del plan';
  END IF;

  -- Salir del Plan Especial (volver a 50/50 o 20/80): se limpia la marca
  IF OLD.credit_plan = 'especial' AND NEW.credit_plan <> 'especial' THEN
    IF COALESCE(public.current_internal_role(), '') NOT IN ('admin', 'rector') THEN
      RAISE EXCEPTION 'Solo el Administrador o el Rector pueden cambiar el plan';
    END IF;
    NEW.special_plan_status   := NULL;
    NEW.special_plan_previous := NULL;
    NEW.has_rector_pending := EXISTS (
      SELECT 1 FROM application_verifications
      WHERE application_id = NEW.id
        AND verification_status = 'requiere_aprobacion_rector'
    );
  END IF;

  -- Plan Especial pendiente: siempre marcado como pendiente del Rector y
  -- no puede aprobarse la solicitud hasta que el Rector decida.
  IF NEW.special_plan_status = 'pendiente_rector' THEN
    NEW.has_rector_pending := true;
    IF NEW.status = 'aprobado' AND OLD.status IS DISTINCT FROM 'aprobado' THEN
      RAISE EXCEPTION 'La solicitud tiene un Plan Especial pendiente de aprobación del Rector';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_special_plan ON applications;
CREATE TRIGGER trg_guard_special_plan
  BEFORE INSERT OR UPDATE ON applications
  FOR EACH ROW EXECUTE FUNCTION public.guard_special_plan();

-- ── 5. Auditoría de cambios ──────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS application_change_log (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id   uuid NOT NULL REFERENCES applications(id) ON DELETE CASCADE,
  field_name       text NOT NULL,
  old_value        text,
  new_value        text,
  changed_by       uuid REFERENCES auth.users(id),
  changed_by_email text,
  changed_by_role  text,
  changed_at       timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_application_change_log_app
  ON application_change_log (application_id, changed_at DESC);

ALTER TABLE application_change_log ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Usuarios internos pueden ver el registro de cambios" ON application_change_log;
CREATE POLICY "Usuarios internos pueden ver el registro de cambios"
  ON application_change_log FOR SELECT
  TO authenticated
  USING (EXISTS (
    SELECT 1 FROM internal_users u
    WHERE u.id = auth.uid() AND u.is_active = true
      AND u.role IN ('admin', 'gestor', 'rector')
  ));
-- Sin políticas de INSERT/UPDATE/DELETE: solo escribe el trigger.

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
    CONTINUE WHEN v_key IN (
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

DROP TRIGGER IF EXISTS trg_log_application_changes ON applications;
CREATE TRIGGER trg_log_application_changes
  AFTER UPDATE ON applications
  FOR EACH ROW EXECUTE FUNCTION public.log_application_changes();
