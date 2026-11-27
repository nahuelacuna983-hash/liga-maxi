# APdB 2027 — Compatibilidad de EFG con Staging

Fecha: 27/11/2026. Propuesta local sobre `codex/apdb-front-g-integration`, fuente EFG `de2e4ccc097a4f718535d7e163cb990b784ce2d9`.

## Decisión

**NO-GO operativo para la migración.** Puede solicitarse al administrador que cierre los requisitos previos descritos al final, pero el respaldo actual no está restaurado con éxito y no hay aceptación institucional real. La migración preparada no amplía asignaciones: conserva el alcance por categoría de la Asociación existente. Por ello esa cuenta no podrá crear categorías en el torneo ni publicar un torneo completo desde esa asignación limitada; esas operaciones requieren una autorización administrativa explícita de alcance torneo u organización. No se debe ensanchar ese permiso por automatismo.

No se ejecutaron escrituras, migraciones, cambios de permisos, autenticación, Storage ni llamadas HTTP remotas. No se inspeccionaron ni copiaron credenciales. La lectura remota de abajo fue exclusivamente de catálogos y resúmenes.

## Estado remoto observado

Consultado el 27/11/2026 en APdB 2027 Staging (`wffvmthdmmjwspnozyrv`) con consultas de lectura. Es una fotografía reciente, no una autorización ni garantía contra cambios posteriores.

- PostgreSQL 17.11.
- Las ocho tablas deportivas objeto de la propuesta tienen RLS activo; las ocho aún tienen una política SELECT con `qual=true`. `organizaciones` tiene además una política pública SELECT independiente, que no se modifica en esta unidad.
- Hay dos torneos en estado `borrador`; la columna `public_visible` todavía no existe. La lectura pública de sus filas deportivas es un riesgo real del estado observado, no un ataque remoto demostrado.
- Las cinco RPC deportivas principales existen, son `SECURITY DEFINER`, pertenecen a `postgres` y conceden ejecución a `authenticated`, no a `anon`. Cuatro tienen `search_path=public,auth` sin `pg_temp`; la propuesta lo fija. La RPC de alta ya incluye `pg_temp`.
- Las RPC existentes `apdb_set_delegate_scope` y `apdb_revoke_delegate_scope` coinciden con sus migraciones versionadas, tienen owner `postgres` y sólo `authenticated` puede ejecutarlas. Exigen `can_manage_users` y limitan actor, destinatario y equipo a la misma organización. Por contrato, ese flag es organizacional y no hereda el límite deportivo de categoría del actor. No es acceso entre organizaciones ni un cambio de EFG, pero Asociación debe aceptar explícitamente ese alcance administrativo.
- Los resúmenes de permisos muestran una asignación activa de Asociación con `can_view`, gestión, corrección, carga de resultados, carga y revisión documental y gestión de usuarios; está limitada a torneo y categoría, sin equipo específico. Una asignación activa de Delegado permite vista/carga de resultados/documentos y está limitada a torneo, categoría y equipo. No se cambiaron estas filas.
- Ambas asignaciones pasan las guardas estructurales; no hay alcances huérfanos. No hay desajustes de categoría en fechas, ni nombres de equipos duplicados en una categoría.
- No existe colisión con `apdb_release_backup`, la tabla de eventos de corrección ni la columna de publicación. Ninguna tabla objetivo carece de RLS.
- El resumen de asignaciones remoto coincide con el descrito arriba. Asociación con alcance por categoría puede operar en su categoría autorizada; la publicación del torneo entero y la creación de categorías nuevas requieren alcance de torneo/org y quedan denegadas por diseño. El administrador institucional debe confirmar si esa limitación es la esperada antes de la aceptación funcional.
- Huella observada de catálogos, definiciones, políticas, grants, columnas y asignaciones: `7ea1c7bc42b06310edd4dc989917fb3db7b4f75f6d04555b2b85beb2e0d67dc9`. Es una huella de comparación, no una huella aprobada para migrar: debe recalcularse inmediatamente antes de cualquier cambio.

