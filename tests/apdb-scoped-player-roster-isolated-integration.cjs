"use strict";
// Runs ONLY against disposable local Supabase, never a hosted project.
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { Client } = require("pg");
for (const k of ["SUPABASE_URL","SUPABASE_ANON_KEY","SUPABASE_SERVICE_ROLE_KEY","DATABASE_URL"])
  assert.ok(process.env[k], k + " required");
const base = process.env.SUPABASE_URL.replace(/\/$/, "");
assert.match(base,/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/i,"Refusing hosted Supabase");
const orgA="10000000-0000-0000-0000-000000000001";
const orgB="10000000-0000-0000-0000-000000000002";
const tournament="20000000-0000-0000-0000-000000000001";
const category="30000000-0000-0000-0000-000000000001";
const teamA="40000000-0000-0000-0000-000000000001";
const teamB="40000000-0000-0000-0000-000000000003";
const players=[crypto.randomUUID(),crypto.randomUUID()];
const suffix=crypto.randomUUID().slice(0,8);
const password="Roster-"+crypto.randomBytes(12).toString("hex")+"!aA";
async function call(path,{token,method="POST",body,service=false}={}){
  const key=service?process.env.SUPABASE_SERVICE_ROLE_KEY:process.env.SUPABASE_ANON_KEY;
  const response=await fetch(base+path,{method,headers:{
    apikey:key,authorization:"Bearer "+(token||key),"content-type":"application/json"
  },body:body?JSON.stringify(body):undefined});
  let data;const raw=await response.text();try{data=JSON.parse(raw)}catch{data=raw}
  return {code:response.status,data};
}
async function account(label){
  const email="roster-"+label+"-"+suffix+"@example.invalid";
  const created=await call("/auth/v1/admin/users",{service:true,body:{email,password,email_confirm:true}});
  assert.equal(created.code,200,JSON.stringify(created.data));
  const logged=await call("/auth/v1/token?grant_type=password",{body:{email,password}});
  assert.equal(logged.code,200,JSON.stringify(logged.data));
  return {id:created.data.id,token:logged.data.access_token};
}
(async()=>{
  const db=new Client({connectionString:process.env.DATABASE_URL});
  await db.connect();
  try{
    const association=await account("association");
    const delegate=await account("delegate");
    const foreign=await account("foreign");
    for(const [user,org,role] of [[association,orgA,"asociacion"],[delegate,orgA,"delegado"],[foreign,orgB,"asociacion"]]){
      await db.query(
        "insert into public.app_users(id,auth_user_id,organizacion_id,display_name,role) values($1,$1,$2,'Roster CI',$3)",
        [user.id,org,role]
      );
    }
    await db.query(
      "insert into public.app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,equipo_id,can_view,can_load_documents) values($1,$2,$3,$4,$5,true,true)",
      [delegate.id,orgA,tournament,category,teamA]
    );
    for(const [id,team,name] of [[players[0],teamA,"Jugador sin documentos A"],[players[1],teamB,"Jugador sin documentos B"]]){
      await db.query(
        "insert into public.team_players(id,organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre,nombre) values($1,$2,$3,$4,$5,$6,$7)",
        [id,orgA,tournament,category,team,team===teamA?"Equipo sintético A":"Equipo sintético A visitante",name]
      );
    }
    const roster=token=>call("/rest/v1/rpc/apdb_list_team_players_for_documents",{
      token,body:{p_categoria_id:category}
    });
    assert.equal((await roster(null)).code,401,"Anonymous access forbidden");
    const other=await roster(foreign.token);
    assert.equal(other.code,200,JSON.stringify(other.data));
    assert.equal(other.data.length,0,"Foreign organization must see no players");
    const member=await roster(delegate.token);
    assert.equal(member.code,200,JSON.stringify(member.data));
    assert.deepEqual(member.data.map(row=>row.id),[players[0]],"Delegate must only see its team");
    const unscoped=await roster(association.token);
    assert.equal(unscoped.code,200,JSON.stringify(unscoped.data));
    assert.equal(unscoped.data.length,0,"Association without review grant must see no players");
    await db.query(
      "insert into public.app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,can_view,can_review_documents) values($1,$2,$3,$4,true,true)",
      [association.id,orgA,tournament,category]
    );
    const assoc=await roster(association.token);
    assert.equal(assoc.code,200,JSON.stringify(assoc.data));
    const actual=new Set(assoc.data.map(row=>row.id));
    for(const id of players)assert.ok(actual.has(id),"Association must see documentless player "+id);
    const direct=await call("/rest/v1/team_players?select=id",{method:"GET",token:delegate.token});
    // Local fixtures may grant table SELECT under RLS; hosted Staging revokes it.
    // Either way, direct access must not expose another team's roster.
    assert.ok([200,403].includes(direct.code), "Direct SELECT must be RLS-scoped or denied");
    if (direct.code === 200) {
      assert.ok(Array.isArray(direct.data), JSON.stringify(direct.data));
      const foreignIds = new Set([players[1]]);
      assert.ok(direct.data.every(row=>!foreignIds.has(row.id)),
        "Direct SELECT must not leak players from an unauthorized team");
    }
    console.log("APDB_DOCUMENT_ROSTER_SCOPED_INTEGRATION_OK");
  } finally {await db.end()}
})().catch(e=>{console.error("APDB_DOCUMENT_ROSTER_SCOPED_INTEGRATION_FAILED",e);process.exitCode=1});
