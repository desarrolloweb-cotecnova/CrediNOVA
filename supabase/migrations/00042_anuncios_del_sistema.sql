-- ============================================================================
-- 00042 · Anuncios del sistema
-- ----------------------------------------------------------------------------
-- Avisos que aparecen en la campana de la cabecera del panel.
--
-- - Lectura: personal interno activo. Los anuncios vencidos solo los ven
--   administrador y rector, para poder editarlos o eliminarlos.
-- - Crear, editar y eliminar: administrador y rector (is_admin()).
--
-- No modifica tablas existentes. Se puede ejecutar antes o después de publicar
-- el sitio: sin esta tabla, la campana solo indica que no pudo cargar anuncios.
-- ============================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.system_announcements (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title      text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  body       text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 2000),
  type       text NOT NULL DEFAULT 'informativo'
             CHECK (type IN ('informativo', 'novedad', 'importante')),
  -- Último día en que se muestra (hora de Colombia); NULL = sin vencimiento
  expires_on date,
  created_by uuid DEFAULT auth.uid() REFERENCES public.internal_users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.system_announcements ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.system_announcements FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.system_announcements TO authenticated;

DROP POLICY IF EXISTS "Personal interno lee anuncios" ON public.system_announcements;
CREATE POLICY "Personal interno lee anuncios" ON public.system_announcements
  FOR SELECT TO authenticated USING (
    public.is_admin()
    OR (
      public.current_internal_role() IS NOT NULL
      AND (expires_on IS NULL OR expires_on >= (now() AT TIME ZONE 'America/Bogota')::date)
    )
  );

DROP POLICY IF EXISTS "Administradores crean anuncios" ON public.system_announcements;
CREATE POLICY "Administradores crean anuncios" ON public.system_announcements
  FOR INSERT TO authenticated WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Administradores editan anuncios" ON public.system_announcements;
CREATE POLICY "Administradores editan anuncios" ON public.system_announcements
  FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Administradores eliminan anuncios" ON public.system_announcements;
CREATE POLICY "Administradores eliminan anuncios" ON public.system_announcements
  FOR DELETE TO authenticated USING (public.is_admin());

COMMIT;
