# CLAUDE.md — CrediNOVA

Guía para Claude Code (y para cualquier desarrollador) que trabaje en este
repositorio. Léela antes de tocar código o base de datos. El estado del
proyecto (qué está hecho, qué falta, decisiones y variables de entorno) está en
**[HANDOFF.md](HANDOFF.md)**.

CrediNOVA es la plataforma de **COTECNOVA** (Corporación de Estudios
Tecnológicos del Norte del Valle, Cartago) para gestionar el **crédito
educativo directo**: el estudiante y su deudor solidario diligencian la
solicitud en línea (con borradores recuperables por código), la consultan con
código + documento, y el personal interno la verifica por secciones, define el
plan de pagos y la tabla de amortización, gestiona la firma (ZapSign) y
autoriza la matrícula.

Idioma: **todo en español** — interfaz, comentarios, mensajes de commit,
migraciones y documentación.

> ⚠️ **Lee primero HANDOFF.md §2.1**: el repositorio tiene **dos líneas de
> desarrollo divergentes** (la rama por defecto y la rama
> `claude/supabase-vercel-integration-te0u7q`) con migraciones de número
> repetido. Este documento describe la rama por defecto e indica entre
> corchetes `[solo te0u7q]` lo que existe únicamente en la otra rama.

---

## 1. Arquitectura

```
Navegador (SPA React)
   │  supabase-js (anon key + JWT del usuario, flujo PKCE)
   ▼
Supabase (proyecto "CrediNOVA", ref ufsfugrwlujelofodnlt, us-west-2, plan Free)
   ├─ Postgres + RLS  ← la autorización real vive aquí (ver §6)
   ├─ Auth (solo Google OAuth @cotecnova.edu.co + MFA TOTP obligatorio)
   ├─ Storage (bucket público `public-documents`)
   ├─ pg_cron (job `supabase-keepalive`, complementario)
   └─ Edge Functions (Deno) — operaciones con service_role y envío de correos
Resend  — correos transaccionales (send-email, send-email-test)
Brevo   — correos con códigos OTP (send-otp; flujo hoy sin uso en la UI)
ZapSign — firma electrónica: NO hay integración por API; el personal pega en
          la solicitud los enlaces de firma (zapsign_*_link)
Vercel  — hosting del frontend + Vercel Cron que llama a /api/keepalive
GitHub Actions — keepalive de respaldo cada 2 días
```

- **No hay backend propio.** El frontend habla directo con Supabase; la
  seguridad depende de **RLS** y de las Edge Functions. Las comprobaciones de
  rol del frontend (`isAdmin`, menú) son solo de UX.
- Lo que necesita la `service_role` (crear/editar/borrar usuarios, borrar
  solicitudes, métricas, `[solo te0u7q]` resetear 2FA) va en **Edge Functions**,
  que validan el rol del llamador (salvo las de correo, ver HANDOFF.md §2.2).
- Origen: el proyecto nació en **Medo.dev (miaoda)** y se migró a Supabase
  propio + Vercel en julio de 2026 (`MIGRACION_CREDINOVA.md`). Quedan
  dependencias `miaoda-*` en `package.json` (sin uso en `src/`), reglas
  `.rules/` y tablas heredadas sin uso.
- Dominio de producción: `credinova.cotecnova.edu.co` (alterno
  `credinova-henna.vercel.app`), según `docs/MIGRACION.md` de la rama te0u7q.

### Stack

| Capa | Tecnología |
|---|---|
| UI | React 18, TypeScript, Vite (`rolldown-vite`), TailwindCSS 3, shadcn/ui (Radix) |
| Ruteo | react-router-dom 7 (rutas con `lazy()` en `src/routes.tsx`) |
| Formularios | react-hook-form + zod |
| Gráficas | recharts |
| Excel | xlsx (reportes) |
| Notificaciones UI | sonner (`toast`) |
| Backend | Supabase (`@supabase/supabase-js` **2.103.1 fijada**) |
| Edge Functions | Deno (`std@0.168.0`, `jsr:@supabase/supabase-js@2`) |
| Lint | Biome 2.4.5 (solo linter; formatter desactivado) |
| Typecheck | `tsgo` (`@typescript/native-preview`) |