El preflight de solo lectura del paquete se ejecutó también contra el proyecto y devolvió su resumen de permisos. La primera consulta exploratoria adicional preguntó directamente por `public_visible` (que todavía no existe); PostgreSQL la rechazó sin cambios. La consulta de catálogo posterior confirmó su ausencia. La unidad migratoria se probó localmente en PostgreSQL 17 descartable.

## Contrato y dependencias

La nueva unidad consolida, en orden y dentro de una transacción, los cuatro candidatos existentes `front-g/01-sports-scope.sql` a `04-results-publication-reads.sql`. No reproduce migraciones base ni altera `supabase/migrations` activas. Requiere el esquema ya versionado hasta `20261126000000_apdb_secure_document_rpc.sql`, las tablas/permisos inspeccionados y PostgreSQL 17. Frontend EFG y migración deben tratarse como una misma versión: el cliente depende de `public_visible` y de las RPC incorporadas por la propuesta.

| Capa | Compatibilidad encontrada | Decisión |
|---|---|---|
| RPC deportiva | Las firmas usadas existen en Staging. El candidato conserva firmas de RPC preexistentes y añade helpers/endpoints de torneo, lectura y playoffs. | Compatible en sintéticos; revisar definición/ACL/fingerprint fresco antes de ejecutar. |
| RLS | Ocho políticas `true` permiten lectura pública amplia hoy. La propuesta agrega ocho guardas restrictivas para cerrar el acceso incluso si queda una política permisiva con otro nombre. | Cambio necesario; los borradores permanecen privados por defecto. |
| Permisos | Asociación actual es categoría-scope; Delegado tiene scope completo hasta equipo. No se insertan ni alteran permisos. | Delegado coincide. Asociación opera deportes sólo en scope asignado; funciones de torneo completo necesitan permiso explícito más amplio. `can_manage_users` es una autorización organizacional separada para las RPC existentes de Delegados. |
| Storage/documentos | La unidad no altera las políticas de Storage. La migración captura su huella y postflight exige que no haya cambiado. | SQL sintético aprobado; acceptance HTTP/JWT/URLs firmadas sigue pendiente. |
| Columnas públicas | Hoy falta `public_visible`; hay columnas internas protegidas en la propuesta mediante grants de proyección. | Postflight comprueba denegación de metadatos internos a `anon` y `authenticated`. |

## Artefactos de revisión

| Archivo | Uso |
|---|---|
| `supabase/candidates/staging-review/20261126150425_apdb_efg_staging_compatibility.sql` | Migración única generada desde 01–04; transacción, fingerprint esperado, recibo SHA-256 de respaldo, guardas de scope y postflight antes del commit. |
| `preflight-readonly.sql` | Catálogo, RLS, funciones/grants y resumen agregado de alcances; termina con `ROLLBACK`. |
| `fingerprint-query.sql` | Recalcular la huella de comparación antes de solicitar la migración. |
| `migration-context-template.sql` | Plantilla, sin valores reales, para suministrar fingerprint y recibo en la misma sesión que la migración. |
| `postflight-readonly.sql` | Verificación posterior de RLS, políticas, publicación, columnas sensibles, grants, RPC, respaldo y huella Storage. |
| `rollback.sql` | Reposición de funciones/owners, ACL, grants y políticas capturados en la base destino; exige aprobación de rollback y que no exista drift. Conserva datos, eventos, documentos y `public_visible`. |
| `source-manifest.json` | Identifica la fuente consolidada y SHA-256 del SQL generado. |
| `tools/staging-review/build-review.cjs` | Genera preflight, postflight, fingerprint, migración, rollback y manifiesto sin conectarse a servicios. |
| `tests/staging-review/atomic.cjs`, `checks.inc` | Harness de PostgreSQL 17 local con identidades y datos sintéticos. |

