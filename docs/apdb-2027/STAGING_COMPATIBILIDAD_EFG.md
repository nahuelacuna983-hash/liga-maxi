# APdB 2027 — Compatibilidad de EFG con Staging

Fecha: 27/11/2026. Propuesta local sobre `codex/apdb-front-g-integration`, fuente EFG `de2e4ccc097a4f718535d7e163cb990b784ce2d9`.

## Decisión

**GO condicionado para solicitar una ventana de migración revisada; NO-GO para ejecutarla ahora.** El preflight remoto actual satisface las guardas técnicas observadas, pero faltan respaldo verificable y aceptación de permisos/circuitos por la institución. La migración preparada no amplía asignaciones: conserva el alcance por categoría de la Asociación existente. Por ello esa cuenta no podrá crear categorías en el torneo ni publicar un torneo completo desde esa asignación limitada; esas operaciones requieren un permiso de alcance torneo u organización. No se debe ensanchar ese permiso por automatismo.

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