### Estructura de carpetas

```
src/
├── App.tsx, main.tsx, routes.tsx   # Router + AuthProvider; rutas en routes.tsx (flag `public`)
├── contexts/AuthContext.tsx        # Sesión Google, perfil (internal_users), FULL_ACCESS_ROLES, caducidad 8 h
├── db/supabase.ts                  # Cliente ÚNICO de Supabase (PKCE); falla si faltan las env vars
├── lib/supabase.ts                 # Reexporta db/supabase (compatibilidad de imports)
├── components/
│   ├── ui/                         # shadcn/ui (no editar salvo necesidad)
│   ├── layouts/AdminLayout.tsx     # Layout del panel: menú (Usuarios solo admin/rector)
│   ├── auth/                       # MfaGuard (exige AAL2), enrolar/verificar TOTP
│   ├── common/                     # AdminProtectedRoute, RouteGuard, PageMeta…
│   ├── application/                # Secciones del formulario público (A–F) y diálogos
│   └── admin/                      # EditableField, PlanEditorDialog (Plan Especial)
├── hooks/                          # use-session-expiry, use-debounce, …
├── lib/                            # creditPlan, application-status, applicationFieldLabels,
│                                   # session-policy, mfa, currency, date, assets
├── pages/                          # Públicas: Landing, NewApplication, Consult, ApplicationView,
│                                   # RecoverDraft, AuthCallback
├── pages/admin/                    # Panel: Dashboard, Applications, ApplicationDetail (≈3.300 líneas),
│                                   # Reports, CreditStudyCosts, AcademicPrograms, UsersManagement,
│                                   # EmailSettings, MonitoreoSupabase
├── services/                       # Acceso a datos: applications, verifications, users, config,
│                                   # emailService, auth (legado; solo caché 'current_user')
└── types/application.ts            # Tipos de dominio (Application, UserRole, CreditPlan…)
api/keepalive.js                    # Función serverless de Vercel (Cron diario 12:17 UTC)
.github/workflows/supabase-keepalive.yml  # Keepalive de respaldo (cada 2 días)
public/documents/autorizaciones-credito-educativo.pdf  # PDF de la Sección F (va con el build)
supabase/
├── migrations/      # 00001…00037 (fuente de verdad del esquema; números repetidos, ver §3)
├── functions/       # 9 Edge Functions (Deno) [te0u7q: 10, + reset-user-mfa]
├── schema.sql       # Volcado de la BD de MEDO (pg 17.6) previo a la migración — NO es el estado actual
├── config.toml      # Solo confirmaciones de email/teléfono desactivadas
└── secrets/required.json   # Lista de secrets de las Edge Functions (tiene duplicados)
docs/
├── prd.md                  # Requisitos funcionales originales (Medo)
└── SEGURIDAD_SESIONES.md   # Política de caducidad de sesión (8 h)
MIGRACION_CREDINOVA.md      # Guía de migración Medo → Supabase propio + Vercel
.rules/                     # Reglas ast-grep heredadas de Medo (check.sh)
```

`[solo te0u7q]`: `.mcp.json` (servidor MCP de Supabase con
`--project-ref=ufsfugrwlujelofodnlt`), `docs/MIGRACION.md` (estado de la
migración), `src/pages/admin/ProfilePage.tsx`, `SecurityPage.tsx`,
`src/pages/CuentaPendientePage.tsx`, `src/lib/applicationValidation.ts`.

---

## 2. Comandos (desarrollo local)

Requisitos: **Node.js ≥ 20** (verificado con 22) y **pnpm** (≥ 9).

```bash
pnpm install
```

```bash
cp .env.example .env   # luego rellenar VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY (ver HANDOFF.md §4)
```

```bash
pnpm dev               # servidor de desarrollo de Vite en http://localhost:5173
```

```bash
pnpm typecheck         # tsgo -p tsconfig.check.json
```

```bash
pnpm build             # build de producción en dist/ (lo mismo que ejecuta Vercel)
```

