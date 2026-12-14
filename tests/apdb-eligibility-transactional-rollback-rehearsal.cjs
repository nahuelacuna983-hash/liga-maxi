"use strict";

// Transactional, disposable-only reversibility check. Never a hosted rollback.
const assert = require("node:assert/strict");
const { Client } = require("pg");

const url = process.env.DATABASE_URL;
if (!url) throw new Error("DATABASE_URL is required for a disposable local database");
const target = new URL(url);
if (!["localhost", "127.0.0.1", "::1", "[::1]"].includes(target.hostname)) {
  throw new Error("REFUSED: rollback rehearsal requires localhost, not hosted Supabase");
}

const sql = `
  DROP TRIGGER apdb_2027_player_roster_change ON public.team_players;
  DROP FUNCTION public.apdb_stamp_player_roster_change();
  DROP FUNCTION public.apdb_set_player_eligibility(uuid,text,text);
  DROP FUNCTION public.apdb_get_player_eligibility(uuid);
  DROP FUNCTION public.apdb_list_player_eligibility_candidates(uuid);
  DROP FUNCTION public.apdb_get_referee_eligibility(uuid);
  DROP FUNCTION public.apdb_get_player_eligibility_history(uuid);
  DROP TABLE public.apdb_player_eligibility_events;
`;

async function main() {
  const db = new Client({ connectionString: url });
  await db.connect();
  let inTransaction = false;
  try {
    const identity = await db.query("select current_database() AS db, inet_server_addr()::text AS server");
    assert.match(identity.rows[0].db, /apdb|postgres/i, "unexpected local DB");
    const before = await db.query(`
      SELECT to_regclass('public.apdb_player_eligibility_events')::text AS eligibility,
        (SELECT count(*)::int FROM public.apdb_player_eligibility_events) AS events,
        (SELECT count(*)::int FROM pg_trigger WHERE tgname='apdb_2027_player_roster_change' AND NOT tgisinternal) AS triggers,
        (SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
          WHERE n.nspname='public' AND p.proname IN (
            'apdb_stamp_player_roster_change','apdb_set_player_eligibility',
            'apdb_get_player_eligibility','apdb_list_player_eligibility_candidates',
            'apdb_get_referee_eligibility','apdb_get_player_eligibility_history')) AS functions
    `);
    assert.equal(before.rows[0].eligibility, "apdb_player_eligibility_events");
    assert.equal(before.rows[0].triggers, 1);
    assert.equal(before.rows[0].functions, 6);
    await db.query("BEGIN");
    inTransaction = true;
    await db.query("SET LOCAL lock_timeout = '5s'");
    await db.query("SET LOCAL statement_timeout = '30s'");
    await db.query(sql);
    const dropped = await db.query(`
      SELECT to_regclass('public.apdb_player_eligibility_events') IS NULL AS no_table,
      (SELECT count(*) FROM pg_trigger WHERE tgname='apdb_2027_player_roster_change') = 0 AS no_trigger
    `);
    assert.equal(dropped.rows[0].no_table, true);
    assert.equal(dropped.rows[0].no_trigger, true);
    // The isolated transaction is ALWAYS rolled back, never committed.
    await db.query("ROLLBACK");
    inTransaction = false;
    const after = await db.query(`
      SELECT to_regclass('public.apdb_player_eligibility_events')::text AS eligibility,
        (SELECT count(*)::int FROM public.apdb_player_eligibility_events) AS events,
        (SELECT count(*)::int FROM pg_trigger WHERE tgname='apdb_2027_player_roster_change' AND NOT tgisinternal) AS triggers,
        (SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
          WHERE n.nspname='public' AND p.proname IN (
            'apdb_stamp_player_roster_change','apdb_set_player_eligibility',
            'apdb_get_player_eligibility','apdb_list_player_eligibility_candidates',
            'apdb_get_referee_eligibility','apdb_get_player_eligibility_history')) AS functions
    `);
    assert.deepEqual(after.rows[0], before.rows[0], "rollback did not restore original catalogue/data");
    console.log("APDB_ELIGIBILITY_TRANSACTIONAL_ROLLBACK_REHEARSAL_OK");
    console.log("SYNTHETIC_ONLY; DDL rolled back; not a hosted rollback or a recovery certification");
  } finally {
    if (inTransaction) await db.query("ROLLBACK").catch(() => {});
    await db.end();
  }
}
main().catch(error => {
  console.error("APDB_ELIGIBILITY_TRANSACTIONAL_ROLLBACK_REHEARSAL_FAILED:", error.message);
  process.exitCode = 1;
});