El SHA-256 del SQL debe comprobarse contra `source-manifest.json` antes de cualquier revisión/ejecución. El texto `backup_receipt_sha256` es una atestación del operador: el SQL comprueba formato y presencia, pero no puede probar que el respaldo externo sea recuperable. Se requieren copia de base de datos y cobertura/retención de documentos y objetos de Storage confirmadas por el administrador.

## Pruebas

Reejecutadas sólo las pruebas afectadas por la compatibilidad:

```text
node tests/staging-review/atomic.cjs
13 positivas, 11 negativas — APROBADO
```

Incluye: el preflight de solo lectura en base local; huella ausente/desfasada y deriva de permisos detenidas; Asociación con permiso deportivo restringido por equipo detenida; nombres alternativos de políticas y grants por columna cubiertos; migración y postflight satisfactorios; cuentas sin permiso, borradores y columnas privadas rechazados; alcances Delegado/Asociación; políticas de documentos/Storage y asignaciones sin cambios; rollback sin setting rechazado y rollback revisado restaura las políticas/funciones originales preservando partidos y eventos de auditoría.

El harness es sintético: no valida GoTrue/JWT reales, PostgREST, HTTP, URLs firmadas, clientes autorizados ni comportamiento de Staging después de cambiar el esquema. Las 7 suites CI y 8 pruebas de navegador EFG ya cerradas no se repitieron porque estos cambios no alteran el frontend ni el candidato EFG.

## Procedimiento de instalación revisable

1. **Detener** si el SHA candidato, firmas RPC, políticas, permisos, versión de PostgreSQL o esquema han cambiado respecto del preflight que aprobó el responsable. Repetir `preflight-readonly.sql`; guardar su salida fuera del repositorio y protegerla como información institucional.
2. Confirmar con Asociación que el alcance de su asignación por categoría es deliberado. Para crear/publicar estructuras a nivel torneo deberá existir una asignación autorizada con ese alcance; no editarla como parte de esta migración ni inferirla del rol.
3. Obtener y comprobar un respaldo recuperable de base y Storage. Registrar el SHA-256 del recibo en un canal operativo protegido, nunca en Git. Mantener los circuitos cerrados a usuarios durante la ventana.
4. Comparar fingerprint fresco, versión, funciones, ACL/grants, políticas, asignaciones y SHA del archivo con el manifiesto. Cualquier diferencia requiere volver a revisión; no copiar el valor anterior de este informe.
5. En una conexión `psql` persistente de Staging autorizada, usar una sesión/archivo operador temporal fuera del repositorio. Sustituir marcadores sólo en ese entorno seguro y ejecutar juntos, sin reconectar:

   ```sql
   select set_config('apdb.approved_fingerprint','<FINGERPRINT_FRESCO_APROBADO>',false);
   select set_config('apdb.backup_receipt_sha256','<SHA256_RECIBO_RESPALDO_VERIFICADO>',false);
   ```

   Verificar que ambas salidas coincidan con el acta de la ventana y luego ejecutar exactamente el SQL versionado de la migración consolidada en esa misma sesión. No usar un editor que cambie de conexión entre el `set_config` y el SQL.

6. Exigir `APDB_CATALOG_POSTFLIGHT_PASS` y commit completo. Si falla una aserción, la transacción debe revertir; guardar error sin exponer tokens y detener el cambio. No reintentar a ciegas.
7. Con autorización funcional, verificar HTTPS, anon ve cero borradores y cero marcadores privados; torneo publicado sólo después de su autorización explícita; Association y Delegado prueban únicamente sus propios alcances; un usuario autenticado fuera de asignación ve cero filas; probar carga/corrección/playoffs según flags; Storage sólo entrega objetos con scope propio y deniega los ajenos. Registrar la aceptación por rol sin incluir PII en Git.
8. Mantener acceso cerrado hasta aprobar los circuitos y artefactos cliente/backend conjuntamente. No modificar `/liga/` ni datos manualmente para compensar un rechazo.