```bash
pnpm preview           # sirve dist/ localmente
```

```bash
pnpm exec biome lint ./src   # linter (formatter desactivado)
```

- **No hay suite de pruebas automatizadas ni CI de build.** Antes de subir
  cambios, como mínimo: `pnpm typecheck` y `pnpm build` sin errores (ambos
  pasan en la rama por defecto al 12-12-2026).
- `pnpm build` exige que existan `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY`
  en tiempo de ejecución del navegador (el cliente lanza error si faltan).
- El `README.md` menciona `pnpm lint`, que **no existe** en `package.json`.
- `pnpm-workspace.yaml` define `minimumReleaseAge: 1440`: pnpm no instala
  versiones publicadas hace menos de 24 h.
- El login local requiere que `http://localhost:5173/auth/callback` esté en
  las Redirect URLs de Supabase Auth (lo está según `docs/MIGRACION.md`).

### Edge Functions

```bash
supabase link --project-ref ufsfugrwlujelofodnlt
```

```bash
supabase functions deploy <nombre-funcion>
```

```bash
supabase secrets set NOMBRE=valor   # nunca commitear valores; ver HANDOFF.md §4
```

### Migraciones

Durante la migración se aplicaron **vía Management API** de Supabase, en
orden; luego se han aplicado a mano (SQL Editor o MCP de Supabase). No hay
garantía de que `supabase_migrations.schema_migrations` refleje todas: antes de
asumir que una migración está en producción, **verifícalo** (HANDOFF.md §2.1).
`supabase db push` desde cero **falla** en la rama por defecto: la `00005`
referencia `credit_study_costs.is_active`, que no existe (corregida solo en
te0u7q), y hay números de versión repetidos.

---

## 3. Convenciones

### Código
- TypeScript + componentes funcionales con hooks. Alias `@/` → `src/`.
- Cliente de Supabase: importar siempre de `@/db/supabase` (o `@/lib/supabase`,
  que lo reexporta). **Nunca** crear otro `createClient` en el navegador: dos
  instancias GoTrue rompen la sesión.
- UI con `@/components/ui` (shadcn). Notificaciones con `toast` de `sonner`.
  Iconos de `lucide-react`.
- Colores institucionales: verde `#00602F` (`--primary`), naranja `#EE7117`
  (`--secondary`/`--accent`). Usar los tokens de Tailwind del tema.
- Nuevas páginas: crear en `src/pages/admin/`, registrar en `src/routes.tsx`
  con `lazy()` (sin `public: true` quedan tras `AdminProtectedRoute` +
  `MfaGuard`) y añadir al menú en `AdminLayout.tsx`.
- Reglas de planes de crédito en `src/lib/creditPlan.ts`; estados (etiqueta,
  icono, color, orden) en `src/lib/application-status.ts`; transiciones en
  `canTransitionStatus()` de `src/services/applications.ts`.
- Los cambios que validan reglas de negocio sensibles (Plan Especial) se hacen
  con **RPC SECURITY DEFINER** + trigger de protección, no solo en el frontend.
- Comentarios en español explicando el **porqué**.
- Logos en `public/images/brand/` y PDF de la Sección F en `public/documents/`:
  para cambiarlos, reemplazar el archivo conservando el nombre.

### Base de datos
- Cada cambio de esquema = **nuevo archivo** `supabase/migrations/000NN_descripcion.sql`.
  Nunca editar una migración ya aplicada en producción.
- ⚠️ Numeración: hay números repetidos (`00009`, `00014`, `00015`, `00016`) y
  las dos ramas usan `00034`/`00035` para cosas distintas. La `00037`
  (cierre del acceso público) ya existe; la siguiente migración nueva debe ser
  **`00038`** (te0u7q llegó a `00036`). Ver HANDOFF.md §2.1.
- Encabezado de comentario que explique problema, decisión y cómo ejecutarla
  (modelo: `00033`, `00034_restrict…`, `00035_plan_especial…`).
- Idempotente y re-ejecutable (`IF NOT EXISTS`, `DROP POLICY IF EXISTS` +
  `CREATE POLICY`, `CREATE OR REPLACE FUNCTION`).
