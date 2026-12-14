# Bitácora del proyecto – Agenda de citas Fundación Social Opciones

Registro corto de lo que se va creando. Más reciente abajo.

## Decisiones acordadas
| Tema | Decisión |
|---|---|
| Sede | Una. No se controlan consultorios; los solapamientos se impiden por especialista |
| Especialistas | 1 por especialidad (el modelo admite varios) |
| Cita | Bloques de 60 min, sin descansos. Zona horaria America/Bogota; `timestamptz` |
| Estados | `confirmada` (ocupa agenda), `cancelada`, `asistida`, `no_asistio` |
| Chatbot | Mínimo 2 h de antelación, máximo 30 días; 1 cita activa por paciente y especialidad |
| Paciente | Tipo y n.º de documento (identifica), nombres, apellidos; teléfono solo contacto |
| Stack | Angular 22.2 (Node 24.22 LTS), Angular Material, Supabase, FullCalendar 7 (MIT) |
| Admin inicial | fundacionsocialopciones2@gmail.com (se identifica por id de usuario; el correo puede cambiarse) |

## Supabase
Proyecto: `chatbot-fundacion` (ref `mibnstzninkpzmlrvlro`, `us-east-1`, plan Free).
Cuenta: fundacionsocialopciones2@gmail.com. Migraciones en [supabase/migrations](../supabase/migrations).

| # | Migración | Qué crea |
|---|---|---|
| 01 | tablas_base | `profiles`, `specialties`, `specialists`, `specialist_specialties`, `patients`, `weekly_schedules`, `time_blocks`, `appointments`, `audit_log`; restricciones EXCLUDE anti-solapamiento |
| 02 | rls_permisos | RLS en todas las tablas, `is_admin()`, `my_specialist_id()`, privilegios mínimos |
| 03 | agenda_nucleo | Esquema interno `agenda`: `free_slots`, `availability`, `book`, `cancel`, `reschedule`, `upsert_patient` |
| 04 | rpc_publicas | `admin_*` (admin), `my_agenda` (especialista), `bot_*` (solo service_role) |
| 05 | conflictos_auditoria | Triggers que impiden cambios de horario/bloqueo/desactivación con citas futuras (SQLSTATE `AG409`); auditoría sin PII; guard de roles |
| 06 | datos_iniciales | 4 especialidades, 4 especialistas y sus horarios |
| 07 | fix_trigger_conflictos | Corrección hallada por las pruebas |
| 08 | rpc_horarios_y_estado | Columna `profiles.email`; RPC atómicas `admin_set_weekly_schedule`, `admin_save_block`, `admin_set_specialist_active` (ejecutada a mano en el SQL Editor; no figura en el historial de migraciones) |

Pruebas: [supabase/tests/01_permisos_agenda.sql](../supabase/tests/01_permisos_agenda.sql) → 33/33 OK (se revierte con ROLLBACK). Las 6 pruebas de la migración 08 también pasaron (conflicto AG409 con ids, bloqueo, desactivación, no-admin); falta guardarlas como archivo.

### Edge Functions
| Función | JWT | Qué hace |
|---|---|---|
| `admin-users` | Sí | Solo administradores (verificado en servidor con `is_admin`). Acciones: `create_specialist` (invita por correo y crea perfil, especialista y especialidades; si algo falla revierte), `change_email`, `set_active` (activa/desactiva; si hay citas futuras responde 409 con los ids; además bloquea/desbloquea el acceso en Auth). Probado: sin token y con la clave pública responde 401. |

Código en [supabase/functions/admin-users](../supabase/functions/admin-users/index.ts).

## Frontend (carpeta `web/`)
Angular 22.2 · Node 24.22 · Material 22 · Signal Forms · FullCalendar 7 (MIT) · Vitest. Compila sin errores (`ng build`).

| Pantalla | Ruta | Rol |
|---|---|---|
| Iniciar sesión / Recuperar / Crear contraseña | `/ingresar`, `/recuperar`, `/restablecer` | público |
| Agenda con filtros, nueva cita, cancelar, reprogramar, asistencia | `/admin/agenda` | admin |
| Especialistas (crear, editar, activar/desactivar, enviar enlace) | `/admin/especialistas` | admin |
| Horarios semanales y bloqueos (con detección de conflictos) | `/admin/horarios` | admin |
| Cursos del chatbot e inscritos (filtros por categoría, curso, estado y nombre/documento) | `/admin/cursos` | admin |
| Asesorías jurídicas y generales y sus solicitudes (mismos filtros) | `/admin/asesorias` | admin |
| Dashboard (inicio del especialista): cifras, próxima cita, por cerrar, hoy, gráficos | `/mi-panel` | especialista |
| Calendario mensual/semanal/diario + lista (móvil) | `/mi-agenda` | especialista |

Diseño: minimalista, azul y amarillo del logo, textos en español, hora de Bogotá, estados de carga/vacío/error/conflicto.
Código: `core/` (modelos, sesión, guards, acceso a datos), `shared/` (marco, estados, selector de cupos), `features/`.

### Notas
- La tabla `documentos_fundacion` y la función `match_documentos` ya existían (no son de este sistema). Se activó RLS en `documentos_fundacion` (sin políticas: solo `service_role` accede).
- Los avisos del linter "SECURITY DEFINER ejecutable por authenticated" son intencionales: cada función `admin_*` verifica `is_admin()` dentro.

### Primer administrador y primera prueba
- Usuario creado en Auth (fundacionsocialopciones2@gmail.com) y perfil `admin` asignado por SQL.
- Error hallado al ingresar: «Tu cuenta no está habilitada». Causa: condición de carrera en `AuthService` (el evento de Supabase y el inicio de sesión cargaban el perfil a la vez). Corrección: las cargas de sesión se encolan. Ingreso verificado por el usuario.

### Verificación contra la base real (20 oct)
- Coinciden con las migraciones: 9 tablas propias con RLS, restricciones EXCLUDE (citas y horarios), 16 políticas, funciones `admin_*`/`my_agenda`/`bot_*` con permisos correctos, triggers de bloqueo/conflicto/auditoría, esquema `agenda` sin acceso para ningún rol, Edge Function `admin-users` v1.
- Datos actuales: 4 especialidades, 4 especialistas (0 con usuario), 8 franjas, 1 perfil (admin), 2 pacientes y 2 citas de prueba.
- **Apareció código que no creó este proyecto:** tablas `bot_config`, `bot_nodos`, `bot_sesiones`, `bot_mensajes`, `bot_inscripciones`, `bot_solicitudes_cita` y funciones `bot_responder`, `bot_formulario`, `bot_form_guardar`, `bot_horarios_disponibles`, etc. (motor de chatbot por menús dentro de Postgres).
- **Lógica duplicada:** `bot_horarios_disponibles` recalcula disponibilidad (por defecto 21 días y 2 h; no 30 días) y `bot_form_guardar` inserta directo en `appointments`, sin pasar por `agenda.book` (sin regla de una cita activa por paciente/especialidad, sin el bloqueo por especialista, clave de idempotencia aleatoria). La restricción EXCLUDE y los triggers de conflicto sí protegen contra solapamientos. Decisión pendiente: unificarlas con `bot_availability`/`bot_book_appointment`.
- Aviso de seguridad de Auth: protección contra contraseñas filtradas desactivada.

### Unificación de reglas del chatbot (20 oct) — migración 09
- Aprobado por el usuario. Se reemplazaron solo 2 funciones del motor de menús; menús, textos y formulario no cambian:
  - `bot_horarios_disponibles` → ahora usa `agenda.availability` (misma disponibilidad del dashboard). `bot_config` solo puede ser más estricta (mín. 2 h, máx. 30 días; hoy 21 días).
  - `bot_form_guardar` → reserva con `bot_book_appointment`: idempotente (clave estable `wa-` + hash de teléfono, especialista y hora), una cita activa por paciente/especialidad, bloqueo por especialista, solo `confirmada` ocupa agenda. Si el horario se ocupó, vuelve a ofrecer fechas; si ya tiene cita activa, lo informa; si hay datos inválidos o error, deja una solicitud en `bot_solicitudes_cita` con el motivo.
- Respaldo para revertir: [supabase/backups/20261020_bot_funciones_originales.sql](../supabase/backups/20261020_bot_funciones_originales.sql).
- Pruebas: 12/12 OK (ventana, paridad con la agenda, reserva, reintento sin duplicar, cupo visible para el dashboard, una cita activa, horario tomado, datos inválidos, inscripciones, `bot_responder`). Revertidas con ROLLBACK.
- Seguridad: la clave `sb_secret_` estaba escrita en el nodo HTTP de n8n (y quedó expuesta en la conversación). Debe rotarse y guardarse como credencial.

### Chatbot sin agenda: informa en vez de pedir «día y horario» (20 oct) — migración 10
- Antes de pedir ningún dato personal, `bot_form_iniciar` revisa si el servicio tiene agenda y horarios. Si no, **informa y no abre el formulario**; la persona sigue en el menú (pie «0 Volver · menu»).
  - Servicio sin especialidad enlazada (hoy: Optometría, Salud mental, Fisioterapia): «ℹ️ Por este chat todavía no es posible agendar *{servicio}*.»
  - Especialidad sin horarios libres: «😕 Por ahora no hay horarios disponibles para *{servicio}*. La agenda se actualiza con frecuencia: intenta de nuevo más adelante.»
  - Textos editables en `bot_config`: `mensaje_sin_agenda` y `mensaje_sin_horarios`.
- Se eliminó el paso «¿Qué día y horario prefieres?» y ya no se promete que la fundación se comunicará. Si una reserva falla por un error inesperado, el bot dice «No pudimos agendar tu cita en este momento…» y deja constancia en `bot_solicitudes_cita`.
- Respaldo: [supabase/backups/20261020_bot_formulario_originales.sql](../supabase/backups/20261020_bot_formulario_originales.sql). Pruebas: [04_bot_sin_agenda.sql](../supabase/tests/04_bot_sin_agenda.sql), 9/9 OK.
- Hallazgo para decidir: los servicios dentales Implantología, Endodoncia, Periodoncia, Higiene oral, Odontopediatría, Laboratorio y Diseño de sonrisa se agendan como «Odontología general» (Dr. Jorge Riveros). Cambiarlo se hace en `bot_nodos.especialidad`.

