"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/run-apdb-current-recovery-evaluation.ps1"),"utf8");
for (const required of [
  "-ConfirmLocalDisposableWrite",
  "run-apdb-staging-fresh-backup.ps1",
  "create-apdb-current-local-db.ps1",
  "restore-apdb-local-atomic.ps1",
  "diagnose-apdb-local-restore.ps1",
  "apdb_2027_current_restore_test",
  "archive_integrity_precheck_passed",
  "if ($LASTEXITCODE -ne 0)",
  "CURRENT_SNAPSHOT_RESTORE_REPORT",
  "NO_GO until Auth/ACL negative tests"
]) assert.ok(script.includes(required), "missing recovery phase/guard: " + required);
assert.ok([...script].every(c=>c.charCodeAt(0)<128));
assert.doesNotMatch(script, /\b(?:DROP DATABASE|TRUNCATE|DELETE FROM|Invoke-RestMethod|Invoke-WebRequest)\b/i);
assert.doesNotMatch(script, /-NonInteractive/);
console.log("APDB_CURRENT_RECOVERY_SINGLE_RUN_SAFETY_CONTRACT_OK");
