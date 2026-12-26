"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/diagnose-apdb-local-restore.ps1"), "utf8");
for (const fragment of ["'127.0.0.1'","'localhost'","5433","'apdb_2027_restore_test'","--username=postgres","Read-Host","-AsSecureString","ZeroFreeBSTR","$env:PGPASSWORD = $oldPassword","PGSSLMODE","SHOW server_version","to_regclass","core_catalog_precheck_passed","NO_GO_RESTORE_AND_MANAGED_SECURITY_NOT_CERTIFIED"]) {
  assert.ok(script.includes(fragment), "missing safety or diagnostic contract: " + fragment);
}
// Avoid PowerShell 5.1 splitting concatenated array elements into extra argv tokens.
for (const option of ['"--host=$HostName"', '"--port=$Port"', '"--dbname=$Database"', '"--command=$sql"']) {
  assert.ok(script.includes(option), "native psql argument must be pre-interpolated: " + option);
}
assert.doesNotMatch(script, /'--(?:host|port|dbname)'\s*\+\s*\$/);
assert.doesNotMatch(script, /--no-password/);
for (const field of [
  "historical_20261212_core_catalog_precheck_passed",
  "current_core_catalog_precheck_passed",
  "database_snapshot_type",
  "apdb_2027_current_restore_test",
  "post_backup_eligibility_events_present",
  "placeholder_roles_are_not_supabase_operational_security",
  "restored_row_counts",
  "rls_table_summary_total_enabled",
  "counts_are_aggregates_only",
  "SELECT count(*)::bigint FROM ",
  "supabase_migrations.schema_migrations",
  "$coreFlags[2] -eq 'true'"
]) assert.ok(script.includes(field), "missing historical snapshot distinction: " + field);
assert.ok(!script.includes("$core -eq 'true,true,true,true'"),
  "do not require post-backup eligibility events in the 12-Dec archive");
assert.ok([...script].every(char => char.charCodeAt(0) < 128), "Windows PowerShell 5.1 git-show transport must remain ASCII-only");
assert.doesNotMatch(script, /\b(?:pg_restore|pg_dump|Invoke-RestMethod|Invoke-WebRequest|Remove-Item|Set-Content|supabase db)\b/i);
assert.doesNotMatch(script, /^\s*(?:DROP|ALTER|TRUNCATE|DELETE FROM|CREATE TABLE|INSERT INTO|UPDATE)\b/im);
console.log("APDB_LOCAL_RESTORE_DIAGNOSTIC_STATIC_CONTRACT_OK");
