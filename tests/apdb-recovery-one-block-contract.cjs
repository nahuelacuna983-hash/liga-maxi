"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../tools/run-apdb-recovery-one-block.ps1"), "utf8");
for (const expected of [
  "verify-apdb-staging-backup-offline.ps1",
  "diagnose-apdb-local-restore.ps1",
  "apdb-staging-*.dump",
  ".manifest.txt",
  "Get-Command powershell.exe",
  "-NoProfile -NonInteractive",
  "archive_precheck_passed",
  "local_core_catalog_precheck_passed",
  "storage_private_bytes_verified = $false",
  "auth_acl_operational_recovery_verified = $false",
  "publication_authorized = $false",
  "NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED"
]) assert.ok(source.includes(expected), "missing one-block contract: "+expected);
assert.doesNotMatch(source, /\b(?:pg_restore|pg_dump|psql|Invoke-RestMethod|Invoke-WebRequest|Remove-Item|Set-Content)\b/i);
assert.doesNotMatch(source, /^\s*(?:DROP|ALTER|TRUNCATE|DELETE FROM|CREATE TABLE|INSERT INTO|UPDATE)\b/im);
assert.match(source, /if \(-not \$archiveOK -or -not \$localOK\) \{ exit 2 \}/);
console.log("APDB_RECOVERY_ONE_BLOCK_STATIC_CONTRACT_OK");
