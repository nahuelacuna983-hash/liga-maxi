# APdB 2027 — preflight combinado de PR #44 + PR #45 (12/12/2026)

**DICTAMEN: GO para pruebas descartables y preparación; NO-GO para migrar Staging, hacer merge o desplegar.**

## Alcance y custodia

Revisión de catálogo y configuración **solo lectura** sobre Supabase Staging `wffvmthdmmjwspnozyrv` (cuenta Yani), corroborado contra la lista de proyectos. El proyecto oficial de producción `eshbydpsmypflfxpmhyk` queda excluido. No se ejecutaron operaciones DDL/DML, no se subieron archivos, no se publicaron frontends ni se consultaron secretos.

## Evidencia del candidato

- PR #44: candidato integrado, borrador, sin merge.
- PR #45: rama `codex/apdb-pr44-scoped-requirements-20261212`, base del PR #44, commit `25fa8f0bc35e9a1b2090e86731bbe2488ad01ee1`.
- Cuatro workflows asociados al commit citado: `document guardrails`, `document RPC contract (isolated)`, `packs C-D` y `cPanel offline` → **SUCCESS**.
- Dentro de `document guardrails`, la integración aislada HTTP con JWT de `apdb_list_document_requirements_scoped` terminó SUCCESS en el job `eligibility-auth-http`. No implica aceptación con JWT en Staging.

## Lecturas efectivas de Staging

- Motor PG 17.12; 2 torneos, 2 categorías, 8 equipos, 0 jugadores, 1 requisito documental (scope team y activo), 0 documentos de jugadores y 0 objetos en Storage.
- Migraciones registradas hasta `20261208013114` (`apdb_secure_document_rpc`). No figuran las nuevas migraciones de elegibilidad ni de RPCs del candidato.
- Existen `team_players`, `apdb_document_access_allowed(uuid,uuid,uuid)`, `apdb_list_team_documents(uuid)`, `apdb_list_player_documents(uuid)`, `apdb_list_sports_admin(text,uuid)` y `apdb_set_playoff_result(uuid,integer,integer)`.
- **Faltan** `apdb_player_eligibility_events`, `apdb_list_team_players_for_documents(uuid)`, `apdb_list_document_requirements_scoped(uuid)`, `apdb_set_player_eligibility(uuid,text,text)` y `apdb_get_player_eligibility_history(uuid)`. Estas son dependencias de instalación, no fallas del CI descartable.
- Los 15 campos/tipos del contrato de `team_players` consultados en `information_schema.columns` son compatibles (**15/15**), sin discrepancias; esto no prueba por sí solo compatibilidad completa de permisos ni comportamiento.\n- Las seis tablas `app_users`, `app_user_permissions`, `document_requirements`, `team_players`, `team_documents` y `player_documents` tienen RLS activo y no conceden SELECT directo a `anon` ni `authenticated`.
- Las RPC actualmente disponibles citadas arriba rechazan EXECUTE a `anon` y permiten `authenticated`. **La autorización por fila depende de la implementación**, no del GRANT solamente.
- Inspección de `pg_get_functiondef` confirma que la implementación alojada de `apdb_document_access_allowed` permite a Asociación por coincidencia de organización, sin permiso explícito `can_review_documents`; las RPC candidatas del PR #44/#45 añaden un control explícito adicional. Se necesita ensayo JWT real en Staging antes de instalar o considerar equivalencia.
- Bucket `documentos` privado, tamaño máximo 10 MiB, MIME PDF/JPEG/PNG, cuatro políticas sobre `storage.objects` para `authenticated` y predicado de ruta. No se ha probado el acceso HTTP con usuarios reales en Staging.

## Compatibilidad y orden candidato (NO ejecutar todavía)

1. Congelar el SHA conjunto de #44 + #45 y verificar que no haya nuevas diferencias en la rama base.
2. Revisar y enumerar **exclusivamente** las migraciones candidatas:
   - `20261123000000_apdb_player_eligibility_events.sql` (eventos/trigger/RPC de habilitación).
   - `20261212000000_apdb_scoped_player_roster_rpc.sql` (planteles sin documentos).
   - `20261212000001_apdb_scoped_document_requirements_rpc.sql` (lectura de requisitos).
3. Ensayar esa secuencia sobre Supabase descartable, nunca ejecutar el directorio histórico completo a ciegas.
4. Verificar con JWT propios de la prueba: anon, delegado autorizado/ajeno/revocado, Asociación con y sin revisión, otras organizaciones, Storage privado.
5. Revisar consultas legacy directas de Drive/documentación: el PR #45 solo reemplaza `document_requirements` en su cargador, no resuelve automáticamente todos los 403 posibles.

## Respaldo/restauración y límites

El backup PG17 auténtico del operador de noviembre **no está disponible en este entorno** y no se certifica como actual al snapshot del 12/12. Las suites de restore PG17 sobre dump sintético validan la mecánica, pero **no restauraron** el dump real actual con ACL, Auth y Storage. El conteo 0 objetos significa que no hay bytes registrados ahora para exportar, pero se debe verificar otra vez antes de intervenir y conservar políticas/configuración de bucket.

**NO-GO** mientras no se capture backup privado fresco, se comprueben SHA/tamaño/fecha/inventario, se restaure en base descartable compatible y se verifiquen ACL/identidades, Auth, configuración y Storage. No colocar el dump en GitHub.

## Autorización separada necesaria

Ninguna conclusión de este preflight autoriza una escritura en Staging, producción, cPanel ni URL 2026. Solo después de respaldo auténtico restaurado, revisión de riesgos y aprobación expresa del usuario se podrá proponer migración controlada en Staging. El rollback de objetos y eventos debe ensayarse en copia descartable y no consiste en borrar tablas automáticamente.
