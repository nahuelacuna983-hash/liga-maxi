'use strict';
// Local-only migration rehearsal. No hosted target or credential discovery.
const fs=require('node:fs'),path=require('node:path');
const tables=['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos'];
const originals=['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category','apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match'];
const additions=['apdb_sports_scope_allowed(uuid,text,text,text)','apdb_sports_read_allowed(uuid,uuid)','apdb_set_playoff_result(uuid,integer,integer)','apdb_set_tournament_publication(uuid,boolean,text)','apdb_list_sports_admin(text,uuid)'];
const ident=s=>'"'+s.replaceAll('"','""')+'"';
function local(db){if(!['127.0.0.1','localhost','::1'].includes(db.connectionParameters?.host))throw Error('Only disposable localhost rehearsal is supported');}
async function snapshot(db){local(db);
 const functions=(await db.query("select pg_get_functiondef(oid) definition from pg_proc where pronamespace='public'::regnamespace and proname=any($1) order by proname",[originals])).rows;
 const policies=(await db.query("select * from pg_policies where schemaname='public' and tablename=any($1) order by tablename,policyname",[tables])).rows;
 const grants=(await db.query("select table_name,grantee,privilege_type from information_schema.role_table_grants where table_schema='public' and table_name=any($1) and grantee in ('anon','authenticated') order by table_name,grantee,privilege_type",[tables])).rows;
 return {functions,policies,grants};
}
async function apply(db){local(db);const dir=path.resolve(__dirname,'../../supabase/candidates/front-g');
 // Compose into ONE transaction: no partial candidate on failure.
 await db.query('begin');try{for(const f of fs.readdirSync(dir).filter(f=>/^0[1-4].*\.sql$/.test(f)).sort()){
  const sql=fs.readFileSync(path.join(dir,f),'utf8').replace(/^begin;\s*$/gmi,'').replace(/^commit;\s*$/gmi,'');await db.query(sql);
 }await db.query('commit');}catch(e){await db.query('rollback');throw e;}
}
async function rollback(db,saved){local(db);await db.query('begin');try{
 // Restore prior definitions before removing helpers; preserve all sports data and new audit events.
 for(const f of saved.functions)await db.query(f.definition);
 const current=(await db.query("select tablename,policyname from pg_policies where schemaname='public' and tablename=any($1)",[tables])).rows;
 for(const p of current)await db.query('drop policy '+ident(p.policyname)+' on public.'+ident(p.tablename));
 for(const p of saved.policies)await db.query('create policy '+ident(p.policyname)+' on public.'+ident(p.tablename)+' as '+p.permissive+' for '+p.cmd+' to '+(Array.isArray(p.roles)?p.roles:p.roles.replace(/[{}]/g,'').split(',')).map(r=>r==='public'?'public':ident(r)).join(',')+(p.qual?' using ('+p.qual+')':'')+(p.with_check?' with check ('+p.with_check+')':''));
 for(const table of tables){
  await db.query('revoke all on public.'+ident(table)+' from anon,authenticated');
  const cols=(await db.query("select column_name from information_schema.columns where table_schema='public' and table_name=$1",[table])).rows.map(r=>ident(r.column_name)).join(',');
  await db.query('revoke select('+cols+') on public.'+ident(table)+' from anon,authenticated');
 }
 for(const g of saved.grants)await db.query('grant '+g.privilege_type+' on public.'+ident(g.table_name)+' to '+ident(g.grantee));
 for(const name of additions.slice().reverse())await db.query('drop function if exists public.'+name);
 // public_visible and apdb_playoff_result_events stay preserved for a later reapply.
 await db.query('commit');}catch(e){await db.query('rollback');throw e;}
}
module.exports={snapshot,apply,rollback};
