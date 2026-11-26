# Frente G — candidato local para revisión de integración

26/11/2026. Rama nueva: `codex/apdb-front-g-integration`.
Base conservada: `codex/apdb-front-e-audit` en `83a1ac32a83f274b809836e055b51b926dee4eba`, con todos los commits E/F.
Implementación: `9dcd3f2714cae6df5a28e052a0b388a0ec5e6b1f`.

**GO para revisión de integración del candidato local completo. No es autorización de fusión, instalación o despliegue.** Los bloqueos conocidos de alta, playoffs y lectura pública tienen implementación y pruebas locales. La equivalencia de Staging y la aceptación con usuarios reales continúan pendientes. No se modificó ni consultó una base remota, Auth, Storage o cuentas reales.

## Implementación y permisos efectivos

| Circuito | Resultado implementado |
|---|---|
| Alta en torneo existente | Usuario administrativo activo, organización coincidente, `can_view` y `can_manage_tournaments`; alcance de torneo/categoría efectivo, sin permiso restringido a equipo |
| Nueva categoría | Requiere permiso del torneo sin restricción de categoría; no hereda autorización de otra categoría |
| Nuevo torneo | Requiere permiso explícito de organización sin restricciones de torneo, categoría o equipo. El rol por sí solo no concede nada |
| Estructura de playoffs | `apdb_upsert_playoff_match` requiere gestión; rechaza marcadores o estado de resultado. Un partido ya puntuado conserva su estructura inmutable |
| Primera carga de playoff | Nueva RPC `apdb_set_playoff_result(uuid,integer,integer)`; Asociación activa y `can_load_results` o `can_correct_results` dentro de su alcance |
| Corrección de playoff existente | Exige `can_correct_results`; no recibe ni modifica equipos, llave, categoría o estructura. Se registra actor y antes/después en tabla de auditoría privada |
| Resultado regular | Conserva el parche E: alcance efectivo y equipo asignado para Delegados; denegación de otro equipo, torneo u organización |
| Publicación | Nueva RPC `apdb_set_tournament_publication(uuid,boolean,text)`: requiere gestión de todo el torneo (o de la organización), sin restricción de categoría/equipo. Botón institucional explícito para publicar/retirar. Ningún torneo se publica automáticamente |
| Público | Sólo `public_visible=true` y estado `publicado`, `en_juego` o `finalizado`. Borradores, `activo` y estados desconocidos permanecen privados |
| Lectura privada deportiva | Asociación dentro de su alcance. Delegado con asignación explícita válida conserva lectura del torneo/categoría asignados, también en borrador; no obtiene otras categorías privadas. No implica permiso para escribir sobre equipos ajenos |
| Notas y autores internos | SELECT directo limitado a columnas deportivas también para `authenticated`. Nueva RPC `apdb_list_sports_admin(text,uuid)` comprueba rol, organización y alcance antes de devolver metadatos privados |
| Documentos y Storage | Se conservan sus RPC/RLS privadas; permisos deportivos no conceden acceso documental. Regresión con registros presentes aprobada |

La lectura privada de Delegados es una adaptación explícita respecto del borrador F, que sólo contemplaba lectura administrativa. Evita bloquear a Delegados legítimos de un piloto todavía no publicado y **no abre esa información a `anon`**. Los datos deportivos de su categoría son distintos de documentos/jugadores de otros equipos, que mantienen el control documental específico.

El frontend separa guardar estructura de guardar resultado: la corrección exige un cruce persistido y rechaza que el formulario intente cambiar sus equipos. El alta selecciona el torneo devuelto por la RPC, evitando volver accidentalmente al último torneo público. Los estados finalizados publicados pueden descubrirse.

## Inicio, privacidad y sesiones

- La pantalla sin torneos públicos mantiene Acceso y la navegación de roles. Después de autenticar, selecciona un torneo permitido, vuelve a consultar categorías y habilita los controles correspondientes.
- Las consultas públicas de partidos, programación y playoffs usan proyecciones permitidas, sin autores ni notas. Asociación recupera esos campos por la RPC privada; su respuesta no se guarda en caché pública.
- Se extiende la comprobación de contexto a las lecturas deportivas y al descubrimiento de torneo. Cambiar sesión, organización o torneo descarta respuestas anteriores. La carga de Asociación comprueba además la categoría seleccionada antes de renderizar.
- En el modo institucional se desactiva la caché deportiva persistente que podía conservar borradores. Las simulaciones del planner siguen persistiendo, pero ahora se separan también por usuario (`v3`) y su lectura/escritura requiere sesión administrativa. No se borran ni importan automáticamente simulaciones antiguas de alcance ambiguo.
- Al salir se limpia memoria y se recarga con el contexto público. Las claves históricas no desbloquean roles institucionales; se conserva su comportamiento sólo fuera del modo institucional.

