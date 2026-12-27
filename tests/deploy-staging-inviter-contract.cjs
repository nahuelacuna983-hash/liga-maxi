const fs = require('fs');
const assert = require('assert');

const script = fs.readFileSync('tools/deploy-apdb-staging-inviter.ps1', 'utf8');
assert.match(script, /wffvmthdmmjwspnozyrv/g);
assert.match(script, /SUPABASE_ACCESS_TOKEN/);
assert.match(script, /Read-Host[\s\S]*AsSecureString/);
assert.match(script, /temporaryToken/);
assert.match(script, /Remove-Item Env:SUPABASE_ACCESS_TOKEN/);
assert.match(script, /functions deploy invitar-delegado/);
assert.doesNotMatch(script, /SUPABASE_SERVICE_ROLE_KEY/);
assert.doesNotMatch(script, /service_role.*=|--token\s+/i);
assert.match(script, /ProjectRef -ne \$expected/);
console.log('APDB_STAGING_INVITE_DEPLOY_CONTRACT_OK');
