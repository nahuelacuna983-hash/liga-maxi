"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/restore-apdb-local-atomic.ps1"), "utf8");
for (const required of [
  "'127.0.0.1'", "'5433'", "'apdb_2027_restore_test'",
  "Get-FileHash", "ArchiveBaseName", "apdb-staging-20261212-200352",
  "--host=$hostName", "--port=$port", "--dbname=$target",
  "--username=postgres", "'--single-transaction'", "'--exit-on-error'",
  "'--no-owner'", "'--no-acl'", "Password LOCAL", "-AsSecureString",
  "RESTORE_EXIT_CODE", "RESTORE_LOG", "$env:PGPASSWORD = $oldPass",
  "EXCLUDED_SCHEMA_CREATION", "--use-list=$catalogList",
  "EnableLocalRoleBootstrap", "NOT datistemplate", "LOCAL_ROLE_BOOTSTRAP",
  "NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS",
  "$roleSql.Add('BEGIN;')", "$roleSql.Add('COMMIT;')",
  "($tableCount -join '').Trim() -ne '0'"
]) assert.ok(script.includes(required), "missing local atomic restore guard: " + required);
assert.ok([...script].every(c => c.charCodeAt(0) < 128), "PS5 transport must remain ASCII");
assert.match(script, /SCHEMA\\s\+-\\s\+public/);
assert.match(script, /\$publicSchemaEntries\.Count -ne 1/);
assert.ok(script.includes("$_ -notmatch"), "only exclude the pre-existing schema creation");
assert.doesNotMatch(script, /--create|--clean|--file=-|\b(?:DROP DATABASE|CREATE DATABASE)\b/i);
assert.doesNotMatch(script, /db\.wffvmthdmmjwspnozyrv\.supabase\.co.*--host/i);
console.log("APDB_ATOMIC_LOCAL_RESTORE_SAFETY_CONTRACT_OK");
