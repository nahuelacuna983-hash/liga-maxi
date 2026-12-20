"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/diagnose-apdb-local-restore.ps1"), "utf8");
for (const fragment of ["'127.0.0.1'","'localhost'","5433","'apdb_2027_restore_test'","--no-password","PGSSLMODE","SHOW server_version","to_regclass","core_catalog_precheck_passed","NO_GO_RESTORE_AND_MANAGED_SECURITY_NOT_CERTIFIED"]) {
  assert.ok(script.includes(fragment), "missing safety or diagnostic contract: " + fragment);
}
assert.doesNotMatch(script, /\b(?:pg_restore|pg_dump|Invoke-RestMethod|Invoke-WebRequest|Remove-Item|Set-Content|supabase db)\b/i);
assert.doesNotMatch(script, /^\s*(?:DROP|ALTER|TRUNCATE|DELETE FROM|CREATE TABLE|INSERT INTO|UPDATE)\b/im);
console.log("APDB_LOCAL_RESTORE_DIAGNOSTIC_STATIC_CONTRACT_OK");
