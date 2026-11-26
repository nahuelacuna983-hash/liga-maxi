# APdB 2027 — manifiesto consolidado E + F + G

26/11/2026. Rama local `codex/apdb-front-g-integration`.

**GO para comenzar una comparación de Staging expresamente autorizada y de sólo lectura. NO-GO para aplicar migraciones, publicar o instalar hasta cerrar las condiciones siguientes.** Esta entrega consolida el candidato existente; no agrega funcionalidad al producto y no sustituye PR #41.

El manifiesto único legible por herramientas es [MANIFIESTO_INTEGRACION.json](consolidacion-efg/MANIFIESTO_INTEGRACION.json): contiene genealogía, inventario de 58 archivos cambiados frente a PR #41, SHA256 de blobs Git, orden SQL, 23 escudos y resultados. Este informe explica cómo interpretar y utilizar ese manifiesto.

## Identidad y genealogía

La fuente funcional consolidada es `66cc91e1bd4ec73898b8bb60c141ff457b5c811c`, que contiene implementación `9dcd3f2714cae6df5a28e052a0b388a0ec5e6b1f` y evidencia G. El commit de cierre que contiene este informe y manifiesto añade solamente consolidación y una adaptación del test de enlaces para Windows. Su SHA final se entrega en la respuesta de cierre; no se inserta una autorreferencia imposible dentro del propio commit.

Cadena lineal comprobada desde PR #41:

| Orden | SHA | Contenido |
|---|---|---|
| Base | `88d61741b52e8ac93c3f4c47342a9661bb4c2b86` | PR #41 |
| E | `e5c1116b59d0547588b2e6a769412feef8b4bdb8` | Correcciones y tests |
| E | `4bb0dbc827ce923c1b0c2f18b32ba14a99d3b313` | Evidencia |
| F | `b1513e87e6549fc5bedd193fcb9f0c8d4892d145` | Compatibilidad |
| F | `83a1ac32a83f274b809836e055b51b926dee4eba` | Visibilidad propuesta |
| G | `9dcd3f2714cae6df5a28e052a0b388a0ec5e6b1f` | Resolución de bloqueos |
| G | `66cc91e1bd4ec73898b8bb60c141ff457b5c811c` | Cierre/evidencia |

La rama E/F continúa apuntando a `83a1ac3`; no se reescribió ningún commit. Los hashes del inventario corresponden a bytes canónicos Git, no a conversiones CRLF del checkout. La fuente fija `66cc91e` permite reproducir el mismo producto aun cuando este cierre agregue documentación.

## Unidad SQL y dependencias

No hay migraciones nuevas activas en `supabase/migrations`. Se propone promover los archivos completos siguientes mediante una migración formal creada con `supabase migration new`, después de revisar el destino. **No ejecutar nuevamente las migraciones base sobre Staging existente.**

| Archivo en `supabase/candidates/front-g/` | Dependencia y cambio | Reversión |
|---|---|---|
| `00-preflight-readonly.sql` | Inventario del destino; funciones/grants/políticas, estados y scopes inconsistentes | Sólo lectura; termina en ROLLBACK |
| `01-sports-scope.sql` | Tablas y flags base; endurece resultados y helper administrativo | Restaurar definiciones y ACL previas de las tres RPC; retirar helper cuando no tenga consumidores |
| `02-public-visibility.sql` | Organización → torneo → categoría; agrega `public_visible=false`, RLS de lectura y columnas públicas | Restaurar políticas/grants del respaldo bajo acceso cerrado; conservar columna y valores |
| `03-administration-playoffs.sql` | Helper de 01 y RPC de alta existente; exige alcance de alta y separa estructura de playoffs | Restaurar las dos definiciones/grants previos, sin eliminar entidades creadas |
| `04-results-publication-reads.sql` | 01–03; resultados/auditoría, publicación, lectura administrativa y Delegados asignados | Retirar nuevas RPC después de restaurar consumidores/políticas; conservar eventos y datos |

01–04 constituyen **una unidad atómica** en ese orden, no cuatro versiones para dejar operativas por separado. El esquema equivalente probado incluye las migraciones versionadas hasta `20261126000000_apdb_secure_document_rpc.sql`. Frontend y SQL deben avanzar juntos: el cliente G depende de nuevas RPC y de `public_visible`. El esquema anterior no satisface ese contrato.

## Matriz final de compatibilidad

