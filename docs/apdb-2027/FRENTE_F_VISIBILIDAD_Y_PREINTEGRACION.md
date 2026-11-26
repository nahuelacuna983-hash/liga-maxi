# Ampliación F — visibilidad, permisos y versión posterior

26/11/2026. Complementa, sin reemplazarlos, los cierres E y F y su evidencia. Se conservan `e5c1116b59d0547588b2e6a769412feef8b4bdb8`, `4bb0dbc827ce923c1b0c2f18b32ba14a99d3b313` y `b1513e87e6549fc5bedd193fcb9f0c8d4892d145`.

**Integración técnica del conjunto actual: NO-GO. Instalación de PR #41 sin correcciones para uso institucional operativo: NO-GO.** La preparación existente sigue intacta; esta decisión no impide conservarla o revisar archivos bajo protección, pero copiar archivos no equivale a aceptar una plataforma segura. No se autoriza ni ejecuta ninguna instalación.

## Causa y política propuesta

En `supabase/migrations/20261111000000_apdb_isolated_schema.sql`, las políticas `*_isolated_public_read` de `categorias` (600), `equipos` (612), `fechas` (615), `fixtures_publicos` (618), `match_schedules` (621), `organizaciones` (624), `partidos` (627), `playoff_matches` (632) y `torneos` (639) permiten SELECT a `anon, authenticated` con `USING (true)`. Ocultar un torneo solamente en JavaScript no impide leer sus filas por API, ni oculta las tablas dependientes.

Propuesta implementada **sólo como parche de revisión**, `supabase/patches/front-f-public-visibility-review.sql`:

| Estado | `public_visible=false` | `public_visible=true` |
|---|---|---|
| `borrador` | Privado | Privado; el flag no vence la condición de borrador |
| `activo` | Privado/preparación | Privado; no implica publicación |
| `publicado` | Privado | Lectura deportiva pública |
| `en_juego` | Privado | Lectura deportiva pública |
| `finalizado` | Privado | Archivo deportivo público |
| Desconocido o nulo | Privado | Privado |

Se agrega `torneos.public_visible boolean NOT NULL DEFAULT false`. No se publica ningún torneo existente automáticamente. `finalizado` no es una autorización implícita para exponer un torneo que nunca fue público. El cambio de flag y estado debe formar parte de una operación institucional autorizada, todavía no implementada como flujo de producto en esta propuesta. No se concede escritura nueva a `anon` ni se crean usuarios.

El helper `apdb_sports_read_allowed(uuid,uuid)` evalúa publicación o identidad administrativa activa con `can_view`, organización coincidente y alcance de torneo/categoría. Las políticas de las seis tablas deportivas dependientes heredan el alcance por UUID de categoría, no por nombres repetidos. Asociación puede ver sus borradores autorizados; no los borradores de otro organizador ni de un torneo fuera de su permiso. El público puede ver torneos explícitamente publicados de cualquier organizador: eso es publicación, no acceso cruzado privado.

`organizaciones` conserva un directorio público (ID, nombre, slug y fecha de creación) para permitir descubrir la institución. `fixtures_publicos` es un archivo JSON sin torneo, categoría UUID ni organización: se conservan sus filas pero se revoca lectura a los roles de aplicación. No se intenta deducir su pertenencia por nombre. Si algún consumidor histórico lo necesita, deberá migrarse a referencias inequívocas antes de reabrirlo; `app_online.js` no lo consulta.

Para `anon`, las tablas de partidos, programación y playoffs conceden únicamente columnas deportivas enumeradas en el parche. Identificadores de quien cargó/confirmó y notas internas quedan excluidos. Esto no realiza un examen semántico de textos arbitrarios: antes de publicar se debe asegurar que nombres, cancha y demás campos públicos no contengan información privada. Documentos y Storage mantienen sus controles existentes y no se hacen públicos mediante este flag.

La política de lectura de `authenticated` conserva sus grants existentes; el nuevo RLS limita filas privadas, pero un usuario autenticado puede leer columnas operativas de filas deportivas publicadas que `anon` no recibe. Si esas columnas deben ser confidenciales también frente a cuentas autenticadas sin asignación, se necesita separar el contrato público mediante vistas/RPC con proyección segura y el contrato administrativo. **No se declara resuelta esa separación por columnas.**

## Evidencia nueva, sin repetir auditorías

`tests/front-f/visibility.cjs` reutiliza exclusivamente la inicialización local y datos sintéticos de E, y ejecuta `visibility.inc`. Base PostgreSQL 17 descartable; ningún SQL se ejecutó en Staging, producción ni bases de usuarios. Resultado versionado: `front-f-evidence/visibility.json`.

