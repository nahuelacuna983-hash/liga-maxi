# APdB 2027 — plan de aceptación controlada en Staging (PR #44)

**Estado: PREPARADO, NO EJECUTADO.** Ningún paso de instalación, migración, `db reset`, escritura en Storage, publicación, merge o cambio de URL está autorizado por este documento.

## Identidad y alcance

- Commit candidato: se fija al aprobar el CI íntegro del PR #44; no utilizar un SHA anterior.
- Backend de prueba **único**: Supabase project `wffvmthdmmjwspnozyrv`, organización `apdb-staging-sintetica`. Validar identidad antes de cualquier intervención.
- Fuente: `index_online.html`, `app_online.js`, adaptador administrativo y las migraciones explícitamente aprobadas.
- Frontend: construir para una **subcarpeta/subdominio protegido**, nunca raíz pública ni URLs 2026.
- Producción `eshbydpsmypflfxpmhyk` y datos oficiales 2026: **fuera de alcance**.
- Trabajar únicamente con cuentas, planteles, archivos y partidos sintéticos. No migrar datos de otro sistema.

## Fase A — sin intervención de base (AUTORIZADA como lectura)

1. Confirmar que el PR #44 se encuentra draft y que CI en el SHA elegido es **todo verde**: `document guardrails`, `document RPC contract`, `packs C-D` y `cPanel offline`.
2. Ejecutar `docs/apdb-2027-staging-preinstall-readonly.sql` **solo en Staging confirmado**. Es SELECT: revisar cada resultado; `BLOCKED` invalida cualquier GO. Para funcionalidades aún no instaladas, `PENDING` debe coincidir exactamente con el conjunto de migraciones propuesto.
3. Registrar funciones existentes, sus `pg_get_functiondef`, grants y firmas; en particular `apdb_document_access_allowed`, `apdb_set_playoff_result`, `apdb_list_sports_admin`.
4. Revisar las migraciones **sin ejecutarlas**: `20261123000000_apdb_player_eligibility_events.sql` (tabla, trigger, RPC, índices) y `20261212000000_apdb_scoped_player_roster_rpc.sql` (RPC). No ejecutar el directorio completo indiscriminadamente: algunas migraciones históricas alteran controles ya instalados.
5. Revisar que `document_requirements` no se lea mediante permisos amplios; el sitio debe mostrar estado explícito si no existe la lectura autorizada. **No conceder SELECT general para evitar un error 403**.
6. Confirmar responsable de operación, ventana de cambio, URL de prueba, cuentas de asociación/delegados, lista de aceptación y forma de recuperación.

## Fase B — respaldo y restauración (requiere autorización operativa)

1. Capturar inventario previo: identificador del proyecto, SHA exacto de frontend, registro de migraciones, hashes de funciones/privilegios y totales por entidades **sin copiar datos sensibles a GitHub**.
2. Realizar respaldo consistente usando `tools/apdb-staging-backup-local.ps1 -OutputDirectory <carpeta-privada>`, con PostgreSQL 17 y credenciales de Staging suministradas de forma segura. El script fija el host de Staging y genera `.dump`, catálogo y manifiesto SHA-256. No pegar claves en chat ni confirmarlas en archivos del repositorio.
3. Guardar respaldo cifrado, fuera de GitHub, y exportar los **bytes de Storage por separado** si hay archivos sintéticos; un dump PostgreSQL contiene metadatos pero no equivale a respaldar objetos de Storage.
4. Ejecutar **solo** el preflight de `tools/apdb-supabase-restore-local.ps1` contra una **base local descartable vacía**, seguida de la restauración local de prueba si el entorno cumple las capacidades. El comando bloquea destinos alojados y bases no vacías.
5. Verificar el catálogo, integridad, conteos, hash, funciones y que la restauración está realmente utilizable. La existencia de un dump no equivale a restauración validada.
6. Si falla cualquier requisito de respaldo o restauración: **NO-GO**. No desplegar.

## Fase C — implementación limitada a Staging (NO AUTORIZADA)

**Requiere instrucción expresa separada del usuario**, luego de revisión de la fase B y evidencias de CI.

1. Comparar nuevamente migraciones y registro remoto, tomar snapshot inmediato y verificar que no hubo drift.
2. Ejecutar exclusivamente migraciones revisadas y autorizadas, una por vez, con registro de versión y resultado. No usar `supabase db reset` en el proyecto alojado.
3. Verificar que las RPC faltantes aparezcan, con EXECUTE **negado a anon** y **concedido a authenticated** solo donde corresponde; revisar security definer, search_path y restricciones por usuario/organización/torneo/categoría/equipo.
4. Casos negativos imprescindibles: anónimo denegado; delegado ajeno no ve planteles; delegado revocado pierde acceso; Asociación sin `can_review_documents` no ve planteles; Asociación con el grant correcto ve solo su alcance. Probar con JWT reales del piloto, nunca suplantaciones con `service_role`.
5. Verificar habilitaciones y su historial append-only, invalidación por cambios de plantel, Storage privado, auditoría y separación documental.
6. Generar paquete con `tools/build-apdb-staging.cjs` y una configuración `staging` privada. Validar hashes y ausencia del endpoint/clave fallback de producción.
7. Publicar **solo en ruta protegida autorizada**, comprobar acceso como visitante/asociación/delegado en escritorio y celular; resultados, tablas, Top 4/6/8, campeón, carga documental, logout y recuperación tras recarga.
8. Mantener el sitio y URL pública actual sin cambios hasta aceptación institucional. No trasladar datos 2026.

## Fase D — reversión y criterios de detención

- Ante acceso cruzado, revelación de documentos privados, ausencia de autorización, cambios inesperados de datos, error de integridad, migración parcial o regresión funcional: detener, bloquear el acceso al **piloto**, no seguir aplicando cambios y preservar logs.
- El rollback de frontend es retirar la ruta **nueva** o devolver el archivo versionado previo en esa ruta. **No** reemplazar ni tocar la URL oficial 2026.
- Reversión de base: **no prometer `DROP` automático**. Las migraciones de habilitación agregan trigger/tabla/eventos; deshacer puede destruir información. Definir un procedimiento técnico de reversión probado primero en **copia descartable** y respaldar cualquier evento generado después de la migración antes de restaurar.
- Solo restaurar una base alojada con una **segunda autorización expresa**, revisión de pérdida de datos y ventana institucional. Jamás restaurar sobre producción como respuesta automática.
- No declarar GO hasta tener: CI del commit verde, backup restaurado en local, permisos negativos verificados, almacenamiento privado, browser integral, evidencias de rollback y aceptación del responsable de Asociación.
- **Cierre 2026 separado**: comprobar datos oficiales, campeones por categoría y PDF de finalización. No inventar campeones ni editar resultados por inferencia.

## Checklist final de decisión

- [ ] CI SHA seleccionado: todo SUCCESS.
- [ ] Preflight catalogal Staging sin `BLOCKED` de prerrequisitos.
- [ ] Revisión de diferencias de RLS/documentos/requirements.
- [ ] Backup privado, SHA verificado y restauración descartable **exitosa**.
- [ ] Migraciones mínimas y rollback aprobados por responsable.
- [ ] Autorización explícita SOLO Staging (no incluye producción).
- [ ] Pruebas JWT reales y circuito completo de navegador.
- [ ] Aceptación institucional antes de la publicación definitiva.

**Intervenciones del usuario:** para autorizar modificaciones en Staging, para aprobar instalación/publicación y para aceptar entrega. Ninguna es necesaria en fases A de lectura y preparación.
