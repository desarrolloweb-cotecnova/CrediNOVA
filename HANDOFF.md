# HANDOFF — CrediNOVA

Documento de traspaso. Estado al **12 de diciembre de 2026**, preparado para
continuar el desarrollo desde la nueva cuenta de Claude
(`desarrolloweb@cotecnova.edu.co`), separada de las actividades de Rectoría.

Arquitectura, comandos, esquema, roles y RLS: ver **[CLAUDE.md](CLAUDE.md)**.

Fuentes de este documento: código y migraciones de la rama por defecto
(`claude/credinova-migration-supabase-pqe2iu`, commit `82b7117`), la rama
`claude/supabase-vercel-integration-te0u7q` (commit `8d3493c`), los PR #1–#10,
`MIGRACION_CREDINOVA.md` y `docs/MIGRACION.md` (rama te0u7q). Lo que no se pudo
confirmar desde el repositorio está marcado **por verificar**.

---

## 1. Estado de la aplicación

**CrediNOVA está en producción** en `https://credinova.cotecnova.edu.co`
(Vercel + Supabase propio `ufsfugrwlujelofodnlt`), según `docs/MIGRACION.md`
(actualizado el 27-07-2026). La migración desde Medo.dev está **terminada**:
esquema aplicado, datos importados y verificados campo por campo (15
programas, 18 solicitudes, 50 verificaciones, 31 cambios de estado).

