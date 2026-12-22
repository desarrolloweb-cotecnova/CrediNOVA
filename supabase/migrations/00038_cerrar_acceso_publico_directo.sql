-- ============================================================================
-- 00038 · Cierra el acceso público directo a solicitudes y OTP  (PASO 2 de 2)
-- ----------------------------------------------------------------------------
-- ⚠️ Aplicar SOLO cuando el frontend que usa las funciones de la 00037 ya esté
--    publicado. Con el sitio anterior, el formulario y la consulta fallarían.
--
-- El personal interno conserva sus políticas (rol authenticated + perfil activo).
-- ============================================================================

-- 1. Elimina toda política de applications y otps que incluya al público. Se
--    buscan por rol y no por nombre, por si producción difiere del repositorio.
--    Los OTP solo los usan las Edge Functions, con service_role.
DO $$
DECLARE
  v_policy record;
BEGIN
  FOR v_policy IN
    SELECT tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('applications', 'otps')
      AND roles && ARRAY['anon', 'public']::name[]
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', v_policy.policyname, v_policy.tablename);
  END LOOP;
END;
$$;

ALTER TABLE public.applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.otps ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.applications, public.otps FROM anon;

-- 2. Cualquier cuenta con sesión podía insertar su propio perfil interno con el
--    rol y estado que quisiera (p. ej. admin activo) y así ver las solicitudes.
--    Los perfiles los crean el trigger handle_new_internal_user() y la Edge
--    Function create-internal-user, que no necesitan esta política.
DROP POLICY IF EXISTS "Usuarios autenticados pueden crear su propio perfil" ON public.internal_users;
