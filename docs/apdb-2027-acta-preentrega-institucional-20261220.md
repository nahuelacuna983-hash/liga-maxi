# APdB 2027 — Acta de preentrega institucional
Fecha de corte: 20/12/2026 (Argentina)

## Decisión: GO para preparar el piloto protegido; NO-GO para publicar

Esta acta NO es una autorizacion para fusionar PR, instalar, publicar, alterar
Staging/produccion, crear usuarios, ni abrir al publico documentos personales.
El objetivo es cerrar el candidato oficial y reservar la intervencion del
operador para decisiones imposibles de automatizar con acceso de solo lectura.

**Repositorio oficial:** `nahuelacuna983-hash/liga-maxi`.
**Candidato:** PR #46 (draft), que se basa en #45 y #44; no mergeado.
**Baseline de CI verificada:** commit
`a3e7f17b8c7a3c97f46d050cc88199c786f47d9c`,
run https://github.com/nahuelacuna983-hash/liga-maxi/actions/runs/50695509965,
3/3 exitosos. Cada commit posterior debe aprobar su propio run; no reutilizar
el dictamen CI de un commit anterior como si fuera el actual.

## Evidencia de recuperacion autentica — aprobada

- Dump real Staging: `apdb-staging-20261220-225512.dump`, SHA-256
  verificado contra el manifiesto privado, `pg_restore` real con salida 0
  en otra base PostgreSQL 17 local: **68 tablas** (30 public, 27 auth,
  10 storage, 1 supabase_migrations). No repetir respaldo ni restore.
- 2/2 archivos binarios reales del unico bucket privado recuperados
  desde API autenticada del proyecto **Staging**, con tamano y SHA-256
  verificados. Los originales estan exclusivamente en PC del operador.
- Segunda copia local de ambos documentos releida y comparada por SHA-256,
  `PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD: 2/2 verified`.
- CI: pruebas aisladas de JWT con varios roles y organizaciones,
  acceso restringido al Storage privado, firmado y lectura binaria de
  PDF **sintetico**, flujo de navegador oficial y ensayo local Windows
  que rechaza corrupcion de archivo.

**Importante:** restaurar archivos a una carpeta Windows no equivale a
importarlos a Supabase Storage aislado. El dump se genero con `--no-acl`
y `--no-owner`; los propietarios y permisos gestionados de Supabase no
estan certificados por esta recuperacion PostgreSQL.

## Verificacion alojada de seguridad — solo lectura

Sobre `APdB 2027 Staging` (`wffvmthdmmjwspnozyrv`), sin mutaciones:

- `public`: 30/30 tablas tienen RLS; `storage`: 10/10.
- `anon`: SELECT solo en 5 tablas publicas de catalogo
  (`organizaciones`, `torneos`, `categorias`, `equipos`,
  `fechas`), todas protegidas por RLS.
- `anon`: cero grants de INSERT/UPDATE/DELETE en tablas publicas.
- 8 tablas sensibles verificadas (`team_players`, `player_documents`,
  `team_documents`, `document_files`, `document_requirements`,
  `app_users`, `app_user_permissions`,
  `apdb_player_eligibility_events`) sin grants directos SELECT
  ni modificaciones para `anon` o `authenticated`. Acceso funcional
  mediante RPC acotadas.
- Bucket `documentos` privado, tamano maximo de objeto 10 MiB y
  restriccion de tipos MIME; existen 2 objetos en metadatos.
- API publishable key de Staging activa, disponible para preparar el
  paquete; no es necesario trasladar una clave `service_role` al
  navegador ni a GitHub.

Los asesores de seguridad de Supabase informan advertencias que NO deben
confundirse con explotaciones confirmadas:

1. Una funcion `SECURITY DEFINER` ejecutable anonimamente:
   `apdb_sports_read_allowed`, aparentemente prevista para consulta
   deportiva publica. Revisar su contrato antes de revocar permisos para
   no inutilizar las vistas publicas.
2. Funciones `SECURITY DEFINER` ejecutables para usuarios autenticados:
   el diseno usa RPC restringidas por autorizacion propia; las pruebas
   aisladas son favorables, pero falta verificarlas con JWT alojados.
3. Proteccion de contrasenas filtradas desactivada: verificar viabilidad
   de habilitarla antes del alta institucional, sin cambiar Auth sin
   autorizacion.

## Entrega web: preparada en codigo, NO instalada

- El generador oficial `tools/prepare-apdb-cpanel.cjs` genera un ZIP
  determinista, valida fuente limpia/SHA, hash de configuracion,
  `sb_publishable_` del proyecto Staging, y bloquea la insercion de
  credenciales privadas o referencias al proyecto de produccion.
- Ya existe un verificador de contenido, SHA256 y acceso autenticado,
  `tools/check-apdb-hosted-release.cjs`, y otro para comprobar
  rechazo anonimo de activos en el subdirectorio
  `/apdb-2027-prueba/` del host institucional.
- **No se ha acreditado una URL institucional protegida e instalada**.
  Ninguno de esos controles concede autorizacion de publicacion y el
  paquete de un commit anterior no puede reutilizarse como version final.
- PR #44, #45 y #46 siguen abiertos en borrador; no fusionar ni pasar
  a `main` sin aprobacion especifica.

## Barreras concretas para declarar GO institucional

1. Ensayar recuperacion de los 2 archivos reales en Storage separado,
   con control de acceso y relectura, sin subirlos a GitHub Actions.
   Si no hay infraestructura local segura, documentar limitacion y
   alternativa de contingencia en vez de inventar una certificacion.
2. Certificar equivalencia de roles/grants y permisos efectivos Auth,
   incluyendo JWT de delegado A, delegado B/otra organizacion y anonimo
   contra preview alojado protegido. No crear cuentas ni alterar
   Staging sin permiso.
3. Construir desde el SHA FINAL elegido y configuracion validada el
   ZIP institucional, instalarlo en subruta protegida con mecanismo de
   retorno, comprobar rechazo anonimo y hash de activos autenticados.
4. Obtener autorizacion expresa y separada de publicacion.

## Plan de intervencion minima

**Trabajo sin el operador:** cerrar CI del HEAD, revisar contratos, preparar
artefactos y pruebas locales/sinteticas, documentar hallazgos precisos,
mantener los respaldos existentes y preparar una sola solicitud de
autorizacion acotada.

**Unico bloque que requiere aprobacion posterior:** identidad de dos
cuentas de prueba autorizadas (sin compartir claves por chat), acceso
al hosting institucional y permiso especifico para instalar una vista
previa protegida o efectuar pruebas alojadas. No suponer que la
aprobacion para evaluar offline es aprobacion para desplegar.

**Prohibiciones:** produccion Supabase
`eshbydpsmypflfxpmhyk`, URLs publicas conocidas de 2026,
`main`, datos personales fuera de PC del operador, costos nuevos y
proyectos auxiliares. Esta acta nunca dispara un despliegue.

## Estado legible por maquina

`tools/apdb-delivery-readiness.cjs` acepta ahora el formato
`apdb-2027-prehandoff-evidence-v2` con las tres etapas actuales de CI
y nueve resultados reales diferenciados. Un CI verde da
`planning: GO` para preparar la evaluacion, no un GO de publicacion.
Los tres logros de recuperacion local constan acreditados; los seis
controles alojados/restantes se mantienen pendientes.