### Sin registro de fallos (20 oct) — migración 11
- A pedido de la fundación, `bot_form_guardar` **ya no escribe nada** cuando una reserva falla: el paciente recibe «No pudimos agendar tu cita en este momento…» y no se guarda ningún registro (esto reemplaza lo anotado en la migración 10 sobre `bot_solicitudes_cita`).
- Verificado (5/5): el fallo avisa, no guarda registro, no crea cita ni paciente; la reserva normal sigue funcionando.
- `bot_solicitudes_cita` ya no recibe filas. Solo `bot_form_guardar` la usaba (ninguna vista, llave ni política depende de ella). Contiene **1 fila anterior** (Optometría, «21 de octubre 10 am», del flujo viejo de preferencia, con teléfono y documento). Pendiente: decidir si se elimina la tabla.

### Tabla `bot_solicitudes_cita` eliminada (20 oct) — migración 12
- La eliminó el usuario a mano en el SQL Editor (`drop table public.bot_solicitudes_cita;`). Verificado: la tabla ya no existe y ninguna función la menciona. Tablas `bot_*` restantes: `bot_config`, `bot_inscripciones`, `bot_mensajes`, `bot_nodos`, `bot_sesiones`.
- Con la tabla ausente, la reserva por el bot, el aviso de fallo y `bot_responder` funcionan (3/3 OK, revertido).
- Estructura (sin datos) respaldada en [supabase/backups/20261020_bot_solicitudes_cita_estructura.sql](../supabase/backups/20261020_bot_solicitudes_cita_estructura.sql). Como la migración 12 se ejecutó a mano, no figura en el historial de Supabase.

### Cierre de sesión por inactividad (20 oct) — frontend
- **15 minutos** sin actividad cierran la sesión; **aviso 60 s antes** con cuenta regresiva y «Continuar sesión» / «Cerrar sesión». Configurable en `environment.ts` (`inactividad`).
- Código: [core/inactividad.service.ts](../web/src/app/core/inactividad.service.ts), [shared/aviso-inactividad.ts](../web/src/app/shared/aviso-inactividad.ts); `AuthService` (cierre local y `sesionPerdida`), `App` (arranque y redirección) e `Ingresar` (mensaje del motivo).
- Decisiones de diseño: compara marcas de tiempo (si el equipo se suspende, al volver cierra de inmediato); la última actividad se comparte entre pestañas por `localStorage` (solo un número); no cuenta el movimiento del ratón; durante el aviso solo «Continuar» extiende; al cerrar se cierran todos los diálogos; `signOut` local (no cierra otros dispositivos); si la sesión se pierde por otra causa (otra pestaña, expiración) se redirige al ingreso; sin sesión no hay oyentes ni temporizadores.
- Pruebas unitarias (Vitest, reloj simulado): 9/9 OK. Hallazgo corregido: el vigilante reintentaba el cierre cada segundo si no cambiaba la sesión; ahora actúa una sola vez por sesión y el cierre local nunca lanza error.
- Límite conocido: es una capa del cliente. La caducidad de sesión del servidor (tiempo máximo e inactividad en Supabase Auth) requiere el plan Pro.

### Nuevas especialidades (21 oct) — migración 13
- Según el cuadro de servicios de la fundación se agregaron 7 especialidades: Endodoncia, Periodoncia, Odontopediatría, Psicología, Fisioterapia, Optometría y Fonoaudiología (60 min). Aparecen solas en el modal «Nuevo especialista» (se leen de la tabla `specialties`).
- Sin especialistas activos no ofrecen cupos y el chatbot no las lista (verificado: sigue ofreciendo las 4 anteriores).
- Diferencias entre el cuadro y lo configurado, **pendientes de decidir**: Dr. Darío Campos figura L–V 8:00–17:00 con citas de **3 horas** (hoy: sábados 9–12, 60 min); hay citas «a domicilio» (Dr. Guerra, Fisioterapia), que el modelo no contempla; «Sede Chapinero» y «Sede Fundación» comparten dirección; faltan los nombres de Fisioterapia, Optometría y Fonoaudiología; 5 especialistas del cuadro aún no están creados (Sergio Rodríguez, Clemencia Vaquero, María, Camilo Alemán, Orquídea Chaparro).

### Acceso del primer especialista de prueba (21 oct)
- Usuario creado por el administrador en Supabase Auth (correo de prueba con alias `+prueba` de la cuenta de la fundación, confirmado, contraseña elegida por el administrador) y enlazado por SQL a **Dr. Darío Campos**: perfil con rol `especialista` y `specialists.profile_id`. No se duplicó el especialista.
- Verificado simulando su sesión (solo lectura): no es administrador; ve únicamente su registro, su perfil, su horario y sus citas; no puede leer la tabla de pacientes. Pendiente: que el usuario lo pruebe en el navegador (calendario).
- El correo definitivo del médico se cambia después desde «Editar especialista».

### Mejoras al calendario del especialista (22 oct) — frontend
- **Lista:** ya no usa la vista semanal de FullCalendar. Es una lista propia con **todas las citas próximas** (confirmadas, desde hoy y hasta ~13 meses; incluye la que está en curso), de la más cercana a la más lejana, sin agrupar por día. Muestra «Próxima», «Hoy»/«Mañana», total de citas, «Actualizar», estados de carga/vacío/error y «Ver detalle». En móvil las filas se apilan como tarjetas. Código: `features/especialista/lista-citas.ts`, `core/citas.util.ts`.
- **Título del mes/semana/día:** barra propia con título grande (hasta 2.4 rem), botones anterior/Hoy/siguiente con etiquetas accesibles y anuncio del periodo (`aria-live`). Se oculta la barra de FullCalendar.
- **Citas más grandes:** FullCalendar 7 usa nombres de clase cifrados (no se pueden estilizar con CSS), así que cada cita usa contenido propio (`eventContent`) con hora, paciente y especialidad en letra de 15 px; en el mes son barras de color sólidas; franjas de 44 px en semana/día; hasta 3 citas por día en el mes; horas en formato 24 h.
- El detalle de la cita pasó a `detalle-cita.ts` (compartido por lista y calendario).
- Cambios de API de FullCalendar 7 hallados al compilar: `slotLabelFormat` → `slotHeaderFormat`; no existe `updateSize()` (se redimensiona solo).
- Pruebas (Vitest): 18/18 OK; nuevas para el orden y filtrado de la lista, estados vacío y de error. **Pendiente: verificación visual en el navegador** (tamaño real de las citas en el mes).

### Especialistas y horarios del cuadro (22 oct) — migración 14
- **Dr. Darío Campos:** horario lunes a viernes 8:00–17:00 y **Cirugía maxilofacial = citas de 180 min** (3 horas, 3 cupos por día: 8–11, 11–14, 14–17). **Se conserva su sábado 9:00–12:00**: tiene una cita futura confirmada (sáb 31 oct 11:00, Johana Galindo Galindo, por WhatsApp) y el sistema no deja quitar el horario sin resolverla. Pendiente: reprogramarla/cancelarla y luego quitar el sábado.
- **5 especialistas creados sin usuario de acceso**, con el horario del cuadro: Dr. Sergio Rodríguez (Endodoncia, L–V 8–17), Dra. Clemencia Vaquero (Periodoncia, L–V 8–17), Dra. María (Odontopediatría, L–V 8–17), Camilo Armando Alemán Herrera y Orquídea Chaparro (Psicología, L–S 8–17). Nombres tal como figuran en el cuadro (se escribió «María» con tilde).
- Verificado: cada especialidad ofrece cupos con su especialista (próximos 14 días: Endodoncia 90, Periodoncia 90, Odontopediatría 90, Psicología 216, Cirugía 31…). Fisioterapia, Optometría y Fonoaudiología siguen sin especialista (faltan nombres) y sin cupos.
- **Pendiente de decisión:** los menús del chatbot de Endodoncia, Periodoncia y Odontopediatría siguen enlazados a «Odontología general» (Dr. Riveros), y «Salud mental» no está enlazado a ninguna especialidad (`bot_nodos.especialidad`). Citas a domicilio (Dr. Guerra, Fisioterapia): el modelo no las contempla.

### Revisión de estructura, estado y configuración (26 oct)
- **Estructura de carpetas** revisada contra la «Angular coding style guide» (v22, consultada por el MCP de Angular): organizar por áreas funcionales, un concepto por archivo, sin nombres genéricos (`utils.ts`), pruebas junto al código. Correcciones (con `git mv`, historial conservado; compila y 18/18 pruebas OK):
  - `shared/util.ts` → `shared/eventos-formulario.ts`; `core/citas.util.ts` → `core/proximas-citas.ts` (+ spec).
  - `core/` agrupado por tema: `core/auth/` (sesión y guards), `core/inactividad/` (servicio y aviso).
  - Archivos de un solo uso movidos a su área: `acceso.ts` → `features/acceso/`; `selector-cupos.ts` y `conflictos.ts` → `features/admin/`; `marco.ts` → `layout/`.
  - `dialogos-cita.ts` (3 componentes) → `nueva-cita.ts`, `reprogramar-cita.ts`, `cancelar-cita.ts`.
- **Gestión de estado:** señales de Angular (`signal`, `computed`, `effect`, `input`); RxJS no se importa en el código de la app (solo `.subscribe` sobre `afterClosed()` de los diálogos de Material); las llamadas a Supabase son Promesas con `async/await`; sin NgRx ni otra librería de estado.
- **Clave en `environment.ts`:** es la clave *publishable* (pública por diseño; la documentación de Supabase la declara segura para el código fuente y el navegador si hay RLS). Se revisó todo el historial de Git (3 commits): no hay claves secretas ni JWT. Mejora recomendada al pasar a producción: entornos separados (`ng generate environments`) con `fileReplacements` y valores de producción inyectados en el despliegue.

### Jerarquía de memoria (`CLAUDE.md`) (26 oct)
- El `CLAUDE.md` general se dividió por ámbito: raíz (principio, índice y convenciones del proyecto), `web/`, `web/src/app/core/` (+ `auth/`, `inactividad/`), `web/src/app/features/admin/`, `web/src/app/features/especialista/` (FullCalendar 7), `supabase/` (arquitectura de la base y motor del chatbot), `supabase/migrations/`, `supabase/tests/` y `supabase/functions/admin-users/`. Los subniveles se cargan solo al trabajar en esa carpeta. Al cambiar el comportamiento de un área, actualizar el `CLAUDE.md` de esa carpeta.

### `web/CLAUDE.md` completado y verificación de TypeScript (26 oct)
- Se llenó la plantilla (Comandos, Stack, Arquitectura, Estructura, Convenciones) con datos reales; se verificó que solo 3 archivos tocan Supabase (capas respetadas).
- **TypeScript estricto:** el `tsconfig.json` no declaraba `strict`; se comprobó que TypeScript 6.0.3 lo aplica por defecto (rechaza `any` implícito y `null` sin comprobar) y se dejó `"strict": true` explícito. `tsc` de app y de specs sin errores.
- **Build de producción** (no se había ejecutado antes): compila; el bundle inicial pesa 733 kB (169.9 kB comprimido) y supera el aviso de 500 kB (el límite de error es 1 MB). Pendiente opcional: reducir el bundle inicial.

