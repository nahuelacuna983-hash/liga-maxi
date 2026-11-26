# Frente E — cierre técnico local

Fecha de referencia: 25/11/2026. Rama `codex/apdb-front-e-audit`.
Base exacta: PR #41, `88d61741b52e8ac93c3f4c47342a9661bb4c2b86`.
Commit de correcciones y pruebas: `e5c1116b59d0547588b2e6a769412feef8b4bdb8`.

**Resultado: GO para revisión de esta rama; NO-GO para integración automática o aceptación multi-organizador sin validar el contrato de permisos del backend destino.** No se publicó, fusionó ni desplegó nada. La rama y sus commits permanecen únicamente en esta computadora. El trabajo local autorizado queda cerrado con evidencia reproducible; la aceptación institucional real sigue pendiente.

## Qué se demostró y dónde

Las vulnerabilidades se reprodujeron ejecutando las migraciones del candidato en PostgreSQL 17.12 real, instalado localmente, con una base efímera y datos enteramente sintéticos. La función `auth.uid()` y las tablas de Storage se simulan. Esto demuestra fallos del SQL versionado bajo esas condiciones; **no demuestra vulnerabilidades en Staging, producción, GoTrue, JWT o el servicio HTTP de Storage**. No se conectó a esos servicios ni se utilizaron credenciales reales.

| Hallazgo del candidato | Evidencia nueva | Corrección / situación |
|---|---|---|
| Asociación puede guardar resultado de otro organizador mediante `apdb_save_result` | Ataque exitoso antes del parche en PostgreSQL | Parche exige organización, alcance y permiso deportivo |
| Delegado puede guardar resultado de otro equipo de su categoría | Ataque exitoso antes del parche | Exige torneo, categoría y equipo asignado; deniega nombres ambiguos |
| Rol Asociación sin permiso deportivo obtiene actor administrador | Llamada al helper exitosa antes del parche | Exige `can_manage_tournaments` y alcance |
| Asociación corrige partido de otro torneo de su organización | Ataque exitoso antes del parche | Exige alcance y `can_correct_results` |
| Descubrimiento institucional elige torneo más reciente de otro organizador | Cliente original elige B; cliente corregido elige A con las mismas filas | Resuelve organización por slug y filtra las consultas; un torneo fijado de otro organizador se rechaza |
| Respuesta documental de sesión anterior vuelve a poblar memoria | Reproducción comparativa del lector real del candidato | Revisión de sesión, usuario, torneo y organización antes de aceptar respuestas |
| Simulaciones del planner comparten clave entre torneos | Colisión reproducida antes del cambio | Espacio de almacenamiento por proyecto, organización y torneo, versión 2 |
| Catálogo documental sin alcance de torneo en cliente | Inspección y prueba nueva del filtro | Conserva requisitos del torneo y plantillas de su organización, excluye otros torneos/organizadores en modo institucional |
| Lectura pública de un torneo borrador de otro organizador | SELECT real como `anon` devuelve fila sintética | No corregido: falta definir política institucional de publicación. No equivale a acceso documental privado |

Las restricciones documentales actuales sí rechazaron accesos ajenos con registros existentes. No se atribuyen al parche deportivo controles que ya estaban implementados en las migraciones del candidato.

## Pruebas ejecutadas

Evidencia JSON, capturas y sumas SHA256: [front-e-evidence](front-e-evidence/).

- PostgreSQL: los cuatro ataques deportivos del candidato se reprodujeron. Después del parche, **6 negativos y 3 positivos** pasaron. Otros **3 negativos** cubren marcador negativo, empate e identidad desactivada; una corrección autorizada adicional pasó.
- Documentos: **7 rechazos** de helper/ruta; delegado ve exactamente su documento y Asociación los dos de su categoría. Dos categorías ajenas devuelven cero documentos, con datos presentes.
- Storage SQL: delegado ve un objeto y Asociación dos; inserción ajena rechazada; UPDATE y DELETE sin autorización afectan cero filas. Vista documental privada y escritura directa de partidos denegadas.
- Cliente: **24 respuestas tardías** descartadas (ocho lectores por cambios de sesión, torneo y organización), dos lecturas vigentes por categoría correctas, conservación de plantillas organizacionales, rechazo de torneo ajeno y claves persistentes separadas por proyecto/torneo.
- Chromium: **4/4 casos**, dos nuevos y dos de regresión afectada; escritorio 1440×900 y móvil 390×844. Aplicación empaquetada real en subruta, JavaScript activo y transporte Supabase sintético. Tabla, fixture 65–59, navegación por roles, respuesta documental tardía, aislamiento de claves y persistencia tras recarga comprobados. Cero errores JavaScript y sin desborde horizontal de la página. Capturas inspeccionadas visualmente; la tabla móvil mantiene desplazamiento interno.
- Contratos afectados aprobados: `app-online-tournament-discovery-contract.cjs`, `apdb-2027-session-rpc-race-contract.cjs`, `app-auth-session-lifecycle.cjs`, `apdb-online-config-contract.cjs`. Sintaxis JavaScript y `git diff --check` correctos.

No se volvieron a ejecutar las siete suites CI completas. Los cuatro contratos y el navegador existente se repitieron porque cambió el código que cubren. Se actualizó únicamente su fixture de organización para acompañar la nueva consulta; no se relajaron sus aserciones.