### Detenerse si

- La huella cambia o no se conoce un recibo de respaldo verificable.
- Hay una asignación que no coincide con organización/torneo/categoría/equipo, un Delegado sin equipo completo o un administrador de scope equipo/`can_view=false`.
- La Asociación espera publicar/crear categorías con una asignación sólo de categoría y el responsable no aprobó ampliar el alcance mediante el proceso de permisos institucional.
- Cambian RLS, grants, owners, firmas/definiciones RPC, objetos Storage, hay una migración parcial, el postflight falla o la autorización real de los tres roles no se completó.

## Rollback

Revertir el cliente EFG primero y mantener acceso cerrado. En una sesión revisada, confirmar que la huella actual coincide exactamente con `post_fingerprint`; solicitar revisión explícita del rollback y ejecutar `select set_config('apdb.allow_rollback','reviewed-closed-access',false);` seguido del `rollback.sql` en esa misma conexión. Si hay drift, no ejecutar el restaurador: comparar catálogos y hacer recuperación dirigida desde el respaldo. El rollback recupera políticas/funciones/grants capturados, pero conserva datos deportivos, partidos, eventos de auditoría, documentos y objetos, la columna/valores de publicación y el snapshot privado para recuperación. Nunca se deben borrar en cascada.

## Bloqueos humanos y autorización

Antes de autorizar la escritura, el administrador debe: (1) repetir el preflight de solo lectura inmediatamente antes; (2) confirmar el alcance esperado de Asociación, en particular publicación/creación de categoría; (3) generar y validar respaldo recuperable de DB + Storage; (4) aprobar la huella fresca y el hash del recibo; (5) reservar ventana con acceso cerrado y operador `psql` persistente; (6) aprobar los criterios de aceptación reales para Público, Delegados, Asociación y documentos. Sin las seis evidencias, la condición es **NO-GO**. Al satisfacerlas, puede autorizarse sólo la ejecución de esta migración exacta más su postflight; no autoriza producción, `/liga/`, otras migraciones ni despliegue de cliente.

No se actualizó el ZIP PR #41 ni el kit `operacion-pr41`; no se cambió `main`, `/liga/` ni Staging.

## Cierre de respaldo y ventana — 27/11/2026

### Inventario verificado

