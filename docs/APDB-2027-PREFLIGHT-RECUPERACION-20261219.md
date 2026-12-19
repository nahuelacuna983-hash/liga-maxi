# APdB 2027 — preflight de recuperación y conciliación de Storage (19/12/2026)

**Solo Staging.** Inspección PostgreSQL alojada read-only, no dump nuevo ni restore ejecutado. No confundir este inventario con un respaldo recuperable.

## Inventario alojado confirmado

| Elemento | Conteo / condición |
| --- | --- |
| Esquema público | 30 tablas |
| Usuarios Auth | 3 |
| Sesiones Auth | 10 al momento de la consulta (dato temporal) |
| Bucket de documentos | `documentos` **privado** |
| Objetos de Storage en ese bucket | **2** |
| Registros documentales con ruta | **3** |
| Rutas de registro que NO tienen objeto | **1** |
| Objetos sin referencia documental | **0** |

### Documentos que sí están completos

1. Documento institucional **Equipo Sintético Norte**: PDF `APDB-2027-PRUEBA-SINTETICA.pdf`, estado `pendiente`, registro vinculado al objeto existente.
2. Documento individual **Jugador Sintético Prueba 01.**: mismo PDF sintético, estado `pendiente`, registro vinculado al segundo objeto existente.

### Registro inconciliado, no borrar automáticamente

- **Equipo Sintético Sur**, `status=pendiente`.
- `file_name=foreign.txt` y `storage_path=synthetic-permissions/ajeno/foreign.txt`.
- **No existe objeto correspondiente** en bucket `documentos`.
- Parece un artefacto de pruebas de alcance/seguridad; **no se comprobó procedencia**. Exige decisión explícita de saneamiento con respaldo previo, para no eliminar evidencia de una prueba.
- No hay indicio de que los dos documentos de Norte estén afectados.

## Aceptación de respaldo / restauración pendiente

Un dump de PostgreSQL puede respaldar metadatos SQL, usuarios Auth y referencias, según los permisos y alcance del dump. **No equivale a copiar los bytes de Storage**. Para dictaminar GO deberán probarse, en un entorno descartable, al menos:

1. Dump auténtico reciente con catálogo, tamaño, checksum SHA-256 y alcance identificado (incluyendo `public`, `auth`, `storage` en lo que el rol permita).
2. Restauración comprobada: tablas, funciones, triggers, roles/políticas (según alcance), recuentos y pruebas funcionales de autenticación.
3. Exportación independiente y restauración de los **dos PDF sintéticos** del bucket privado, conservando rutas, permisos y prueba de apertura por usuario correcto, y denegación a cuenta ajena.
4. Conciliación `storage.objects` ↔ `team_documents`/`player_documents`; registrar y tratar el registro ficticio de Equipo Sur, sin borrado silencioso.
5. Rollback de una eventual publicación, manteniendo URL pública existente y cPanel intacto hasta autorización.

**Estado:** respaldo/restauración integral **NO VERIFICADOS** en este bloque; sigue NO-GO para publicación. Las pruebas deportivas transaccionales están documentadas por separado en `docs/APDB-2027-ACEPTACION-DEPORTIVA-STAGING-20261219.md`.
