"use strict";
// Behavioral harness for the OFFLINE PowerShell verifier; pg_restore is deliberately
// replaced by a fixture command. This does not certify that any real dump restores.
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

const script = path.resolve(__dirname, "../tools/verify-apdb-staging-backup-offline.ps1");
const root = fs.mkdtempSync(path.join(os.tmpdir(), "apdb-backup-precheck-"));
const fake = path.join(root, "bin");
fs.mkdirSync(fake);
const mock = path.join(fake, "pg_restore");
fs.writeFileSync(mock, [
  "#!/bin/sh",
  'if [ "$1" = "--version" ]; then echo "pg_restore (PostgreSQL) 17.12"; exit 0; fi',
  'if [ "$1" != "--list" ]; then exit 4; fi',
  "echo '1; 0 100 TABLE DATA public team_players postgres'",
  "echo '2; 0 101 TABLE DATA auth users postgres'",
  'if [ "$FAKE_MISSING_STORAGE" != "1" ]; then',
  "  echo '3; 0 102 TABLE DATA storage objects postgres'",
  "fi",
  "echo '4; 0 103 TABLE DATA supabase_migrations schema_migrations postgres'",
  ""
].join("\n"));
fs.chmodSync(mock, 0o755);
const dump = path.join(root, "synthetic.dump");
const sourceBytes = Buffer.from("synthetic fake archive - testing verifier logic only\n");
fs.writeFileSync(dump, sourceBytes);
const sha = crypto.createHash("sha256").update(sourceBytes).digest("hex").toUpperCase();
const manifest = path.join(root, "synthetic.manifest.txt");
const baseManifest = [
  "Project: APdB 2027 Staging ONLY",
  "Host: db.wffvmthdmmjwspnozyrv.supabase.co",
  "Created UTC: 2026-12-20T00:00:00Z",
  "Bytes: " + sourceBytes.length,
  "SHA256: " + sha,
  "Storage object bytes require a separate authorized export."
].join("\n") + "\n";
let counter = 0;
function scenario(label, manifestText, opts = {}) {
  fs.writeFileSync(manifest, manifestText);
  const report = path.join(root, "report-" + (++counter) + ".json");
  const env = { ...process.env, PATH: fake + path.delimiter + process.env.PATH,
    FAKE_MISSING_STORAGE: opts.missingStorage ? "1" : "0" };
  const run = spawnSync("pwsh", [
    "-NoLogo", "-NoProfile", "-NonInteractive", "-File", script,
    "-DumpPath", dump, "-ManifestPath", manifest, "-ReportPath", report
  ], { env, encoding: "utf8", timeout: 30000 });
  if (run.error) throw run.error;
  assert.equal(run.status, opts.expectedStatus ?? 0,
    label + ": unexpected exit; " + run.stdout + "\n" + run.stderr);
  assert.ok(fs.existsSync(report), label + ": missing JSON evidence");
  const obj = JSON.parse(fs.readFileSync(report, "utf8"));
  assert.equal(obj.mode, "OFFLINE_READ_ONLY");
  assert.equal(obj.verdict, "NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED");
  assert.equal(obj.archive_integrity_precheck_passed, opts.expectedPassed ?? true);
  assert.ok(obj.issues.some(x => x.includes("Storage")), "Storage recovery caveat absent");
  return obj;
}
try {
  const good = scenario("valid archive metadata", baseManifest);
  assert.equal(good.archive_sha256_matches_manifest, true);
  assert.equal(good.archive_bytes_match_manifest, true);
  assert.ok(good.schema_table_data_entries.public >= 1);
  assert.ok(good.schema_table_data_entries.auth >= 1);
  assert.ok(good.schema_table_data_entries.storage >= 1);

  scenario("invalid hash", baseManifest.replace(sha, "0".repeat(64)),
    { expectedStatus: 2, expectedPassed: false });
  scenario("invalid byte length", baseManifest.replace(
    "Bytes: " + sourceBytes.length, "Bytes: 999999"),
    { expectedStatus: 2, expectedPassed: false });
  scenario("wrong source", baseManifest.replace(
    "db.wffvmthdmmjwspnozyrv.supabase.co", "db.not-staging.example"),
    { expectedStatus: 2, expectedPassed: false });
  scenario("missing Storage table data", baseManifest,
    { missingStorage: true, expectedStatus: 2, expectedPassed: false });

  console.log("APDB_BACKUP_OFFLINE_BEHAVIORAL_FIXTURE_TESTS_OK (synthetic mock catalog only)");
} finally {
  fs.rmSync(root, { recursive: true, force: true });
}