| Recurso | Cobertura comprobada | Recuperabilidad comprobada |
|---|---|---|
| Dump PostgreSQL Staging del 24/11 | Archivo local en `C:\Users\yanam\Documents\APDB-2027-Backup\apdb-2027-staging.dump`, 487.263 bytes. Su SHA-256 real coincide con el informe local del operador: `8074d05758b2ca40a625ffd1634f013b0f0db93bb3bc9ea5b1380a364296ac11`. `pg_restore 17.12 --list` lee un catálogo de 716 entradas: `public` 28, `auth` 27, `storage` 10, `realtime` 2, `supabase_migrations` 1 y `vault` 1 entradas `TABLE DATA`; lista las extensiones `pg_stat_statements`, `pgcrypto`, `supabase_vault` y `uuid-ossp`. | **No.** El log asociado prueba que `pg_restore --single-transaction` abortó al crear `supabase_vault` porque falta `supabase_vault.control`; la transacción dejó el destino anterior sin tablas. El dump y su catálogo son legibles, pero no se ha demostrado una restauración íntegra. Es una copia del 24/11, no un respaldo de ventana actual. |
| Auth dentro del dump | Están incluidas tablas/datos de `auth` en el catálogo, incluso el almacén de usuarios y sesiones. No se abrió ni imprimió ningún dato de Auth. | **Parcial/desconocida.** El dump usa `--no-owner --no-acl`; no recupera roles/ACL del clúster. No existe export separado comprobado de configuración de Auth, proveedor externo, parámetros de correo/JWT ni material de recuperación. La presencia de datos de `vault` en el catálogo no prueba que el destino pueda descifrarlos sin la configuración/llave gestionada correspondiente. |
| Storage dentro del dump | Incluye 10 entradas `TABLE DATA` del esquema `storage` (metadatos). Lectura remota agregada el 27/11: 1 bucket, 0 filas en `storage.objects`, 4 políticas de Storage y 3 filas en `auth.users`. Hay 2 registros `team_documents` con `storage_path` y 0 coincidencias en `storage.objects`; requieren reconciliación documental, no se deben declarar objetos recuperados. | **No integral.** El dump SQL no contiene bytes de los objetos en el almacenamiento externo. El estado observado sin objetos no permite inferir el estado en la fecha del dump ni autoriza a ignorar una exportación separada en el momento del respaldo. No hay export/manifest de bytes de Staging verificado. |
| ZIP `apdb-2027-respaldo-20261125.zip` | Archivo local de 27.027.046 bytes. El catálogo abrió y se pudieron leer íntegramente los streams de 100 archivos. Raíz `apdb-2027-prueba`, contiene `.htaccess` y recursos del piloto; SHA-256 `3340ecbe66a617d95c5d321e9270fa90dd2094e0f3b0041651c38cc62eeedd15`. | **Sólo archivos web.** No contiene `.dump`, `.sql`, export de Auth ni archivos de Storage. La lectura íntegra de entradas no es una restauración probada en un destino web descartable; no respalda Supabase Staging. No se extrajo encima de ningún sitio en este trabajo. |
| CI sintético de restore | El informe de restaurador conserva ejecución aprobada en CI contra un Supabase PG17 sintético con `supabase_vault`, Auth/Storage y una fila de prueba. | **Sólo sintético.** No es una restauración de este dump ni de datos Staging. |

No se encontraron en el directorio privado revisado un export separado de Auth, `storage-api-manifest.json`, ni un paquete de bytes de Storage. El script de exportación de Storage existente (`tools/supabase-storage-backup.cjs`) **rechaza endpoints hosted** y sólo permite localhost; no se usó para Staging. No se leyeron archivos de configuración privada ni credenciales.

### Permisos vigentes y operaciones

- **Asociación** conserva su asignación actual `can_view`, gestión/corrección/carga deportiva y documental, gestión de usuarios y revisión documental, acotada a un torneo y categoría, sin equipo específico. Las pruebas sintéticas E/F/G demuestran operaciones deportivas en ese alcance y rechazos al cruzar categoría/torneo/organización. Esta migración no inserta ni modifica permisos.
- Con esa asignación de categoría, puede administrar equipos de la categoría autorizada y corregir/cargar resultados dentro de sus alcances concedidos. No puede crear una categoría que aún no forma parte de su scope ni publicar/retirar un torneo completo: ambas operaciones exigen alcance torneo u organización. Cualquier ampliación necesita una aprobación administrativa separada, previa y explícita; no se infiere del rol ni de `can_manage_users`.
- `can_manage_users=true` habilita por contrato las RPC actuales de asignación/revocación de Delegados a nivel de organización; se comprobó su definición/ACL remota en lectura. El actor, Delegado destino y equipo deben ser de esa organización. Ese alcance administrativo es independiente del scope deportivo por categoría y debe constar en la aceptación real de Asociación.
- **Delegado** mantiene su asignación a torneo, categoría y equipo, con carga de resultados y documentos y sin gestión/corrección. La prueba sintética permite su propio equipo y niega otros. La aceptación real autenticada aún falta.

### Preflight inmediato y huellas

El archivo `supabase/candidates/staging-review/preflight-readonly.sql` abre `BEGIN TRANSACTION READ ONLY`, calcula fingerprint en la primera consulta, presenta definiciones/owners/grants/policies, conteos e irregularidades agregadas, y termina con `ROLLBACK`. Repetirlo desde una conexión TLS autorizada inmediatamente antes de la ventana y guardar la salida fuera de Git, en almacenamiento protegido. Su primer fingerprint corresponde a la misma instantánea de esa transacción. `fingerprint-query.sql` queda como cálculo independiente de solo lectura.

