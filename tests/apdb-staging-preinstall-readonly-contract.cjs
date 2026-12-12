"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const sql = fs.readFileSync("docs/apdb-2027-staging-preinstall-readonly.sql","utf8");
const executable = sql
  .split("\n")
  .filter(line => !/^\s*--/.test(line))
  .join("\n")
  .replace(/\/\*[\s\S]*?\*\//g,"");
const statements = executable.split(";").map(s=>s.trim()).filter(Boolean);
assert.equal(statements.length,4,"Expected exactly four read-only catalog checks");
for (const stmt of statements) {
  assert.match(stmt,/^(?:with\b[\s\S]*?\bselect\b|select\b)/i,"Statement must be a SELECT/CTE");
  const tokens = stmt.replace(/'(?:''|[^'])*'/g, "''");
  assert.doesNotMatch(tokens,/\b(?:insert|update|delete|drop|alter|create|truncate|grant|revoke|execute|call|copy|do|vacuum)\b/i,"No data or privilege mutations");
  assert.doesNotMatch(stmt,/\bfor\s+update\b/i);
}
for (const name of [
  "apdb_list_team_players_for_documents","apdb_set_player_eligibility",
  "apdb_get_player_eligibility","apdb_list_player_eligibility_candidates",
  "apdb_get_referee_eligibility","apdb_get_player_eligibility_history",
  "apdb_set_playoff_result","document_requirements"
]) assert.ok(executable.includes(name),name+" must be verified");
console.log("APDB_STAGING_PREINSTALL_READONLY_GATE_OK");