## SQL propuesto y orden exacto

Archivos completos en `supabase/candidates/front-g/`. Son **propuestas versionadas**, no migraciones activas en `supabase/migrations`; ningún comando automático de Supabase las aplicará por haberlas agregado a la rama.

1. `00-preflight-readonly.sql`: comparación de funciones, propietarios, grants, políticas, estados y conteos de inconsistencias. Sólo lectura; no se ejecutó en Staging. Su sintaxis/consultas se probaron localmente.
2. `01-sports-scope.sql`: incorpora el parche deportivo E.
3. `02-public-visibility.sql`: incorpora la propuesta F, columna `public_visible`, RLS por torneo/categoría y bloqueo del archivo JSON sin alcance.
4. `03-administration-playoffs.sql`: reemplaza alta administrativa y limita la RPC de estructura de playoffs.
5. `04-results-publication-reads.sql`: lectura privada de Delegados asignados, separación de columnas también para autenticados, RPC de resultados/auditoría, publicación explícita y lectura administrativa.

Los archivos 01–04 forman **una única unidad de instalación**. No dejar visible un estado intermedio entre 02 y 04. El ensayo local elimina los BEGIN/COMMIT internos y aplica los cuatro en una transacción. Al promoverlos a migración formal, crearla con `supabase migration new` y ensamblar el contenido revisado en ese orden; no inventar una versión ya aplicada ni volver a ejecutar el esquema base sobre un destino existente.

Dependencias comprobadas: esquema y migraciones versionadas hasta `20261126000000_apdb_secure_document_rpc.sql`, tablas/flags de permisos de E, funciones administrativas y tablas de playoffs. Se agrega una tabla de auditoría `apdb_playoff_result_events` y la columna de publicación; no se eliminan datos ni se modifican usuarios. Se conserva `fixtures_publicos`, pero sin lectura de aplicación hasta que tenga un alcance inequívoco.

## Pruebas y evidencia

Evidencia JSON, capturas e inventario con SHA256: [front-g-evidence](front-g-evidence/). El inventario enumera los 15 archivos de implementación respecto del cierre F; la documentación/evidencia de este cierre se agrega aparte.

| Control | Resultado |
|---|---|
| PostgreSQL 17.12, cuatro propuestas compuestas | **16 positivos / 34 negativos**, aprobados |
| Alta | Propia, creación legítima global y nueva categoría con alcance de torneo; rechazos de otro torneo/organización, categoría no asignada y falta de permisos |
| Playoffs | Gestión separada de resultados, corrección válida sin gestión, denegación de estructura al corrector y de corrección al gestor/cargador sin flag; preservación de equipos/llave |
| Publicación/privacidad | Publicación legítima, rechazo a alcance insuficiente y estado inválido; anonimato sin borradores; lectura privada propia; columnas internas denegadas y metadata administrativa acotada |
| Documentos/Storage | **7 negativos de helpers/rutas**, más filas de documentos propias/ajenas, objetos existentes, inserción ajena, UPDATE/DELETE y vista privada. Se reutilizan estos controles porque la nueva RLS deportiva puede afectar sus dependencias |
| Auditoría | Actor y resultado posterior comprobados como propietario del cluster de prueba; lectura directa del registro denegada al rol de aplicación |
| Rollback/reaplicación | Snapshot de funciones, políticas y grants restaurado; partidos y un evento de auditoría conservados; reaplicación repetida aprobada |
| Cliente | **12 respuestas deportivas tardías** descartadas; RPC de resultado sin payload de estructura; rechazo de cambio de equipos/cruce inexistente; aislamiento del planner por identidad |
| Regresión de E afectada | **24 respuestas privadas tardías** descartadas; alcance documental y descubrimiento conservados |
| Chromium | **8/8**: cuatro regresiones y cuatro casos G, escritorio/móvil, con/sin torneos públicos; Público, Asociación y Delegado, login sintético, persistencia tras recarga, cambio de usuario y logout |
| Contratos afectados | Descubrimiento, resultado seguro, configuración aislada, race documental y ciclo de sesión aprobados; sintaxis y diff sin errores |