- Toda tabla nueva: `ENABLE ROW LEVEL SECURITY` + políticas explícitas.
- **`anon` no tiene políticas sobre `applications`**: el formulario público
  usa las RPC de la `00037`. Una columna nueva que deba diligenciar el
  solicitante hay que añadirla a `applicant_editable_columns()`.
- Roles en políticas: comparar con `role IN ('admin','rector')` (o usar
  `public.is_admin()` / `public.current_internal_role()`); **no** usar los
  nombres antiguos `administrador`/`aprobador` (ver la política de DELETE de
  `applications`, rota por esto).
- Funciones SECURITY DEFINER: `SET search_path = public` y `REVOKE`/`GRANT`
  explícitos (por defecto Supabase concede EXECUTE a `anon`).
- **Nunca** sembrar usuarios en `auth.users` por SQL sin poner `''` en las
  columnas de token (GoTrue falla con HTTP 500; ver `00034_remove_seeded…` en te0u7q).

### Git
- Commits estilo Conventional Commits en español: `feat(modulo): …`,
  `fix(modulo): …`, `docs: …`.
- Trabajo en ramas `claude/<tema>` → Pull Request → merge a la rama principal.
  **No existe `main`:** la rama por defecto del repositorio es
  `claude/credinova-migration-supabase-pqe2iu`. La rama que despliega Vercel en
  producción está **por verificar** (HANDOFF.md §2.1).
- **Nunca** subir `.env` ni secretos (están en `.gitignore`).

---

## 4. Estructura de la base de datos

Esquema `public` (Postgres de Supabase). Fuente de verdad:
`supabase/migrations/`. El estado descrito aquí se **verificó reproduciendo
todas las migraciones** (rama por defecto + correcciones/añadidos de te0u7q) en
un Postgres 16 local el 12-12-2026. `supabase/schema.sql` es el volcado de
Medo y **no** coincide (nombres de políticas y función
`can_manage_verifications()` distintos).

### Solicitudes (núcleo)
| Tabla | Propósito |
|---|---|
| `applications` | Solicitud completa (≈110 columnas): `application_code` (único), `status`, `is_draft`, `draft_code` (único), `draft_current_step`; datos del deudor solidario (`cosigner_*`), del estudiante (`student_*`), pago del estudio de crédito (`credit_study_*`), plan (`credit_plan`, `semester_value`, `initial_payment`, `number_of_installments`, `financed_amount`, `payment_day_of_month` ∈ {1,15}), `amortization_schedule` (jsonb), enlaces ZapSign (`zapsign_send_link`, `zapsign_cosigner_send_link`, `zapsign_signed_link`), `has_rector_pending`, solicitud de eliminación (`deletion_requested_at`, `deletion_requested_by` = email), Plan Especial (`special_plan_status`, `special_plan_justification`, `special_plan_requested_by/_at`, `special_plan_reviewed_by/_at`, `special_plan_review_notes`, `special_plan_previous` jsonb), `rejection_reason`, `assigned_to → internal_users`. |
| `application_verifications` | Verificación por sección: `section_name` (`student`, `cosigner`, `payment`, `plan`, `initial_payment`), `verification_status`, `notes`, `verified_by → auth.users`. UNIQUE (`application_id`, `section_name`). |
| `application_status_history` | Historial de estados (`previous_status`, `new_status`, `changed_by → auth.users`, `notes`). También registra las decisiones del Plan Especial. |
| `application_change_log` | Auditoría campo a campo de cambios hechos por usuarios internos (`field_name`, `old_value`, `new_value`, `changed_by`, `changed_by_email`, `changed_by_role`). Solo la escribe el trigger. (migración `00035_plan_especial…`) |

### Catálogos
| Tabla | Propósito |
|---|---|
| `academic_programs` | Programas (`name` único, `tuition_amount`, `is_active`). La lee el keepalive. |
| `credit_study_costs` | Valor del estudio de crédito por año (`year` único, `amount`). |

