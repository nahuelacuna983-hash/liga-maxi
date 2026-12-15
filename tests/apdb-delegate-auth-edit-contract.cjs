const assert = require("node:assert/strict");
const fs = require("node:fs");

const source = fs.readFileSync("app_online.js", "utf8");

assert.match(source, /function delegadoTieneEdicionInstitucional\(\)/);
assert.match(source, /permiso\.role === "delegado"/);
assert.match(source, /permiso\.can_load_results \|\| permiso\.can_correct_results \|\| permiso\.can_load_documents/);
assert.match(source, /Edición habilitada con tu sesión institucional/);
assert.doesNotMatch(
  source,
  /if \(window\.APDB_STAGING === true\) \{ setStatus\(\$\("delegado-status"\),"Ingresa con tu cuenta institucional en Acceso\."/,
  "Staging must not stop at the legacy-key message"
);
assert.match(source, /supabaseClient\.rpc\("apdb_save_result"/);

console.log("APDB_DELEGATE_AUTH_EDIT_CONTRACT_OK");