- **25 positivos y 77 negativos aprobados**: seis estados, flag encendido/apagado, torneos y seis tablas dependientes con filas existentes; administración propia y rechazos por organización/torneo; Delegado y Asociación sin permiso no obtienen borradores.
- `anon` no puede seleccionar autores ni notas internas. El archivo JSON histórico se deniega tanto a `anon` como a Asociación. El directorio institucional sigue accesible.
- Aplicación repetida del parche correcta en el esquema descartable. Composición con el parche deportivo E comprobada: Delegado conserva carga propia y rechazo de equipo ajeno; no se repitió la suite E completa.
- Un control adicional confirmó que la proyección pública actual `id,cargado_por,cargado_en` falla por permisos con el parche. **Es una incompatibilidad prevista y bloqueante, no un test omitido ni una aprobación del frontend.**

Los resultados E (sesiones, permisos deportivos y navegador) y F (8 positivos/15 negativos de contratos) se conservan sin volver a ejecutarlos. Este parche no amplía las condiciones de las RPC de escritura: por ejemplo, el permiso de carga deportiva puede seguir autorizando una operación por ID aunque el torneo no tenga lectura pública. La aceptación debe distinguir publicación pública de operaciones privadas autorizadas.

Reproducir solamente esta ampliación:

```powershell
Set-Location C:\Users\yanam\apdb-front-e
$env:NODE_PATH='C:\Users\yanam\Documents\Codex\liga-maxi\node_modules'
node tests/front-f/visibility.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo de visibilidad sintetica' }
```

La evidencia regenerada queda en `audit-output/front-f-visibility.json`. No requiere URL, token, usuario ni contraseña reales.

## Matriz de permisos para aceptación real

Todos los permisos deportivos E requieren usuario activo, `can_view`, organización del usuario y del permiso coincidentes con la del torneo. Un alcance nulo de torneo/categoría en Asociación es deliberadamente más amplio; no debe concederse para evitar errores de aceptación.

| Perfil/circuito | Flags mínimos y alcance | Riesgo de bloqueo legítimo / prueba de aceptación |
|---|---|---|
| Público anónimo | Sin cuenta; estado publicable y `public_visible=true` | Torneos `activo`, borrador, finalizado sin consentimiento o estados históricos desconocidos desaparecen; confirmar estado y autorización, no auto-publicar |
| Asociación: lectura de borradores | Rol `asociacion`/`admin_general`, `can_view`, organización y torneo/categoría permitidos | Rol solo sin fila de permiso no basta; verificar lectura propia y rechazo ajeno |
| Asociación: primera carga de resultado | `can_load_results` **o** `can_correct_results`; scope deportivo, `equipo_id` nulo | Usuarios antes admitidos sólo por rol quedan rechazados |
| Asociación: corrección/anulación/resolución | `can_correct_results`; mismo scope | `can_load_results` no habilita corregir; probar los cinco estados del contrato |
| Asociación: programación y publicación de fixture | `can_manage_tournaments`; mismo scope | Permisos de una categoría no habilitan otra; no expandirlos automáticamente |
| Asociación: playoffs | Actualmente `can_manage_tournaments` a través del helper, incluso al cargar resultado | Corrección sin gestión se rechaza; resolver separación de acciones o aceptar expresamente esa política antes de integrar |
| Asociación: alta deportiva | `can_manage_tournaments` y `can_view` | **Bloqueante conocido:** la RPC de alta sólo limita por organización y puede modificar otro torneo; requiere corrección independiente |
| Asociación: revisión documental | `can_review_documents`, rol administrativo, organización y scope documental válidos | No inferir que gestión deportiva incluye acceso documental; comprobar contrato documental por separado |
| Asociación: asignación de Delegados | `can_manage_users`, organización válida del actor y destinatario | No es consecuencia de `can_manage_tournaments`; revisar si su alcance organizacional amplio es el autorizado |
| Delegado: carga deportiva | `can_view`, `can_load_results`; organización, torneo, categoría y equipo explícitos; equipo activo y nombre inequívoco en el partido | Permisos sólo por categoría, sin equipo/torneo, o nombres duplicados se deniegan; probar equipo propio y ajeno |
| Delegado: documentación | `can_view`, `can_load_documents`, scope documental de equipo | Carga deportiva no concede documentación ni revisión; probar aislamiento y Storage HTTP autorizado |

No se identificaron cuentas reales ni se modificó ninguna asignación. Los usuarios potencialmente afectados se describen por perfil de permisos. El fixture histórico de integración sin `equipo_id` es una incompatibilidad comprobada con el contrato E, no prueba de una cuenta real mal configurada.

