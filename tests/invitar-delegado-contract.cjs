const fs = require('fs');
const assert = require('assert');

const fn = fs.readFileSync('supabase/functions/invitar-delegado/index.ts', 'utf8');
const app = fs.readFileSync('app_online.js', 'utf8');
const config = fs.readFileSync('supabase/config.toml', 'utf8');

assert.match(fn, /Authorization/);
assert.match(fn, /auth\.getUser\(\)/);
assert.match(fn, /role.*asociacion.*admin_general/s);
assert.match(fn, /can_manage_users/);
assert.match(fn, /auth\.admin\.inviteUserByEmail/);
assert.match(fn, /candidate\.protocol !== "https:"/);
assert.match(fn, /candidate\.origin !== requestOrigin/);
assert.match(fn, /invalid_redirect/);
assert.match(fn, /SUPABASE_SERVICE_ROLE_KEY/);
assert.match(fn, /SUPABASE_SECRET_KEYS/);
assert.match(fn, /secretKeys\.default/);
assert.match(fn, /SUPABASE_PUBLISHABLE_KEYS/);
assert.match(fn, /publishableKeys\.default/);
assert.match(fn, /APDB_ALLOWED_ORIGINS/);
assert.doesNotMatch(fn, /Access-Control-Allow-Origin.*\*/);
assert.match(fn, /origin_not_allowed/);
assert.doesNotMatch(fn, /console\.(log|error).*serviceRoleKey/);
assert.match(fn, /authentication_required/);
assert.match(fn, /not_authorized/);
assert.match(app, /functions\/v1\/invitar-delegado/);
assert.doesNotMatch(app, /SUPABASE_SERVICE_ROLE_KEY|service_role|auth\.admin/);
assert.match(config, /\[functions\.invitar-delegado\][\s\S]*verify_jwt = true/);

console.log('APDB_INVITE_DELEGATE_CONTRACT_OK');
