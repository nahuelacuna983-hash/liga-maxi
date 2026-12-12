"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const migration = fs.readFileSync("supabase/migrations/20261212000000_apdb_scoped_player_roster_rpc.sql", "utf8");
const frontend = fs.readFileSync("app_online.js", "utf8");

assert.match(migration, /CREATE OR REPLACE FUNCTION public\.apdb_list_team_players_for_documents\(p_categoria_id uuid\)/);
assert.match(migration, /SECURITY DEFINER/);
assert.match(migration, /auth\.uid\(\) IS NULL OR p_categoria_id IS NULL/);
assert.match(migration, /public\.apdb_document_access_allowed\(/);
assert.match(migration, /perm\.can_review_documents/);
assert.match(migration, /perm\.can_view/);
assert.match(migration, /perm\.equipo_id IS NULL/);
assert.match(migration, /perm\.torneo_id IS NULL OR perm\.torneo_id = tp\.torneo_id/);
assert.match(migration, /perm\.categoria_id IS NULL OR perm\.categoria_id = tp\.categoria_id/);
assert.match(migration, /au\.auth_user_id = auth\.uid\(\)/);
assert.match(migration, /tp\.categoria_id = p_categoria_id/);
assert.match(migration, /tp\.activo = true/);
assert.match(migration, /REVOKE ALL ON FUNCTION public\.apdb_list_team_players_for_documents\(uuid\) FROM PUBLIC/);
assert.match(migration, /REVOKE ALL ON FUNCTION public\.apdb_list_team_players_for_documents\(uuid\) FROM anon/);
assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.apdb_list_team_players_for_documents\(uuid\) TO authenticated/);

const roster = frontend.slice(frontend.indexOf("async function cargarJugadoresDirectosCategoria("), frontend.indexOf("async function cargarDocumentosJugadoresCategoria("));
assert.match(roster, /\.rpc\("apdb_list_team_players_for_documents", \{ p_categoria_id: categoriaId \}\)/);
assert.doesNotMatch(roster, /\.from\("team_players"\)/);
const category = frontend.slice(frontend.indexOf("async function cargarJugadoresCategoria("), frontend.indexOf("async function cargarJugadoresDirectosCategoria("));
assert.match(category, /await cargarJugadoresDirectosCategoria\(categoriaId\)/);
assert.doesNotMatch(category, /normalizarJugadoresDesdeDocumentos\(data \|\| \[\]\)/);
console.log("APDB_SCOPED_PLAYER_ROSTER_CONTRACT_OK");
