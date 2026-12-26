"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const creator = fs.readFileSync(path.join(__dirname, "../tools/create-apdb-current-local-db.ps1"), "utf8");
const restore = fs.readFileSync(path.join(__dirname, "../tools/restore-apdb-local-atomic.ps1"), "utf8");
for (const required of [
  "127.0.0.1", "5433", "apdb_2027_current_restore_test",
  "apdb_2027_restore_test", "--template=template0",
  "--encoding=UTF8", "Read-Host", "-AsSecureString",
  "SECOND_DISPOSABLE_DATABASE_CREATED", "$env:PGPASSWORD = $oldPass"
]) assert.ok(creator.includes(required), "missing secondary local DB safety guard: " + required);
assert.ok([...creator].every(x => x.charCodeAt(0) < 128));
assert.doesNotMatch(creator, /DROP DATABASE|--clean|--force|TRUNCATE/i);
for (const required of [
  "TargetDatabase", "ArchiveBaseName",
  "apdb_2027_current_restore_test",
  "apdb-staging-20261212-200352"
]) assert.ok(restore.includes(required), "missing new archive/target gate: " + required);
assert.match(restore, /ValidateSet\('apdb_2027_restore_test','apdb_2027_current_restore_test'\)/);
console.log("APDB_SECOND_DISPOSABLE_LOCAL_DATABASE_STATIC_CONTRACT_OK");