### Subagente `security-reviewer` (27 oct)
- Creado en `.claude/agents/security-reviewer.md` (modelo sonnet). Herramientas: Read, Glob, Grep, Bash y 5 del MCP de Supabase de solo lectura (`get_advisors`, `list_tables`, `list_migrations`, `list_edge_functions`, `get_edge_function`). Revisa: autenticación/RBAC, secretos, validación de entradas, límites y abuso, CORS/configuración, fugas de datos en errores (prioridad máxima) y sesión. Informe por hallazgo con ubicación, severidad, categoría OWASP, escenario y arreglo.
- Límites conocidos: «solo lectura» es una instrucción (Bash no se puede restringir por herramienta); sin `execute_sql` no puede leer políticas RLS ni GRANT en vivo (los lee de las migraciones). Quedaron fuera a propósito la minimización de datos personales y la inyección SQL explícitas.
- Hallazgo abierto que debe reportar: la clave `sb_secret_` escrita en el nodo de n8n (pendiente de rotar).

### Primera revisión de seguridad completa (27 oct) — agente `security-reviewer`
- Alcance: 14 migraciones, 3 respaldos, Edge Function (código desplegado = repositorio), `web/src`, árbol de trabajo e historial de git (6 commits, sin secretos), contrastado en vivo (advisors, RLS activo, migraciones, función desplegada). `npm audit --omit=dev`: 0 vulnerabilidades.
- **Resultado: 1 Critical (ya conocido, fuera del repo), 0 High, 4 Medium, 7 Low.** Autorización en base de datos, Edge Function y escalada de rol: sin hallazgos.
- Critical: clave `sb_secret_` en un nodo de n8n (rotar y mover a credencial/Edge Function). Medium: (1) el bot revela que un documento tiene cita activa y `upsert_patient` sobrescribe el teléfono de un paciente existente; (2) sin límite de reservas por teléfono; (3) `bot_mensajes`/`bot_sesiones` guardan datos personales sin retención y `bot_responder` no está en el repo; (4) la inscripción a cursos no captura excepciones. Low: contraseñas filtradas desactivadas; `APP_URL`/`ALLOWED_ORIGINS` por defecto a localhost; registro público de usuarios posiblemente activo; sin CSP/cabeceras (hosting sin definir); `ErrorApi.detalle`/`mensajeDeError` conservan el mensaje crudo; 4 funciones ajenas sin `search_path`; el MCP de Supabase del agente no es de solo lectura por configuración.
- No verificado: políticas RLS y GRANT en vivo, código de `bot_responder`, flujo de n8n (firma de Meta, límites, retención), configuración de Auth, secretos de la función desplegada, hosting.
- Decisiones pendientes del usuario: cuáles correcciones aplicar (ver el resumen de la conversación).

### Correcciones del informe de seguridad (27 oct) — migración 15 y frontend
- **Teléfono (Medium):** el bot ya no sobrescribe el teléfono ni los nombres de un paciente existente (`agenda.upsert_patient_desde_bot`); el panel del administrador sí puede actualizar el teléfono (`agenda.upsert_patient` sin cambios).
- **Confirmación de cita ajena (Medium):** el bot responde el mismo texto ante cualquier fallo («No pudimos agendar tu cita… Si ya tienes una cita en este servicio y necesitas cambiarla… comunícate con la fundación»); ya no afirma que el documento tenga cita activa.
- **Límite por teléfono (Medium):** máximo **2 citas activas** (confirmadas y futuras) por número de WhatsApp. Se cuenta con un hash SHA-256 del número en `agenda.reservas_por_telefono` (esquema interno, sin acceso de la API), con bloqueo consultivo por número; cancelar libera cupo; un reintento idempotente no cuenta; reprogramar conserva el origen. El teléfono pasó a ser obligatorio para reservar por el bot. Límite = constante `c_max_por_telefono` en `bot_book_appointment`.
- **Intento fallido sin datos:** una reserva rechazada ya no deja al paciente creado (se revierte con un sub-bloque).
- **Inscripción a cursos (Medium):** captura errores y responde un mensaje amable sin detalle de Postgres.
- **Frontend (Low):** `ErrorApi` ya no guarda el mensaje crudo (se eliminó `detalle`) y `mensajeDeError()` solo muestra mensajes de `ErrorApi`; el resto, un texto fijo.
- Verificado: suite nueva `supabase/tests/05_endurece_canal_whatsapp.sql` 19/19 OK; regresión de las suites 03, 04 y las secciones afectadas de la 01: 20/20 OK (se actualizaron dos expectativas de las pruebas 01 y 03 por el cambio de comportamiento); frontend 23/23 pruebas, con `errores.spec.ts` nuevo. Versiones anteriores de las funciones: migraciones 03, 04 y 11.
- Sin cambiar a propósito: retención de `bot_mensajes`/`bot_sesiones` y el código de `bot_responder` (dependen del dueño del motor), configuración de Auth y de n8n (acciones del usuario).

### Teléfono del paciente visible para el especialista (28 oct) — migración 16
- **Decisión del responsable del proyecto:** el especialista ve el teléfono de contacto del paciente en el detalle de su cita (antes se ocultaba por minimización). `my_agenda` ahora devuelve `patient_phone`, solo de las citas del propio especialista.
- Migración 16 (recrea la función: `drop` + `create`): el MCP devolvió «declined» y el usuario la ejecutó a mano en el SQL Editor; verificada. Esa versión mostraba el teléfono solo en citas confirmadas.
- Migración 17 (28 oct): a pedido del usuario, el teléfono llega en **todas** las citas del especialista (confirmadas, asistidas, no asistidas y canceladas). Solo cambia el cuerpo (`create or replace`, aplicada por el MCP; permisos conservados).
- Verificado con `supabase/tests/06_my_agenda_telefono.sql`: 7/7 OK (teléfono en todas las citas propias, NULL si no hay, ninguna cita ajena, administrador y `anon` sin acceso).
- Frontend (27/27 pruebas): el detalle muestra el teléfono como enlace `tel:` y «No registrado» si no hay. La lista de próximas citas no lo muestra.
- Punto para revisión jurídica (Ley 1581): confirmar que el especialista necesita este dato también en citas pasadas.

### El especialista marca asistencia y cancela sus propias citas (28 oct) — migración 18
- **Decisión del responsable del proyecto:** cada especialista puede registrar «Asistió»/«No asistió» y cancelar citas, **solo de sus propios pacientes**.
- Migración 18 (aplicada por el MCP): `agenda.set_attendance` (misma lógica para administración y especialista), `my_set_attendance` y `my_cancel_appointment` (verifican `my_specialist_id()`; una cita ajena responde `not_found`, sin revelar que existe), y `admin_set_attendance` pasa a usar la misma función. Permisos: solo `authenticated` y `service_role`.
- Reglas en la base: asistencia solo en citas `confirmada` que ya empezaron (`not_started` si no); estado final no reversible; cancelar solo citas futuras (`in_past`). La cancelación libera el cupo y queda en `audit_log` con el actor.
- Verificado con `supabase/tests/07_especialista_gestiona_citas.sql`: 16/16 OK (propias sí, ajenas `not_found`, administrador no usa `my_*`, especialista no usa `admin_*`, `anon` denegado).
- Frontend: el detalle ofrece «Asistió»/«No asistió» (con confirmación) si la cita ya empezó y «Cancelar cita» (motivo opcional) si aún no; calendario y lista se recargan solos. Compilación correcta y 39/39 pruebas (nuevas: `detalle-cita.spec.ts` ampliado y `cancelar-cita-propia.spec.ts`).
- Límites conocidos: un clic equivocado en asistencia no se puede corregir desde la interfaz (solo por SQL); al cancelar, el paciente **no recibe aviso automático** (el diálogo lo advierte).
- Punto para revisión jurídica (Ley 1581): confirmar que el especialista puede cancelar citas sin pasar por administración.

### Dashboard del especialista y menú lateral (28 oct) — migración 19 y frontend
- **Decisiones del responsable del proyecto:** nueva pestaña «Dashboard», primera del especialista y su pantalla de inicio; tarjetas Hoy, Semana (lunes a domingo), Mes, Canceladas e Inasistencia, más próxima cita, citas por cerrar, citas de hoy, gráfico por día y estado del mes. Menú lateral izquierdo para ambos roles. La validación de la cédula en el chatbot queda en espera.
- Criterio acordado: «citas» = confirmadas + asistidas + no asistió; las canceladas se cuentan aparte. Inasistencia = no asistió / (asistidas + no asistió) del mes; sin citas resueltas se muestra «—».
- Migración 19 (aplicada por el MCP): `agenda.dashboard(especialista, instante)` hace todos los cálculos en hora de Colombia; `public.my_dashboard()` la expone solo al especialista (su propio id, hora actual). Permisos: `authenticated` y `service_role`; administrador → `forbidden`; `anon` sin acceso.
- Verificado con `supabase/tests/08_my_dashboard.sql`: 19/19 OK (instante fijo 28-oct 15:00, semana que cruza al 1-nov, canceladas aparte, citas de otro especialista excluidas, próxima cita, por cerrar, inasistencia nula sin datos, permisos).
- Frontend: `features/especialista/panel.ts` (ruta `/mi-panel`, inicio del especialista), `resumen.ts` (solo formato de texto), `AgendaApi.miDashboard()`. Gráficos en HTML/CSS sin librería, con tabla equivalente para lectores de pantalla. Los colores de estado de la app no se distinguen bien entre sí con daltonismo si van juntos; por eso los estados van en filas separadas con nombre y cifra (no se cambiaron los colores).
- `layout/marco.ts`: menú lateral (`mat-sidenav`) para administrador y especialista; en pantallas anchas es fijo y se contrae a íconos (la preferencia se guarda en el navegador), por debajo de 840 px se abre con ☰.
- Compilación correcta y 50/50 pruebas. Pendiente: revisarlo en el navegador.