Preparación del entorno de operador (contraseña sólo en `PGPASSFILE` local protegido; nunca en el comando, repo o log):

```powershell
$Repo = 'C:\Users\yanam\apdb-front-e'
Set-Location $Repo
$env:PGHOST = 'db.wffvmthdmmjwspnozyrv.supabase.co'
$env:PGPORT = '5432'
$env:PGDATABASE = 'postgres'
$env:PGSSLMODE = 'require'
$env:PGUSER = '<usuario-operador-autorizado>'
$env:PGPASSFILE = '<archivo-pgpass-protegido-fuera-del-repo>'
psql -X -v ON_ERROR_STOP=1 --file supabase/candidates/staging-review/preflight-readonly.sql
```

El comando anterior es exclusivamente el preflight de lectura. Para la migración —sólo tras las seis autorizaciones— abrir una única sesión `psql` persistente, emitir `set_config` con fingerprint/recibo aprobados y cargar la migración exacta en esa conexión, sin reconectar. El `SET` de sesión no debe guardarse en `.ps1`, Git ni un log. Si el endpoint/rol no puede ejecutar el preflight completo, detenerse; no sustituirlo por una URL/pooler ni por un rol menos privilegiado sin nueva revisión.

Referencias de bytes conocidas para comparar, no para reutilizar como aprobación:

- Catálogo Staging consultado en lectura el 27/11: `7ea1c7bc42b06310edd4dc989917fb3db7b4f75f6d04555b2b85beb2e0d67dc9`. La lectura de huella repetida en este cierre coincidió con la anterior. Antes de migrar debe recalcularse y aprobarse la salida fresca; cualquier diferencia es **STOP**, aunque sea legítima.
- Migración exacta de esta rama: SHA-256 `e7c15d7dc966fc2096b6984ecfc13627f4826d4925a418f2a5cc39abbc924e0d`, comprobado contra `source-manifest.json`.
- Dump Staging de 24/11: SHA-256 `8074d05758b2ca40a625ffd1634f013b0f0db93bb3bc9ea5b1380a364296ac11`; acredita la identidad de esos bytes, no su restaurabilidad ni vigencia.
- No existe aún un recibo de respaldo integral verificado. **No introducir ningún hash inventado** en `migration-context-template.sql`. La migración comprueba sólo que el valor de recibo tenga 64 dígitos hexadecimales; no valida por sí sola contenido, custodia ni restauración.

El recibo previo a una eventual autorización debe ser externo al repositorio, revisado por el responsable y su hash SHA-256 debe calcularse sobre un manifiesto que incluya como mínimo: proyecto origen, hora y operador, versión de clientes/servidor, nombre/cobertura/bytes/SHA del dump, SHA del catálogo, destino y resultado del restore, reporte de comparación sanitizado, cobertura Auth/ACL/config, inventario/bytes/hashes de Storage (o conteo cero vuelto a comprobar), incidencias y aprobación. No debe contener contraseñas, tokens, usuarios, archivos médicos ni valores secretos. Hashes sin restore y sin inventario Auth/Storage no constituyen recibo suficiente.

### Restauración descartable: procedimiento listo y límite actual

La secuencia queda preparada para el dump ya existente, pero **no se puede ejecutar exitosamente aquí**: Windows sólo tiene PostgreSQL 17.12 independiente; falta `supabase_vault.control`, no se encontró Docker ni Supabase CLI, y ya hay un log auténtico del restore abortado en esa extensión. No saltar la extensión, no usar un stub ni restaurar parcialmente para declarar GO.