Los tests de navegador interceptan el SDK CDN con un transporte sintético y bloquean el resto del tráfico externo. Las solicitudes del QR externo quedan bloqueadas y registradas. No hubo solicitudes de base de datos a producción. La compilación sintética verifica ausencia de URL e identificador históricos de producción. **Ese paquete temporal es material de prueba y no una entrega instalable.**

## Dependencias y aceptación pendiente

- Los nueve archivos se generan correctamente. El código referencia 23 escudos, todos presentes en el repositorio; **no están incluidos en esos nueve archivos**. La instalación existente debe conservar los 23 recursos según su kit. El navegador de esta prueba usa equipos sintéticos con iniciales: no certifica que los escudos estén servidos por el hosting.
- Persisten dependencias de jsDelivr (`supabase-js@2`, versión mayor mutable, sin SRI) y del proveedor externo de QR. Son dependencias preexistentes, no conexiones introducidas por esta rama. Fijar versión/integridad y reemplazar QR externo son mejoras independientes.
- El Service Worker versionado no implementa caché en su manejador fetch. Las pruebas bloquean Service Workers; no certifican ausencia de un worker antiguo registrado en el dominio real.
- El código fuente conserva el fallback histórico para la aplicación existente; el constructor institucional lo elimina. No se modificó esa aplicación ni su configuración. El descubrimiento institucional depende del slug configurado `apdb`; no se añadió un selector multi-organizador de producto.
- Los partidos identifican equipos por nombre. El parche deniega coincidencias ambiguas para Delegados; migrar a IDs de equipos es una mejora de modelo pendiente.
- Público: nueva evidencia real de renderizado local de categorías, tabla, fixture y móvil. Playoffs y campeones no recibieron una nueva aceptación con usuarios; se conserva la evidencia anterior, sin ampliarla artificialmente.
- Delegados y Asociación: controles SQL y navegación local comprobados. Login real, asignaciones efectivas, generación completa de fixtures, revisión documental y auditoría con cuentas autorizadas permanecen pendientes en Staging.
- Storage privado: RLS SQL comprobada, pero no carga/descarga HTTP, URLs firmadas, expiración, JWT ni revocación real de sesión. Los tests no equivalen a aceptación de usuarios autorizados.

## Compatibilidad y límites de integración

`supabase/patches/front-e-result-scope-review.sql` es un **parche de revisión**, transaccional y probado localmente. No está agregado a migraciones ni al diferencial de Staging y no se ejecuta automáticamente. Integrar solamente el JavaScript no corrige las RPC del servidor.

El parche exige permisos explícitos: Asociación necesita los flags y alcance correspondientes; Delegados necesitan equipo, categoría y torneo. Usuarios que antes operaban sólo por rol o categoría podrían quedar bloqueados. Antes de una integración posterior se requiere cotejar, con autorización, las definiciones reales y el modelo de asignaciones de Staging; preparar la migración y su reversión a partir de esas definiciones; y ejecutar aceptación autorizada. No se presupone que el SQL del repositorio sea idéntico al backend existente.

La clave nueva del planner no importa simulaciones antiguas de alcance ambiguo; éstas permanecen en almacenamiento local sin borrarse. Los filtros institucionales se activan mediante la configuración de Staging existente. No se modificaron formatos de los nueve archivos ni los procedimientos del kit.

PR #41 y su worktree permanecen sin cambios. El ZIP preparado mantiene SHA256 `169572d4110796b873719e099a15149173745ad97fbdf8c9ac6a9dc47acbf374`. No se escribió en `C:\APDB-Privado\operacion-pr41`, alojamiento, `/liga/`, `main`, Auth, Storage o bases remotas. Esta rama no reemplaza silenciosamente aquel candidato. La preparación de instalación sigue conservada; no se otorga una certificación de seguridad multi-organizador al candidato sin estas verificaciones posteriores.

## Inventario y reproducción local

Código: `app_online.js`; parche SQL de revisión; fixture ajustado en `tests/apdb-institutional-js-enabled.spec.cjs`. Nuevos tests: `tests/front-e/{client-audit.cjs,pg-audit.cjs,browser.spec.cjs,playwright.config.cjs}`. Documentación: este informe, evidencia JSON/PNG y SHA256SUMS. `.gitignore` excluye reportes regenerables de `audit-output/`.

Comandos para esta computadora, sin red ni credenciales reales (requieren Node, PostgreSQL 17 y dependencias/Chromium ya instalados):

```powershell
Set-Location C:\Users\yanam\apdb-front-e
$env:NODE_PATH='C:\Users\yanam\Documents\Codex\liga-maxi\node_modules'
$env:APDB_AUDIT_PGBIN='C:\Program Files\PostgreSQL\17\bin'
node tests/front-e/client-audit.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo cliente' }
node tests/front-e/pg-audit.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo PostgreSQL sintetico' }
node C:/Users/yanam/Documents/Codex/liga-maxi/node_modules/@playwright/test/cli.js test --config tests/front-e/playwright.config.cjs
if ($LASTEXITCODE -ne 0) { throw 'Fallo navegador' }
git diff --check
```

El runner PostgreSQL crea y elimina su propio cluster temporal en localhost y puerto libre; nunca usa una URL de base externa. Los resultados regenerados quedan en `audit-output/`; la evidencia revisada está versionada en documentación. Cualquier fallo de estos comandos detiene una aceptación posterior. No ejecutar el parche en un servicio remoto como parte de esta reproducción.