### Rediseño con profundidad en toda la app (28 oct) — frontend
- **Decisión del responsable del proyecto:** aplicar las seis ideas propuestas para que la interfaz sea menos plana; la profundidad la decidí para **toda la app** (si solo el Dashboard la tuviera, la agenda y las tablas del administrador se verían planas a su lado). Se descartó el 3D literal (biseles, perspectiva) porque cansa y baja el contraste.
- Estilos globales (`styles.scss`): sombra de dos capas con tinte azul, borde más suave, radio de 16 px y elevación al pasar el mouse en tarjetas con acciones (`.tarjeta--accion`, desactivada con «reducir movimiento»). Afecta `.tarjeta`, `.tabla`, `.estado`, el calendario y los diálogos. `marco.ts`: barra y menú con sombra suave, fondo con degradado leve, ítem activo con relieve.
- Dashboard: saludo por nombre y hora de Bogotá; tarjetas de cifras con ícono de color, franja de acento y pastilla de comparación de una línea («+3 vs. ayer»; la frase completa queda para lectores de pantalla); «Próxima cita» como tarjeta protagonista (degradado azul, pastilla amarilla con el tiempo que falta, botones propios); estados vacíos con ícono grande; barras con degradado y el día de hoy en amarillo con contorno; barras de estado más gruesas.
- Accesibilidad: el color nunca es la única pista, los textos conservan contraste AA y el amarillo de las barras lleva contorno oscuro (el amarillo solo no llega a 3:1 sobre blanco).
- Presupuesto de estilos por componente subido a aviso 8 kB / error 12 kB en `angular.json` (el CSS del Dashboard pesa ~5,8 kB). Se tocó una configuración sin que se pidiera expresamente: queda anotado por si se prefiere revertirlo.
- 55/55 pruebas y compilación correcta. **No se ha visto en el navegador:** pendiente la revisión visual (colores, espacios, menú contraído y vista móvil).

### Pestaña «Cursos» del administrador (30 oct) — migración 20 y frontend
- **Decisión del responsable del proyecto:** nueva pestaña «Cursos» para ver todos los cursos y las personas inscritas, con filtros. Pidió revisar primero las tablas y no crear tablas innecesarias.
- Revisión de Supabase: **no existe una tabla de cursos**. El catálogo es el menú del chatbot (`bot_nodos`): los cursos son los nodos tipo `info` bajo las ramas con acción «inscripción» — Cursos de idiomas (8), Cursos de seguridad privada (15, en dos submenús), Primaria y bachillerato por ciclos (2) y Técnicos laborales (5): 30 cursos. Las inscripciones están en `bot_inscripciones` (3 reales al 30 oct, todas «pendiente»), con FK `curso_id → bot_nodos` y copia en texto del título y la categoría. Ambas tablas son del motor del chatbot, con RLS activo y sin políticas.
- Migración 20 (aplicada por el MCP), **sin tablas nuevas y sin tocar las tablas `bot_*`**: `agenda.cursos_catalogo()` (regla del catálogo), `public.admin_cursos()` (catálogo con número de inscritos; incluye «Sin curso vinculado» si un curso se borra del menú) y `public.admin_inscripciones(curso, categoría, estado, búsqueda)` (máx. 500, más recientes primero; búsqueda por nombre o documento sin puntos). Ambas exigen `is_admin()`; especialista → `forbidden`; `anon` sin acceso.
- Verificado con `supabase/tests/09_admin_cursos.sql`: 14/14 OK.
- Frontend: `features/admin/cursos.ts` (catálogo por categoría con contador; clic en un curso filtra sus inscritos), filtros (categoría, curso, estado, nombre o documento), tabla que se apila en móvil y `detalle-inscripcion.ts` con toda la información (documento, WhatsApp, teléfono de contacto, correo, ciudad, dirección, modalidad, fecha de autorización de datos). 64/64 pruebas y compilación correcta. Pendiente: revisarlo en el navegador.
- Solo lectura: el estado de la inscripción (pendiente, contactado, matriculado, cancelado) se muestra pero no se puede cambiar desde el dashboard.

### Pestaña «Asesorías» del administrador (30 oct) — migración 21 y frontend
- **Decisiones del responsable del proyecto:** una pestaña «Asesorías» con las asesorías jurídicas **y** las generales, filtrables; solo lectura; la solicitud de prueba por WhatsApp la hará él.
- Revisión de Supabase: no hay una tabla propia de asesorías. Los tipos están en el menú del bot (`bot_nodos`): **Asesoría jurídica** → Consultoría legal general, Defensa de derechos humanos, Derechos de petición; **Asesorías generales** → contables, empresariales y financieras, capacitaciones y diplomados, cátedra de la paz, derechos humanos, medios de comunicación alternativos, servicio social y pasantías, y el submenú «Simposios y bienestar empresarial» (3). Las solicitudes van a `bot_solicitudes` (`tipo = 'servicio'`; la misma tabla guarda citas sin agenda y urgencias). Al 30 oct la tabla tiene **0 registros**.
- Migración 21 (aplicada por el MCP), sin tablas nuevas y sin tocar las `bot_*`: `agenda.asesorias_nodos()`, `public.admin_asesorias()` y `public.admin_solicitudes_asesoria(...)`, ambas exigen `is_admin()`. Si el bot guarda la rama en vez del tipo concreto, la solicitud se muestra como «<rama>: sin tipo específico».
- Verificado con `supabase/tests/10_admin_asesorias.sql`: 15/15 OK (incluye que las citas de la misma tabla no aparecen).
- Frontend: `features/admin/asesorias.ts` y `detalle-solicitud.ts` (incluye el texto del caso, la preferencia y las notas). El catálogo agrupado y sus estilos pasaron a ser compartidos con Cursos (`agrupar-catalogo.ts`, clases globales). 73/73 pruebas y compilación correcta. Pendiente: revisarlo en el navegador.
- Punto para revisión jurídica (Ley 1581): el campo «detalle» puede contener información sensible del caso; solo lo ve el administrador.
- Por confirmar con la primera solicitud real: si `bot_solicitudes.servicio_id` guarda el tipo concreto (p. ej. «Derechos de petición») o la rama.

### Diagnóstico: el bot no muestra a los psicólogos (25 nov) — solo lectura, sin cambios
- Reporte: al agendar Psicología por WhatsApp el bot no muestra a Orquídea Chaparro ni a Camilo Alemán.
- Verificado por el MCP (consultas de solo lectura y la conversación de prueba en `bot_mensajes`): el nodo `sal_mental` **sí** está enlazado a «Psicología» (lo anotado el 22 oct ya no aplica); ambos especialistas están activos, con horario L–S 8–17, y el bot calcula los mismos 324 cupos que `agenda.availability` en 21 días. Fechas y horas se ofrecen bien.
- **Causa 1 (la que se ve):** la línea «👨‍⚕️ Profesional:» de la ficha del servicio sale del texto fijo `bot_nodos.profesional`, escrito a mano en cada nodo, no de la tabla `specialists`. Todos los nodos de odontología lo tienen; `sal_mental` lo tiene vacío, así que la ficha no nombra a nadie.
- **Causa 2:** `bot_horas_libres` usa `distinct on (inicio) … order by inicio, especialista`: si ambos están libres a esa hora, asigna siempre al primero en orden alfabético (Camilo). Orquídea solo recibe citas por WhatsApp cuando Camilo ya está ocupado a esa hora.
- Hallazgo aparte: `bot_horarios_disponibles` ya no llama a `agenda.availability` como dejó la migración 09 (hoy repite la lógica en SQL propio). Los resultados coinciden por ahora, pero las reglas pueden desalinearse.

### El paciente elige el profesional por WhatsApp (25 nov) — migración 22
- **Decisiones del usuario:** (a) la ficha toma los profesionales de `specialists`; (b) el paciente elige el profesional; (c) `bot_horarios_disponibles` vuelve a usar `agenda.availability`.
- Migración 22 `bot_elegir_profesional` (aplicada por el MCP), sin tablas nuevas y sin tocar datos de `bot_nodos`:
  - `bot_horarios_disponibles` → envoltorio de `agenda.availability` (mín. 2 h, máx. 30 días; `bot_config` solo puede ser más estricta). Pasa a `SECURITY DEFINER`, `search_path = ''`, solo `service_role`: el bot corre como `service_role`, que no tiene USAGE en `agenda` (probable razón de la reescritura anterior).
  - Nuevas: `bot_profesionales_libres(especialidad)`, `bot_fechas_libres(especialidad, especialista)`, `bot_horas_libres(especialidad, fecha, especialista)`; las versiones anteriores delegan con especialista nulo (la reprogramación de «Mis citas» las sigue usando sin filtro).
  - Paso nuevo «profesional» en la cita (`bot_form_siguiente`, `bot_form_pregunta`, `bot_formulario`): «👨‍⚕️ ¿Con qué profesional quieres tu cita?», solo si hay 2 o más con horarios libres; con uno se asigna sin preguntar. Fechas y horas se filtran por el elegido.
  - Ficha del servicio (`bot_nodo_resp`): «Profesional(es)» sale de los especialistas activos de la especialidad enlazada; `bot_nodos.profesional` queda como respaldo (los nombres cortos de odontología pasan a nombre completo, p. ej. «Dr. Jorge Riveros»).
  - Las tres funciones grandes se modificaron con reemplazos puntuales verificados (cada texto original debía aparecer una sola vez); respaldo en [supabase/backups/20261125_bot_antes_de_22.sql](../supabase/backups/20261125_bot_antes_de_22.sql).
- Verificado con [supabase/tests/11_bot_elegir_profesional.sql](../supabase/tests/11_bot_elegir_profesional.sql): **10/10 OK** (mismos 324 cupos que la agenda, permisos, conversación completa por `bot_responder` que agenda con Orquídea Chaparro, ficha con ambos nombres, Periodoncia sin pregunta). Sin datos residuales. Linter: sin avisos nuevos.
- Límite conocido: si el horario se ocupa justo antes de confirmar, el bot vuelve a preguntar el profesional (antes volvía a la fecha).

### Hallazgos sobre el motor del bot (25 nov) — sin cambios, para decidir
- Después de la migración 21 alguien **reescribió el motor del bot fuera de las migraciones**: ya no existen `bot_book_appointment`, `bot_availability` ni `bot_list_specialties`. `bot_form_guardar` y `bot_gestion` (reprogramar) **insertan directo en `appointments`**, sin `agenda.book`/`agenda.reschedule`. Con eso se perdió lo de la migración 15: límite de 2 citas activas por teléfono, una cita activa por paciente y especialidad, idempotencia (la clave ahora es aleatoria), y no pisar datos de un paciente existente (depende de `bot_guardar_paciente`, no revisada). Además, si la reserva falla se guarda el texto del error de Postgres (`sqlerrm`) en `bot_solicitudes.motivo`. Lo que sigue protegiendo: `appointments_no_overlap` impide dos citas a la vez con el mismo especialista.
- Linter: `public.revisar_inactividad()` es `SECURITY DEFINER` y la pueden ejecutar `anon` y `authenticated` por la API.

