# Frente F — compatibilidad y preintegración

26/11/2026. Comparación local exacta, sin consultar ni modificar Staging.

Base PR #41: `88d61741b52e8ac93c3f4c47342a9661bb4c2b86`.
Frente E conserva ambos commits: `e5c1116b59d0547588b2e6a769412feef8b4bdb8` y `4bb0dbc827ce923c1b0c2f18b32ba14a99d3b313`.

**NO-GO para integrar el conjunto como solución completa de aislamiento. GO para continuar su revisión y resolver los bloqueos identificados.** El frontend y las firmas RPC son compatibles con el esquema versionado, pero la semántica de autorización cambia y queda una entrada administrativa con alcance más amplio. No se ejecutó una integración ni se modificó código del producto en este Frente F.

## Diferencias exactas

18 archivos, 730 líneas agregadas y 20 eliminadas, más dos PNG. El [manifiesto](front-f-evidence/diff-manifest.json) contiene cada ruta, estado y SHA256 de los bytes del blob Git de Frente E, sin depender de conversiones CRLF del checkout.

| Archivos | Alcance |
|---|---|
| `app_online.js` | Único archivo de runtime modificado; descubrimiento institucional por organización, filtro de requisitos, contexto de respuestas privadas, limpieza y almacenamiento del planner |
| `supabase/patches/front-e-result-scope-review.sql` | Un helper nuevo y reemplazo de tres funciones; no es migración activa |
| `tests/apdb-institutional-js-enabled.spec.cjs` | Fixture sintético adaptado a consulta de organización |
| `tests/front-e/client-audit.cjs`, `pg-audit.cjs`, `browser.spec.cjs`, `playwright.config.cjs` | Pruebas locales nuevas |
| `.gitignore` | Exclusión de resultados regenerables |
| `docs/apdb-2027/FRENTE_E_CIERRE_TECNICO.md` | Informe anterior conservado |
| `docs/apdb-2027/front-e-evidence/` | `.gitattributes`, `SHA256SUMS.txt`, cinco JSON y dos PNG; rutas completas en manifiesto |

No hay cambios en migraciones activas, diferencial de Staging, constructor del paquete, HTML, adaptador, manifiesto, Service Worker o iconos. El paquete futuro necesitará regenerar integridad y ZIP por el cambio de JavaScript; el ZIP de PR #41 no contiene estas correcciones y no se reemplazó.

## Compatibilidad frontend y backend

El frontend sigue usando los mismos nombres, argumentos y respuestas RPC. Las columnas requeridas por las consultas nuevas existen en `20261111000000_apdb_isolated_schema.sql`. El descubrimiento agrega lectura de `organizaciones` por slug `apdb`; las políticas versionadas permiten esa lectura pública. Se debe comprobar el slug y el acceso efectivo en el backend destino. `APDB_TOURNAMENT_ID`, si se proporciona, restringe el resultado al mismo organizador.

El filtro documental conserva plantillas con torneo nulo de la organización activa, pero excluye las de organización nula en modo institucional. Si el destino depende de plantillas globales sin organización, necesita una decisión explícita y migración controlada de esas referencias; no ampliar automáticamente el filtro. La clave del planner y el ID de organización resuelto invalidan espacios antiguos de caché sin borrar sus datos.

Las respuestas privadas se verifican contra versión de sesión, usuario, torneo y organización. Las pruebas de Frente E para estos cambios se conservan y no se repitieron. Esto protege los lectores cubiertos; no sustituye autorización del servidor ni demuestra que toda RPC del sistema respete el mismo alcance.