### Usuarios
| Tabla | Propósito |
|---|---|
| `internal_users` | Personal interno, 1:1 con `auth.users` (`id` FK ON DELETE CASCADE): `email` (único), `full_name`, `role` ∈ {`admin`,`gestor`,`rector`}, `is_active`. |

### Heredadas de Medo sin uso en el frontend actual
`otps` (códigos OTP; solo las Edge Functions `send-otp`/`verify-otp`, cuyo
diálogo no se monta en ninguna página), `application_history` (reemplazada por
`application_status_history`), `phone_validations`, `payment_plans` (la
amortización vive en `applications.amortization_schedule`), `audit_logs`.
`application_documents` existió y se **eliminó** a propósito en `00014`.

### Restricciones (CHECK) — no hay enums de Postgres
| Columna | Valores |
|---|---|
| `applications.status` | `borrador` (default), `en_revision`, `requiere_ajustes`, `aprobado`, `pendiente_firma`, `matricula_autorizada`, `rechazado`, `cancelado` |
| `applications.credit_plan` | `50/50`, `20/80`, `especial` (`especial` solo en `00035_plan_especial…`) |
| `applications.special_plan_status` | `pendiente_rector`, `aprobado_rector`, `rechazado_rector` |
| `applications.student_document_type` / `cosigner_document_type` | `CC`, `TI` / `CC`, `CE` |
| `applications.student_shift` | `Diurna`, `Nocturna`, `Sabatina` |
| `applications.payment_day_of_month` | `1`, `15` |
| `application_verifications.verification_status` | `cumple`, `no_cumple`, `requiere_aprobacion_rector`, `autorizado_rector` |
| `internal_users.role` | `admin`, `gestor`, `rector` |

Los enums `document_type`/`document_category` existieron y se eliminaron en `00014`.

Flujo de estados (frontend, `canTransitionStatus`): `borrador → en_revision →
(requiere_ajustes ↔ en_revision) → aprobado → pendiente_firma →
matricula_autorizada`; `rechazado` y `cancelado` son terminales. La solicitud
pasa sola a `aprobado` cuando todas las secciones están en `cumple`/`autorizado_rector`
**y** la tabla de amortización está completa.

### Funciones
| Función | Uso | EXECUTE |
|---|---|---|
| `is_admin()` | SECURITY DEFINER; admin **o** rector activo. Usada en RLS de `internal_users`. | por defecto |
| `current_internal_role()` | SECURITY DEFINER; rol del usuario activo (`00035_plan_especial…`). | por defecto |
| `apply_special_plan(uuid, numeric, numeric, integer, numeric, smallint, text)` | Admin/Rector asignan Plan Especial (1–3 cuotas, justificación obligatoria; solo en `en_revision`/`requiere_ajustes`). Admin → `pendiente_rector`; Rector → `aprobado_rector`. | `authenticated` |
| `review_special_plan(uuid, boolean, text)` | Solo el Rector aprueba/rechaza; al rechazar restaura `special_plan_previous`. | `authenticated` |
| `handle_new_internal_user()` | Trigger de alta (ver abajo). | — |
| `guard_special_plan()` | Trigger: el Plan Especial solo cambia vía RPC (`credinova.via_rpc`); bloquea `aprobado` con Plan Especial pendiente. | — |
| `log_application_changes()` | Trigger SECURITY DEFINER que llena `application_change_log`. | — |
| `update_updated_at_column()` | Trigger genérico de `updated_at`. | — |
| `monitor_get_db_size/table_sizes/active_connections/auth_users_count/storage_stats/buckets()` | Métricas para la página de Monitoreo. | solo `service_role` (`00034_restrict…`) |
| `is_internal_user()` | SECURITY DEFINER; usuario interno activo de cualquier rol (`00037`). Usada en RLS. | por defecto |
| `submit_application(jsonb)` | Formulario público: crea la solicitud (`en_revision`), genera el código en el servidor y solo escribe las columnas del solicitante. Devuelve `{id, application_code}`. | `anon`, `authenticated` |
| `save_application_draft(text, jsonb, integer)` | Crea (código `NULL`) o actualiza un borrador; devuelve el código. | `anon`, `authenticated` |
| `get_application_draft(text)` | Recupera un borrador por su código. | `anon`, `authenticated` |
| `finalize_application_draft(text, jsonb)` | Convierte el borrador en solicitud con código nuevo. | `anon`, `authenticated` |
| `get_application_public(text, text)` | Consulta pública por código **y** documento del estudiante; omite campos internos. | `anon`, `authenticated` |
| `applicant_editable_columns()`, `write_applicant_data(uuid, jsonb)`, `new_application_code()` | Helpers internos de las RPC anteriores (lista blanca de columnas, escritura dinámica, código aleatorio de 6 caracteres). | nadie (solo el owner) |
| `get_user_profile(uuid)`, `is_active_admin()` | Heredadas (00004), sin uso conocido. | por defecto |
| `[solo te0u7q]` `update_my_full_name(text)` | El usuario cambia solo su nombre. | `authenticated` |
| `[solo te0u7q]` `admin_revoke_user_sessions(uuid)` | Borra `auth.sessions` de un usuario (reset de 2FA). | solo `service_role` |