| Operación legítima | Frontend/RPC | Permiso y lectura efectivos | Estado de validación |
|---|---|---|---|
| Público, tabla, fixture, playoffs | Proyecciones deportivas, sin notas/autores | RLS: flag explícito y estado `publicado/en_juego/finalizado`; borradores ocultos | Local aprobado; publicación real pendiente |
| Acceso sin torneo público | Inicio vacío permite login; redescubrimiento tras Auth | Sesión válida obtiene sólo alcances autorizados | Navegador sintético aprobado |
| Alta en torneo/categoría existentes | `apdb_ensure_tournament_category_teams` | Asociación activa, `can_view`, `can_manage_tournaments`, organización y scope coincidentes; sin restricción de equipo | Positivos y rechazos entre torneos/organizaciones aprobados |
| Crear categoría/torneo | Misma RPC | Categoría nueva: alcance de todo el torneo. Torneo nuevo: permiso explícito de organización, sin restricciones de torneo/categoría/equipo | Casos legítimos aprobados; no se amplían permisos reales |
| Resultado regular de Delegado | `apdb_save_result` | `can_view`, `can_load_results`; torneo/categoría/equipo explícitos; equipo activo, nombre no ambiguo y participante del partido | Propio permitido, ajeno rechazado |
| Corregir resultado regular | `apdb_association_update_result` | Asociación, `can_correct_results` y scope | Aprobado localmente |
| Estructura de playoffs | `apdb_upsert_playoff_match` | Gestión deportiva; no admite marcadores como atajo | Gestor permitido, corrector sin gestión rechazado |
| Cargar/corregir playoff | `apdb_set_playoff_result` | Primera carga: carga o corrección. Resultado existente: corrección. Siempre Asociación y scope | Corrector legítimo sin gestión permitido; estructura preservada |
| Leer datos deportivos privados | RPC administrativa y RLS | Asociación acotada; Delegado asignado puede leer deportes de su categoría privada. `authenticated` por sí solo no obtiene notas internas | Positivos/negativos aprobados |
| Publicar/retirar torneo | `apdb_set_tournament_publication` | Gestión de todo el torneo/organización; no sólo una categoría | Local aprobado; ninguna publicación real |
| Documentación y Storage | RPC y políticas documentales existentes | Flags documentales y equipo/scope propios; deporte no concede documentos | SQL con filas/objetos sintéticos aprobado; Storage HTTP/JWT pendiente |
| Sesiones y persistencia | Guardas por contexto, caché deportiva institucional desactivada, planner por usuario | Respuestas anteriores descartadas; plan de una identidad no reaparece en otra | Cliente y navegador aprobados |

Casos que **deben** bloquearse: rol Asociación sin permiso, Delegado sin equipo, corrector que modifica estructura, gestor que corrige sin flag, nombres ambiguos y publicación desde permiso limitado a categoría. No son regresiones a resolver otorgando privilegios. Si una cuenta real legítima depende de esos patrones, hay que revisar su asignación explícita con el administrador; no se modificó ni inventarió ninguna cuenta real en este trabajo.

## Evidencia conservada y controles de consolidación

Se verificaron 20 archivos contra las sumas archivadas de E/G; se conservan también los informes y JSON F. El código funcional y los SQL coinciden con el cierre G, por lo que no se repitieron sus pruebas pesadas:

- PostgreSQL descartable G: **16 positivos, 34 negativos**, siete negativos documentales más comprobaciones con documentos/objetos presentes, auditoría y rollback/reaplicación.
- Cliente: 12 respuestas deportivas y 24 privadas tardías descartadas.
- Chromium: **8/8**, escritorio/móvil, tres roles, con/sin torneos públicos, recarga y cambio de sesión.

Ejecutados en esta consolidación, todos aprobados:

1. `node tests/apdb-staging-build.cjs`: construcción sintética, integridad, rechazo de manipulación y archivo extra, enlaces, sobrescritura y siete configuraciones inseguras.
2. `node tests/apdb-cpanel-preparation.cjs`: 11 negativos y ZIP determinista.
3. `node tests/apdb-package-receipt.cjs`: recibo y cuatro negativos.
4. `node tests/app-online-secure-result-contract.cjs`.
5. `node tests/apdb-online-config-contract.cjs`.

El primer intento del test de build encontró `EPERM` al crear un symlink de archivo en Windows. Se adaptó **sólo ese fixture** para crear una junction real, que el mismo verificador debe rechazar. El test completo pasó después. No se relajó la condición de archivos regulares ni se cambió el verificador; el caso de symlink de archivo continúa ejecutándose fuera de Windows. No se presenta esa primera ejecución como aprobada.

Estos tests usan configuración sintética y archivos temporales. No validan credenciales, JWT, PostgREST o Storage remoto, ni producen una entrega autorizada para instalar.

## Plan reproducible de empaquetado y 23 escudos

Se reutilizan `prepare-apdb-cpanel.ps1/.cjs`, `build-apdb-staging.cjs`, `verify-apdb-release.cjs` y `apdb-package-receipt.cjs`. El preparador toma bytes del commit, exige checkout limpio, configuración externa cuyo hash fue autorizado y destino nuevo; genera nueve archivos, manifiesto y ZIP determinista. No usar el constructor parcial de actualización como paquete definitivo.

**No se ejecutaron los comandos siguientes ni se leyó una configuración real.** Después de autorización de configuración y aceptación del backend, reproducir desde la fuente funcional fija:

