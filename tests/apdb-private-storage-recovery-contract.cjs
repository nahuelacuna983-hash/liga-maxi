"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const script = fs.readFileSync(path.join(__dirname, "../tools/verify-apdb-private-storage-recovery.ps1"), "utf8");
for (const required of [
  "apdb-private-storage-20261220-232357-1095886",
  "PRIVATE-storage-manifest.json",
  "wffvmthdmmjwspnozyrv",
  "apdb-staging-20261220-225512.dump",
  "object-0001.bin", "object-0002.bin",
  "Get-FileHash", "SHA256",
  "Copy-Item", "[IO.File]::ReadAllBytes",
  "SetAccessRuleProtection", "SetAccessControl",
  "PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD: 2/2 verified",
  "LOCAL_BINARY_REPLAY_PASSED_NOT_OPERATIONAL_GO",
  "NO_GO until isolated Supabase Storage service replay"
]) assert.ok(script.includes(required), "Missing offline file recovery control: " + required);
assert.ok([...script].every(c=>c.charCodeAt(0)<128), "Windows PowerShell 5.1 script transport must be ASCII");
assert.doesNotMatch(script, /\b(?:Invoke-WebRequest|Invoke-RestMethod|curl|wget|psql|pg_restore|Remove-Item)\b/i);
assert.doesNotMatch(script, /eshbydpsmypflfxpmhyk/);
console.log("APDB_PRIVATE_STORAGE_LOCAL_RESTORE_CONTRACT_OK");