| Función SQL | Contrato de Frente E | Dependencias/versionado |
|---|---|---|
| `apdb_sports_scope_allowed(uuid,text,text,text)` | Nueva, retorna boolean; autenticado; requiere `can_view`, organización y alcance; flags según acción | Usuarios, permisos, categorías, torneos y equipos del esquema base |
| `apdb_save_result(uuid,integer,integer)` | Misma firma y retorno `partidos`; Delegado requiere equipo explícito del partido, categoría y torneo; Asociación requiere carga o corrección | Reemplaza definición de `20261111000001_apdb_isolated_auth_storage.sql` |
| `apdb_association_update_result(uuid,integer,integer,text,text)` | Misma firma y retorno; exige corrección y alcance; validación explícita de estados/marcadores | Misma migración base; conserva registro en `result_change_logs` |
| `apdb_admin_actor_for_category(uuid)` | Misma firma y retorno `app_users`; agrega permiso de gestión y alcance | Reemplaza helper de `20261111000002_apdb_secure_schedule_playoffs.sql` |

El último helper afecta indirectamente `apdb_upsert_match_schedule`, `apdb_upsert_playoff_match` y `apdb_publish_fixture`. Las tres conservan su firma, pero ahora pueden denegar usuarios que antes accedían sólo por rol. Ninguna política RLS fue reemplazada por el parche: el endurecimiento está dentro de funciones SECURITY DEFINER. No confundir igualdad de políticas con igualdad de autorización efectiva.

El diferencial `staging-candidate/apdb-2027-staging-differential.sql` no contiene las tres funciones deportivas reemplazadas ni el helper nuevo. Aplicar sólo ese diferencial no instala Frente E. Las definiciones versionadas no son una exportación comprobada del Staging actual.

## Pruebas adicionales y hallazgos

Se reutilizó exclusivamente la inicialización del PostgreSQL efímero y los fixtures de Frente E; **no se repitieron sus pruebas ni las siete suites CI**. PostgreSQL 17.12 local, identidades y Storage simulados, transacciones revertidas. Resultados: [compatibility.json](front-f-evidence/compatibility.json).

- Catálogo antes/después: firmas, tipos de retorno y grants de las tres funciones existentes idénticos; todas las políticas RLS idénticas.
- Aplicación repetida del parche sin error en el esquema local completo.
- **8 positivos:** cinco estados de resultado usados por el frontend (`jugado`, administrativo 0–0, resoluciones 20–0 y 0–20, anulación con nulos), programación propia, playoff propio y publicación de fixture en categoría autorizada vacía.
- **15 negativos:** cinco de programación (organización, torneo, Delegado, rol sin permiso y partido de categoría discordante), cuatro de playoffs, cuatro de publicación de fixture, Delegado histórico sin equipo explícito y Asociación con permiso de corrección pero sin gestión intentando playoffs.
- **Reproducción adicional confirmada:** `apdb_ensure_tournament_category_teams` acepta a Asociación con permiso de gestión limitado al torneo A y agrega un equipo en el torneo A2 de la misma organización. La función devuelve A2 y los dos IDs de equipo, incluido el existente. La transacción se revierte. Este camino no llama al helper corregido; está definido en `20261122000000_apdb_administrative_onboarding_rpc.sql` y ya existía en PR #41.

| Clasificación | Hallazgo y consecuencia |
|---|---|
| **Bloqueante para certificar aislamiento integral** | Alta administrativa no respeta torneo/categoría del permiso. Frente E no la corrige. Definir alcance de creación frente a modificación de torneos existentes y agregar autorización y pruebas específicas antes de aprobar el conjunto |
| **Bloqueante de integración desatendida** | No existe migración activa que instale el parche; el JavaScript solo no corrige el servidor |
| **Bloqueante de contrato/aceptación hasta resolver** | Playoffs exige gestión de torneos incluso para cargar resultados. Un usuario con corrección pero sin gestión queda rechazado; confirmar modelo funcional o separar permisos por acción, sin conceder gestión indiscriminadamente |
| **Pendiente de Staging** | Definiciones reales, grants, propietario de funciones, flags y scopes de usuarios, slug, plantillas documentales globales y divergencias del esquema |
| **No bloqueante, adaptación de pruebas requerida al activar SQL** | Fixture de `tests/apdb-supabase-isolated-integration.cjs:57` crea Delegado sin equipo. Es incompatible con el contrato nuevo; actualizar datos sintéticos con alcance explícito y conservar el caso antiguo como rechazo. No se ejecutó esa suite con credenciales |
| **No bloqueante por sí solo** | Invalidación del namespace de simulaciones/cachés y nuevas denegaciones explícitas; documentar experiencia y mensajes |
| **Pendiente de política institucional** | Lectura pública de borradores ya documentada en E; sigue sin modificarse y no se puede prometer confidencialidad de esos datos deportivos |