## Bloqueos, comparación con Staging y mejoras

**Bloqueantes del conjunto actual:**

1. Alta administrativa fuera del torneo asignado, reproducida en F; no corregida por estos parches.
2. Frontend público solicita columnas internas denegadas por esta propuesta. Debe separar proyecciones públicas/administrativas y evitar `SELECT *` en esas tablas. La inicialización también debe permitir iniciar sesión cuando no haya torneos públicos; no convertir la ausencia de torneo en una barrera de acceso a los administradores.
3. Decisión pendiente sobre permisos de resultados de playoffs y sobre confidencialidad de columnas ante usuarios autenticados no asignados.
4. No existe todavía una migración activa conjunta ni un contrato autorizado de publicación. Instalar el parche solo puede dejar el público vacío o con errores.

**Pendiente de cotejo autorizado con Staging:** estado real de funciones, políticas permisivas adicionales (se combinan y podrían reabrir lecturas), grants y propietarios; valores de estado y uso de plantillas globales; integridad de referencias entre programación/partido/categoría; consumidores del archivo histórico; permisos efectivos y versiones instaladas. También falta probar PostgREST/JWT, Storage HTTP, cachés del dominio y aceptación de perfiles reales. Ningún hallazgo local se presenta como vulnerabilidad demostrada en ese backend.

**Mejoras separadas:** índices y coste de helpers RLS bajo carga; reemplazar nombres de equipos por IDs en partidos; fijar versión e integridad del SDK CDN; reemplazar proveedor externo de QR; herramientas de migración de simulaciones locales. No justifican debilitar los bloqueos anteriores.

## Inventario y secuencia de versión posterior a PR #41

Se puede preservar PR #41 y construir una versión posterior; no es necesario reiniciar la aplicación ni descartar E. Inventario existente exacto en `front-f-evidence/diff-manifest.json`.

Archivos concretos que forman la propuesta actual:

- `app_online.js` y `supabase/patches/front-e-result-scope-review.sql` de E; tests y evidencia E ya inventariados.
- `supabase/patches/front-f-public-visibility-review.sql` de esta ampliación.
- `tests/front-f/compatibility.cjs`, `checks.inc`, `visibility.cjs`, `visibility.inc` y ambos informes F con sus JSON de evidencia.
- Aún por implementar y revisar: ajuste de consultas públicas/inicialización en `app_online.js`, corrección del alta administrativa y decisión de permisos de playoffs. No se presenta ese trabajo pendiente como archivo existente.

Orden futuro, **no ejecutado**:

1. Resolver los bloqueos anteriores en cambios independientes; ampliar sólo sus pruebas. Conservar los commits E/F sin reescribir historia.
2. Obtener autorización y comparar el destino con el esquema local. Exportar definiciones, grants y políticas para rollback; no ejecutar la cadena base sobre un proyecto existente.
3. Crear con `supabase migration new` una migración de autorización deportiva basada en E y en el alta corregida. Crear después otra de publicación/lectura basada en el parche F. Los timestamps se asignarán al crear las migraciones: **no hay archivos de migración activos nuevos en esta entrega**.
4. Probar la composición de ambas migraciones y el frontend corregido en PostgreSQL descartable/entorno local equivalente. Exigir: scope de alta, permisos de playoffs, anonimato con filas dependientes, columnas internas, lectura administrativa, roles legítimos, ausencia de torneos públicos, frontend móvil/escritorio y rollback. La composición SQL comprobada no sustituye esa aceptación conjunta con el frontend corregido.
5. Incorporar la aprobación explícita de publicación como operación separada; no inferirla de datos históricos. Mantener `public_visible=false` hasta esa autorización. No modificar usuarios para hacer pasar tests.
6. Tras autorización de Staging, aplicar en ventana controlada y aceptar allí. Si hay fallo, mantener el acceso cerrado; restaurar frontend/funciones desde el respaldo verificado sin volver a exponer borradores. Conservar la columna y sus valores durante rollback; no borrar torneos ni resultados. No restaurar automáticamente `USING (true)` como solución operativa.
7. Sólo después, integrar una nueva versión y generar nuevos nueve archivos, manifiesto de integridad y ZIP. Mantener PR #41, su ZIP y `C:\APDB-Privado\operacion-pr41` como entregas históricas intactas. Publicación, fusión y despliegue requieren autorización específica.

La implementación se apoya en las reglas oficiales de [RLS de Supabase](https://supabase.com/docs/guides/database/postgres/row-level-security): los filtros del cliente no reemplazan las políticas de base de datos. Se consultó el [changelog](https://supabase.com/changelog.md); esta entrega no actualiza SDK/CLI ni utiliza APIs remotas.
