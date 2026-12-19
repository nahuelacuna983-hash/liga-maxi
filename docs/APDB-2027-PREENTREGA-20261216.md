# APdB 2027 — preentrega y controles de aceptación (16/12/2026)

**Destino:** Asociación / equipo técnico. **Clasificación:** informe de Staging, no acta de producción.  
**Proyecto:** Supabase Staging `wffvmthdmmjwspnozyrv` (PostgreSQL 17, bucket `documentos` privado).  
**Repositorio:** `nahuelacuna983-hash/liga-maxi`. **Frontend:** `/apdb-2027-staging/` protegido por HTTP Basic.

## Estado por circuito

| Circuito | Evidencia | Estado |
|---|---|---|
| Acceso institucional Delegado Norte | Capturas de sesión y rol del operador | Comprobado en navegador |
| Guardas vistas administrativas | PR #49 y navegador sin errores 403 de vistas admin | Comprobado |
| Carga y metadatos PDF sintético | RPC y Storage; objeto existente referenciado | Comprobado |
| Recuperación PDF privado | Confirmación visual del operador con `Ver` tras instalar frontend PR #50 | Comprobado |
| RLS positivo / negativo | Norte ve PDF propio, ruta Sur denegada, auditor e identidad desconocida denegados, revocación revertida | Comprobado mediante SQL con JWT sintético |
| Solicitud HTTP sin credenciales | CI #49941666656 prueba URL pública y ruta autenticada sin sesión (sin exponer contenido) | Comprobado |
| Solicitud HTTP **con otra sesión autenticada** | No existe prueba E2E de descarga autenticada con cuenta ajena | **Pendiente obligatorio** |
| Conciliación de Storage | 2 PDFs sintéticos: 1 referenciado, 1 sin referencia. No borrar por SQL | **Pendiente API Storage** |
| Aceptación deportiva y documental integral | Recorrido institucional completo incluyendo habilitación, fichajes, fixture, series, resultados, auditoría y PDF oficial | **Pendiente** |
| Backup + restauración Auth/Storage | Evidencia anterior parcial; no confundir backup de Postgres con recuperación de Auth/Storage | **Pendiente dictamen** |

## Identificación exacta: copia sintética sin referencia

Bucket: `documentos` (**privado**). Objeto sobrante:

```
apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/1797393014344-apdb-2027-prueba-sintetica.pdf
```

Objeto **vigente — no borrar**:

```
apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/1797393030571-apdb-2027-prueba-sintetica.pdf
```

Ambos PDFs pesan 26791 bytes. El primero tiene cero referencias en `team_documents` y el segundo tiene una. Antes del borrado consultar otra vez el conteo. Borrado **solo por la interfaz Supabase Storage o API `remove`**, nunca `DELETE FROM storage.objects`. Luego verificar 1 objeto restante y que el documento de Norte siga abriendo.

## Prueba HTTP cruzada mínima pendiente

Con una **cuenta de prueba ajena autenticada de verdad** y un JWT obtenido mediante el flujo normal de Auth (no fabricado por SQL), solicitar `storage/v1/object/authenticated/documentos/<ruta vigente>`. Resultado esperado: acceso denegado; mientras tanto Norte con su sesión accede con éxito. No usar un enlace firmado previamente por Norte: el bearer del enlace permite acceso incluso a terceros por su vigencia. Registrar códigos de respuesta, jamás tokens o datos de sesión.

## Reglas de seguridad y despliegue

- No tocar producción, datos 2026, cPanel fuera de Staging ni cambiar el bucket a público.
- No cargar datos personales ni documentos médicos en ensayos.
- No fusionar PR #50 ni dictaminar GO automático. Conservar respaldo de `app_online.js` ya desplegado.
- Para aprobación productiva exigir ventana, respaldo/restauración comprobada, prueba institucional real, control de permisos y plan de reversión.

## Trazabilidad

- Correctivo: [PR #50](https://github.com/nahuelacuna983-hash/liga-maxi/pull/50).
- CI integrado: [#49715367891](https://github.com/nahuelacuna983-hash/liga-maxi/actions/runs/49715367891).
- HTTP anónimo: [#49941666656](https://github.com/nahuelacuna983-hash/liga-maxi/actions/runs/49941666656).
- Bitácora: [#47](https://github.com/nahuelacuna983-hash/liga-maxi/issues/47).

**Dictamen de preentrega: NO-GO para producción; Staging documental positivo, con controles finales pendientes.**