El hallazgo nuevo es una limitación del código SQL versionado, demostrada en PostgreSQL local con datos sintéticos. **No es evidencia de una vulnerabilidad en el backend real de Staging.** El parche E mantiene los controles deportivos y documentales comprobados, pero no garantiza aislamiento completo a través de todas las entradas administrativas.

## Migraciones necesarias y propuesta futura — no ejecutada

1. Mantener PR #41 y sus artefactos intactos. Elegir un candidato posterior independiente basado en los dos commits conservados y en este informe.
2. Resolver localmente el alcance de `apdb_ensure_tournament_category_teams` y la política de resultados de playoffs. Preparar cambios separados y probar asignación limitada, organización ajena, creación autorizada y rechazo sin permisos. No incorporar una solución por mera ampliación de privilegios.
3. Con autorización futura, obtener definiciones/grants/versiones del backend destino y un inventario mínimo de permisos y plantillas, sin secretos. Comparar hashes/definiciones; detenerse ante divergencias no revisadas. No asumir que la cadena de migraciones base puede ejecutarse sobre Staging existente.
4. Crear mediante `supabase migration new` una migración futura, cuyo identificador se asignará en ese momento: helper deportivo nuevo, reemplazo de las tres funciones, grants explícitos y corrección administrativa aprobada. Depende de las tablas base, las RPC de 20261111000001/2 y el contrato de alta de 20261122000000. No requiere tablas nuevas, cambios de Storage o RLS por el parche E. Cualquier reconciliación de datos/permisos constituye una operación separada y autorizada; no inventar asignaciones.
5. Preparar rollback con las definiciones y grants **del destino verificado**, restaurar las funciones consumidoras y retirar el helper nuevo sólo si no tiene dependencias. Conservar datos deportivos y auditoría. Restaurar automáticamente las definiciones vulnerables del candidato no es una solución segura: ante fallo, mantener cerrado el acceso operativo hasta resolución.
6. En un entorno local equivalente, probar migración, repetición, rollback y restauración, actualizar los fixtures afectados y repetir sólo los contratos invalidados por las nuevas correcciones. Verificar que no se amplían permisos y que las cargas válidas siguen funcionando.
7. Tras autorización específica, validar en Staging con cuentas autorizadas y datos de prueba: JWT real, RPC, asignaciones, documentación/Storage HTTP y aceptación de los tres perfiles. Nada de ello se ejecutó en este frente.
8. Recién con esos controles aprobados, autorizar la integración del candidato posterior, regenerar sus nueve archivos, integridad y ZIP, y preparar su instalación. No reutilizar las sumas del ZIP PR #41 para el nuevo JavaScript ni modificar su kit en el proceso.

## Reproducción y entrega local

```powershell
Set-Location C:\Users\yanam\apdb-front-e
$env:NODE_PATH='C:\Users\yanam\Documents\Codex\liga-maxi\node_modules'
node tests/front-f/compatibility.cjs
if ($LASTEXITCODE -ne 0) { throw 'Compatibilidad local fallida' }
```

El runner carga el bootstrap local existente y `checks.inc`; no acepta URL remota ni credenciales. La evidencia regenerada va a `audit-output/front-f-compatibility.json`. Nuevos archivos F: este informe, dos tests en `tests/front-f/` y `front-f-evidence/{.gitattributes,diff-manifest.json,compatibility.json}`. Los archivos de runtime, el parche E y sus dos commits no se modificaron. No se publicó, fusionó, desplegó ni accedió al alojamiento. El GO pendiente corresponde a una integración futura revisada; no a la instalación ya preparada de PR #41.
