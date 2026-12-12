"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");

const sql = fs.readFileSync("supabase/migrations/20261212000001_apdb_scoped_document_requirements_rpc.sql", "utf8");
const js = fs.readFileSync("app_online.js", "utf8");
const start = js.indexOf("async function cargarRequisitosDocumentales()");
const stop = js.indexOf("async function cargarEquiposCategoria(", start);
assert(start >= 0 && stop > start, "Expected documentary loader");
const loader = js.slice(start, stop);

assert.match(sql, /CREATE FUNCTION public\.apdb_list_document_requirements_scoped\(\s*p_torneo_id uuid\s*\)/);
assert.match(sql, /SECURITY DEFINER/);
assert.match(sql, /auth\.uid\(\) IS NULL/);
assert.match(sql, /r\.organizacion_id = t\.organizacion_id/);
assert.match(sql, /r\.torneo_id = t\.id/);
assert.match(sql, /r\.categoria_id IS NULL OR r\.categoria_id = c\.id/);
assert.match(sql, /public\.apdb_document_access_allowed\(/);
assert.match(sql, /perm\.can_review_documents/);
assert.match(sql, /perm\.can_view/);
assert.match(sql, /perm\.equipo_id IS NULL/);
assert.match(sql, /REVOKE ALL ON FUNCTION public\.apdb_list_document_requirements_scoped\(uuid\) FROM PUBLIC/);
assert.match(sql, /REVOKE ALL ON FUNCTION public\.apdb_list_document_requirements_scoped\(uuid\) FROM anon/);
assert.match(sql, /GRANT EXECUTE ON FUNCTION public\.apdb_list_document_requirements_scoped\(uuid\) TO authenticated/);
assert.match(loader, /\.rpc\("apdb_list_document_requirements_scoped",\s*\{/);
assert.doesNotMatch(loader, /\.from\("document_requirements"\)/);
assert.doesNotMatch(sql, /GRANT SELECT ON public\.document_requirements TO authenticated/i);

console.log("APDB_SCOPED_REQUIREMENTS_CONTRACT_OK");
