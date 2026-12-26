> **Actualizacion de preentrega 20/12/2026:** para la decision consolidada,
> usar `docs/apdb-2027-acta-preentrega-institucional-20261220.md` y el
> validador `tools/apdb-delivery-readiness.cjs` (formato v2). El CI
> [50695509965](https://github.com/nahuelacuna983-hash/liga-maxi/actions/runs/50695509965)
> aprobo las tres etapas sobre `a3e7f17b8c7a3c97f46d050cc88199c786f47d9c`.
> Toda frase historica de este documento sobre "pendiente de CI"
> se refiere a ejecuciones anteriores, no invalida aquel run.
> Verificar siempre el CI del SHA **actual** antes de entregar.
> Los dos archivos privados autenticos YA fueron descargados,
> restaurados y releidos en copias binarias locales; **no** se probo
> su importacion a un servicio Supabase Storage independiente.

## Estado consolidado tras la recuperacion real y prueba de lectura aislada (20/12/2026)

**Evidencia autentica entregada por operador:** nuevo dump de Staging
`apdb-staging-20261220-225512.dump`, SHA256 coincidente con manifest;
restauracion atomica de 68 tablas en una segunda base descartable local
`apdb_2027_current_restore_test` (exit 0) con jugadores=1,
usuarios Auth=3, metadatos Storage=2 y nueva tabla de elegibilidad presente.
Se descargaron con autenticacion los **2 archivos privados reales** y
se verifico su SHA256, tamano, y una segunda copia binaria en carpeta local
protegida (`PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD: 2/2 verified`).
Los archivos privados y su manifest permanecen **SOLO EN LA PC DEL OPERADOR**.

**Verificacion de seguridad alojada READ-ONLY:** 30/30 tablas public y 10/10
tablas storage tienen RLS activado; el rol anon dispone de SELECT en
cinco tablas de catalogo publico (organizaciones, torneos, categorias,
equipos, fechas) y no tiene concesiones de INSERT/UPDATE/DELETE
sobre tablas public. Policias privadas de storage.objects requieren
`authenticated` y validacion por equipo. Estas son comprobaciones
estaticas, no pruebas de sesiones JWT reales.

**Pruebas aisladas ya existentes:** usuarios sinteticos de distintas
organizaciones y equipos, RPC de documentos, acceso anonimo,
revocacion de permisos, URLs firmadas y circuitos de habilitacion.
Refuerzo del 20/12: el test `apdb-2027-private-storage-isolated.cjs`
comprueba ademas que las URL firmadas permiten **leer los bytes
originales** de un PDF sintético en Supabase local. No utiliza
los documentos privados del operador. La ejecucion CI de ese nuevo
cambio requiere resultado SUCCESS, aun no acreditado en el presente bloque.

**NO-GO pendientes que requieren prueba separada:**
1. Importar los dos archivos privados reales a un **servicio Storage aislado**
   bajo una organizacion de acceso controlado y verificar la relectura
   de cada objeto segun hash del manifest local, sin enviarlos a un
   runner de GitHub ni modificar Staging. Requiere infraestructura local
   compatible (Docker/Supabase) o un entorno descartable expresamente
   autorizado con manejo seguro de documentos.
2. Reproducir permisos/roles gestionados y grants Auth/ACL del servicio
   Supabase: el dump `--no-owner --no-acl` y los roles placeholders
   locales NO equivalen a restauracion de seguridad completa.
3. Ejecutar verificaciones negativas de usuario delegado,
   usuario de otra organizacion y anonimo contra un preview
   protegido con identidades autorizadas, sin acceder a PII real
   ni modificar produccion.

El resultado de estos puntos, junto con aprobacion de publicacion,
constituye el bloqueo final. **No generar aplicaciones paralelas, no
reiniciar respaldos ya acreditados y no tocar las URL oficiales
existentes hasta el GO firmado.**

# APdB 2027 — recuperación verificable antes de publicación

**Estado:** NO-GO hasta completar esta aceptación. **Alcance:** únicamente el
proyecto Staging `wffvmthdmmjwspnozyrv` y una restauración **descartable local**.
No ejecutar migraciones, despliegues o reparaciones de permisos sobre el servicio
alojado como parte de este procedimiento.

## Evidencia de origen y límites del respaldo disponible

El script `tools/apdb-staging-backup-local.ps1` usa `pg_dump` 17, formato
custom, esquemas `public`, `auth`, `storage` y `supabase_migrations`,
**con `--no-owner --no-acl`**. Por diseño, su archivo no puede certificar
restitución de propietarios ni ACL. Los registros `storage.objects` son
**metadatos**: sus archivos privados necesitan un respaldo separado del
contenido binario; jamás subirlos a GitHub ni compartir URLs firmadas.

La inspección de Staging del 20/12/2026 observó (solo recuentos):
3 usuarios Auth, 1 jugador, 1 evento de habilitación, 2 requisitos
documentales, 1 bucket privado y 2 objetos Storage. Son datos **de ese
momento**, no un valor fijo para todos los respaldos, ni prueba de integridad.

## Avance probado el 20/12/2026

Un restore autentico del dump del 12/12 en la copia **local descartable**
finalizo con `RESTORE_EXIT_CODE: 0`; luego se verificaron 29 tablas public,
27 auth, 10 storage y 1 supabase_migrations: **67 tablas**. Las tres
tablas clave anteriores al 12/12 estan presentes. `public.apdb_player_eligibility_events`
no corresponde al dump antiguo y su ausencia NO invalida ese restore.
Los roles locales fueron creados como placeholders NOLOGIN y no son prueba
de seguridad operativa. Quedan sin probar los bytes privados y permisos.

Una consulta read-only a Staging confirma posteriormente 30 tablas public,
27 auth, 10 storage, 3 usuarios Auth, 1 jugador, 1 evento eligibility,
2 metadatos de objetos privados y 22 registros de migraciones.
Por tanto **el dump del 12/12 esta desactualizado**, aunque se haya restaurado.

## Paso siguiente: crear y verificar un respaldo actualizado (solo Staging)

Desde la raiz del repositorio con el codigo del PR #46 actualizado,
ejecutar en Windows PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\run-apdb-staging-fresh-backup.ps1
```

Este script requiere la clave de la **base de Staging autorizada**, no la
local; la solicita ocultandola. Ejecuta solo `pg_dump` sobre el host fijo
`db.wffvmthdmmjwspnozyrv.supabase.co`, conserva los archivos anteriores,
prepara manifiesto y catalogo, y verifica SHA256/bytes/esquemas en un nuevo
JSON local. NO captura los **bytes de los archivos privados** de Storage;
no subir el dump, manifest ni logs con datos a GitHub ni a este chat.
El resultado sigue **NO-GO operativo** hasta la restauracion aislada del
nuevo dump, equivalencia de roles/ACL y recuperacion real de Storage.

## Una sola sesion autorizada para el respaldo actualizado (opcion preferida)

Cuando los siete scripts de `tools/` estan disponibles juntos desde el
HEAD del PR #46, una unica invocacion concentra los cuatro pasos anteriores:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\run-apdb-current-recovery-evaluation.ps1 -ConfirmLocalDisposableWrite
```

Se solicitan credenciales de **Staging** y de **PostgreSQL local**, por separado;
nunca compartirlas ni guardarlas en el informe. Esta orden hace un nuevo
`pg_dump` de Staging en modo lectura, lo verifica, crea solo
`apdb_2027_current_restore_test` en 127.0.0.1:5433, intenta restore atomico,
y comprueba recuentos y RLS de la copia. NO borra ni sobreescribe la base
historica; si el destino nuevo ya existe, **se detiene en vez de borrarlo**.
NO usa la base de produccion ni despliega la aplicacion.

Importante: esta ejecucion aun **NO certifica** autorizacion JWT/Auth,
permisos efectivos ni recuperación de **bytes privados de Storage**.
Una salida `SQL_RESTORE_PRECHECK_COMPLETE: yes` significa solo que
el dump actualizado se restauro y verifico a nivel de catalogo/datos
agregados. La publicacion requiere aprobacion independiente.

## Restaurar el respaldo actualizado en OTRA base local (sin pisar la de 12/12)

Solo despues de generar un respaldo actualizado valido y confirmado, crear
una segunda base descartable en **127.0.0.1:5433**:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\create-apdb-current-local-db.ps1
```

Este paso CREA UNICAMENTE la base `apdb_2027_current_restore_test`,
si el cluster local contiene solo `postgres` y la copia historica
`apdb_2027_restore_test`, y el segundo nombre no existe. **No tocar ni borrar
la copia de 12/12**. La base nueva queda creada incluso si una
restauracion posterior falla; si falla, revisar el log, NO borrar ni
recrear automaticamente.

Ejecutar `restore-apdb-local-atomic.ps1` con
`-TargetDatabase apdb_2027_current_restore_test` y
`-ArchiveBaseName apdb-staging-AAAAMMDD-HHMMSS` del nuevo respaldo
(aplicar exclusivamente el nombre verificado, sin extension).
Mantener `-EnableLocalRoleBootstrap` DESACTIVADO salvo decision
explicita y justificada; los roles locales ya fueron preparados
para la copia historica. El restore es atomico y requiere que la
segunda base este vacia. Si el dump tiene dependencias nuevas
de Supabase, registrar el primer error; no ignorarlo ni saltar
arbitrariamente entradas del catalogo.

Finalmente ejecutar `diagnose-apdb-local-restore.ps1` con
`-Database apdb_2027_current_restore_test` y un `-ReportPath`
nuevo. El informe separa `current_core_catalog_precheck_passed`,
recuentos de filas y metadatos RLS. Aun pasando el diagnostico,
**Auth real, ACL y los bytes Storage siguen NO-GO** hasta recuperacion
y pruebas independientes en entorno aislado.

## Etapa A — comprobar el archivo sin tocar ninguna base

En Windows PowerShell (PostgreSQL 17 `pg_restore` disponible en PATH),
desde la raíz del repositorio, usando las rutas **reales del operador**
y sin revelar credenciales:

```powershell
.\tools\verify-apdb-staging-backup-offline.ps1 `
  -DumpPath 'C:\Users\<usuario>\Documents\APDB-2027-Backup\apdb-staging-20261212-200352.dump' `
  -ManifestPath 'C:\Users\<usuario>\Documents\APDB-2027-Backup\apdb-staging-20261212-200352.manifest.txt' `
  -ReportPath 'C:\Users\<usuario>\Documents\APDB-2027-Backup\precheck-20261212.json'
```

El verificador NO se conecta a Postgres, no modifica respaldos, no sobrescribe
el informe, comprueba SHA-256, bytes, identidad declarada y entradas de datos
del catálogo. `archive_integrity_precheck_passed=true` **solo** significa
que este precheck del archivo fue superado. Su verdict sigue siendo
`NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED` hasta las pruebas posteriores.
Si faltan hash/bytes/esquemas, sale con error; **no** interpretar una salida
parcial o un `pg_restore --list` exitoso como restauración probada.

## Etapa B — restauración real aislada (pendiente)

1. Confirmar la instancia local descartable, `127.0.0.1:5433` y una base
   creada exclusivamente para prueba. **Comprobar destino antes de ejecutar**
   comandos destructivos; nunca usar hostname remoto ni producción.
2. Restaurar en una instancia local preparada con extensiones y roles
   compatibles con Supabase. Guardar el log completo, exit status y conteo
   de errores del restore. Un restore con errores de permisos, objetos
   omitidos o tablas vacías es NO-GO; no maquillar errores con `--exit-on-error`
   desactivado ni eliminar objetos solo para lograr un resultado limpio.
3. Comparar objetos y recuentos coherentes con el **momento de captura**
   del respaldo: `public`, `auth`, `storage`, migraciones, triggers
   y funciones. El conteo cero de tablas visto en una restauración local
   previa constituye un **fallo no resuelto**, no evidencia de backup vacío.
4. Ejecutar las consultas de solo lectura
   `tests/security/apdb_restored_managed_acl_readonly.sql` **solo sobre
   esa instancia local**. Verificar roles gestionados, owners, permisos
   efectivos, RLS y funciones. No trasladar privilegios de Staging a ciegas.
5. Recuperar en un Storage **aislado** los bytes privados por una exportación
   autorizada; cotejar inventario y hash del contenido, probar lectura con
   identidad habilitada y rechazo con identidad ajena.
6. Repetir lectura tras reinicio del entorno descartable y documentar
   resultado; ensayar un rollback **real** sobre la copia local. El rollback
   transaccional sintético del CI no equivale a restauración operativa.

## Bloque único disponible (recomendado)

Para evitar ejecutar dos diagnósticos separados, desde PowerShell situado en el
repositorio actualizado a la rama candidata del PR #46, usar **una sola orden**:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\run-apdb-recovery-one-block.ps1
```

El comando selecciona el dump más reciente que tenga manifiesto del mismo
nombre en `Documents\APDB-2027-Backup`, no pide claves ni accede a servicios
remotos y genera **tres archivos JSON** allí: precheck de archivo, diagnóstico
de la base local `127.0.0.1:5433/apdb_2027_restore_test` y resumen
consolidado. Si no existe la base o no se cumplen los controles, registra
NO-GO. Si ambas comprobaciones pasan, **sigue NO-GO para recuperación
operativa** hasta completar permisos Auth/ACL, bytes privados de Storage y
pruebas de acceso reales. No ejecuta `pg_restore`, no elimina objetos ni
intenta corregir automáticamente la base local.

Esta orden **requiere que la copia local del repositorio tenga el script**
`tools/run-apdb-recovery-one-block.ps1`. Si no está, actualizar el
repositorio a la rama candidata de manera controlada; no ejecutar scripts
descargados de enlaces desconocidos. El diagnóstico no certifica la
restauración completa por sí solo.

## Diagnóstico de la restauración local existente (sin modificarla)

Si ya existe la base descartable `apdb_2027_restore_test` en PostgreSQL
17 puerto **5433**, NO volver a restaurar a ciegas. Ejecutar desde la raíz
del repositorio, en PowerShell, un solo comando:

```powershell
.\tools\diagnose-apdb-local-restore.ps1 -ReportPath "$env:USERPROFILE\Documents\APDB-2027-Backup\diagnostico-local.json"
```

**El informe no se sobrescribe**: cambiar el nombre del reporte si ya existe.
Este comando solo consulta catálogos del servidor local, no necesita acceso a
Staging ni descarga datos personales. Devuelve código 2 si faltan esquemas u
objetos clave y mantiene dictamen `NO_GO_RESTORE_AND_MANAGED_SECURITY_NOT_CERTIFIED`
aun cuando todos estén presentes. Si no se puede conectar, no se genera
una certificación. Nunca usar este script contra un servidor alojado.

La comparación con el dump capturado (etapa A), el log real del restore,
los roles/ACL y los bytes privados continúa siendo obligatoria.

## Verificacion de bytes privados de Storage (pendiente de ejecucion autorizada)

El dump actualizado del 20/12 fue restaurado correctamente en la segunda base
local descartable; `storage.objects` contiene **dos filas**. Esto NO
significa que sus archivos binarios hayan sido recuperados. La documentacion
oficial de Supabase distingue metadatos PostgreSQL y bytes reales de Storage,
que se descargan desde la API autenticada de buckets privados.

Script preparado en `tools/export-apdb-staging-private-storage.ps1`,
solo para Staging `wffvmthdmmjwspnozyrv`, lectura GET unicamente. Requisitos:

- Base local `127.0.0.1:5433/apdb_2027_current_restore_test`
  restaurada con el snapshot del 20/12 y su clave local de PostgreSQL 17.
- **Clave legacy `service_role` exclusivamente de STAGING**, obtenida por
  quien administra ese proyecto desde Dashboard / Project Settings / API Keys.
  No usar una clave de Produccion, ni publicarla en chat, GitHub, logs o
  variables persistentes; el script la solicita oculta y la usa solo en memoria.
  Si Staging solo dispone de nuevas `sb_secret_...`, no usar este script
  sin adaptar de forma segura la autenticacion. No rotar ni crear claves para
  intentar superar un error.
- Ejecutar desde Windows PowerShell:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\export-apdb-staging-private-storage.ps1`.

El script exige **exactamente dos objetos privados** en el inventario de la
restauracion local; construye URLs solo con host Staging fijo; usa el endpoint
Supabase Storage `/storage/v1/object/authenticated` con Bearer; y descarga
a una carpeta local nueva de acceso restringido al usuario Windows.
Nombra los ficheros `object-0001.bin`, `object-0002.bin` para evitar
exponer rutas privadas en consola, conserva una correspondencia completa
y los SHA256 en `PRIVATE-storage-manifest.json` local y compara tamanos
de metadatos cuando consten. **Todo el directorio es sensible**: protegerlo
con cifrado/BitLocker; no subir ningun archivo, manifest ni token a GitHub
o al chat. Un fallo deja NO-GO y no se deben publicar documentos.

**Limites**: hash calculado tras descarga no prueba igualdad contra un
hash de origen independiente; no se ha verificado restauracion real de
bytes sobre un Storage separado, ni autorizado acceso por JWT positivo y
negativo. Los roles locales NOLOGIN no equivalen a Supabase Auth.
No declarar GO ni desplegar hasta comprobar permisos efectivos y probar
relectura en un entorno aislado con los archivos.

### Auditoria estatica read-only de Staging (20/12/2026)

- `public`: **30/30** tablas con RLS activo; `storage`: **10/10**;
  `auth`: **16/27** (servicios internos gestionados; no equiparar a
  tablas API publicas).
- `storage.buckets`: **1 privado**, 0 publicos; `storage.objects`:
  **2 metadatos**.
- `storage.objects` tiene politicas separadas `SELECT/INSERT/UPDATE/DELETE`
  solo para `authenticated`, con comprobaciones
  `apdb_storage_team_path_allowed` para lectura/escritura.
- 35 funciones `apdb_*` en `public`, todas SECURITY DEFINER;
  solo `apdb_sports_read_allowed` es ejecutable por `anon`.
  Estos hallazgos son evidencia estructural, NO pruebas JWT del usuario
  real o aislamiento entre equipos/organizaciones.

## Ensayo de restauracion local de los archivos privados (protegido)

El operador confirmo el 20/12/2026 la descarga real de 2/2 archivos del
bucket privado de Staging, con inventario SQL/JSON coincidente, tamanos y
SHA256 locales; registro de evidencia en
`apdb-private-storage-20261220-232357-1095886` bajo su propio Windows.
Los nombres internos de Storage y el manifiesto NUNCA deben compartirse.

Nuevo control `tools/verify-apdb-private-storage-recovery.ps1`: no necesita
claves ni PostgreSQL; verifica el manifiesto de la copia protegida,
comprueba tamano y SHA256 de cada uno de los dos archivos; luego los
restaura como copias binarias en una **nueva carpeta local** con ACL
restringida al mismo usuario Windows, vuelve a abrir los bytes y compara
SHA256 otra vez. Produce un informe local sin rutas privadas ni datos
de los documentos; no borra ni cambia los archivos originales.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\verify-apdb-private-storage-recovery.ps1
```

`PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD: 2/2 verified` solo acredita
la restauracion/relectura binaria **local**, no la importacion a un
servidor Storage aislado. El GO operativo sigue bloqueado hasta ensayar
lectura en Supabase Storage independiente con permisos Auth y ACL reales;
el backend local de PostgreSQL, sin Supabase Storage ni Docker, no equivale
a esa prueba. Nunca cargar originales privados al runner CI publico.

## Etapa C — autorización de aceptación

El GO requiere **todas** estas evidencias: integridad de archivo;
restore local íntegro y sin errores no explicados; Auth funcional;
roles/owners/ACL compatibles; Storage privado recuperado con bytes;
pruebas negativas por equipo/rol y sesión; logs y rollback examinados;
pruebas de la URL protegida y aprobación separada de publicación.

Si cualquier evidencia falta, registrar NO-GO y continuar trabajo en rama
candidata. Nunca modificar `main`, producción, temporada 2026 ni la URL
pública existente para resolver este bloqueo.
