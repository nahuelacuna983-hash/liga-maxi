"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/run-apdb-staging-fresh-backup.ps1"), "utf8");
for (const required of [
  "db.wffvmthdmmjwspnozyrv.supabase.co",
  "apdb-staging-backup-local.ps1",
  "verify-apdb-staging-backup-offline.ps1",
  "Read-Host", "-AsSecureString", "ZeroFreeBSTR",
  "archive_integrity_precheck_passed",
  "FRESH_STAGING_BACKUP_VERIFIED",
  "NO_GO until isolated restore",
  "$env:PGPASSWORD = $oldPassword",
  "$env:PGHOST = $oldHost"
]) assert.ok(script.includes(required), "missing staging-only backup guard: " + required);
assert.ok([...script].every(c => c.charCodeAt(0) < 128), "PowerShell 5.1 transport must be ASCII");
assert.doesNotMatch(script, /\b(?:pg_restore --dbname|DROP DATABASE|CREATE DATABASE|ALTER ROLE|TRUNCATE|DELETE FROM)\b/i);
assert.doesNotMatch(script, /eshbydpsmypflfxpmhyk/);
console.log("APDB_FRESH_STAGING_BACKUP_STATIC_CONTRACT_OK");
