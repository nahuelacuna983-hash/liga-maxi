"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/verify-apdb-staging-backup-offline.ps1"), "utf8");
assert.match(script, /\[CmdletBinding\(\)\]/);
for (const field of ["DumpPath", "ManifestPath", "ReportPath", "StorageEvidencePath", "Get-FileHash", "pg_restore", "TABLE DATA", "archive_sha256_matches_manifest", "schema_table_data_entries", "NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED"]) {
  assert.ok(script.includes(field), "offline precheck is missing: " + field);
}
assert.match(script, /OFFLINE_READ_ONLY/);
assert.match(script, /archive_integrity_precheck_passed/);
assert.match(script, /if \(-not \$archivePrecheckPassed\) \{ exit 2 \}/);
assert.match(script, /\$requiredCatalogPresent = \$false/);
assert.match(script, /Storage object bytes require a separate/);
assert.match(script, /Role\/owner\/ACL recovery not established/);
assert.doesNotMatch(script, /\b(?:pg_dump|psql|Invoke-RestMethod|Invoke-WebRequest|Start-Process|Remove-Item|Set-Content|supabase db)\b/i);
assert.doesNotMatch(script, /^\s*(?:DROP|ALTER|TRUNCATE|DELETE FROM|CREATE TABLE)\b/im);
console.log("APDB_BACKUP_OFFLINE_PRECHECK_STATIC_CONTRACT_OK");