| Módulo | Ruta | Estado |
|---|---|---|
| Landing + guía del proceso | `/` | ✅ Operativo |
| Nueva solicitud (secciones A–F, borrador con código, correo de confirmación) | `/solicitud/nueva` | ✅ Operativo. `[te0u7q]` validaciones y advertencias extra del formulario |
| Recuperar borrador por código | `/solicitud/recuperar-borrador` | ✅ Operativo |
| Consultar solicitud (código + documento) y ver solicitud | `/solicitud/consultar`, `/solicitud/:codigo` | ✅ Operativo — desde la `00037` va por RPC y exige el documento (pendiente de desplegar, §2.2) |
| PDF de autorizaciones (Sección F) | `public/documents/…pdf` | ✅ Corregido (PR #4/#5) |
| Login Google @cotecnova.edu.co + 2FA TOTP obligatorio | `/admin/login`, `/auth/callback` | ✅ Operativo |
| Caducidad de sesión a 8 h | (global) | ✅ En el cliente — ⚠️ falta en el servidor (§2.3) |
| Panel / dashboard | `/admin/dashboard` | ✅ Operativo |
| Solicitudes: listado con pestañas por estado y "Requiere Rector" | `/admin/solicitudes` | ✅ Operativo (PR #3) |
| Detalle: verificación por secciones, cambio de estado, amortización, enlaces ZapSign, avance automático a Aprobado | `/admin/solicitudes/:id` | ✅ Operativo (PR #10 corrigió solicitudes atascadas) |
| Edición de secciones A–E por Admin/Rector + auditoría de cambios | `/admin/solicitudes/:id` | ✅ Código en la rama por defecto (PR #9) — migración `00035_plan_especial…` **por verificar en producción** |
| Plan Especial (1–3 cuotas, aprobación del Rector, correo) | `/admin/solicitudes/:id` | ✅ Código (PR #9) — mismas dependencias que la fila anterior |
| Eliminación de solicitudes (gestor solicita, admin/rector aprueba) | `/admin/solicitudes/:id` | ✅ Operativo |
| Reportes + exportación Excel | `/admin/reportes` | ✅ Operativo |
| Costos de estudio y programas académicos | `/admin/costos-estudio`, `/admin/programas` | ✅ Operativo |
| Usuarios y permisos (activar, rol) | `/admin/usuarios` | ✅ Operativo — Edge Functions de alta/baja ya validan el rol en el código (pendiente de desplegar, §2.2). `[te0u7q]` botón de reset de 2FA |
| Configuración de correo (envío de prueba) | `/admin/configuracion-correo` | ✅ Operativo si los secrets de Resend están cargados (**por verificar**) |
| Monitoreo de Supabase | `/admin/monitoreo-supabase` | ✅ Operativo |
| Mi Perfil, Verificación en dos pasos, Cuenta pendiente | `/admin/perfil`, `/admin/seguridad` | `[solo te0u7q]` — no existen en la rama por defecto |
| Aviso de hora de vencimiento de sesión en el menú | (global) | 🟡 PR #7 abierto, sin mergear |
| Keepalive de Supabase (Vercel Cron + GitHub Actions + pg_cron) | `/api/keepalive` | ✅ En la rama por defecto (PR #8). Funciona solo si esa rama es la desplegada (§2.1) |
| Verificación OTP por correo (Brevo) | — | ⏸️ Funciones desplegadas pero el diálogo no se usa en ninguna página |

Últimos trabajos (más reciente primero): cierre del acceso público a las
tablas y validación de rol en `create-internal-user`/`delete-internal-user`
(migración `00037`, 12-12-2026, **sin desplegar**); notas de verificación editables y
avance automático tras guardar la amortización (PR #10, 11-12-2026); edición
de secciones C–E, Plan Especial y auditoría (PR #9, 11-12-2026); keepalive
externo y restricción de `monitor_*` (PR #8, 17-11-2026); pestañas de estado y
PDF de la Sección F (PR #3–#6, 06-08-2026); caducidad de sesión 8 h (PR #2).

---

## 2. Pendientes

### 2.1 Bloqueante: dos líneas de desarrollo divergentes

Desde el commit `9db7e89` (27-07-2026) el trabajo se partió en dos ramas:

| | `claude/credinova-migration-supabase-pqe2iu` | `claude/supabase-vercel-integration-te0u7q` |
|---|---|---|
| Rol en GitHub | **Rama por defecto** | Rama con PR #1 abierto contra la por defecto |
| Commits propios | 14 (PR #2, #3, #4, #8, #9, #10) | 17 (marca, Mi Perfil, 2FA, cuenta pendiente, reset-user-mfa, dominio propio, validaciones, Resend robusto, PR #5 y #6) |
| Migraciones propias | `00034_restrict_monitor_functions`, `00035_plan_especial_y_auditoria` | `00034_remove_seeded_password_users`, `00035_allow_users_update_own_name`, `00036_admin_revoke_user_sessions` + correcciones a `00005` y `00015` |
| Keepalive externo | Sí (`api/keepalive.js`, `vercel.json` con cron, workflow) | No |
| `.mcp.json`, `docs/MIGRACION.md` | No | Sí |

Evidencia contradictoria sobre **qué rama publica Vercel**: el PR #5
(06-08-2026) afirma que producción se construía desde **te0u7q**, y el PR #6
dice que el *Production Branch* de Vercel apuntaba a la **por defecto** y pide
cambiarlo a mano. Los PR #8–#10 se mergearon luego en la por defecto. **Por
verificar** en Vercel → proyecto `credinova` → Settings → Git → Production
Branch, y en el último deployment.

Pasos recomendados:
- [ ] Confirmar la rama de producción en Vercel (arriba).
- [ ] Confirmar qué migraciones están en producción. Consultas sugeridas (SQL
      Editor o MCP de Supabase):
      `select version, name from supabase_migrations.schema_migrations order by 1;`
      y comprobar que existan `applications.special_plan_status`, la tabla
      `application_change_log`, y las funciones `apply_special_plan`,
      `update_my_full_name`, `admin_revoke_user_sessions`, y que
      `monitor_get_db_size` no sea ejecutable por `anon`.
- [ ] Unificar ramas: mergear la por defecto en te0u7q (o al revés) resolviendo
      `AdminApplicationDetailPage.tsx`, `AdminLayout.tsx`, `applications.ts`,
      `vercel.json` (conservar el cron y la exclusión de `/api/`), `send-email*`.
- [ ] Al unificar, llevar también `00037_cerrar_acceso_publico.sql` y los
      cambios de `src/services/applications.ts` y de las Edge Functions
      `create-internal-user`/`delete-internal-user` (no chocan con te0u7q).
- [ ] Renumerar las migraciones de la rama por defecto al unificar:
      `00034_restrict_monitor_functions` → `00037_…` y
      `00035_plan_especial_y_auditoria` → `00038_…` (solo el nombre del
      archivo; si ya están aplicadas, no re-ejecutarlas), y llevar a la rama
      unificada las correcciones de `00005` y `00015`.
- [ ] Dejar una sola rama principal (opcional: renombrarla a `main`) y
      configurarla como rama por defecto en GitHub y *Production Branch* en Vercel.
- [ ] Cerrar o actualizar el PR #1 (te0u7q → por defecto) y el PR #7.

### 2.2 Seguridad

Corregido en el código el 12-12-2026 (migración `00037_cerrar_acceso_publico.sql`
+ Edge Functions + `src/services/applications.ts`), **pendiente de desplegar**:

- [x] `create-internal-user` y `delete-internal-user` no validaban al llamador: ahora
      exigen JWT de un admin/rector activo; alta solo `@cotecnova.edu.co`;
      nadie puede borrarse a sí mismo.
- [x] `applications` legible/modificable por `anon` sin el documento: anon ya
      no tiene políticas; el formulario usa RPC SECURITY DEFINER que generan el
      código en el servidor, solo escriben una lista blanca de columnas
      (`applicant_editable_columns()`) y exigen código + documento para consultar.
- [x] `otps` legible por `anon`: sin políticas (solo service_role).
- [x] Catálogos escribibles por cualquier autenticado (incluso inactivo):
      ahora solo usuario interno activo. Bucket `public-documents`: solo admin/rector.
- [x] Política INSERT de la propia fila en `internal_users`: eliminada.
- [x] Política DELETE de `applications` con el rol `administrador`: eliminada.
- [x] Tablas heredadas (`payment_plans`, `phone_validations`, `audit_logs`,
      `application_history`): solo personal interno.

Verificado reproduciendo todas las migraciones en un Postgres 16 local y
probando como `anon`, usuario inactivo, gestor y admin; `pnpm typecheck`,
`pnpm build` y `biome lint` en verde. Las Edge Functions se validaron solo
sintácticamente (sin acceso a `deno.land` no se pudo hacer `deno check`).

Para desplegar (en este orden, lo más seguido posible, porque el frontend
anterior deja de crear/consultar solicitudes en cuanto se aplica la `00037`, y el
frontend nuevo no funciona hasta que la migración esté aplicada):
- [ ] Desplegar las Edge Functions:
      `supabase functions deploy create-internal-user delete-internal-user`.
- [ ] Aplicar `00037_cerrar_acceso_publico.sql` en Supabase (SQL Editor o MCP).
- [ ] Publicar el frontend (merge en la rama de producción, ver §2.1). Si la
      rama desplegada es te0u7q, primero hay que llevarle estos cambios.
- [ ] Probar en producción: nueva solicitud, guardar/recuperar/enviar
      borrador, consulta con código + documento, alta y baja de un usuario.

Sigue pendiente:
- [ ] `send-email` / `send-email-test` / `send-otp` se pueden invocar sin
      sesión: riesgo de abuso del envío de correos. Valorar exigir sesión
      interna en `send-email-test` y limitar destinatarios/frecuencia en `send-email`.
- [ ] `send-otp`/`verify-otp` y la tabla `otps` no se usan: eliminarlas.

### 2.3 Configuración (fuera del código)
- [ ] **Time-box de sesiones en el servidor**: Supabase → Authentication →
      Sessions → *Time-box user sessions* = `8 hours` (inactividad vacío).
      Ver `docs/SEGURIDAD_SESIONES.md`.
- [ ] **Secrets de Edge Functions** (`RESEND_API_KEY`, `RESEND_FROM_EMAIL`,
      `BREVO_API_KEY`): `docs/MIGRACION.md` los dejó como pendientes el
      27-07-2026 — **por verificar** si ya se cargaron (probar desde
      *Configuración Correo*).
- [ ] **Keepalive**: si la rama desplegada tiene `api/keepalive.js`, verificar
      en Vercel → Settings → Cron Jobs; cargar en GitHub → Settings → Secrets
      and variables → Actions los secrets `SUPABASE_URL` y `SUPABASE_ANON_KEY`
      (**por verificar**) y ejecutar el workflow a mano una vez.
- [ ] **Conexión GitHub ↔ Vercel**: el 27-07-2026 faltaba (despliegues por CLI);
      los PR #5/#6 hablan de despliegue desde ramas, así que probablemente ya
      existe — **por verificar**.
- [ ] Revisar en Supabase → Auth: proveedor Email deshabilitado, Google
      activo, MFA TOTP habilitado, Site URL y Redirect URLs al dominio vigente.
- [ ] Solicitud **78FY9Y**: el número de recibo trae una fecha (`18/06/2026`);
      pendiente de revisión del gestor (según `docs/MIGRACION.md`).

### 2.4 Código / deuda técnica
- [ ] `supabase/schema.sql` es el volcado de **Medo**, no el estado actual.
      Regenerarlo con `supabase db dump --schema public` o eliminarlo.
- [ ] `00005_fix_rls_policies.sql` en la rama por defecto **rompe** una
      instalación desde cero (`credit_study_costs.is_active` no existe); la
      corrección está en te0u7q.
- [ ] Políticas duplicadas/redundantes heredadas (p. ej. dos SELECT en
      `academic_programs`, dos INSERT en `payment_plans`); limpiar al endurecer RLS.
- [ ] Tablas sin uso: `otps`, `application_history`, `phone_validations`,
      `payment_plans`, `audit_logs`; funciones `get_user_profile`,
      `is_active_admin`; Edge Functions `send-otp`/`verify-otp`;
      `OTPVerificationDialog.tsx`; `src/lib/cloudinary-loader.ts`.
- [ ] Cloudinary: `VITE_CLOUDINARY_*` están en `.env.example` y en la
      documentación, pero **ningún código las lee** (la carga de documentos se
      eliminó en `00014`). Retirarlas o documentar su uso futuro.
- [ ] Quitar dependencias heredadas de Medo (`miaoda-auth-react`,
      `miaoda-react-devkit`, `miaoda-sc-plugin`) y reglas `.rules/` si no se usan.
- [ ] `README.md`: lista `pnpm lint` (no existe) y Cloudinary como servicio en
      uso; `supabase/secrets/required.json` tiene secrets duplicados (corregido en te0u7q).
- [ ] `src/services/auth.ts` conserva `register`/`login` por contraseña sin uso.
- [ ] `AdminApplicationDetailPage.tsx` tiene ≈3.300 líneas; dividir por secciones.
- [ ] No hay pruebas automatizadas ni CI; solo `pnpm typecheck` + `pnpm build`.
- [ ] ZapSign no está integrado por API (enlaces pegados a mano). Integración
      opcional a futuro.

### 2.5 Migración a la nueva cuenta de Claude
- [ ] Conectar el GitHub de la nueva cuenta y dar acceso a la app de Claude al
      repo `desarrolloweb-cotecnova/CrediNOVA`.
- [ ] Crear en la nueva cuenta un **entorno de Claude Code** con las
      variables `SUPABASE_ACCESS_TOKEN` y `VERCEL_TOKEN` (tokens **nuevos**, a
      nombre de la nueva cuenta) y red permitida a `api.supabase.com` y
      `api.vercel.com`.
- [ ] El `VERCEL_TOKEN` del entorno actual de Rectoría **ya no es válido**
      (la API respondió `invalidToken` el 12-12-2026): generar uno nuevo con
      alcance al team `credinova-3371`.
- [ ] Revocar los tokens antiguos asociados a la sesión de Rectoría una vez la
      nueva cuenta funcione (Supabase → Account → Access Tokens; Vercel →
      Account → Tokens).
- [ ] Llevar `.mcp.json` a la rama principal al unificar (hoy solo está en te0u7q).
- [ ] Confirmar que `desarrolloweb@cotecnova.edu.co` siga siendo admin activo en
      `internal_users` (el trigger lo trata como cuenta de arranque) — **por verificar**.
- [ ] Las cuentas de Vercel (`credinova@cotecnova.edu.co`), Supabase (org
      Cotecnova), Google Cloud (cliente OAuth), Resend, Brevo, ZapSign y
      Cloudinary siguen a nombre de sus dueños actuales; decidir si se
      transfieren o comparten con la nueva cuenta.

---

## 3. Decisiones tomadas

| Decisión | Motivo |
|---|---|
| Salir de Medo.dev a Supabase propio + Vercel | Control de datos, costos y despliegue. |
| Reusar el proyecto Supabase `CrediNOVA` ya existente (us-west-2) en vez de crear uno nuevo | Estaba vacío; evitaba otro proyecto en el plan Free. |
| Autorización por RLS y Edge Functions; sin backend propio | Simplicidad; la regla vive junto a los datos. |
| Login **solo con Google** (`hd=cotecnova.edu.co`, consentimiento Interno) y proveedor Email deshabilitado | Cuentas institucionales; elimina contraseñas (se borró la función `auth-login` con contraseña-backdoor). |
| 2FA TOTP obligatorio (MFA nativo de Supabase, AAL2) | Requisito de seguridad institucional, igual que en CampusNOVA. |
| Cuentas nuevas por Google entran `gestor` **inactivas**; excepciones: primer usuario y `desarrolloweb@` | Nadie del dominio obtiene acceso solo por iniciar sesión; evita el problema del huevo y la gallina. |
| Borrar los usuarios sembrados con contraseña (`00034_remove…`, te0u7q) | Sus columnas de token en NULL provocaban HTTP 500 en GoTrue. |
| Roles `admin`/`gestor`/`rector`; `rector` con los mismos permisos que `admin` | Rectoría opera el sistema; los nombres antiguos (`administrador`, `aprobador`) se migraron en `00030`. |
| Sesión con tope absoluto de 8 h (no por inactividad) | Obliga a re-autenticarse cada día sin cortar la jornada. Mismo valor en CampusNOVA, DocuNOVA y ParkiNOVA. |
| Plan Especial solo interno, por RPC SECURITY DEFINER + trigger de protección | Que no se pueda asignar desde el formulario público ni saltarse la aprobación del Rector. |
| Si el Admin asigna el Plan Especial queda pendiente; si lo asigna el Rector queda aprobado; al rechazar se restaura el plan anterior | Control del Rector sobre condiciones excepcionales sin perder el plan original. |
| Auditoría automática campo a campo (`application_change_log`) por trigger | Trazabilidad de la edición de secciones por Admin/Rector. |
| Edición de secciones solo en `en_revision`/`requiere_ajustes`; Sección F de solo lectura | Lo aprobado o firmado no se altera. |
| Aprobación automática cuando todas las secciones cumplen **y** la amortización está completa | Evitar aprobar sin plan de pagos. |
| Eliminación en dos pasos (gestor solicita, admin/rector aprueba vía Edge Function) | Borrar es irreversible y requiere service role. |
| PDF de autorizaciones servido con la app (`public/documents/`) | Dejar de depender del bucket y del proyecto Supabase (causaba 404). |
| Keepalive externo (Vercel Cron diario + GitHub Actions cada 2 días) | Supabase Free pausa por falta de actividad externa; `pg_cron` no cuenta. |
| `monitor_*` solo ejecutables por `service_role` | Exponían métricas internas a visitantes sin sesión. |
| ZapSign sin integración API (enlaces manuales) | Heredado de Medo; suficiente para el volumen actual. |
| Correo con Resend (eventos) y Brevo (OTP); cuentas reutilizadas de Medo | Minimizar cambios en la migración. |

---

## 4. Variables de entorno (solo nombres)

### Frontend (Vercel → Environment Variables y `.env` local)
| Variable | Uso |
|---|---|
| `VITE_SUPABASE_URL` | URL del proyecto Supabase |
| `VITE_SUPABASE_ANON_KEY` | Clave pública anon |
| `VITE_CLOUDINARY_CLOUD_NAME` | Declarada en `.env.example`; **sin uso en el código** |
| `VITE_CLOUDINARY_UPLOAD_PRESET` | Declarada en `.env.example`; **sin uso en el código** |

### Servidor de Vercel (`api/keepalive.js`)
| Variable | Uso |
|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Opcionales; si faltan usa las `VITE_*` |
| `CRON_SECRET` | Opcional; si existe, solo Vercel Cron puede invocar `/api/keepalive` |

### GitHub Actions (Settings → Secrets and variables → Actions)
| Variable | Uso |
|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Workflow `supabase-keepalive.yml` |

### Edge Functions (Supabase → Edge Functions → Secrets)
| Variable | Uso |
|---|---|
| `RESEND_API_KEY` | `send-email`, `send-email-test` |
| `RESEND_FROM_EMAIL` | Remitente de Resend (si falta usa una dirección por defecto del código) |
| `BREVO_API_KEY` | `send-otp` (sin ella devuelve los códigos en la respuesta, modo desarrollo) |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` | Inyectadas automáticamente por Supabase; no definirlas a mano |

### Auth (Supabase → Authentication → Providers → Google)
| Variable | Uso |
|---|---|
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Cliente OAuth de Google Cloud Console (URI de redirección `https://<ref>.supabase.co/auth/v1/callback`) |

### Entorno de Claude Code
| Variable | Uso |
|---|---|
| `SUPABASE_ACCESS_TOKEN` | Servidor MCP de Supabase (`.mcp.json`) y Management API |
| `VERCEL_TOKEN` | API/CLI de Vercel para revisar proyectos y despliegues (el actual está vencido) |

---

## 5. Ecosistema NOVA

CrediNOVA comparte políticas (Google @cotecnova.edu.co, 2FA obligatorio,
sesión de 8 h, cuentas pendientes de activación) con CampusNOVA, DocuNOVA,
ParkiNOVA y GestiNOVA. Cada uno vive en su propio repositorio con su propio
`HANDOFF.md`; el estado de la **migración de GestiNOVA** se documenta en el
repositorio de GestiNOVA, no aquí.
