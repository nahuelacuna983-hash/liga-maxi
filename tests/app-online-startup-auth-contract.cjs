"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");

const source = fs.readFileSync("app_online.js", "utf8");
const startup = source.slice(source.indexOf("async function inicializar() {"));

assert.ok(
  startup.indexOf("await inicializarSesionAuth();") < startup.indexOf("await cargarTorneoActivo();"),
  "Auth debe inicializarse antes del descubrimiento institucional"
);
assert.match(
  source,
  /No se pudo descubrir la organización institucional; se mantiene disponible el acceso Auth\./,
  "El fallo de descubrimiento no debe bloquear el acceso Auth"
);
assert.match(
  source,
  /window\.APDB_STAGING === true && !\(estado\.authUser\?\.id && torneoPreferido\)/,
  "El contexto autenticado debe poder resolver el torneo por el permiso recibido"
);
assert.match(source, /authInicializada: false/);
assert.match(source, /if \(estado\.authInicializada\) return;/);

console.log("APDB_APP_ONLINE_STARTUP_AUTH_CONTRACT_OK");
