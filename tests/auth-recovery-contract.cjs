const assert = require("node:assert/strict");
const fs = require("node:fs");

const source = fs.readFileSync("app_online.js", "utf8");
assert.match(source, /resetPasswordForEmail\(email, \{ redirectTo \}\)/);
assert.match(source, /updateUser\(\{ password \}\)/);
assert.match(source, /Si el email está registrado, recibirás un enlace/);
assert.doesNotMatch(source, /auth\/v1\/admin\/|service_role|inviteUserByEmail/);
assert.match(fs.readFileSync("index_online.html", "utf8"), /id="auth-recover"/);
assert.match(fs.readFileSync("index_online.html", "utf8"), /id="auth-recovery-panel"/);
console.log("APDB_AUTH_RECOVERY_CONTRACT_OK");