### Reservas del bot otra vez con las reglas de la agenda (25 nov) — migración 23
- **Decisión del usuario:** aplicar las protecciones de reserva, pero **quitar** dos reglas del canal WhatsApp: el límite de 2 citas activas por teléfono y «una cita activa por paciente y especialidad».
- Migración 23 `bot_reservas_con_reglas_de_agenda` (aplicada por el MCP):
  - `agenda.book_core(…, p_una_por_especialidad)`: el mismo código de `agenda.book` con esa regla opcional. `agenda.book` queda como envoltorio con la regla **activa**, así que el administrador (`admin_book_appointment`) no cambia.
  - `public.bot_reservar_cita` (→ `agenda.book_core` sin la regla, origen `whatsapp`, mín. 2 h o más según `bot_config`, máx. 30 días) y `public.bot_reprogramar_cita` (verifica que el documento sea el dueño → `agenda.reschedule`). Ambas `SECURITY DEFINER`, solo `service_role`.
  - `bot_form_guardar`: reserva con `bot_reservar_cita`; si el horario se ocupó vuelve a la fecha **conservando el profesional**; cualquier fallo deshace el paciente recién creado (SQLSTATE centinela `AG498`/`AG499`) y la solicitud de respaldo guarda «Error al agendar automáticamente» **sin** el texto de Postgres.
  - `bot_form_iniciar`: cada formulario lleva una `clave` aleatoria; la cita usa `wa-<clave>` como clave de idempotencia (un mensaje repetido no duplica; una reserva nueva usa otra clave).
  - `bot_gestion` reprograma con `bot_reprogramar_cita` (antes insertaba a mano) y `bot_gestion_pregunta` ofrece solo horarios del profesional de la cita (`agenda.reschedule` conserva el profesional).
  - El límite por teléfono no se volvió a crear; `agenda.reservas_por_telefono` queda sin uso por el bot.
  - `bot_guardar_paciente` revisada: ya no pisa nombres ni teléfono de un paciente existente (solo llena el teléfono si estaba vacío). Sin cambios.
- Verificado con [supabase/tests/12_bot_reservas_reglas_agenda.sql](../supabase/tests/12_bot_reservas_reglas_agenda.sql): **13/13 OK** (2 citas de Psicología del mismo paciente por WhatsApp, 3.ª cita desde el mismo teléfono, reintento sin duplicar, horario ocupado, origen y clave, reprogramación con dueño y misma profesional, reserva fallida sin paciente residual ni texto de error, el administrador conserva su regla, permisos). Sin datos residuales.
- Respaldo: [supabase/backups/20261125_bot_antes_de_23.sql](../supabase/backups/20261125_bot_antes_de_23.sql).
- Sin cambios: la **cancelación** por WhatsApp (`bot_gestion`, paso `g_confirmar`) sigue actualizando la cita directamente (estado, fecha y motivo coherentes); se puede pasar a `agenda.cancel` si se quiere una sola regla también ahí.

### Pestaña «Agenda pendiente» del administrador (25 nov) — migración 24 y frontend
- **Pedido del usuario:** una pestaña con las personas que agendaron citas «abiertas» por el bot (eligen ellas mismas día y hora), para los servicios de salud sin especialistas: Fonoaudiología, Optometría y Fisioterapia.
- Revisión de Supabase: el bot guarda esas citas en `bot_solicitudes` con `tipo = 'cita'` y la preferencia escrita en `preferencia`. El campo `motivo` distingue: «Sin agenda en línea» (servicio sin especialistas), «Atención a domicilio», «Error al agendar automáticamente» y reprogramaciones sin horarios (estas sin servicio del menú). Al 25 nov: 2 registros, ambos de Optometría, pendientes. **Se muestran todos los motivos**, porque todos necesitan que la fundación llame a confirmar.
- Migración 24 `admin_agenda_pendiente` (aplicada por el MCP), sin tablas nuevas y sin tocar las `bot_*`: `agenda.servicios_cita_nodos()`, `public.admin_servicios_cita()` (catálogo con pendientes por servicio y si tiene agenda en línea) y `public.admin_citas_pendientes(servicio, estado, búsqueda)` (máx. 500, más recientes primero). Ambas exigen `is_admin()`; especialista → `forbidden`; `anon` sin acceso.
- Verificado con [supabase/tests/13_admin_agenda_pendiente.sql](../supabase/tests/13_admin_agenda_pendiente.sql): **9/9 OK** (asesorías y urgencias no aparecen, filtros, búsqueda por documento con puntos, Fonoaudiología/Optometría/Fisioterapia marcadas sin agenda y primero, Psicología con agenda, permisos).
- Frontend: menú «Agenda pendiente» (`/admin/agenda-pendiente`, ícono `pending_actions`), `features/admin/agenda-pendiente.ts` (catálogo en dos grupos: «Sin agenda en línea» y «Con agenda en línea»; clic en un servicio filtra; filtros de servicio, estado y nombre/documento; columna «Día y hora que pidió») y `detalle-cita-pendiente.ts`. 79/79 pruebas (6 nuevas) y compilación de producción correcta. Pendiente: revisarlo en el navegador.
- **Cambio pedido por el usuario (25 nov):** se quitaron las tarjetas del catálogo («Sin agenda en línea» / «Con agenda en línea»); la pantalla queda con los filtros (el de «Servicio» se llena con `admin_servicios_cita`) y la tabla. 79/79 pruebas y compilación correcta.
- **También en «Cursos» y «Asesorías» (pedido del usuario, 25 nov):** se quitaron las tarjetas del catálogo; quedan filtros y tabla. El catálogo ahora solo llena los filtros. Se borraron sus estilos `.catalogo*` y constantes sin uso. 78/78 pruebas y compilación correcta.
- Solo lectura: el estado (pendiente, contactado, agendada, atendida, cancelada) se muestra pero no se cambia. Para agendar, el administrador crea la cita en «Agenda» (los servicios sin especialistas necesitan primero un especialista con horario).

### Cambio de estado en «Agenda pendiente» (25 nov) — migración 25 y frontend
- **Pedido del usuario:** el administrador debe poder cambiar el estado de cada solicitud (no tienen especialista) para saber cuáles ya gestionó y cuáles siguen pendientes.
- Migración 25 `admin_estado_cita_pendiente` (aplicada por el MCP): `public.admin_cambiar_estado_cita_pendiente(id, estado_actual, estado)`, exige `is_admin()`, solo filas `tipo = 'cita'`, estados pendiente/contactado/agendada/atendida/cancelada. Si el estado ya cambió (otra persona o el paciente por WhatsApp) devuelve `status_changed` y no lo pisa. Solo actualiza la columna `estado`; no crea citas ni avisa al paciente; sin cambios en el código del bot.
- Efecto en el bot: «Mis citas y trámites» solo muestra al paciente las solicitudes pendiente/contactado/agendada; las «atendida» y «cancelada» dejan de aparecerle. Si el paciente cambia la fecha preferida por WhatsApp, la solicitud vuelve a «pendiente».
- Verificado con [supabase/tests/14_admin_estado_cita_pendiente.sql](../supabase/tests/14_admin_estado_cita_pendiente.sql): **8/8 OK**.
- Frontend: selector «Estado de la gestión» y botón «Guardar estado» en el detalle; al guardar se cierra, avisa y recarga la lista. El título pasó a «Todas las solicitudes de cita». 84/84 pruebas y compilación correcta.

### Pestaña «Urgencias» del administrador (26 nov) — migración 26 y frontend
- **Pedido del usuario:** ver todas las urgencias reportadas por el bot con los datos de la persona, para atenderlas. Eligió: tarjetas de atención; las atendidas y canceladas pasan a un «Historial»; contador en el menú y notas de seguimiento; el aviso por fuera del dashboard queda para otra fase; el registro de «quién y cuándo atendió» (tabla nueva) se pospone.
- Revisión: las urgencias se guardan en `bot_solicitudes` (`tipo = 'urgencia'`, prioridad alta). Al 26 nov hay 1 real pendiente desde el 4 nov. No existe ningún aviso cuando llega una.
- Migración 26 `admin_urgencias` (aplicada por el MCP), sin tablas nuevas y sin tocar el código del bot: `admin_urgencias(vista, búsqueda)` (por atender: sin atender primero y la que más espera; historial: recientes primero; máx. 500), `admin_urgencias_resumen()`, `admin_cambiar_estado_urgencia` y `admin_agregar_nota_urgencia` (agrega «fecha · autor: texto» a `notas`, máx. 500 caracteres, sin reemplazar). La regla de cambio de estado quedó única en `agenda.cambiar_estado_solicitud` (la usa también Agenda pendiente). Todas exigen `is_admin()`.
- Verificado con [supabase/tests/15_admin_urgencias.sql](../supabase/tests/15_admin_urgencias.sql): **10/10 OK**.
- Frontend: menú «Urgencias» (`/admin/urgencias`) con contador de sin atender (se consulta cada minuto; no impide el cierre por inactividad; en móvil aparece sobre ☰); tarjetas con espera, síntomas, atención/dirección, última nota, «Llamar», «WhatsApp» y «Ver y gestionar»; vista Historial con búsqueda. 105/105 pruebas y compilación correcta. Pendiente: revisarlo en el navegador.
- Como «atendida» y «cancelada» dejan de salir en «Mis citas y trámites» del bot, la persona deja de ver su reporte al cerrarlo.

### «Urgencias»: diseño lista + detalle (26 nov) — migración 27 y frontend
- **Pedido del usuario:** con muchas urgencias las tarjetas saturan la pantalla; eligió «Lista + detalle» entre tres opciones (las otras: tabla compacta y tablero por columnas).
- Migración 27 `urgencias_pestanas_y_atencion`: `admin_urgencias(vista, búsqueda, atención)` con vistas `sin_atender`, `en_gestion`, `historial` y filtro `sede`/`domicilio` (reemplaza la firma de la 26). Prueba [15](../supabase/tests/15_admin_urgencias.sql) actualizada: **11/11 OK**.
- Frontend: pestañas con cantidad (sin atender y en gestión), filtros, lista compacta (nombre, espera, síntoma, ícono de domicilio) y panel de detalle al lado, sin ventanas; en pantallas angostas el detalle reemplaza la lista. Al guardar un estado, la urgencia pasa a su pestaña y se abre la siguiente. 109/109 pruebas y compilación correcta. Pendiente: revisarlo en el navegador.