### Triggers
| Tabla | Trigger | Función |
|---|---|---|
| `auth.users` | `on_auth_user_created` (AFTER INSERT) | `handle_new_internal_user()`: solo correos `@cotecnova.edu.co`; rol desde `user_metadata.role` si viene de `create-internal-user` (activo); `desarrolloweb@cotecnova.edu.co` o primer usuario → `admin` activo; el resto → `gestor` **inactivo** (`00033`). |
| `applications` | `trg_guard_special_plan` (BEFORE INSERT/UPDATE) | `guard_special_plan()` |
| `applications` | `trg_log_application_changes` (AFTER UPDATE) | `log_application_changes()` |
| `applications`, `internal_users`, `phone_validations` | `update_*_updated_at` | `update_updated_at_column()` |

### Storage y tareas programadas
- Bucket `public-documents` (público, 10 MB, PDF/PNG/JPEG) — creado en `00015`.
  El PDF de la Sección F ya **no** se sirve desde aquí sino desde `public/documents/`.
- `pg_cron`: job `supabase-keepalive` (`0 6 */3 * *`, llama a
  `monitor_get_db_size()`). No evita la pausa del plan Free por sí solo.

### Edge Functions (`supabase/functions/`)
| Función | Qué hace | Quién puede (validación en el código) |
|---|---|---|
| `create-internal-user` | Crea usuario en Auth (con contraseña) + `internal_users` con rol. Solo correos `@cotecnova.edu.co`. | admin / rector activo |
| `update-internal-user` | Cambia nombre, correo, rol o estado. | admin / rector activo |
| `delete-internal-user` | Borra de `internal_users` y de Auth (no a sí mismo). | admin / rector activo |
| `delete-application` | Borra una solicitud (y en cascada su historial). | admin / rector activo |
| `send-email` | Correos de eventos de la solicitud vía Resend. | cualquiera con la anon key |
| `send-email-test` | Correo de prueba (página Configuración Correo). | cualquiera con la anon key |
| `send-otp` / `verify-otp` | Códigos OTP por correo (Brevo) para estudiante y deudor. Sin uso en la UI actual. | cualquiera con la anon key |
| `supabase-monitor` | Métricas (llama a `monitor_get_*` con service role). | usuario interno activo |
| `[solo te0u7q]` `reset-user-mfa` | Borra factores TOTP y revoca sesiones. | admin / rector activo |

`supabase/config.toml` no declara `verify_jwt`, así que aplica el valor por
defecto de Supabase (exige un JWT válido; la anon key lo es).

---

## 5. Roles

Columna `internal_users.role` (CHECK). Constantes en
`src/contexts/AuthContext.tsx` (`FULL_ACCESS_ROLES = ['admin','rector']`).

