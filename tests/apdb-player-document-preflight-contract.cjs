// Staging player-document upload cannot leave orphan objects if registration is absent.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const s = fs.readFileSync("app_online.js","utf8");
const a = s.indexOf("async function subirDocumentoJugadorDelegado(event) {");
const b = s.indexOf("async function desbloquearDelegado()",a);
assert(a>=0 && b>a);
const block=s.slice(a,b);
const staging=block.indexOf("if (window.APDB_STAGING === true)");
const preflight=block.indexOf('"apdb_player_document_upload_ready"');
const reject=block.indexOf("if (readyError || uploadReady !== true)");
const upload=block.indexOf(".upload(storagePath, file");
const register=block.indexOf('"mark_player_document_uploaded"');
assert(staging>0 && staging<preflight);
assert(preflight<reject && reject<upload && upload<register);
assert(block.includes('No repitas la carga'));
assert(s.includes('"apdb_team_document_upload_ready"'), "existing team-upload guard preserved");
console.log("PASS: player document upload fails closed before Storage in Staging");