### Ajustes de diseño del administrador (26 nov) — migración 28 y frontend
- **Aclaración del usuario:** todos los datos que hay hoy en el dashboard son de prueba, no reales (incluida la urgencia del 4 nov).
- **Pedido:** aplicar los ajustes de diseño propuestos en la revisión del proyecto.
- Migración 28 `admin_inicio` (aplicada por el MCP, solo lectura, sin tocar las `bot_*`): pendientes por tipo (urgencias, citas por confirmar, inscripciones, asesorías) con la fecha más antigua, y citas de hoy no canceladas (hora de Bogotá). Exige `is_admin()`. Prueba [16](../supabase/tests/16_admin_inicio.sql): **4/4 OK**.
- Frontend: pantalla «Inicio» (nueva llegada del administrador) con cinco tarjetas enlazadas a cada pestaña ya filtrada; menú agrupado en «Atención», «Solicitudes» y «Configuración»; patrón «lista + detalle» compartido (`lista-detalle.ts`) en Urgencias, Agenda pendiente, Cursos y Asesorías, sin tablas ni ventanas de detalle. Cursos y Asesorías siguen de solo lectura (ahora con botones de llamada y WhatsApp). 113/113 pruebas y compilación correcta. Pendiente: revisarlo en el navegador.

### Enlace de invitación para especialistas (26 nov) — migración 29, Edge Function y frontend
- **Decisión del usuario:** no tienen los correos de los especialistas; se eligió un enlace de invitación (se descartó el registro abierto).
- Migración 29 `invitaciones_especialista`: tabla `agenda.invitaciones_especialista` (solo la huella SHA-256 del enlace; un solo uso; vence en 72 h; una abierta por especialista), `admin_crear_invitacion`, `admin_anular_invitacion`, `admin_invitaciones` y, solo para `service_role`, `invitacion_consultar` / `invitacion_canjear` (nunca vincula una cuenta que ya tenga perfil). Prueba [17](../supabase/tests/17_invitaciones_especialista.sql): **9/9 OK**.
- Edge Function nueva [invitacion-especialista](../supabase/functions/invitacion-especialista/index.ts), pública (`verify_jwt: false`; la credencial es el enlace). Desplegada y probada en vivo con un especialista ficticio temporal (token inventado → 404, contraseña corta → 400, correo en uso → 409, alta correcta → 200, reutilizar → 404, la cuenta inicia sesión como especialista y solo ve su ficha, no puede generar invitaciones, el canje directo está prohibido). El especialista y la cuenta de prueba se borraron.
- Frontend: en «Especialistas», «Generar enlace de acceso» / «Nuevo enlace» / «Anular enlace», ventana con copiar y enviar por WhatsApp; página pública `/invitacion` para escribir correo y contraseña. 123/123 pruebas y compilación correcta. Pendiente: probarlo en el navegador.
- Límites: el enlace usa la dirección desde la que entra el administrador (hoy `localhost`, solo abre en ese equipo); el correo que escribe el especialista no se verifica (si lo escribe mal no podrá recuperar la contraseña).

### Modo oscuro (26 nov) — frontend
- **Pedido del usuario:** una configuración de modo oscuro opcional, con diseño y letras coherentes.
- Selector «Apariencia» (barra superior y pantallas de acceso): **Claro** (por defecto, como antes), **Oscuro** y **Según el equipo**. Se recuerda en cada navegador (no va a la base de datos).
- Todos los colores pasaron a variables con su versión clara y oscura en `styles.scss`; Material y el calendario siguen el mismo modo. Contraste calculado en 36 pares de texto (mínimo 4,66 en oscuro y 5,82 en claro; WCAG AA pide 4,5) y 8 elementos gráficos (≥ 3).
- Revisado con capturas en Chrome sin ventana y **datos simulados** (ingreso, Inicio, Urgencias, Especialistas, Dashboard, calendario, un diálogo y vista de celular). No se revisaron una por una: Cursos, Asesorías, Agenda, Agenda pendiente, Horarios ni los demás diálogos.
- Corregido de paso: en celular la «lista + detalle» se salía de la pantalla.
- 129/129 pruebas y compilación correcta.

### Error al arrancar el servidor de desarrollo (26 nov)
- Síntoma: `EPERM: operation not permitted, rename …\.angular\cache\…\vite\deps_temp_* -> deps` y en el navegador «504 Outdated Optimize Dep».
- Se reprodujo con la caché recién borrada: algo bloquea la carpeta temporal. Causa **probable, no demostrada**: el antivirus ReasonLabs (RAV), activo en el equipo.
- Solución aplicada: `serve.options.prebundle: false` en [angular.json](../web/angular.json) (solo afecta al desarrollo). Verificado con `npm start`: /ingresar y /recuperar cargan sin peticiones fallidas.
- Opcional: excluir la carpeta del proyecto en el antivirus y volver a probar sin ese ajuste.

### Menos desplazamiento en las pantallas (26 nov) — frontend
- **Pedido del usuario:** demasiado scroll en las pestañas; que la lista de la izquierda se vea completa, la ficha sea más pequeña y quede un espacio de 8 px (interpretado como margen inferior, según su captura).
- Causa: las filas de la lista se ensanchaban con textos largos (barra horizontal) y las dos tarjetas tenían altura limitada con scroll propio.
- Cambios: sin barras internas (solo desplaza la página); filas que recortan el texto; ficha en columnas (etiqueta sobre el dato); filtros y botones en una fila (Cursos, Asesorías, Agenda pendiente); márgenes y rellenos más pequeños; 8 px al final de cada pantalla.
- Medido en Chrome sin ventana con datos simulados (1170×700): lista y ficha sin desbordes; en Cursos solo sobran 45 px de página. En Urgencias la ficha es más alta (estado y notas) y la página aún se desplaza. 129/129 pruebas y compilación correcta.
- **Tarjetas separadas:** el usuario aclaró que los 8 px que pedía son **entre cada tarjeta de la lista**; cada solicitud pasó a ser una tarjeta propia (sin la caja que las agrupaba).
- **Paginación (aprobada por el usuario):** la lista compartida (`lista-detalle.ts`) muestra 8 por página con «1–8 de 20 · Página 1 de 3»; al cambiar de página abre la primera. Separación entre las dos tarjetas: 8 px. Pagina sobre lo ya cargado (máximo 500, el límite de las consultas). 134/134 pruebas, compilación correcta y revisado en claro y oscuro con 20 registros simulados.

### Estados e historial en Cursos y Asesorías (26 nov) — migración 30 y frontend
- **Pedido del usuario:** cambiar el estado de gestión, ver en la pantalla principal solo lo pendiente de confirmación y dejar lo confirmado en otra pestaña.
- Pestañas: «Por confirmar» (pendiente, contactado — decisión de implementación: «contactado» sigue sin confirmar), «Confirmados» (matriculado; asesorías agendada o atendida) y «Cancelados» (aparte, para no mezclarlos con los confirmados).
- Migración 30 (aplicada por el MCP), sin tablas nuevas y sin tocar el código del bot. Prueba [18](../supabase/tests/18_gestion_inscripciones_asesorias.sql): **6/6 OK**. 142/142 pruebas del frontend y compilación correcta.
- Efecto en el bot: una inscripción cancelada, o una asesoría atendida o cancelada, deja de aparecerle a la persona en «Mis citas y trámites».

### Tratamiento de datos (26 nov) — observaciones, sin cambios (requiere concepto jurídico)
- El bot pide el número de documento **antes** de pedir la autorización.
- El texto de autorización no enlaza una política de tratamiento, no identifica al responsable ni dice que, para datos de salud, la persona no está obligada a autorizar.
- `bot_mensajes` guarda las conversaciones (incluidos síntomas) y no se encontró ninguna función que las borre.
- Siguen pendientes: transferencia internacional (Supabase `us-east-1`, OpenAI, n8n), plazos de conservación y el repositorio público.

### Bot: la autorización de datos va primero (26 nov) — migración 31
- **Decisión del usuario:** cambiar el bot según las observaciones de tratamiento de datos.
- Migración 31 `bot_autorizacion_primero` (aplicada por el MCP): en citas, inscripciones, asesorías y urgencias el primer paso es la autorización, antes del número de documento. Ya no se reutiliza la anterior: se pide en cada formulario (las personas conocidas la verán siempre).
- Texto nuevo en `bot_texto_autorizacion`: responsable, datos y finalidad, aviso de dato sensible (salud: no está obligado a autorizar; asesorías: no está obligado a contar datos sensibles), derechos y teléfono. El enlace a la política aparece solo si se llena `bot_config.enlace_politica_datos` (hoy vacío).
- Si en una urgencia no se autoriza, el rechazo recuerda el 123 y la línea 106.
- Sin cambios: «Mis citas y trámites» (sigue pidiendo el documento para consultar), borrado de conversaciones y plazos de conservación.
- Verificado: [prueba 19](../supabase/tests/19_bot_autorizacion_primero.sql) **10/10 OK**; pruebas 11 y 12 actualizadas al nuevo orden y repetidas (8/8 comprobaciones). Respaldo: [supabase/backups/20261126_bot_antes_de_31.sql](../supabase/backups/20261126_bot_antes_de_31.sql).

### Confirmaciones automáticas por WhatsApp (2 dic) — migración 32, frontend y flujo de n8n
- **Pedido del usuario:** que al confirmar desde el dashboard una cita sin especialista, a la persona le llegue sola la confirmación a WhatsApp.
- **Decisiones del usuario:** al marcar «Agendada» el administrador escribe fecha, hora y profesional (la dirección sale sola); avisan la cita pendiente agendada, la asesoría agendada y el curso matriculado (la cancelación no); se cierra `revisar_inactividad` al público. No sabe si tiene acceso a Meta.
- **Migración 32** `avisos_whatsapp` (aplicada por el MCP): bandeja de salida `agenda.avisos_whatsapp`; `admin_agendar_solicitud`, `admin_aviso`, `admin_reintentar_aviso`; para n8n (solo `service_role`) `bot_avisos_pendientes` y `bot_aviso_resultado`. Las funciones de estado ya no aceptan «agendada» sin datos (`schedule_required`). Reprogramar anula el aviso no enviado y crea otro; cancelar también anula. Sin reintento automático: un envío sin respuesta en 15 minutos queda «fallido» y se reintenta desde el dashboard. Nueva clave `bot_config.idioma_plantillas` = `es_CO`.
- **Dashboard:** en Agenda pendiente y Asesorías, «Agendada» pide fecha, hora y profesional («Agendar y avisar» / «Reprogramar y avisar»); en Cursos se avisa que «Matriculado» envía WhatsApp; la ficha muestra la situación del mensaje (en cola, enviándose, enviado, falló + «Reintentar»).
- **n8n:** archivo `Avisos de confirmacion.json` en la carpeta `flujo chatbot` (fuera del repositorio), **inactivo**: cada minuto toma los avisos, envía la plantilla y reporta el resultado. No contiene la clave de Supabase (usa una credencial «Supabase API» que hay que elegir al importarlo).
- **Plantillas por crear en Meta** (categoría Utilidad, idioma español de Colombia `es_CO`, pie «Fundación Social Opciones»):
  - `atencion_confirmada`: «Hola {{1}}, quedó confirmada tu atención de {{2}} para el {{3}} con {{4}}. Lugar: {{5}}. Si necesitas cambiarla, escríbenos por este chat.»
  - `inscripcion_confirmada`: «Hola {{1}}, tu inscripción en {{2}} quedó confirmada. Pronto te compartiremos los detalles para comenzar. Si tienes dudas, escríbenos por este chat.»