```powershell
Set-Location C:\Users\yanam\apdb-front-e
$Candidate='66cc91e1bd4ec73898b8bb60c141ff457b5c811c'
$Source='C:\APDB-Privado\fuente-efg-66cc91e'
$Delivery='C:\APDB-Privado\entrega-efg-66cc91e'
# Ambas rutas deben ser nuevas; no reutilizar entrega-88d61741 ni operacion-pr41.
git worktree add --detach $Source $Candidate
if ($LASTEXITCODE -ne 0) { throw 'No se pudo fijar la fuente' }
Set-Location $Source
.\tools\prepare-apdb-cpanel.ps1 `
  -ConfigPath '<RUTA_EXTERNA_DE_CONFIGURACION_AUTORIZADA>' `
  -OutputDirectory $Delivery `
  -ExpectedCommit $Candidate `
  -ApprovedConfigSha256 '<SHA256_APROBADO_PREVIAMENTE>' `
  -ApprovePublishableConfiguration
node tools/verify-apdb-release.cjs (Join-Path $Delivery 'package')
if ($LASTEXITCODE -ne 0) { throw 'Paquete no verificado' }
```

El consentimiento del parámetro se refiere a procedencia de configuración, no a desplegar. Usar sólo la clave publishable aprobada; nunca credenciales de base, service-role, sesiones, dumps o archivos de configuración dentro del ZIP. No recalcular un hash desconocido y tratarlo como aprobación. Misma fuente y misma configuración aprobada deben dar los mismos bytes; si difieren, detener la entrega.

Los **23 escudos del repositorio coinciden byte a byte con los 23 del respaldo conservado en `operacion-pr41/rollback-runtime/assets/escudos`**. Cada ruta y SHA256 está en el manifiesto único. No forman parte de los nueve archivos: deben conservarse como activos existentes, o trasladarse separadamente desde el respaldo verificado si faltan. No añadir `assets/` al ZIP de nueve archivos ni borrar carpetas durante la actualización. La comprobación local no certifica que el hosting los esté sirviendo.

El ZIP PR #41 mantiene SHA256 `169572d4110796b873719e099a15149173745ad97fbdf8c9ac6a9dc47acbf374`. No se reemplazó, ni se modificó el kit, `.htaccess`, Directory Privacy o el alojamiento.

## Comparación pendiente y condiciones de parada

La primera validación autorizada en Staging debe ser sólo lectura: ejecutar/revisar el preflight, contrastar funciones/firmas/propietarios, grants de tabla **y columna**, políticas adicionales, estado de migraciones, scopes y nombres ambiguos; comprobar publicación prevista y consumidores de `fixtures_publicos`. Ese archivo histórico permanece cerrado por carecer de organización/torneo inequívocos.

Detenerse ante divergencias no revisadas, scopes inconsistentes, políticas permisivas adicionales, grants excesivos, fuentes privadas en columnas públicas o ausencia de respaldo restaurable. El recuento de permisos del preflight no sustituye la aceptación de asignaciones reales. La configuración autorizada histórica no acredita automáticamente compatibilidad del nuevo backend.

Después de resolver la comparación hacen falta autorización específica de escritura y un plan de datos de prueba: Auth/JWT, RPC y Storage HTTP reales; carga/corrección deportiva, estructura de playoffs, alta, publicación/retirada, documentos y auditoría con cuentas autorizadas. No se demostró ninguna vulnerabilidad en el Staging real ni se certificó su estado.

## Reversión completa, sin pérdida de datos

Antes de cualquier cambio autorizado, conservar: los nueve archivos anteriores con hashes, los 23 escudos, protección del directorio, esquema/definiciones/propietarios/ACL de funciones, grants de tabla y columna, todas las políticas y respaldo de datos con procedimiento de restauración comprobado. El helper local de ensayo no es un restaurador universal del destino: sus snapshots se probaron contra el esquema versionado, no contra divergencias desconocidas.

Con acceso institucional cerrado, una migración fallida revierte su transacción completa. Si falla la aceptación después de aplicar, restaurar código anterior y funciones/grants/políticas desde **ese respaldo exacto**, en una ventana coordinada sin clientes usando contratos intermedios. Restituir consumidores antes de retirar helpers nuevos. Preservar `public_visible`, los eventos de `apdb_playoff_result_events`, torneos, equipos, resultados, documentos y objetos; no borrar datos para revertir código. Los permisos/asignaciones reales tampoco deben resetearse.

Restaurar los archivos permitidos, no vaciar la subruta ni copiar una raíz de dominio. Mantener escudos y Directory Privacy. Comparar hashes y volver a verificar HTTP/autenticación antes de cualquier reapertura. La restauración de políticas históricas puede reintroducir su lectura amplia; rollback técnico exitoso **no autoriza** reabrir operación institucional insegura. PR #41 sigue recuperable como artefacto separado, sin recibir una certificación de seguridad nueva.

## Decisión final

**GO para iniciar la comparación autorizada de sólo lectura en Staging.** La evidencia local permite revisar el candidato completo y sus permisos, sin exigir otra auditoría general. **NO-GO para migrar, instalar o desplegar todavía:** faltan la comparación, el rollback específico y la aceptación real autorizada. CDN/QR, caché/Service Worker del dominio, rendimiento y reglas deportivas con datos reales permanecen como riesgos de aceptación, no como pruebas locales ya realizadas.

No se publicó ni fusionó ninguna rama. El cierre, el manifiesto y todos los commits están únicamente en esta computadora. La rama original E/F, PR #41, su ZIP, el kit, `main`, `/liga/`, producción y Staging permanecen intactos.
