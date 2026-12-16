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
