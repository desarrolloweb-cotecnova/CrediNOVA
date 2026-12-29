# CrediNOVA — Documentación técnica y funcional

> Plataforma de gestión del **crédito educativo** de COTECNOVA (Corporación de
> Estudios Tecnológicos del Norte del Valle). Este documento explica cómo
> funciona el proyecto completo: qué hace, cómo está construido, cómo fluyen los
> datos y cómo se opera.
>
> Documentos complementarios:
> - [`README.md`](../README.md) — arranque rápido.
> - [`MIGRACION_CREDINOVA.md`](../MIGRACION_CREDINOVA.md) — configuración paso a paso de Supabase, Google OAuth y Vercel.
> - [`docs/SEGURIDAD_SESIONES.md`](./SEGURIDAD_SESIONES.md) — política de caducidad de sesiones (8 h).
> - [`docs/prd.md`](./prd.md) — documento de requisitos original (parte de su contenido ya no aplica).

---

## Índice

1. [Visión general](#1-visión-general)
2. [Arquitectura](#2-arquitectura)
3. [Estructura del repositorio](#3-estructura-del-repositorio)
4. [Instalación y desarrollo local](#4-instalación-y-desarrollo-local)
5. [Usuarios y roles](#5-usuarios-y-roles)
6. [Mapa de rutas](#6-mapa-de-rutas)
7. [Flujo público: el estudiante](#7-flujo-público-el-estudiante)
8. [Ciclo de vida de una solicitud (estados)](#8-ciclo-de-vida-de-una-solicitud-estados)
9. [Flujo interno: el panel administrativo](#9-flujo-interno-el-panel-administrativo)
10. [Planes de crédito](#10-planes-de-crédito)
11. [Autenticación, 2FA y sesiones](#11-autenticación-2fa-y-sesiones)
12. [Base de datos](#12-base-de-datos)
13. [Seguridad a nivel de filas (RLS)](#13-seguridad-a-nivel-de-filas-rls)
14. [Edge Functions (backend)](#14-edge-functions-backend)
15. [Notificaciones por correo](#15-notificaciones-por-correo)
16. [Integraciones externas](#16-integraciones-externas)
17. [Capa de servicios del frontend](#17-capa-de-servicios-del-frontend)
18. [Despliegue y operación](#18-despliegue-y-operación)
19. [Calidad de código y convenciones](#19-calidad-de-código-y-convenciones)
20. [Limitaciones conocidas y pendientes](#20-limitaciones-conocidas-y-pendientes)
21. [Glosario](#21-glosario)

---

## 1. Visión general

CrediNOVA digitaliza el proceso con el que un estudiante de COTECNOVA financia
su semestre:

1. El **estudiante**, junto con su **deudor solidario** (codeudor), diligencia
   en línea una solicitud de crédito — sin crear cuenta.
2. El **personal interno** (gestor, administrador, rector) revisa la solicitud
   sección por sección, marca cada una como *cumple / no cumple / requiere
   aprobación del rector*, y el sistema cambia el estado de forma automática.
3. Aprobada la solicitud, se diligencia la **tabla de amortización** (cuotas y
   fechas), se envían los documentos para **firma electrónica** con ZapSign y,
   una vez firmados, se emite la **autorización de matrícula financiera**.
4. Durante todo el proceso el estudiante consulta el estado con su **código de
   solicitud + número de documento**, y recibe correos en los hitos clave.

### Actores

| Actor | Acceso | Qué hace |
|---|---|---|
| Estudiante | Público (sin login) | Crea la solicitud, guarda borradores, consulta el estado, descarga el calendario de cuotas. |
| Deudor solidario | Indirecto | Sus datos van en la solicitud; recibe correos y firma en ZapSign. |
| Gestor | Panel interno | Verifica secciones, gestiona estados, solicita eliminaciones. |
| Administrador | Panel interno | Todo lo del gestor + edición de datos, Plan Especial (sujeto a aprobación), usuarios, eliminación. |
| Rector | Panel interno | Mismos permisos que el administrador + aprueba/rechaza el Plan Especial y las secciones que requieren su aprobación. |

---

## 2. Arquitectura

```
┌──────────────────────────────┐        ┌──────────────────────────────────────────┐
│  Navegador (SPA React)       │        │  Supabase                                │
│  Vite + React 18 + TS        │ HTTPS  │  ┌──────────────┐  ┌──────────────────┐  │
│  Tailwind + shadcn/ui        ├───────►│  │ PostgREST    │  │ Auth (GoTrue)    │  │
│  supabase-js (anon key)      │        │  │ + RLS        │  │ Google OAuth+TOTP│  │
│                              │        │  └──────┬───────┘  └──────────────────┘  │
│  Servido por Vercel (CDN)    │        │         │ Postgres 17 (+ pg_cron)        │
└───────────┬──────────────────┘        │  ┌──────▼──────────────────────────┐     │
            │ functions.invoke          │  │ Edge Functions (Deno)           │     │
            └──────────────────────────►│  │ service_role → Resend / Brevo   │     │
                                        │  └─────────────────────────────────┘     │
┌──────────────────────────────┐        │  Storage: bucket public-documents        │
│ Vercel Cron → /api/keepalive ├───────►└──────────────────────────────────────────┘
│ GitHub Actions (respaldo)    │
└──────────────────────────────┘        Externos: Resend (correo), Brevo (OTP),
                                        ZapSign (firma, manual), Cloudinary
```

**Principios del diseño**

- **No hay servidor propio de aplicación.** El frontend habla directamente con
  Supabase usando la *anon key*; la autorización la imponen las **políticas RLS**
  de Postgres, los **triggers** y las **funciones RPC** `SECURITY DEFINER`.
- Lo que necesita privilegios elevados (crear usuarios de Auth, borrar en
  cascada, enviar correos con claves secretas) vive en **Edge Functions** que
  usan la `service_role` key, inyectada por Supabase.
- El único código de servidor en Vercel es `api/keepalive.js`, que evita que el
  proyecto gratuito de Supabase se pause.

### Stack

| Capa | Tecnología |
|---|---|
| UI | React 18, React Router 7, Tailwind CSS 3, shadcn/ui (Radix), lucide-react, sonner (toasts) |
| Formularios | react-hook-form + zod |
| Datos | `@supabase/supabase-js` 2.103 |
| Gráficas / reportes | recharts, xlsx (exportar Excel) |
| Build | Vite (rolldown-vite), TypeScript 5.9, `tsgo` para typecheck |
| Backend | Supabase: Postgres 17, Auth, Storage, Edge Functions (Deno) |
| Hosting | Vercel (SPA + función serverless + cron) |

---

## 3. Estructura del repositorio

```
CrediNOVA/
├── api/keepalive.js              # Función serverless de Vercel (ping diario a Supabase)
├── .github/workflows/            # Keepalive de respaldo (GitHub Actions)
├── .rules/                       # Reglas ast-grep (lint estructural) + scripts de chequeo
├── docs/                         # Documentación (este archivo, PRD, seguridad de sesiones)
├── public/
│   ├── documents/                # PDF de autorizaciones que se descarga en el formulario
│   └── images/brand/             # Logos (placeholders: reemplazar conservando el nombre)
├── src/
│   ├── main.tsx                  # Punto de entrada: monta <App/> dentro de HelmetProvider
│   ├── App.tsx                   # Router + AuthProvider + guard de rutas protegidas
│   ├── routes.tsx                # Tabla de rutas (públicas y protegidas), carga perezosa
│   ├── db/supabase.ts            # Cliente único de Supabase (PKCE, sesión persistente)
│   ├── contexts/AuthContext.tsx  # Sesión, perfil interno, login Google, caducidad
│   ├── components/
│   │   ├── application/          # Pasos del formulario público y diálogos
│   │   ├── admin/                # Campo editable con auditoría, editor de plan
│   │   ├── auth/                 # Enrolamiento y verificación TOTP, MfaGuard
│   │   ├── common/               # AdminProtectedRoute, PageMeta, RouteGuard…
│   │   ├── layouts/AdminLayout   # Barra lateral y cabecera del panel
│   │   └── ui/                   # Componentes shadcn/ui
│   ├── hooks/                    # use-session-expiry, use-debounce, use-mobile…
│   ├── lib/                      # Lógica pura: planes, estados, moneda, fechas, MFA, sesión
│   ├── pages/                    # Páginas públicas y admin/
│   ├── services/                 # Acceso a datos (Supabase) y correo
│   └── types/application.ts      # Tipos del dominio
├── supabase/
│   ├── migrations/               # 00001 … 00042 (aplicar en orden)
│   ├── functions/                # 9 Edge Functions (Deno)
│   ├── schema.sql                # Volcado del esquema (anterior a la migración 00035)
│   ├── config.toml               # Config mínima de Auth
│   └── secrets/required.json     # Lista de secrets que necesitan las funciones
├── vercel.json                   # Rewrites SPA + cron del keepalive
├── vite.config.ts                # Alias "@" → src, plugin SVGR
└── tailwind.config.js            # Paleta institucional y tipografías
```

---

## 4. Instalación y desarrollo local

**Requisitos:** Node.js ≥ 20 y pnpm ≥ 9. Opcional: Supabase CLI.

```powershell
pnpm install
Copy-Item .env.example .env   # y completar los valores
pnpm dev                      # http://localhost:5173
```

### Variables de entorno (frontend)

| Variable | Uso |
|---|---|
| `VITE_SUPABASE_URL` | URL del proyecto Supabase. |
| `VITE_SUPABASE_ANON_KEY` | Clave pública *anon*. Si falta alguna de las dos, la app falla al arrancar con un mensaje claro (`src/db/supabase.ts`). |
| `VITE_CLOUDINARY_CLOUD_NAME` | Cuenta de Cloudinary. |
| `VITE_CLOUDINARY_UPLOAD_PRESET` | Preset de carga sin firma. |

Variables solo de Vercel: `CRON_SECRET` (opcional, protege `/api/keepalive`).
Secrets de Edge Functions: ver [§14](#14-edge-functions-backend).

### Scripts

| Comando | Qué hace |
|---|---|
| `pnpm dev` | Servidor de desarrollo de Vite. |
| `pnpm build` | Build de producción a `dist/`. |
| `pnpm preview` | Sirve el build localmente. |
| `pnpm typecheck` | Verificación de tipos con `tsgo -p tsconfig.check.json`. |

> El README menciona `pnpm lint`, pero ese script no existe en `package.json`; el
> chequeo de tipos es `pnpm typecheck`. Las reglas de Biome y ast-grep se
> ejecutan por separado (ver [§19](#19-calidad-de-código-y-convenciones)).

Para probar el panel en local, en Supabase → *Authentication → URL
Configuration* debe estar `http://localhost:5173/auth/callback` como Redirect URL.

---

## 5. Usuarios y roles

Los usuarios internos viven en `auth.users` (Supabase Auth) y tienen un perfil en
la tabla `internal_users` con `role` y `is_active`.

| Rol (`role`) | Etiqueta | Permisos principales |
|---|---|---|
| `gestor` | Gestor | Ver y gestionar solicitudes, verificar secciones, cambiar estados, **solicitar** la eliminación de una solicitud. |
| `admin` | Administrador | Todo lo anterior + editar los datos de las secciones, asignar Plan Especial (queda pendiente del Rector), aprobar eliminaciones, gestionar usuarios. |
| `rector` | Rector | Mismos permisos que `admin` (migración 00032) + **único** que aprueba/rechaza el Plan Especial; si él lo asigna, queda aprobado de inmediato. |

`FULL_ACCESS_ROLES = ['admin', 'rector']` en `AuthContext`; en la base de datos
`is_admin()` también acepta ambos.

### Alta de usuarios

Hay dos caminos, ambos resueltos por el trigger `handle_new_internal_user`
sobre `auth.users` (versión vigente: migración 00033):

1. **Autoregistro con Google.** Cualquier correo `@cotecnova.edu.co` que inicie
   sesión crea su perfil como **`gestor` inactivo**. No entra al panel hasta que
   un admin/rector lo active en *Usuarios y Permisos*.
2. **Creado por un admin** desde *Usuarios y Permisos* (Edge Function
   `create-internal-user`): llega con `role` en los metadatos y queda **activo**.

**Arranque (bootstrap):** si `internal_users` está vacía, o el correo es
`desarrolloweb@cotecnova.edu.co`, el usuario entra como **admin activo**. Así
el primer administrador no necesita a nadie para activarse.

Correos de otro dominio: el trigger no les crea perfil y el frontend cierra la
sesión de inmediato con el aviso *“Acceso restringido”*.

---

## 6. Mapa de rutas

Definidas en `src/routes.tsx`. Las que no llevan `public: true` se envuelven en
`AdminProtectedRoute` (sesión + perfil activo + 2FA). Cualquier otra ruta
redirige a `/`.

### Públicas

| Ruta | Página | Propósito |
|---|---|---|
| `/` | `LandingPage` | Presentación, planes, guía del proceso, botones *Solicitar* / *Consultar*. |
| `/solicitud/nueva` | `NewApplicationPage` | Formulario de 6 pasos (también continúa borradores). |
| `/solicitud/recuperar-borrador` | `RecoverDraftPage` | Recuperar un borrador con su código. |
| `/solicitud/consultar` | `ConsultApplicationPage` | Pide código + documento del estudiante. |
| `/solicitud/:codigo` | `ApplicationViewPage` | Estado de la solicitud y acciones según el estado. |
| `/admin/login` | `AdminLoginPage` | Botón *Iniciar sesión con Google*; muestra avisos `?inactivo=1` y `?expirada=1`. |
| `/auth/callback` | `AuthCallbackPage` | Retorno del OAuth de Google. |

### Protegidas (panel)

| Ruta | Página | Notas |
|---|---|---|
| `/admin/dashboard` | `AdminDashboard` | Indicadores: totales, por estado, montos aprobados. |
| `/admin/solicitudes` | `AdminApplicationsPage` | Listado con búsqueda (código, nombre, cédula) y filtro por estado o *pendiente del Rector*. |
| `/admin/solicitudes/:id` | `AdminApplicationDetailPage` | Corazón del panel (ver [§9](#9-flujo-interno-el-panel-administrativo)). |
| `/admin/reportes` | `AdminReportsPage` | Filtros por estado/plan/fechas, exporta a Excel e imprime. |
| `/admin/costos-estudio` | `CreditStudyCostsPage` | Valor del estudio de crédito por año. |
| `/admin/programas` | `AcademicProgramsPage` | Programas académicos y valor de matrícula. |
| `/admin/configuracion-correo` | `EmailSettingsPage` | Envío de correo de prueba (`send-email-test`). |
| `/admin/usuarios` | `UsersManagementPage` | Solo admin/rector (el menú lo oculta al gestor). |
| `/admin/monitoreo-supabase` | `MonitoreoSupabasePage` | Tamaño de BD, tablas, conexiones, storage. |

---

## 7. Flujo público: el estudiante

> **Sobre las capturas** ([`docs/capturas/`](./capturas/)): las 01 a 05 son de la
> versión en producción. Las demás se tomaron ejecutando este mismo código en
> local contra un servidor de prueba: **todos los nombres, documentos, valores y
> programas que aparecen en ellas son ficticios**.

**Página de inicio** (`/`): presenta los planes, los requisitos, la guía del
proceso y los botones *Solicitar Crédito* y *Consultar Solicitud*.

![Página de inicio](./capturas/01-inicio.png)

<details>
<summary>Vista en celular</summary>

![Inicio en celular](./capturas/06-inicio-movil.png)

</details>

### 7.1 Crear una solicitud

![Formulario de nueva solicitud — paso 1](./capturas/02-nueva-solicitud.png)

Desde la landing, *Solicitar crédito* abre `StartApplicationDialog`, que ofrece
**nueva solicitud**, **recuperar borrador** o **retomar el crédito anterior**
(ver [§7.3](#73-retomar-los-datos-de-un-crédito-anterior)). El formulario
(`NewApplicationPage`, validado con zod) tiene 6 pasos:

| Paso | Componente | Contenido |
|---|---|---|
| 1 | `StudentSection` | Datos personales, contacto, programa, semestre, jornada, si trabaja, parentesco con el deudor. |
| 2 | `CosignerSection` | Deudor solidario: identificación, familia, ocupación, empresa/ingresos, referencias familiar/personal/comercial. |
| 3 | `CreditStudySection` | Recibo, fecha y valor del pago del **estudio de crédito**. |
| 4 | `CreditPlanSection` | Plan 50/50 o 20/80, valor del semestre, cuota inicial, n.º de cuotas, día de pago (1 o 15). |
| 5 | `InitialPaymentSection` | Recibo, fecha y valor de la **cuota inicial** pagada. |
| 6 | `AuthorizationsSection` | Aceptación de autorizaciones del estudiante y del deudor (PDF descargable en `public/documents/`). |

**Paso 2 — Deudor solidario.** Los datos laborales cambian según la ocupación.

![Paso 2 — Deudor solidario](./capturas/22-solicitud-paso-2.png)

**Paso 3 — Pago del estudio de crédito.** Un botón lleva a generar el recibo y
pagarlo por PSE; después se registran el número, la fecha y el valor. También
ofrece guardar y continuar después.

![Paso 3 — Pago del estudio de crédito](./capturas/23-solicitud-paso-3.png)

**Paso 4 — Plan de crédito.** El valor del semestre se llena solo según el
programa elegido y no se puede editar.

![Paso 4 — Plan de crédito](./capturas/24-solicitud-paso-4.png)

**Paso 5 — Cuota inicial.** Igual que el paso 3: se paga por PSE y se registra
el comprobante.

![Paso 5 — Cuota inicial](./capturas/25-solicitud-paso-5.png)

**Paso 6 — Autorizaciones.** Se lee el PDF, se marcan las dos casillas y se
pulsa *Enviar Solicitud*. (En la captura el visor del PDF sale vacío por la
herramienta con que se tomó.)

![Paso 6 — Autorizaciones](./capturas/26-solicitud-paso-6.png)

Reglas de validación destacadas:

- La cuota inicial debe ser **≥ al mínimo del plan** (50 % o 20 % del semestre, truncado a entero).
- El monto pagado de la cuota inicial debe ser **≥** la cuota inicial pactada.
- Máximo de cuotas: 2 en 50/50 y 3 en 20/80.
- Documento: estudiante `CC`/`TI`; deudor `CC`/`CE`.

Al enviar:

- Si venía de un borrador → `finalizeDraft()`; si no → `createApplication()`.
- Se genera un **código de solicitud** de 6 caracteres (alfabeto sin `0/O/1/I`
  para evitar confusiones), único frente a `application_code` y `draft_code`.
- La solicitud queda en **`en_revision`**.
- Se envía el correo `solicitud_enviada` al estudiante y al deudor.
- `ApplicationConfirmationDialog` muestra el código al usuario.

### 7.2 Borradores

En cualquier paso se puede **guardar borrador** (`saveDraft()`): la fila se
guarda con `is_draft = true`, `status = 'borrador'`, un `draft_code` y el paso
actual (`draft_current_step`). El estudiante recibe el correo
`borrador_guardado` con el código. Para continuar, ingresa el código (diálogo de
inicio, o la página `/solicitud/recuperar-borrador`): los datos se cargan en
`sessionStorage` y el formulario retoma el paso guardado. Un borrador
`cancelado` no se puede recuperar.

![Recuperar borrador](./capturas/04-recuperar-borrador.png)

### 7.3 Retomar los datos de un crédito anterior

Tercera opción del diálogo de inicio (`PreviousCreditForm`). Inicia una
**solicitud nueva** con las secciones A y B de un crédito ya aprobado:

1. Se pide tipo, número y fecha de expedición del documento del **estudiante** y
   del **deudor solidario**. Los seis datos deben coincidir con los registrados;
   en los números se ignoran puntos, espacios y guiones.
2. La función `get_previous_credit_data()` busca la solicitud más reciente en
   `aprobado`, `pendiente_firma` o `matricula_autorizada` creada en los
   **últimos 10 meses** (así se interpreta "semestre anterior"; el plazo se cambia
   en esa función). Si no hay coincidencia, el mensaje no indica qué dato falló.
3. El formulario abre en el paso 1 con A y B diligenciadas y editables. Las
   secciones C a F quedan vacías. El crédito anterior no se modifica.

El valor del semestre se toma del **valor vigente** del programa. Si el programa
ya no está activo, el campo queda vacío y el estudiante debe elegir otro.

### 7.4 Consultar el estado

`/solicitud/consultar` pide código + documento del estudiante y lleva a
`/solicitud/:codigo`.

![Consultar solicitud](./capturas/03-consultar.png)

La vista muestra un mensaje distinto según el estado:

- **En revisión / Requiere ajustes:** estado y motivo de los ajustes.
- **Aprobado:** condiciones del crédito, tabla de cuotas e instrucciones para la
  firma; permite **descargar las cuotas como `.ics`** (Google Calendar, iPhone)
  o agregarlas a Google Calendar.

  ![Consulta — aprobado](./capturas/27-consulta-aprobado.png)

- **Pendiente firma:** instrucciones de ZapSign (foto del documento + selfie).

  ![Consulta — pendiente de firma](./capturas/28-consulta-firma.png)

- **Matrícula autorizada:** confirmación final.

  ![Consulta — matrícula autorizada](./capturas/29-consulta-matricula.png)

Debajo del mensaje, la página muestra todos los datos registrados en la solicitud.

---

## 8. Ciclo de vida de una solicitud (estados)

Definidos en `ApplicationStatus` y configurados visualmente en
`src/lib/application-status.ts`.

```
                ┌──────────┐
                │ borrador │ (formulario público, is_draft = true)
                └────┬─────┘
                     │ el estudiante envía
                     ▼
              ┌─────────────┐  alguna sección "no cumple"  ┌──────────────────┐
              │ en_revision │ ───────────────────────────► │ requiere_ajustes │
              │             │ ◄─────────────────────────── │                  │
              └──────┬──────┘   se corrige / reverifica    └──────────────────┘
                     │ todas las secciones cumplen + amortización completa
                     │ + sin Plan Especial pendiente  (automático)
                     ▼
               ┌──────────┐  se guarda el link de envío de ZapSign
               │ aprobado │ ─────────────────────────────┐
               └──────────┘                              ▼
                                               ┌─────────────────┐
                                               │ pendiente_firma │
                                               └────────┬────────┘
                                                        │ se guarda el link del documento firmado
                                                        ▼
                                             ┌──────────────────────┐
                                             │ matricula_autorizada │ (final)
                                             └──────────────────────┘

  rechazado (final)  ← acción manual desde cualquier estado activo
  cancelado (final)  ← acción manual; el botón solo aparece en borradores
```

Transiciones válidas (`canTransitionStatus()` en `services/applications.ts`):

| Desde | Hacia |
|---|---|
| `borrador` | `en_revision`, `cancelado` |
| `en_revision` | `requiere_ajustes`, `aprobado`, `rechazado`, `cancelado` |
| `requiere_ajustes` | `en_revision`, `cancelado` |
| `aprobado` | `pendiente_firma`, `cancelado` |
| `pendiente_firma` | `matricula_autorizada`, `cancelado` |
| `matricula_autorizada`, `rechazado`, `cancelado` | — (finales) |

Esta tabla no se impone en todos los casos: el botón *Rechazar Solicitud* aparece
en cualquier estado que no sea borrador, rechazado o cancelado (incluso con la
matrícula autorizada) y no la consulta.

Cada cambio se registra en `application_status_history` (estado anterior,
nuevo, quién y una nota).

---

## 9. Flujo interno: el panel administrativo

### 9.0 Recorrido: del login al dashboard

1. **Login** (`/admin/login`): *Iniciar sesión con Google* con la cuenta
   institucional ([captura en §11.1](#111-inicio-de-sesión-solo-personal-interno)).
2. **Segundo factor:** la primera vez se configura con un QR; después solo se
   pide el código de 6 dígitos ([capturas en §11.2](#112-doble-factor-totp-obligatorio)).
3. **Dashboard:** es la primera pantalla del panel.

**Dashboard** (`/admin/dashboard`). Las tarjetas resumen solicitudes, borradores,
en revisión, pendientes del Rector, aprobadas y valor aprobado. *Aprobadas* y
*Valor Aprobado* suman los estados aprobado, pendiente de firma y matrícula
autorizada; el valor es el del semestre completo, no solo lo financiado. Debajo
están las 10 solicitudes más recientes; el código abre el detalle.

![Dashboard](./capturas/09-dashboard.png)

El menú lateral lleva a *Solicitudes*, *Reportes* y *Configuración*. El gestor
ve lo mismo, menos *Usuarios y Permisos*.

**Ayuda y anuncios.** En la cabecera, junto al perfil:

- **Ayuda (?)** explica qué contiene la página actual y qué se puede hacer en ella.
  Los textos están en `src/lib/page-help.ts`; si una página cambia, se actualizan ahí.
- **Anuncios (campana)** muestra los avisos del sistema y cuántos no se han visto (se
  recuerda por usuario en cada navegador). Administrador y rector los publican,
  editan y eliminan; pueden llevar una fecha límite, después de la cual solo ellos los ven.

**Solicitudes** (`/admin/solicitudes`). Se busca por código, nombre o cédula y se
filtra por estado; cada pestaña muestra su cantidad. *Requiere Rector* reúne las
que esperan su decisión. *Ver* abre el detalle.

![Listado de solicitudes](./capturas/10-solicitudes.png)

**Detalle de la solicitud.** Arriba, una barra muestra el avance (Revisión →
Aprobado → Firmas → Matrícula). `AdminApplicationDetailPage` organiza la solicitud en pestañas:

### 9.1 Pestaña *Estudio de Crédito*

Las secciones del formulario se muestran como tarjetas:

| Sección | Contenido | Clave de verificación |
|---|---|---|
| A | Información del estudiante | `student` |
| B | Información del deudor solidario | `cosigner` |
| C | Pago del estudio de crédito | `payment` |
| D | Plan de crédito + **tabla de amortización** | `plan` |
| E | Pago de la cuota inicial | `initial_payment` |
| F | Autorizaciones y declaraciones | — (solo lectura) |

Además: *Gestión de Estado* (rechazar, cancelar, solicitar/aprobar eliminación),
*Historial de Estados* e *Historial de Cambios en los Datos* (auditoría).

![Detalle — estado y Sección A](./capturas/11a-detalle-estudiante.png)

**Verificación por sección.** Para A–E el usuario elige un estado y escribe una
nota (`application_verifications`, una fila por sección, *upsert*):

| Estado | Significado |
|---|---|
| `cumple` | La sección está correcta. |
| `no_cumple` | Hay que corregir algo. |
| `requiere_aprobacion_rector` | Excepción que debe autorizar el Rector (se le envía un correo). |
| `autorizado_rector` | El Rector la autorizó; cuenta como cumplida. |

Sección B marcada como *Requiere Aprobación Rector*. *Dar Resolución* registra la
decisión; el botón aparece para el Rector y también para el administrador:

![Detalle — Sección B pendiente del Rector](./capturas/11b-detalle-deudor-rector.png)

**Cambio automático de estado** (`evaluateAutoStatus()`), que se ejecuta al
guardar una verificación o la amortización, y una vez al abrir la solicitud:

1. Si **todas** las secciones están en `cumple` o `autorizado_rector`:
   - con Plan Especial pendiente del Rector → se queda en `en_revision`;
   - con la novedad *un solo deudor* pendiente, o si el deudor solidario es el
     mismo estudiante sin autorización del Rector → se queda en `en_revision`;
   - con amortización completa (si hay cuotas: cada fila con fecha y valor > 0) → **`aprobado`**;
   - sin amortización completa → se queda en `en_revision` con aviso.
2. Si alguna sección está en `no_cumple` → **`requiere_ajustes`**.
3. En cualquier otro caso → `en_revision`.

También actualiza la columna `has_rector_pending`, que alimenta el filtro
*Pendiente del Rector* del listado. Si el cambio automático falla, se muestra el
error (antes se perdía en silencio).

**Edición de datos.** Admin y rector pueden editar campos de las secciones
(`EditableField`) mientras la solicitud está en `en_revision` o
`requiere_ajustes`. Cada cambio queda auditado por un trigger en
`application_change_log` (campo, valor anterior, nuevo, quién y rol). Las
etiquetas legibles de los campos están en `src/lib/applicationFieldLabels.ts`.

**Editor del plan (Sección D).** `PlanEditorDialog` permite cambiar el plan;
pasar a Plan Especial usa la RPC `apply_special_plan` (ver [§10](#10-planes-de-crédito)).
Al asignar el Plan Especial se borra la amortización para diligenciarla de nuevo.

![Detalle — plan y tabla de amortización](./capturas/11c-detalle-plan-amortizacion.png)

**Novedad *un solo deudor* (Sección B).** Para las solicitudes que rectoría
autoriza solo con el estudiante, que en el formulario repite sus datos como
deudor solidario. `SingleDebtorPanel` avisa si ambos documentos coinciden:

- Cualquier usuario interno la solicita con una justificación
  (`request_single_debtor`): queda pendiente y se envía correo al Rector. Si la
  registra el Rector, queda autorizada de inmediato.
- Solo el Rector decide (`review_single_debtor`). Al autorizar, la Sección B queda
  *Autorizado por Rector*; al rechazar, queda *No cumple* y la solicitud pasa a
  `requiere_ajustes`.
- Admin o rector pueden retirarla (`remove_single_debtor`); la Sección B se
  verifica de nuevo.
- Se puede usar hasta antes de enviar a firma (también en `aprobado`).

Autorizada, los documentos salen con una sola firma, no se envían correos de
deudor solidario y la consulta pública solo menciona la firma del estudiante.

**Historiales.** Al final quedan los cambios de estado y cada dato editado, con
su valor anterior, el nuevo y quién lo cambió.

![Detalle — historiales](./capturas/11d-detalle-historiales.png)

### 9.2 Pestaña *Firmas* (aprobado / pendiente firma / matrícula autorizada)

La firma se hace en **ZapSign**, fuera de la app. El panel guarda los enlaces:

La pestaña ayuda a preparar el pagaré: datos listos para copiar, número del
pagaré (`AAAAMM001-CÓDIGO`), nombre sugerido del archivo y *Descargar Excel*
(respaldo, para combinar correspondencia en Word).

**Generar PDF para firma** crea en el navegador el formato institucional *Acta de
compromiso estudiante y garantías* (versión 6): acta, pagaré, carta de
instrucciones y poder. Código en `src/lib/guarantees/` (`template.ts` tiene el texto
legal tomado del Word; si el formato cambia de versión, se actualiza ahí).

- Lleva dos firmas, o solo la del estudiante con *un solo deudor* autorizado.
- El valor, las fechas y el lugar del pagaré van **en blanco a propósito**: se
  diligencian según la carta de instrucciones.
- Se bloquea si falta la decisión del Rector, la amortización o datos de firmantes.

1. El gestor sube el PDF a ZapSign y pega el/los **link(s) de envío**
   (estudiante y, opcional, deudor) → `saveZapSignSendLink()` → estado
   **`pendiente_firma`**.
2. Con las firmas completas, pega el **link del documento firmado** →
   `saveZapSignLink()` → estado **`matricula_autorizada`** + correo al estudiante.

Paso 1, con la solicitud aprobada:

![Firmas — paso 1](./capturas/13-firmas-aprobado.png)

Paso 2, esperando las firmas:

![Firmas — paso 2](./capturas/14-firmas-pendiente.png)

### 9.3 Pestaña *Matrícula Financiera*

Visible solo en `matricula_autorizada`: genera la *Autorización de Matrícula
Financiera* para imprimir y entregar al estudiante. El logo sale roto porque
falta el archivo en el repositorio (ver [§20](#20-limitaciones-conocidas-y-pendientes)).

![Matrícula financiera](./capturas/15-matricula.png)

### 9.4 Eliminación de solicitudes

- El **gestor** no borra: *solicita* la eliminación (`deletion_requested_at/by`).
- **Admin/rector** ven el aviso y la **aprueban** (Edge Function
  `delete-application`, que borra en cascada) o la **rechazan** (limpia los campos).

### 9.5 Reportes

Se eligen estados, planes y rango de fechas, y se pulsa *Generar Reporte*.
Muestra los totales y la tabla; *Exportar Excel* descarga
`Reporte_CrediNOVA_<fecha>.xlsx` e *Imprimir* genera la versión en papel. Los
borradores nunca se incluyen, aunque se marque ese filtro.

![Reportes](./capturas/16-reportes.png)

### 9.6 Configuración

**Costos de Estudio.** Valor del estudio de crédito por año. El landing muestra el del
año más reciente registrado, así que al crear el del año siguiente empieza a regir de inmediato.

![Costos de estudio](./capturas/17-costos-estudio.png)

**Programas Académicos.** Nombre y valor de matrícula, que llena el valor del
semestre en el formulario. Los inactivos no aparecen para el estudiante.

![Programas académicos](./capturas/18-programas.png)

**Correo Electrónico.** Envía un correo de prueba y muestra a quién se notifica
en cada evento.

![Configuración de correo](./capturas/19-correo.png)

**Usuarios y Permisos** (solo administrador y rector). Crear, editar, activar y
eliminar usuarios. Quien entra por primera vez con Google aparece *Inactivo* y
se activa aquí. Las tarjetas de permisos son texto informativo: dicen que el
Rector solo lee la configuración, pero en el código tiene los mismos permisos
que el administrador.

![Usuarios y permisos](./capturas/20-usuarios.png)

**Monitoreo Supabase.** Al pulsar *Refrescar datos* compara el uso (base de datos,
almacenamiento, usuarios y conexiones) con los límites del plan gratuito.

![Monitoreo de Supabase](./capturas/21-monitoreo.png)

---

## 10. Planes de crédito

Reglas en `src/lib/creditPlan.ts`:

| Plan | Quién lo asigna | Cuota inicial mínima | Cuotas máx. | Saldo financiado |
|---|---|---|---|---|
| **50/50** (corto plazo) | Estudiante | 50 % del semestre | 2 | semestre − cuota inicial |
| **20/80** (mediano plazo) | Estudiante | 20 % del semestre | 3 | semestre − cuota inicial |
| **Especial** | Solo admin/rector | sin mínimo | 3 | valor configurado (`financed_amount`) |

### Plan Especial

El Rector lo aprueba o lo rechaza desde la Sección D del detalle:

![Plan Especial — vista del Rector](./capturas/12-plan-especial-rector.png)

Creado en la migración 00035 para casos excepcionales:

- **Admin** lo asigna con `apply_special_plan()` → `special_plan_status = 'pendiente_rector'`, se marca `has_rector_pending` y se notifica al Rector por correo.
- **Rector** lo asigna → queda `aprobado_rector` de inmediato.
- El **Rector** revisa con `review_special_plan()`: aprobar, o rechazar con motivo obligatorio (al rechazar se **restaura el plan anterior**, guardado en `special_plan_previous`).
- Validaciones en la RPC: justificación obligatoria, 1–3 cuotas, día de pago 1 o 15, semestre > 0, financiado > 0, cuota inicial + financiado ≤ semestre, y la solicitud debe estar en `en_revision` o `requiere_ajustes`.
- El trigger `guard_special_plan` impide asignar o modificar el Plan Especial por fuera de esas RPC (incluido el formulario público) y **bloquea pasar a `aprobado`** con el plan pendiente.

---

## 11. Autenticación, 2FA y sesiones

### 11.1 Inicio de sesión (solo personal interno)

![Acceso administrativo](./capturas/05-login-admin.png)

1. `/admin/login` → `signInWithGoogle()` con `hd=cotecnova.edu.co` y `prompt=select_account`.
2. Google → Supabase → `/auth/callback` (flujo **PKCE**, `detectSessionInUrl`).
3. `AuthContext` escucha `onAuthStateChange`:
   - descarta correos fuera de `@cotecnova.edu.co` (cierra sesión);
   - carga el perfil desde `internal_users` y lo cachea en `localStorage['current_user']`.
4. `AdminProtectedRoute` exige, en orden: sesión → perfil existente y activo (si no, `/admin/login?inactivo=1`) → **2FA**.

La restricción fuerte de dominio está en la pantalla de consentimiento de Google
configurada como **Interna** y en el proveedor Email/Password deshabilitado
(ver `MIGRACION_CREDINOVA.md`).

### 11.2 Doble factor (TOTP) obligatorio

`MfaGuard` usa el MFA nativo de Supabase (`src/lib/mfa.ts`):

| Situación | Pantalla |
|---|---|
| Sesión ya en **AAL2** | Acceso al panel. |
| Tiene factor TOTP verificado, sesión en AAL1 | `MfaVerifyCard`: código de 6 dígitos. |
| No tiene factor | `MfaEnrollCard`: escanear QR (o clave manual) con Google Authenticator/Authy y confirmar. |

Primera vez (el QR de la captura es de ejemplo):

![Configurar el 2FA](./capturas/07-2fa-configurar.png)

Siguientes ingresos:

![Verificar el 2FA](./capturas/08-2fa-verificar.png)

El resultado se cachea en memoria por usuario para no consultar en cada
navegación.

### 11.3 Caducidad de sesión (8 horas)

Tope absoluto de 8 h desde `last_sign_in_at` (no es por inactividad). Aviso 5
minutos antes; al caducar, cierra sesión y recarga en `/admin/login?expirada=1`.
Detalle completo en [`SEGURIDAD_SESIONES.md`](./SEGURIDAD_SESIONES.md).

### 11.4 Usuarios públicos

Los estudiantes **no tienen cuenta**: acceden con rol `anon`. Su “credencial” es
el código de solicitud + número de documento, o el código de borrador.

---

## 12. Base de datos

Postgres 17 en Supabase. El esquema se construye aplicando
`supabase/migrations/` en orden (`supabase db push`). `supabase/schema.sql` es un
volcado de referencia **anterior a la 00035** (no incluye Plan Especial ni
auditoría).

### 12.1 Tablas

| Tabla | Propósito |
|---|---|
| `applications` | Tabla central: una fila por solicitud o borrador. ~100 columnas con prefijos `student_*`, `cosigner_*`, `credit_study_*`, `initial_payment_*`, `zapsign_*`, `special_plan_*`, `deletion_*`. |
| `application_verifications` | Verificación por sección (`student`, `cosigner`, `payment`, `plan`, `initial_payment`). Única por (`application_id`, `section_name`). |
| `application_status_history` | Historial de cambios de estado. |
| `application_change_log` | Auditoría campo a campo de las ediciones internas (00035). |
| `internal_users` | Perfil del personal: `email`, `full_name`, `role`, `is_active`. `id` = `auth.users.id`. |
| `academic_programs` | Programas y valor de matrícula; `is_active` controla si aparecen en el formulario. |
| `credit_study_costs` | Valor del estudio de crédito por año. |
| `system_announcements` | Anuncios de la campana del panel. |
| `otps` | Códigos OTP por correo (15 min de vigencia). |
| `payment_plans`, `phone_validations`, `application_history`, `audit_logs` | Tablas heredadas del diseño inicial; el flujo actual casi no las usa (la amortización vive en `applications.amortization_schedule`, JSONB). |

`application_documents` existió (00009) y se eliminó en la 00014.

### 12.2 Columnas clave de `applications`

| Columna | Notas |
|---|---|
| `application_code` | Código público de 6 caracteres. En borradores es igual al `draft_code`. |
| `is_draft`, `draft_code`, `draft_current_step` | Gestión de borradores. |
| `status` | Uno de los 8 estados (CHECK constraint). |
| `credit_plan` | `50/50`, `20/80` o `especial`. |
| `semester_value`, `initial_payment`, `number_of_installments`, `financed_amount`, `payment_day_of_month` | Condiciones del crédito. |
| `amortization_schedule` | JSONB: `[{ installmentNumber, dueDate, amount }]`. |
| `has_rector_pending` | Bandera para el filtro *Pendiente del Rector*. |
| `rejection_reason` | Motivo de rechazo, ajustes o cancelación. |
| `zapsign_send_link`, `zapsign_cosigner_send_link`, `zapsign_signed_link` | Enlaces de firma. |
| `deletion_requested_at`, `deletion_requested_by` | Solicitud de eliminación del gestor. |

### 12.3 Funciones y triggers

| Objeto | Tipo | Qué hace |
|---|---|---|
| `handle_new_internal_user()` | Trigger en `auth.users` | Crea el perfil interno (ver [§5](#5-usuarios-y-roles)). |
| `is_admin()`, `is_active_admin()`, `can_manage_verifications()`, `current_internal_role()` | Helpers RLS | Consultan el rol del usuario autenticado. |
| `apply_special_plan()`, `review_special_plan()` | RPC `SECURITY DEFINER` | Plan Especial. |
| `request_single_debtor()`, `review_single_debtor()`, `remove_single_debtor()` | RPC `SECURITY DEFINER` | Novedad *un solo deudor*. |
| `get_previous_credit_data()` | RPC `SECURITY DEFINER` (pública) | Devuelve las secciones A y B del último crédito aprobado (ver [§7.3](#73-retomar-los-datos-de-un-crédito-anterior)). |
| `save_application_draft()`, `submit_application()`, `get_application_draft()`, `get_application_status()` | RPC `SECURITY DEFINER` (públicas) | Único acceso del público a `applications`: guardar borrador, enviar, recuperar por código y consultar por código + documento. Solo aceptan y devuelven campos del formulario; el estado y el código los fija la base de datos. |
| `guard_special_plan()` | Trigger en `applications` | Protege el Plan Especial. |
| `guard_single_debtor()` | Trigger en `applications` | Protege la novedad *un solo deudor* e impide aprobar si el deudor solidario es el mismo estudiante sin autorización. |
| Trigger de auditoría | Trigger en `applications` | Escribe `application_change_log`. |
| `update_updated_at_column()` | Trigger | Mantiene `updated_at`. |
| `monitor_get_*()` | Funciones | Métricas para el monitoreo; desde la 00034 solo las ejecuta `service_role`. |

### 12.4 Historial de migraciones (resumen)

| Rango | Tema |
|---|---|
| 00001–00008 | Esquema inicial, RLS, migración a Supabase Auth, correcciones de políticas. |
| 00009–00016 | Campos del formulario v3, ciudad/departamento, plan de crédito, borradores, bucket `public-documents`, verificaciones e historial. |
| 00021–00027 | ZapSign, amortización, flag de Rector, finalización anónima de borradores, solicitudes de eliminación. |
| 00028–00029 | Funciones de monitoreo y job `pg_cron` (no evita la pausa por sí solo). |
| 00030–00034 | Roles `admin`/`rector`, rector = admin, Google → inactivo por defecto, restricción de funciones de monitoreo. |
| 00035 | Plan Especial y auditoría de cambios. |
| 00036 | Retomar los datos de un crédito anterior. |
| 00037 | Funciones para los flujos públicos de solicitudes. |
| 00038 | Cierre del acceso público directo a `applications` y `otps`, y del autoregistro en `internal_users`. **Va después de publicar el frontend** (ver [§18](#18-despliegue-y-operación)). |
| 00039 | Solo el personal interno activo modifica programas, matrículas y costos; cierre de `payment_plans` y `phone_validations`. |
| 00040 | Novedad *un solo deudor*. **Va antes de publicar el frontend** que la usa. |
| 00041 | Valores de matrícula 2027, programas nuevos, opciones y derechos de grado. |
| 00042 | Anuncios del sistema. |

> Hay números repetidos (`00009`, `00014`, `00015`, `00016`) con nombres
> distintos; el orden real lo da el nombre completo del archivo.

---

## 13. Seguridad a nivel de filas (RLS)

RLS está activo en todas las tablas. En resumen:

- El público (`anon`) no tiene acceso directo a `applications` ni a `otps`. Crea,
  consulta y continúa solicitudes solo por medio de funciones RPC que exigen el
  código (y el documento, en la consulta). Directamente solo lee los catálogos
  del formulario.
- Programas académicos y costos del estudio: lectura pública; solo un perfil interno
  **activo** (admin, rector o gestor) los crea, edita o elimina.
- **No agregar políticas para `anon` sobre `applications`:** una política no puede
  comprobar qué código escribió el usuario, así que expondría todas las filas.
- La gestión de solicitudes, verificaciones, historiales y usuarios está pensada para el
  personal interno, según su rol.
- El bucket `public-documents` es de lectura pública.

Las políticas exactas están en `supabase/migrations/`. Las reglas de negocio más
sensibles (Plan Especial, auditoría) se imponen en triggers/RPC, no solo en el
frontend.

---

## 14. Edge Functions (backend)

En `supabase/functions/`, escritas en Deno. Se despliegan con
`supabase functions deploy`. Supabase inyecta `SUPABASE_URL`,
`SUPABASE_ANON_KEY` y `SUPABASE_SERVICE_ROLE_KEY`.

| Función | La llama | Qué hace |
|---|---|---|
| `send-email` | `emailService.ts` | Plantillas HTML por evento y envío vía **Resend**. |
| `send-email-test` | Configuración de correo | Envía un correo de prueba y reporta si hay claves configuradas. |
| `send-otp` | `OTPVerificationDialog` | Genera 2 OTP (estudiante y deudor), los guarda en `otps` (15 min) y los envía por **Brevo**. |
| `verify-otp` | — | Valida ambos OTP y los marca como usados. |
| `create-internal-user` | Usuarios y Permisos | Crea el usuario en Auth con `role` en metadatos y garantiza la fila en `internal_users`. |
| `update-internal-user` | Usuarios y Permisos | Actualiza Auth e `internal_users`. |
| `delete-internal-user` | Usuarios y Permisos | Borra el perfil y el usuario de Auth. |
| `delete-application` | Detalle de solicitud | Borra `payment_plans`, `phone_validations`, verificaciones, historial y la solicitud. |
| `supabase-monitor` | Monitoreo | Ejecuta las `monitor_get_*` con service role. |

### Secrets

```powershell
supabase secrets set RESEND_API_KEY="..." RESEND_FROM_EMAIL="..." BREVO_API_KEY="..."
```

Si `RESEND_FROM_EMAIL` no está definido, se usa `creditoycartera@cotecnova.edu.co`.

---

## 15. Notificaciones por correo

`src/services/emailService.ts` invoca `send-email`. Si el envío falla, se
muestra un aviso pero el flujo continúa (el correo nunca bloquea la operación).

| Evento | Cuándo | Destinatarios |
|---|---|---|
| `borrador_guardado` | Se guarda un borrador | Estudiante (con el código) |
| `solicitud_enviada` | Se envía la solicitud | Estudiante + deudor |
| `en_revision` | Cambio de estado | Nadie |
| `requiere_ajustes` | Cambio de estado | Estudiante |
| `aprobado` | Cambio de estado | Estudiante + deudor |
| `pendiente_firma` | Cambio de estado | Nadie (ZapSign envía su propio correo) |
| `matricula_autorizada` | Cambio de estado | Estudiante |
| `rechazado` | Cambio de estado | Estudiante + deudor |
| `cancelado` | Cambio de estado | Nadie |
| `rector_required` | Sección marcada *requiere aprobación del rector* o Plan Especial asignado por admin, o novedad *un solo deudor* solicitada | `rector@cotecnova.edu.co` (fijo en el código) |

La matriz de destinatarios está en `EVENT_RECIPIENTS`. Los correos llevan el
enlace a `/solicitud/consultar` del dominio actual.

---

## 16. Integraciones externas

| Servicio | Uso | Configuración |
|---|---|---|
| **Supabase** | BD, Auth, Storage, Edge Functions. | `.env` / Vercel; ver `MIGRACION_CREDINOVA.md`. |
| **Google Cloud (OAuth)** | Login del personal. | Cliente OAuth web, consentimiento *Interno*. |
| **Resend** | Correos transaccionales (`send-email`). | `RESEND_API_KEY`, `RESEND_FROM_EMAIL`. |
| **Brevo** | Envío de OTP (`send-otp`). | `BREVO_API_KEY`. |
| **ZapSign** | Firma electrónica. Integración **manual**: la app solo guarda los enlaces. | Cuenta ZapSign. |
| **Cloudinary** | Cargador del widget de subida (`src/lib/cloudinary-loader.ts`). Actualmente ninguna pantalla lo usa. | `VITE_CLOUDINARY_*`. |
| **Vercel** | Hosting, rewrites SPA, cron del keepalive. | `vercel.json`. |

---

## 17. Capa de servicios del frontend

Las páginas no llaman a Supabase de forma dispersa: usan `src/services/`. Las
funciones devuelven `{ success, data?, error? }` y registran el error en consola.

| Archivo | Funciones principales |
|---|---|
| `applications.ts` | `createApplication`, `saveDraft`, `getDraftByCode`, `getPreviousCreditData`, `finalizeDraft`, `getApplicationByCodeAndDocument`, `getApplicationById`, `updateApplicationStatus`, `canTransitionStatus`, `cancelApplication`, `saveZapSignSendLink`, `saveZapSignLink`, `saveAmortization`, `updateApplicationData`, `applySpecialPlan`, `reviewSpecialPlan`, `getApplicationChangeLog`, `requestDeletion`, `rejectDeletion`, `deleteApplication`, `getApplicationsForReport`. Convierte entre camelCase (TS) y snake_case (BD) con `formToDbFormat` / `dbToApplication`. |
| `verifications.ts` | `saveVerification`, `getVerifications`, `saveStatusHistory`, `getStatusHistory`, `checkAllVerificationsMet`, `hasAnyNonCompliant`, `hasRectorPending`, `SECTION_LABELS`. |
| `emailService.ts` | `notifyDraftSaved`, `notifyApplicationSubmitted`, `notifyStatusChange`, `notifyRectorRequired`. |
| `users.ts` | `getAllUsers`, `createUser`, `updateUser`, `deleteUser`, `isAdministrator`. |
| `config.ts` | CRUD de `credit_study_costs` y `academic_programs`. |
| `announcements.ts` | CRUD de `system_announcements`. |
| `auth.ts` | Funciones heredadas de login con contraseña; hoy se usan sobre todo `getCurrentUserSync` / `setCurrentUser` (caché del perfil). |

Utilidades en `src/lib/`: `currency.ts` (formato COP sin decimales), `date.ts`
(formatos de fecha y `.ics`), `creditPlan.ts`, `application-status.ts`,
`applicationFieldLabels.ts`, `mfa.ts`, `session-policy.ts`, `assets.ts` (rutas
de logos).

Errores de negocio lanzados por triggers (`RAISE EXCEPTION`, código `P0001`) se
muestran tal cual al usuario.

---

## 18. Despliegue y operación

### Despliegue

- **Frontend:** Vercel importa el repo; build `vite build` → `dist/`. Todas las
  rutas salvo `/api/*` se reescriben a `index.html` (SPA).
- **Base de datos:** `supabase link` + `supabase db push`.
- **Orden para las migraciones 00036 a 00038** (sin interrumpir el servicio):
  1. Ejecutar la 00036 y la 00037 (SQL Editor de Supabase). El sitio actual sigue igual.
  2. Publicar el frontend en Vercel y probar guardar, recuperar, enviar y consultar.
  3. Ejecutar la 00038. Quien tenga abierto el formulario anterior deberá recargarlo.

  `supabase db push` las aplicaría todas de una vez: usarlo solo después del
  paso 3, para registrarlas (las tres se pueden ejecutar de nuevo sin problema).
- **Funciones:** `supabase functions deploy` + `supabase secrets set`.
- **Auth:** proveedor Google activo, Email desactivado, TOTP habilitado, Site
  URL y Redirect URLs (`/auth/callback`) de producción, previews y localhost.
- **Recomendado:** *Authentication → Sessions → Time-box user sessions = 8 hours*.

La guía completa, con el arranque del primer administrador y la lista de
verificación end-to-end, está en [`MIGRACION_CREDINOVA.md`](../MIGRACION_CREDINOVA.md).

### Keepalive (plan gratuito de Supabase)

Supabase pausa el proyecto tras ~7 días sin actividad externa:

1. **Vercel Cron** (principal): `GET /api/keepalive` todos los días a las 12:17 UTC. Consulta `academic_programs`. Protegido con `CRON_SECRET` si está definido.
2. **GitHub Actions** (respaldo): `.github/workflows/supabase-keepalive.yml` cada 2 días; requiere los secrets `SUPABASE_URL` y `SUPABASE_ANON_KEY`.

### Monitoreo

La página *Monitoreo Supabase* muestra el uso de BD y storage frente a los
límites del plan.

---

## 19. Calidad de código y convenciones

- **TypeScript** estricto con alias `@/` → `src/`. `pnpm typecheck` usa `tsgo`.
- **Biome** (`biome.json`): solo lint de reglas puntuales (dependencias no
  declaradas, redeclaraciones, CommonJS); el formateador está desactivado.
- **ast-grep** (`.rules/*.yml`, ejecutadas por `.rules/check.sh`): reglas de UI
  como uso correcto de `SelectItem`, contraste, anidamiento de `Slot`, hook de
  toasts y lectura del body en Edge Functions. `.rules/testBuild.sh` prueba el build.
- **Idioma:** UI, comentarios, commits y documentación en español.
- **Commits:** convención tipo `feat(solicitudes): …`, `fix(…): …`.
- **Diseño:** verde institucional `#00602F`, naranja `#EE7117`, gris `#525252`;
  tipografías Poppins (títulos) y Source Sans 3 (cuerpo). Configurado en
  `tailwind.config.js` e `index.css`.
- Las páginas se cargan de forma perezosa (`React.lazy`) desde `routes.tsx`.

---

## 20. Limitaciones conocidas y pendientes

Puntos detectados al revisar el código, útiles para priorizar mejoras:

**Funcionalidad**

- `OTPVerificationDialog` y `verify-otp` existen pero el formulario actual no los usa.
- Cloudinary está configurado pero ninguna pantalla sube archivos.
- ZapSign es manual (copiar y pegar enlaces); no hay webhook.
- El correo del Rector (`rector@cotecnova.edu.co`) está fijo en el código.
- El cambio automático de estado se ejecuta en el navegador; si dos personas
  editan a la vez, el último en guardar decide.

**Mantenimiento**

- `supabase/schema.sql` está desactualizado respecto a la 00035.
- `supabase/secrets/required.json` repite claves.
- El README menciona `pnpm lint`, que no existe.
- `docs/prd.md` describe roles (`Aprobador`) que ya no aplican.
- Los logos de `public/images/brand/` son provisionales.

---

## 21. Glosario

| Término | Significado |
|---|---|
| **Deudor solidario** | Codeudor que respalda el crédito del estudiante. |
| **Estudio de crédito** | Pago previo que cubre el análisis de la solicitud (valor por año en `credit_study_costs`). |
| **Cuota inicial** | Pago inicial del semestre según el plan. |
| **Saldo financiado** | Lo que se paga en cuotas tras la cuota inicial. |
| **Amortización** | Tabla de cuotas con fecha y valor. |
| **Matrícula financiera** | Autorización final para que el estudiante quede matriculado. |
| **AAL1 / AAL2** | Nivel de autenticación de Supabase: solo Google / Google + TOTP. |
| **RLS** | *Row Level Security*: políticas de Postgres que filtran qué filas ve o cambia cada usuario. |
| **RPC** | Función de Postgres invocada vía `supabase.rpc()`. |
| **Edge Function** | Función serverless de Supabase (Deno). |