Cuando el administrador disponga de un runtime Supabase compatible PG17 local, separado, sin túnel/proxy remoto, con las extensiones incluidas en el catálogo y una DB descartable nueva y vacía, la secuencia exacta es:

```powershell
$Repo = 'C:\Users\yanam\apdb-front-e'
$Dump = 'C:\Users\yanam\Documents\APDB-2027-Backup\apdb-2027-staging.dump'
$Out = 'C:\APDB-Privado\restore-test-20261127' # nueva, fuera del repo y con acceso restringido
Set-Location $Repo
$env:Path = 'C:\Program Files\PostgreSQL\17\bin;' + $env:Path
# Crear apdb_restore_test vacía dentro del runtime local comprobado, nunca en un host remoto.
createdb --host=127.0.0.1 --port=<PUERTO_LOCAL> --username=postgres apdb_restore_test
pwsh -NoProfile -File tools/apdb-supabase-restore-local.ps1 `
  -Mode preflight -DumpPath $Dump -TargetDatabase apdb_restore_test `
  -TargetHost 127.0.0.1 -TargetPort <PUERTO_LOCAL> -TargetUser postgres `
  -OutputDirectory $Out
pwsh -NoProfile -File tools/apdb-supabase-restore-local.ps1 `
  -Mode restore -DumpPath $Dump -TargetDatabase apdb_restore_test `
  -TargetHost 127.0.0.1 -TargetPort <PUERTO_LOCAL> -TargetUser postgres `
  -OutputDirectory $Out
```

La contraseña se proporciona sólo mediante `PGPASSFILE` local protegido o prompt oculto; no como argumento. Preflight debe producir `APDB_SUPABASE_RESTORE_PREFLIGHT_OK`; restore actualmente sólo emite `APDB_SUPABASE_RESTORE_EXECUTED_VERIFICATION_PENDING`, no aprobación integral. Después se requieren conteos de datos comparables al snapshot fuente, revisión de errores/objetos, comparación de snapshots sanitizados (`tools/apdb-compare-snapshots.cjs` cubre catálogo/funciones/RLS/Auth/Storage, no filas ni bytes), comprobación de roles/ACL y validación de Auth gestionado, Storage, documentos y URLs. Un restore parcial, una sección faltante, diferencia no explicada o comparación de bytes fallida es **NO-GO**. No limpiar ni borrar el dump de origen al terminar.

### Requisitos definitivos antes de autorizar cambio

1. Proveer un entorno local descartable Supabase PG17 con `supabase_vault` y demás extensiones requeridas; restaurar el dump íntegro y resolver los fallos hasta tener comparación aprobada. No existe ese entorno en esta estación.
2. Obtener un **respaldo nuevo** para la ventana: dump DB y catálogo legible; validar Auth (datos, roles/ACL, configuración y recuperación de secretos) por separado; exportar bytes privados de Storage y probar hashes si el inventario fresco no es cero. El dump del 24/11 falla restore y es insuficiente.
3. Investigar los dos `team_documents.storage_path` sin objeto correspondiente y decidir la acción documental institucional sin borrar filas ni inventar archivos.
4. Asociación confirma por escrito las operaciones permitidas con su scope actual y el alcance organizacional de `can_manage_users`; cualquier permiso adicional se gestiona y aprueba por separado, nunca como parte de esta migración.
5. Completar aceptación real autorizada de Público, Delegado, Asociación, documentos/Auth/Storage; pruebas sintéticas no equivalen a sesiones institucionales.
6. Repetir `preflight-readonly.sql` en ventana, verificar la huella fresca, revisar SHA de migración y aprobar recibo integral. Mantener acceso cerrado; el responsable autoriza expresamente sólo esa migración y el postflight.

Hasta completar los seis puntos: **NO-GO operativo**, sin excepciones por el hash correcto o por CI sintético. No se creó, leyó ni alteró ningún secreto; no se modificó Staging, PR #41, el ZIP, el kit, permisos, `main`, producción ni `/liga/`.