| Rol | Alcance |
|---|---|
| `admin` | Acceso total al panel: solicitudes, edición de secciones A–E (en `en_revision`/`requiere_ajustes`), catálogos, usuarios, correo, monitoreo, aprobar eliminaciones. Asigna Plan Especial **pendiente** de aprobación del Rector. (Antes `administrador`.) |
| `rector` | Igual que `admin` (`00032`) y además es el **único** que aprueba/rechaza el Plan Especial (`review_special_plan`); recibe los casos `requiere_aprobacion_rector`. (Antes `aprobador`.) |
| `gestor` | Rol por defecto. Verifica secciones, cambia estados, guarda amortización y enlaces ZapSign, **solicita** la eliminación (la aprueba admin/rector). No ve Usuarios y Permisos. |
| *(anónimo)* | Landing, nueva solicitud, borradores por código, consulta por código + documento, ver solicitud por código. |

Reglas de cuenta:
- Acceso **solo con Google**, dominio `@cotecnova.edu.co` (`hd` en OAuth +
  validación en `AuthContext` + pantalla de consentimiento *Interna*).
- Toda cuenta nueva por Google entra **inactiva** como `gestor`; un
  admin/rector la activa en *Usuarios y Permisos*. Inactivo → `/admin/login?inactivo=1`
  (`[solo te0u7q]` pantalla "Tu cuenta está pendiente").
- **2FA TOTP obligatorio** para el panel (`MfaGuard` exige AAL2).
- **Sesión con tope absoluto de 8 h** desde `last_sign_in_at`
  (`src/lib/session-policy.ts`, `docs/SEGURIDAD_SESIONES.md`).

---

## 6. Políticas de seguridad (RLS)

RLS activado en las 12 tablas de `public`. Las políticas son **permisivas**: si
varias aplican, basta con que una lo permita. Tabla del **efecto neto** tras la
migración `00037` (verificado reproduciendo las migraciones y probando con los
roles `anon` y `authenticated`; `int.` = usuario interno activo de cualquier
rol, `is_internal_user()`; `admin` = admin/rector activo, `is_admin()`):

| Tabla | anon | authenticated — lectura | authenticated — escritura |
|---|---|---|---|
| `applications` | **ninguna** (solo vía RPC `submit_application`, `save_application_draft`, `get_application_draft`, `finalize_application_draft`, `get_application_public`) | int. | UPDATE int.; sin INSERT ni DELETE directos (el borrado va por la Edge Function `delete-application`) |
| `application_verifications` | — | int. | INSERT/UPDATE int.; sin DELETE |
| `application_status_history` | — | int. | INSERT int. |
| `application_change_log` | — | int. | ninguna (solo el trigger) |
| `internal_users` | — | su propia fila; admin todas | UPDATE/DELETE admin; sin INSERT (lo hacen el trigger y `create-internal-user`) |
| `academic_programs` | SELECT activos | todos | INSERT/UPDATE/DELETE int. |
| `credit_study_costs` | SELECT | todos | INSERT/UPDATE/DELETE int. |
| `otps` | — | — | ninguna (solo service_role desde las Edge Functions) |
| `payment_plans` | — | int. | INSERT/UPDATE int. |
| `phone_validations` | — | int. | ALL int. |
| `audit_logs` | — | int. | INSERT int. |
| `application_history` | — | int. | INSERT int. |
| `storage.objects` (`public-documents`) | SELECT | SELECT | INSERT/UPDATE/DELETE admin |

Las RPC públicas exigen conocer el código (6 caracteres de un alfabeto de 32,
generado con aleatoriedad criptográfica) y, para consultar una solicitud
enviada, también el documento del estudiante.

Reglas para cambios de seguridad:
1. **Nunca** confiar en el frontend para autorizar; toda regla nueva va en RLS
   o en una función SECURITY DEFINER / Edge Function que valide el rol.
2. Una política que bloquea un UPDATE no da error: devuelve **0 filas
   afectadas**. Si "no se guarda" algo, revisar primero RLS.
3. Una política nueva más restrictiva **no** basta si sigue existiendo otra
   permisiva más amplia: hay que borrar la amplia (`DROP POLICY`).
4. Nunca exponer la `service_role` en el frontend; solo en Edge Functions.
5. Toda Edge Function con service role debe verificar el JWT del llamador y su
   rol activo en `internal_users` antes de actuar (modelo: `delete-application`).
