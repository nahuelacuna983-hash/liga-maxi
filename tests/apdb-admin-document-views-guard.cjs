// Contract: administrative views are never fetched by delegated or anonymous Staging sessions.
// Run: node tests/apdb-admin-document-views-guard.cjs
const assert = require("node:assert/strict");
const fs = require("node:fs");
const src = fs.readFileSync(require("node:path").join(__dirname, "../app_online.js"), "utf8");
assert.match(src, /function puedeConsultarVistasDocumentalesAdmin\(\)/);
assert.match(src, /window\.APDB_STAGING !== true/);
assert.match(src, /estado\.authUser && \(estado\.permisosAuth \|\| \[\]\)\.some/);
assert.match(src, /permiso\.role === "asociacion" \|\| permiso\.role === "admin_general"/);
for (const [name, view] of [
  ["cargarDocumentosDriveCategoria", "v_drive_player_documents_admin"],
  ["cargarAuditoriaDocumentalCategoria", "v_document_audit_results_admin"]
]) {
  const start = src.indexOf("async function " + name + "(");
  assert.ok(start >= 0, name + " must exist");
  const end = src.indexOf("\nasync function ", start + 1);
  const body = src.slice(start, end > start ? end : undefined);
  const guard = body.indexOf("if (!puedeConsultarVistasDocumentalesAdmin())");
  const query = body.indexOf('.from("' + view + '")');
  assert.ok(guard >= 0 && query > guard, name + " must guard before query");
  assert.match(body.slice(guard, query), /return \[\];/);
}
assert.match(src, /apdb_list_usage_events_admin/);
assert.match(src, /apdb_list_result_change_logs_admin/);
console.log("PASS: Staging admin document view reads are role-gated and previous audit fixes retained");

const vm = require("node:vm");
const begin = src.indexOf("function puedeConsultarVistasDocumentalesAdmin() {");
const end = src.indexOf("\nasync function cargarDocumentosDriveCategoria(", begin);
assert.ok(begin >= 0 && end > begin);
const fnSource = src.slice(begin, end).trim();
function permitted({ staging = true, auth = true, permissions = [] }) {
  const context = {
    window: { APDB_STAGING: staging },
    estado: { authUser: auth ? { id: "synthetic-auth" } : null, permisosAuth: permissions },
    TORNEO_ID: "synthetic-tournament"
  };
  return vm.runInNewContext(fnSource + "\npuedeConsultarVistasDocumentalesAdmin()", context, { timeout: 250 });
}
const asociacion = { role: "asociacion", active: true, torneo_id: "synthetic-tournament", equipo_id: null };
assert.equal(permitted({ permissions: [asociacion] }), true, "active Association can access");
assert.equal(permitted({ permissions: [{ ...asociacion, role: "admin_general" }] }), true, "active general admin can access");
assert.equal(permitted({ permissions: [{ role: "delegado", can_review_documents: true }] }), false, "delegado with review flag must not access admin view");
assert.equal(permitted({ permissions: [asociacion], auth: false }), false, "anonymous user blocked");
assert.equal(permitted({ permissions: [] }), false, "missing permissions blocked");
assert.equal(permitted({ permissions: [{ ...asociacion, active: false }] }), false, "revoked permission blocked");
assert.equal(permitted({ permissions: [{ ...asociacion, torneo_id: "other-tournament" }] }), false, "foreign tournament blocked");
assert.equal(permitted({ permissions: [{ ...asociacion, equipo_id: "team-1" }] }), false, "team-scoped role blocked");
assert.equal(permitted({ staging: false, auth: false, permissions: [] }), true, "legacy non-Staging behavior maintained");
console.log("PASS: role guard positive and negative cases");
