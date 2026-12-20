"use strict";
const assert=require("node:assert/strict");
const fs=require("node:fs");
const path=require("node:path");
const s=fs.readFileSync(path.join(__dirname,"../tools/export-apdb-staging-private-storage.ps1"),"utf8");
for(const expected of [
  "wffvmthdmmjwspnozyrv","apdb_2027_current_restore_test",
  "storage.objects o JOIN storage.buckets b","b.public=false",
  "expected exactly 2 private objects","-AsSecureString",
  "Legacy SERVICE_ROLE KEY of STAGING", "claims.role -ne 'service_role'",
  "storage/v1/object/authenticated/", "Invoke-WebRequest",
  "-MaximumRedirection 0", "Get-FileHash", "SHA256",
  "SetAccessRuleProtection", "SetAccessControl",
  "foreach ($entry in $decoded)", "decoded JSON entries", "PRIVATE_STORAGE_INVENTORY",
  "PRIVATE_STORAGE_BACKUP_COMPLETE", "RECOVERY_VERDICT: NO_GO",
  "$env:PGPASSWORD = $oldPass"
]) assert.ok(s.includes(expected), "missing private Storage export guard: "+expected);
assert.ok([...s].every(x=>x.charCodeAt(0)<128),"PowerShell 5.1 transport must be ASCII");
assert.doesNotMatch(s,/\b(?:Invoke-RestMethod.*-Method\s+(?:Delete|Put|Post)|Remove-Item|DROP TABLE|DELETE FROM|INSERT INTO|UPDATE storage\.)\b/i);
assert.doesNotMatch(s,/eshbydpsmypflfxpmhyk/);
console.log("APDB_PRIVATE_STORAGE_READONLY_EXPORT_STATIC_CONTRACT_OK");
