# APdB 2027 — aceptación deportiva alojada (19/12/2026)

**Alcance:** Supabase **Staging** `wffvmthdmmjwspnozyrv`, datos sintéticos, consultas y escrituras únicamente dentro de transacciones `BEGIN … ROLLBACK`. No se tocaron producción, temporadas 2026, `main` ni cPanel.

## Resultado ejecutado, no estimado

| Prueba SQL alojada | Evidencia | Resultado |
| --- | --- | --- |
| Empate 60–60 en partido de fase regular pendiente | `apdb_save_result` devolvió `APDB_INVALID_SPORT_RESULT` | PASS: empate rechazado |
| Resultado de fase regular 65–59 | `apdb_save_result`, lectura dentro de transacción | PASS: guardado reversible |
| Corrección de final 72–66 a 71–65 | `apdb_set_playoff_result` y exactamente 1 evento `apdb_playoff_result_events` | PASS: corrección auditada |
| Delegado intenta corregir una final | JWT sintético de `delegado`, excepción `42501` | PASS: denegado |
| Sin identidad Auth intenta corregir una final | JWT vacío, excepción `42501` | PASS: denegado |
| Reversión y conservación de marcadores | `ROLLBACK` + lecturas de base | PASS: partido regular pendiente, final sigue 72–66, cero eventos nuevos |

**IDs usados en Staging:** partido regular `a7000000-0000-4000-8000-000000000102`; final `b8a4f054-b6d2-4ee4-a49c-dbad2931a29a`. Son identificadores de datos ficticios. Nunca ejecutar los cambios de ejemplo fuera de una transacción que termina en ROLLBACK.

## Inventario deportivo confirmado

- Torneos de 2027: **2**, ambos en estado `borrador` y `public_visible=false`.
- Categorías: **Femenino Staging** (playoffs, clasificados=4, final y semifinal a 1 partido) y **QA Cuatro Equipos** (sin playoffs).
- Equipos totales: **8**.
- `partidos`: **7** (2 ya jugados, 5 pendientes), todos asociados a Femenino Staging; revisar que el séptimo partido corresponde a prueba previa y no duplicación publicada.
- `playoff_matches`: **3**, dos semifinales y una final sintética, todos con resultado.
- La evidencia específica **Top 6 / Top 8 / Bo3** sigue siendo la de CI aislado de PR #44/#46. **No se ensayó Top 6/8 ni Bo3 sobre Staging alojado en este bloque**, y no se debe declarar aceptado aquí.
- El documento individual y el de equipo siguen pendientes; esta sesión también comprobó que habilitar deportivamente sin ambos documentos aprobados es imposible, mediante transacciones reversibles.

## Implicancias para el dictamen institucional

**Aprobado en Staging alojado:** resultado regular sin empate, corrección de final con auditoría, rechazo de identidad no autorizada y conservación del estado tras rollback.

**Pendiente para GO de entrega:** validación de fixture/top4/6/8 y Bo3 en navegador contra versión de evaluación; listados de arbitraje y PDF oficial; pruebas de recarga; respaldo auténtico reciente y restauración completa con Auth, políticas y **bytes** de Storage; operación asistida por Asociación; checklist de publicación y reversión.

El dump PostgreSQL por sí solo **no demuestra recuperación de los archivos de Storage**. No se generó ni restauró un respaldo en esta sesión. No fusionar PR ni habilitar producción automáticamente.
