-- ============================================================================
-- 00039 · Solo el personal interno modifica programas, matrículas y costos
-- ----------------------------------------------------------------------------
-- Había políticas con condición `true` para cualquier cuenta con sesión, que
-- anulaban las que exigen un perfil interno activo (las políticas permisivas se
-- suman). También había lectura pública en payment_plans y phone_validations.
--
-- - academic_programs y credit_study_costs: la lectura no cambia; crear, editar
--   y eliminar exige un perfil interno activo (admin, rector o gestor).
-- - payment_plans y phone_validations (sin uso hoy): solo personal interno.
--
-- No borra datos ni requiere publicar el sitio.
-- ============================================================================

BEGIN;

-- Se eliminan por tabla y no por nombre, porque producción difiere del repositorio
DO $$
DECLARE
  v_policy record;
BEGIN
  FOR v_policy IN
    SELECT tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND (
        (tablename IN ('academic_programs', 'credit_study_costs') AND cmd <> 'SELECT')
        OR tablename IN ('payment_plans', 'phone_validations')
      )
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', v_policy.policyname, v_policy.tablename);
  END LOOP;
END;
$$;

-- current_internal_role() devuelve NULL si no hay un perfil interno activo
CREATE POLICY "Personal interno crea programas" ON public.academic_programs
  FOR INSERT TO authenticated WITH CHECK (public.current_internal_role() IS NOT NULL);
CREATE POLICY "Personal interno edita programas" ON public.academic_programs
  FOR UPDATE TO authenticated USING (public.current_internal_role() IS NOT NULL);
CREATE POLICY "Personal interno elimina programas" ON public.academic_programs
  FOR DELETE TO authenticated USING (public.current_internal_role() IS NOT NULL);

CREATE POLICY "Personal interno crea costos" ON public.credit_study_costs
  FOR INSERT TO authenticated WITH CHECK (public.current_internal_role() IS NOT NULL);
CREATE POLICY "Personal interno edita costos" ON public.credit_study_costs
  FOR UPDATE TO authenticated USING (public.current_internal_role() IS NOT NULL);
CREATE POLICY "Personal interno elimina costos" ON public.credit_study_costs
  FOR DELETE TO authenticated USING (public.current_internal_role() IS NOT NULL);

CREATE POLICY "Personal interno gestiona planes de pago" ON public.payment_plans
  FOR ALL TO authenticated USING (public.current_internal_role() IS NOT NULL);
CREATE POLICY "Personal interno gestiona validaciones" ON public.phone_validations
  FOR ALL TO authenticated USING (public.current_internal_role() IS NOT NULL);

COMMIT;