- **Verificado:** [prueba 20](../supabase/tests/20_avisos_whatsapp.sql) **10/10 OK** y prueba 18 repetida **6/6** (sin dejar datos); frontend 146/146 y compilación correcta; el flujo de inactividad siguió respondiendo 200 después de cerrar la función.
- **No verificado:** el flujo no se ha importado ni ejecutado en n8n y no se ha enviado ningún mensaje real.
- Ojo: mientras el flujo esté inactivo los avisos quedan «en cola» y **saldrán todos al activarlo**, incluso los de fechas pasadas. Antes de activarlo, revisar la cola.

### Dirección de la sede en el WhatsApp (2 dic) — migración 33
- **Pedido del usuario:** que el mensaje lleve la dirección de la fundación.
- Toda atención en sede usa `bot_config.direccion_sede` (tomada del menú del bot: Sede Chapinero, Carrera 13 # 63-21, Oficina 207, Edificio Pasaje 63, Bogotá). Domicilio y virtual no cambian; los servicios para empresas añaden «o en las instalaciones de tu empresa». La plantilla de Meta no cambia (va en {{5}}). Si la sede se muda, cambiar esa clave y el menú del bot.
- Verificado: [prueba 21](../supabase/tests/21_aviso_direccion_sede.sql), 5/5 casos correctos, sin dejar datos.

### Revisión previa a producción (5 dic) — solo lectura, sin cambios en el sistema
- El usuario informa que ya tiene la autorización de las plantillas de Meta y el host.
- Compilación correcta (aviso: carga inicial 757 kB, presupuesto 500 kB) y 146/146 pruebas.
- Supabase: migraciones hasta la 33 aplicadas; las dos Edge Functions activas; cola de avisos vacía; `enlace_politica_datos` vacío; registro público todavía activo; protección de contraseñas filtradas desactivada.
- n8n: el archivo `Avisos de confirmacion.json` está con `active: false`; no se comprobó su estado dentro de n8n.
- Los cambios desde el commit `f4fc492` (migraciones 30–33 y su frontend) siguen sin commit.

### Preparación para HostGator (5 dic) — frontend
- Plantillas `atencion_confirmada` e `inscripcion_confirmada`: activas en Meta (Utilidad, Spanish COL), según captura del usuario del 2 dic. Host elegido: HostGator.
- Nuevo [web/public/.htaccess](../web/public/.htaccess) (se copia a la compilación): HTTPS, rutas de la aplicación, cabeceras de seguridad (CSP) y caché.
- `angular.json`: `inlineCritical: false` en producción, porque insertaba código en línea que la CSP bloquea.
- Verificado: compilación y carga de `/ingresar` en Chrome sin ventana con esa CSP, sin mensajes de consola. No probado en HostGator ni con sesión iniciada.

- Commit `2a837d6` en la rama `produccion`. Paquete para subir: `web/dist/agenda-hostgator.zip` (no va al repositorio).
- Limpieza de datos de prueba: el usuario eligió borrar sin copia y quitar la cuenta de especialista de prueba, pero la ejecución del SQL fue rechazada en la confirmación. **No se borró nada.**

### Primer aviso por WhatsApp enviado (5 dic)
- El usuario importó y activó el flujo «Avisos de confirmacion» en n8n (Docker en su equipo) y marcó «Agendada» una cita pendiente.
- Primer intento: n8n no llegaba a Supabase (`ECONNABORTED`, 20 s); los registros no mostraban ninguna petición de n8n desde las 7:09 p. m. y Docker no respondía. Tras reiniciar Docker Desktop, el aviso 12 (`atencion_confirmada`) pasó a «enviado» en el primer intento, con identificador de Meta. La entrega en el teléfono no se comprobó desde aquí.
- n8n corre en el equipo del usuario: si se apaga o Docker falla, el chatbot y los avisos se detienen (los avisos esperan en cola). Pendiente decidir dónde alojarlo en producción.

### Segunda revisión para producción (8 dic) — solo lectura, sin cambios en el sistema
- Supabase: cola de avisos vacía (4 avisos en total, ninguno pendiente); siguen los datos de prueba (10 citas, 4 pacientes, 213 mensajes del bot, cuenta `+prueba`); `enlace_politica_datos` vacío; protección de contraseñas filtradas desactivada; Edge Functions activas (no se puede comprobar desde aquí si tienen `APP_URL`/`ALLOWED_ORIGINS`).
- n8n: los tres flujos usan el número de Meta con id `1403532702835082` (no se sabe si es el de prueba o el definitivo). «Chatbot fundacion» e «Chatbot inactividad» llevan la clave secreta de Supabase escrita en el flujo; «Avisos de confirmacion» usa una credencial.
- Riesgos nuevos anotados: plan Free de Supabase sin copias de seguridad y con pausa por inactividad; la app de Meta debe estar en modo «Live» (pide URL de política de privacidad) y el token de WhatsApp debe ser permanente (usuario del sistema), no el temporal de 24 h.
- Lista de pasos entregada al usuario en el chat.
- n8n irá en el VPS de HostGator (VPS OCI NVMe 2, en línea), según el usuario.
- Limpieza de datos de prueba: el usuario aprobó la lista (citas, pacientes, solicitudes, inscripciones, mensajes, sesión, avisos, invitación abierta, auditoría y cuenta `+prueba`; el Dr. Darío Campos se conserva sin cuenta). La ejecución por el MCP fue **rechazada** dos veces por la confirmación del conector (sin reglas de permisos que lo bloquearan); el usuario ejecutó el mismo SQL en el SQL Editor de Supabase.
- **Verificado después del borrado:** citas, pacientes, solicitudes, inscripciones, mensajes, sesiones, avisos, invitaciones y auditoría en 0; 1 usuario y 1 perfil (administradora); 9 especialistas (ninguno con cuenta), 40 horarios, 69 nodos y 17 claves de configuración del bot intactos.
- Dominio `fundacionsocialopciones.org`: vencido el 15 oct, en `redemptionPeriod` desde el 25 nov (registrado por Wix/Tucows; DNS en Wix). Recuperable solo con la cuenta de Wix del practicante anterior, a la que nadie tiene acceso; estimado hasta ~25 dic. Le toca a la fundación (representante legal, soporte de Wix). Entrega del proyecto: viernes 11 dic.
- **Decisión del usuario:** el dashboard irá en **Vercel** (no en HostGator); el VPS de HostGator aloja solo n8n. Propuesta para n8n sin dominio propio: `bot.108-174-154-252.sslip.io` con Caddy y certificado HTTPS automático (se descartó ngrok por la cuenta y los límites del plan gratis). Pendiente: `vercel.json` equivalente al `.htaccess` (rutas y cabeceras CSP) y que la app de Meta esté en modo «Live».
- El sábado 9–12 del Dr. Darío Campos (migración 14) ya no tiene la cita que impedía quitarlo; no se tocó, queda para decisión del usuario.

### Revisión del VPS de HostGator para n8n (9 dic) — solo lectura desde fuera, sin credenciales
- VPS OCI NVMe 2 (Monterrey, 1 vCPU, 2 GB RAM, 50 GB), IP `108.174.154.252`, SSH en el puerto `22022` con `root`; backup del VPS **apagado**.
- n8n ya instalado y respondiendo en `http://108.174.154.252` (puerto 80, **sin HTTPS**: la contraseña viaja sin cifrar, cookie `secure:false`). En el 443 responde un proxy con «404» (no sirve n8n). El 5678 no está expuesto. La cuenta de dueño ya está creada (`showSetupOnFirstLoad:false`).
- n8n anuncia la URL `n8n.vpsco-2155166.vpshostgator.com`, pero ese nombre **no existe en DNS**: no sirve para webhooks.
- HostGator no ofrece MCP ni API para administrar el VPS. Vías posibles: SSH con clave (panel «Claves SSH») y la API pública de n8n (clave de API creada en n8n). n8n trae activo su propio módulo MCP.
- Plan de migración entregado en el chat; nada se cambió en el VPS ni en n8n.

### n8n en el VPS: HTTPS, zona horaria y swap (9 dic)
- Acceso por SSH con clave dedicada (`~/.ssh/hostgator_vps`, sin frase; la pública se agregó en «Claves SSH» del panel). Instalación en `/opt/n8n-traefik`: Docker Compose con Traefik, n8n principal + worker (modo cola), Postgres 15 y Redis. n8n 3.4.2, AlmaLinux 9.9.
- Copias previas en `/root/backups` del VPS: `docker-compose.yml.bak-20261209` y `db_n8n-20261209.sql.gz` (mismo servidor, no protegen si el VPS falla).
- Cambios en el compose: dominio `bot.108-174-154-252.sslip.io` (sustituye al nombre inexistente de HostGator), `N8N_PROTOCOL=https`, `N8N_SECURE_COOKIE=true`, zona horaria `America/Bogota` (estaba `America/Sao_Paulo`), quitado el acceso HTTP por IP, redirección 80→443, `chmod 600` al compose. Swap de 1 GB (`/swapfile`, en `/etc/fstab`).
- Verificado desde fuera: `https://bot.108-174-154-252.sslip.io` responde 200 con certificado válido (Let's Encrypt), `http` redirige (302) a https, cookie `secure:true`. Contenedores arriba.
- Costo adicional: ninguno.
- Pendiente: importar los 3 flujos, crear credenciales (Supabase, Meta, OpenAI), apagar los flujos del n8n local, cambiar la URL del webhook en Meta, activar el backup del panel, rotar la clave secret de Supabase, cambiar la contraseña de `root`.

### Flujos importados al n8n del VPS (9 dic) — inactivos
- Copias limpias en `flujo chatbot\produccion\` (fuera del repo): «Chatbot fundacion» y «Chatbot inactividad» tenían la clave `sb_secret_` escrita en los encabezados `apikey` y `Authorization`; en las copias esos nodos usan la credencial «Supabase API». Los originales no se tocaron.
- Con el conector MCP de n8n se crearon los 3 flujos desde código del SDK (mismo comportamiento y mismo número de Meta `1403532702835082`): `Chatbot inactividad` (u6SxCKRHyIpkh57v), `Chatbot fundacion` (zZrEvBRXiRfEge65), `Avisos de confirmacion` (EW0IEnPGMjFA3BB6). Nombres de nodos acortados (sin sufijos «1»/«2»). Quedan en el proyecto personal del dueño, con `active: false`.
- Verificado: los 3 existen, ninguno activo; conexiones de «Avisos de confirmacion» correctas (envío → «Marcar enviado» / «Marcar fallido»).
- La instancia no tiene ninguna credencial: hay que crear «Supabase API», «WhatsApp account» (WhatsApp API) y «WhatsApp OAuth account» y elegirlas en los nodos. Los valores los pone el usuario en n8n.
- Pendiente: crear credenciales, apagar los flujos del n8n local, activar los del VPS, comprobar el webhook en Meta, probar con un número propio y rotar la clave secret de Supabase.
- El usuario creó las 3 credenciales en el n8n del VPS (`Supabase account`, `WhatsApp account`, `WhatsApp OAuth account`; tipos correctos, verificado por lista). Los valores no se pueden leer ni verificar desde aquí.
- Prueba de la clave de Supabase (9 dic, 10:17 p. m. hora Colombia): con la cola de avisos vacía (0 filas en `agenda.avisos_whatsapp`), se ejecutó una vez «Avisos de confirmacion» a mano. `bot_avisos_pendientes` respondió 200 con lista vacía y el flujo terminó sin enviar nada. Como esa función solo la ejecuta `service_role`, la credencial «Supabase account» es una clave secret válida. WhatsApp sigue sin probarse.
- **Cambio a producción (9 dic, ~10:31 p. m. hora Colombia):** el usuario apagó los flujos del n8n local; se publicaron (activaron) los 3 flujos en el VPS, todos con estado `activated` y sin errores de activación. Verificado en los registros: «Chatbot inactividad» y «Avisos de confirmacion» se ejecutan cada minuto (ejecuciones 2–7) y terminan bien; 0 ejecuciones con error. No se envió ningún WhatsApp (cola vacía).
- **Prueba con número propio (9 dic, 10:36 p. m.):** el usuario escribió «Hola» y el bot respondió. En n8n del VPS: ejecución 14 por webhook (WhatsApp Trigger → bot_responder → «Enviar respuesta» exitoso, con identificador de mensaje de Meta) y ejecuciones 15–16 (actualizaciones de estado, descartadas por el filtro). Es decir, Meta ya entrega al webhook del VPS (el disparador lo registró al activar) y el token de WhatsApp envía. No hizo falta cambiar la URL a mano en Meta.
- **Sigue sin verificar:** el aviso de confirmación (plantilla `atencion_confirmada`) con una cita real.
- **Aviso de confirmación verificado (9 dic, 11:25 p. m.):** el usuario confirmó una cita y el aviso 16 (`atencion_confirmada`) pasó a «enviado» con identificador de Meta, 1 intento, sin error. Tardó ~60 s en salir porque el flujo revisaba la cola una vez por minuto (el envío en sí, <1 s). Se cambió el disparador de «Avisos de confirmacion» a **cada 15 segundos** (nodo renombrado «Cada 15 segundos») y se republicó; verificado en los registros (ejecuciones a :03, :18, :33, :48), sin errores del worker. Retraso esperado ahora: 0–15 s. La recepción en el teléfono no se comprobó desde aquí. «Chatbot inactividad» sigue cada minuto.
- **Clave secret rotada y backup activado (10 dic, ~4:30 a. m. UTC):** el usuario dice haber rotado la clave `sb_secret_` y activado el backup del VPS en HostGator. Verificado después: los 3 flujos siguen corriendo sin errores 401/403 (15 ejecuciones en 3 min, todas terminadas) y una ejecución manual de «Avisos de confirmacion» (ejecución 240) respondió 200 de Supabase con la credencial actual. No se pudo comprobar desde aquí que la clave vieja ya esté borrada ni el estado del backup.
- El usuario ya cambió la contraseña de `root` del VPS (no pasó por Claude). Por decisión suya no se desactivó el acceso SSH por contraseña: el servidor sigue aceptando clave y contraseña. Memoria del VPS justa (~600 MB disponibles y ~490 MB de swap en uso).
- Credenciales asignadas por MCP a los 10 nodos que las usan (verificado leyendo los 3 flujos); siguen inactivos. Pendiente: probar que las claves funcionan, apagar el n8n local, activar en el VPS y comprobar el webhook de Meta.

### Frontend a Vercel (14 dic) — preparación
- Decisión vigente: dashboard en **Vercel, plan Hobby (gratis)**, importado desde el repositorio de GitHub con *Root Directory* `web`. Hay MCP oficial de Vercel (`mcp.vercel.com`), pero no hace falta: el despliegue se hace importando el repositorio y la verificación desde aquí (curl, navegador sin ventana, MCP de Supabase). Aviso dado al usuario: Hobby es para uso personal/no comercial; la fundación decide.
- `web/vercel.json` (nuevo): `npm ci` + `npm run build`, salida `dist/web/browser`, reescritura de toda ruta a `index.html` (Vercel sirve primero los archivos que existen), las mismas cabeceras que tenía `.htaccess` (CSP, nosniff, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, `Permissions-Policy`) y caché: archivos con hash un año `immutable`, el resto `no-cache`.
- CSP: el hash del script del modo oscuro depende de los finales de línea. En Git (y en Vercel) `index.html` está en LF → `sha256-npmMo…` (el de la CSP); en este equipo se compila con CRLF → `sha256-alzy…`. La CSP lleva los dos. Hallazgo: el paquete para HostGator compilado aquí el 5 dic llevaba el hash CRLF, es decir, con ese `.htaccess` el script del modo oscuro habría quedado bloqueado (no llegó a publicarse).
- `web/package.json`: `engines.node = 24.x` (Angular 22 exige Node 24). `web/public/.htaccess` eliminado (Vercel no lo usa y lo publicaría como archivo); sus reglas están en `vercel.json` y en el historial de Git. `web/CLAUDE.md` actualizado.
- Verificado: compilación de producción limpia en este equipo (solo la advertencia conocida de presupuesto, 757 kB); el `.htaccess` ya no sale en `dist`.
- Pendiente: push del usuario; importar en Vercel; en Supabase Auth poner la URL de Vercel como *Site URL* y en *Redirect URLs*; secretos `APP_URL`/`ALLOWED_ORIGINS` de `admin-users` e `invitacion-especialista`; verificar en producción (rutas, cabeceras, consola, inicio de sesión, recuperación por correo, invitación y aviso de WhatsApp).

## Pendiente
- ~~Limpiar los datos de prueba antes de abrir~~ — hecho el 8 dic (ver «Segunda revisión para producción»).
- Decidir si se quita el sábado 9–12 del Dr. Darío Campos y darle acceso con su correo real (enlace de invitación).
- Avisos por WhatsApp: comprobar el acceso a Meta, crear las dos plantillas, importar el flujo, elegir las credenciales, revisar la cola, activar y probar con un número propio.
- Decidir si cancelar una cita o solicitud también debe avisar por WhatsApp.
- Revisión jurídica del texto de autorización y redacción de la política de tratamiento; luego poner su enlace en `bot_config.enlace_politica_datos`.
- Definir el nombre legal exacto del responsable (hoy «Fundacion Social Opciones», sin tilde, tomado de `bot_config.nombre_fundacion`) y el canal para ejercer derechos.
- Plazo de conservación de `bot_mensajes` y borrado automático.
- Verificado el 26 nov: el **registro público sigue activo** en Supabase (`disable_signup: false`). Desactivarlo en el panel (Authentication → «Allow new users to sign up»); las invitaciones no lo necesitan.
- Publicar el sistema (hosting) y definir `APP_URL` / `ALLOWED_ORIGINS` en las dos Edge Functions para que los enlaces de invitación funcionen fuera del equipo local.
- Urgencias, fase 2: aviso por WhatsApp o correo al llegar una urgencia (n8n); definir a quién y por dónde. Hoy solo se ve entrando al dashboard.
- Urgencias: historial de cambios de estado (quién y cuándo atendió, tiempos de respuesta, «atendidas hoy»); requiere una tabla nueva.
- Decidir si en «Agenda pendiente» el administrador puede escribir notas libres de la gestión. (El estado y la fecha ya están: migraciones 25 y 32; no crea la cita en el calendario de un especialista.)
- Decidir si la cancelación por WhatsApp pasa por `agenda.cancel` (hoy es una actualización directa en `bot_gestion`).
- Informar a la persona que mantiene el bot que `revisar_inactividad()` quedó solo para `service_role` (migración 32).
- Las migraciones 09–21, las pruebas 03–10 y `supabase/backups/` anteriores no están en el repositorio (nunca se subieron); recuperarlas del equipo donde se crearon.
- Confirmar con la prueba por WhatsApp cómo guarda el bot el tipo de asesoría (`servicio_id`).
- Decidir si el administrador puede cambiar el estado de una solicitud de asesoría y escribir notas (la tabla ya tiene `estado` y `notas`).
- Decidir si el administrador puede cambiar el estado de una inscripción (pendiente → contactado → matriculado / cancelado) desde la pestaña Cursos, y si se necesita exportar los inscritos (por ejemplo a Excel).
- Validación de la cédula en el chatbot (en espera; propuesta: reglas por tipo de documento en Postgres, rechazo de números basura y confirmación en el bot).
- Decidir si se permite corregir una asistencia mal marcada y si el paciente debe recibir aviso por WhatsApp al cancelar el especialista.
- Rotar la clave `sb_secret_` de Supabase (Critical del informe de seguridad)
- Del informe de seguridad, a cargo del usuario en el panel: activar protección de contraseñas filtradas, desactivar el registro público, definir `APP_URL`/`ALLOWED_ORIGINS` de la Edge Function antes de producción y cabeceras CSP al elegir hosting
- Exportar a una migración el motor del chatbot (`bot_*`), que hoy no está en el repositorio.
- Rotar la clave secret de Supabase y pasarla a una credencial de n8n (o usar una Edge Function intermedia).
- Probar en el navegador el resto de pantallas (especialistas, horarios, agenda, calendario) y corregir lo que aparezca.
- Edge Function `bot-api` (contrato para n8n) y pruebas de concurrencia real con solicitudes paralelas.
- Pruebas unitarias del frontend (Vitest) y revisión de accesibilidad.
- Documentación de instalación e integración con n8n.
- Quitar una especialidad a un especialista con citas futuras de esa especialidad aún no se valida.
- Revisión jurídica (Ley 1581): transferencia internacional (Supabase `us-east-1`, OpenAI, n8n), autorización de datos, retención.
