"use strict";
// E2E authorization for scoped documentary requirements against LOCAL disposable Supabase only.
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const {Client} = require("pg");
for (const k of ["SUPABASE_URL","SUPABASE_ANON_KEY","SUPABASE_SERVICE_ROLE_KEY","DATABASE_URL"])
  assert.ok(process.env[k], k + " required");
const base = process.env.SUPABASE_URL.replace(/\/$/,"");
assert.match(base,/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i,"Refusing nonlocal Supabase");
assert.match(process.env.DATABASE_URL,/^(postgres(?:ql)?:\/\/).*(@localhost:|@127\.0\.0\.1:)/i,"Refusing remote PostgreSQL");
const orgA="10000000-0000-0000-0000-000000000001";
const orgB="10000000-0000-0000-0000-000000000002";
const tournament=crypto.randomUUID(),category=crypto.randomUUID();
const teamA=crypto.randomUUID(),teamB=crypto.randomUUID();
const requirement=crypto.randomUUID(), globalRequirement=crypto.randomUUID(), hidden=crypto.randomUUID();
const pass="Requirements-"+crypto.randomBytes(12).toString("hex")+"!aA";
const suffix=crypto.randomUUID().slice(0,8);
async function http(path,{token,method="POST",body,service=false}={}){
  const key=service?process.env.SUPABASE_SERVICE_ROLE_KEY:process.env.SUPABASE_ANON_KEY;
  const response=await fetch(base+path,{method,headers:{
    apikey:key,authorization:"Bearer "+(token||key),"content-type":"application/json"
  },body:body===undefined?undefined:JSON.stringify(body)});
  const raw=await response.text();let data;
  try{data=JSON.parse(raw)}catch{data=raw}
  return {code:response.status,data};
}
async function account(label,org,role){
  const email="requirements-"+label+"-"+suffix+"@example.invalid";
  const created=await http("/auth/v1/admin/users",{service:true,body:{email,password:pass,email_confirm:true}});
  assert.equal(created.code,200,JSON.stringify(created.data));
  const logged=await http("/auth/v1/token?grant_type=password",{body:{email,password:pass}});
  assert.equal(logged.code,200,JSON.stringify(logged.data));
  return {id:created.data.id,org,role,token:logged.data.access_token};
}
(async()=>{
  const db=new Client({connectionString:process.env.DATABASE_URL});
  await db.connect();
  try{
    const association=await account("association",orgA,"asociacion");
    const delegate=await account("delegate",orgA,"delegado");
    const outsider=await account("outsider",orgB,"asociacion");
    const revoked=await account("revoked",orgA,"delegado");
    for(const u of [association,delegate,outsider,revoked]){
      await db.query("insert into public.app_users(id,auth_user_id,organizacion_id,display_name,role) values($1,$1,$2,'Requirements CI',$3)",[u.id,u.org,u.role]);
    }
    await db.query("insert into public.torneos(id,organizacion_id,nombre,temporada) values($1,$2,'Requisitos seguros CI','2027')",[tournament,orgA]);
    await db.query("insert into public.categorias(id,torneo_id,nombre) values($1,$2,'Requisitos CI')",[category,tournament]);
    for(const [id,name] of [[teamA,"Delegado autorizado"],[teamB,"Equipo ajeno"]]){
      await db.query("insert into public.equipos(id,categoria_id,nombre) values($1,$2,$3)",[id,category,name]);
    }
    await db.query("insert into public.document_requirements(id,organizacion_id,torneo_id,categoria_id,nombre,scope,activo) values($1,$2,$3,$4,'Requisito de categoria','player',true)",[requirement,orgA,tournament,category]);
    await db.query("insert into public.document_requirements(id,organizacion_id,torneo_id,nombre,scope,activo) values($1,$2,$3,'Requisito general','team',true)",[globalRequirement,orgA,tournament]);
    await db.query("insert into public.document_requirements(id,organizacion_id,torneo_id,nombre,scope,activo) values($1,$2,$3,'Requisito inactivo','team',false)",[hidden,orgA,tournament]);
    const grant=async(user,team,review=false)=>{
      await db.query("insert into public.app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,equipo_id,can_view,can_load_documents,can_review_documents) values($1,$2,$3,$4,$5,true,true,$6)",[user.id,orgA,tournament,category,team,review]);
    };
    await grant(delegate,teamA);
    await grant(revoked,teamA);
    const rpc=(token,tournamentId=tournament)=>http("/rest/v1/rpc/apdb_list_document_requirements_scoped",{token,body:{p_torneo_id:tournamentId}});
    assert.equal((await rpc(null)).code,401,"Anon must not execute");
    const foreign=await rpc(outsider.token);
    assert.equal(foreign.code,200,JSON.stringify(foreign.data));
    assert.deepEqual(foreign.data,[],"Foreign organization must see nothing");
    const withoutGrant=await rpc(association.token);
    assert.equal(withoutGrant.code,200,JSON.stringify(withoutGrant.data));
    assert.deepEqual(withoutGrant.data,[],"Association without review grant must see nothing");
    const delegated=await rpc(delegate.token);
    assert.equal(delegated.code,200,JSON.stringify(delegated.data));
    assert.deepEqual(new Set(delegated.data.map(x=>x.id)),new Set([requirement,globalRequirement]),"Delegate receives only active authorized category/global requirements");
    assert.ok(delegated.data.every(x=>x.organizacion_id===orgA && x.torneo_id===tournament),"No cross-org or cross-tournament rows");
    await db.query("insert into public.app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,can_view,can_review_documents) values($1,$2,$3,$4,true,true)",[association.id,orgA,tournament,category]);
    const assoc=await rpc(association.token);
    assert.equal(assoc.code,200,JSON.stringify(assoc.data));
    assert.deepEqual(new Set(assoc.data.map(x=>x.id)),new Set([requirement,globalRequirement]),"Granted association reads active scoped requirements");
    const direct=await http("/rest/v1/document_requirements?select=id",{token:delegate.token,method:"GET"});
    assert.ok([200,403].includes(direct.code),"Direct SELECT must be denied or RLS filtered");
    if(direct.code===200)assert.ok(direct.data.every(x=>![hidden].includes(x.id)),"Direct SELECT may not leak inactive requirement");
    await db.query("delete from public.app_user_permissions where user_id=$1",[revoked.id]);
    const afterRevoke=await rpc(revoked.token);
    assert.equal(afterRevoke.code,200,JSON.stringify(afterRevoke.data));
    assert.deepEqual(afterRevoke.data,[],"Revoked delegate must lose access without token refresh");
    console.log("APDB_SCOPED_REQUIREMENTS_JWT_INTEGRATION_OK");
  }finally{await db.end()}
})().catch(e=>{console.error("APDB_SCOPED_REQUIREMENTS_JWT_INTEGRATION_FAILED",e);process.exitCode=1});