No se repitieron las siete suites CI completas. El test de descubrimiento ahora exige `finalizado`; las dos aserciones de planner de E se adaptaron al contrato nuevo: misma identidad conserva namespace, recarga anónima no recupera el plan de otra persona. No se eliminaron rechazos para aceptar errores.

Navegador usa el HTML/JavaScript empaquetado, pero intercepta el SDK con transporte sintético y bloquea tráfico externo. PostgreSQL es un motor real **local descartable**, con `auth.uid()` y tablas de Storage simuladas. No equivale a JWT/GoTrue/PostgREST/Storage HTTP reales. Los paquetes temporales de estas pruebas no son ZIP instalables ni sustituyen el entregable de PR #41.

## Reproducir sin servicios remotos

```powershell
Set-Location C:\Users\yanam\apdb-front-e
$env:NODE_PATH='C:\Users\yanam\Documents\Codex\liga-maxi\node_modules'
node tests/front-g/integration.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo SQL/rollback' }
node tests/front-g/client.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo cliente' }
node tests/front-e/client-audit.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo regresion E' }
node C:/Users/yanam/Documents/Codex/liga-maxi/node_modules/@playwright/test/cli.js test --config tests/front-g/playwright.config.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo navegador' }
```

`tools/front-g/local-rehearsal.cjs` rechaza hosts distintos de localhost. El runner crea su propio cluster temporal y lo elimina al terminar. No utiliza variables con credenciales reales ni descubre proyectos remotos.

## Integración futura y rollback

1. Revisar esta rama y los SQL completos. Comparar el destino autorizado con `00-preflight-readonly.sql`: detenerse ante divergencias de firmas, políticas adicionales, grants de columna, propietarios, scopes incoherentes, equipos ambiguos o referencias de programación inconsistentes. No compensar errores otorgando permisos generales.
2. Exportar definiciones, grants, políticas y datos del destino **antes** de cualquier cambio. El snapshot del ensayo local cubre el esquema versionado; no es un restaurador universal de un Staging que aún no se inspeccionó.
3. Preparar migración formal y rollback específico desde esa exportación. Mantener acceso cerrado durante migración, cambio del frontend y validación. Aplicar la unidad completa y comprobar permisos antes de permitir usuarios.
4. Generar nuevos nueve archivos, integridad y ZIP del candidato G con configuración autorizada, en otra carpeta. No reutilizar las sumas ni sobreescribir el ZIP/kit de PR #41. El frontend G depende de las nuevas RPC y columna; no desplegarlo solo contra el backend anterior.
5. Si falla, mantener el acceso cerrado, restaurar primero el frontend anterior y las definiciones/grants/políticas del respaldo exacto. Conservar columna/valores de publicación, tabla de auditoría, partidos y documentos; no hacer DROP de datos para desinstalar código. El ensayo local demuestra esa conservación y reaplicación.
6. La restauración de las políticas históricas vuelve a su comportamiento permisivo conocido. No reabrir operación institucional por el mero éxito del rollback; revisar la condición de seguridad. Se mantiene intacta la posibilidad técnica de recuperar el candidato anterior.

## Condiciones reales pendientes y decisión

Para autorizar Staging o instalación faltan comparación de esquema/permisos reales, revisión de datos publicables, aceptación con cuentas autorizadas, Auth/JWT real, Storage HTTP, cachés/Service Workers del dominio y comportamiento con datos/volumen reales. No se afirma que Staging fuera vulnerable, ni que las pruebas locales certifiquen su configuración.

Las reglas deportivas de empates/series conservan el comportamiento del cliente existente; la nueva separación de permisos no pretende redefinir reglamentos. El archivo histórico sin tenant queda cerrado; si un consumidor externo lo requiere, debe migrarse antes de habilitarlo. Estas condiciones están explicitadas para la aceptación, no ocultas como trabajo ya realizado.

**GO de revisión del candidato G completo. NO-GO para desplegar sin las comprobaciones y autorización anteriores.** La decisión previa sobre PR #41 sin correcciones no se revoca: sigue sin certificación de aislamiento para uso institucional operativo.

La rama E/F permanece en `83a1ac32a83f274b809836e055b51b926dee4eba`. PR #41 conserva su worktree limpio y el ZIP SHA256 `169572d4110796b873719e099a15149173745ad97fbdf8c9ac6a9dc47acbf374`. No se escribió en el kit operativo, `main`, `/liga/`, alojamiento o servicios remotos. No hubo publicación, fusión ni despliegue. Todos los commits de G son locales.
