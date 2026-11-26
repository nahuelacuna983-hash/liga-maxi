'use strict';
// Real disposable PostgreSQL 17, synthetic auth.uid and Storage tables. No HTTP/JWT/service emulation.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),cp=require('node:child_process'),net=require('node:net');
const assert=require('node:assert/strict');
const {Client}=require('pg');
const bin=process.env.APDB_AUDIT_PGBIN||'C:/Program Files/PostgreSQL/17/bin';
const repo=path.resolve(__dirname,'../..');
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'apdb-front-e-'));
const data=path.join(tmp,'pg');
const exe=n=>path.join(bin,n+(process.platform==='win32'?'.exe':''));
const run=(name,args)=>cp.execFileSync(exe(name),args,{encoding:'utf8',windowsHide:true,stdio:name==='pg_ctl'?'ignore':['ignore','pipe','pipe']});
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
let started=false,db;
(async()=>{
 assert.match(run('postgres',['--version']),/17\./);
 const s=net.createServer();await new Promise(r=>s.listen(0,'127.0.0.1',r));const port=s.address().port;await new Promise(r=>s.close(r));
 run('initdb',['-D',data,'--auth=trust','--username=postgres','--encoding=UTF8','--no-locale']);
 run('pg_ctl',['-D',data,'-l',path.join(tmp,'server.log'),'-o','-h 127.0.0.1 -p '+port,'-w','start']);started=true;
 db=new Client({host:'127.0.0.1',port,user:'postgres',database:'postgres'});await db.connect();
 await db.query(`create role anon;create role authenticated;create schema auth;create schema storage;
 create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
 grant usage on schema auth,storage,public to anon,authenticated;
 create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
 create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb);
 alter table storage.objects enable row level security;
 grant select,insert,update,delete on storage.objects to authenticated;`);
 for(const f of fs.readdirSync(path.join(repo,'supabase/migrations')).filter(f=>f.endsWith('.sql')).sort()){
  try{await db.query(fs.readFileSync(path.join(repo,'supabase/migrations',f),'utf8'));}catch(e){throw new Error('Migration '+f+': '+e.message);}
 }
 await db.query(`insert into organizaciones(id,nombre,slug) values($1,'Synthetic A','audit-a'),($2,'Synthetic B','audit-b');`,[id(1),id(2)]);
 await db.query(`insert into torneos(id,organizacion_id,nombre,temporada,estado) values($1,$2,'A','2027','en_juego'),($3,$4,'B','2027','borrador'),($5,$2,'A2','2027','en_juego');`,[id(11),id(1),id(12),id(2),id(13)]);
 for(const [c,t] of [[21,11],[22,12],[23,13]])await db.query('insert into categorias(id,torneo_id,nombre) values($1,$2,$3)',[id(c),id(t),'Same category']);
 for(const [e,c,n] of [[31,21,'Own'],[32,21,'Other'],[33,21,'Third'],[34,22,'Own'],[35,23,'Own']])await db.query('insert into equipos(id,categoria_id,nombre) values($1,$2,$3)',[id(e),id(c),n]);
 for(const [u,role] of [[41,'asociacion'],[42,'delegado'],[43,'asociacion']])await db.query('insert into app_users(id,auth_user_id,organizacion_id,display_name,role) values($1,$1,$2,$3,$4)',[id(u),id(1),'synthetic',role]);
 await db.query(`insert into app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,equipo_id,can_load_results,can_load_documents) values($1,$2,$3,$4,$5,true,true)`,[id(42),id(1),id(11),id(21),id(31)]);
 await db.query(`insert into app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,can_correct_results,can_manage_tournaments,can_review_documents) values($1,$2,$3,$4,true,true,true)`,[id(41),id(1),id(11),id(21)]);
 for(const [m,c,l,v] of [[51,21,'Own','Other'],[52,21,'Other','Third'],[53,22,'Own','Other'],[54,23,'Own','Other']])await db.query('insert into partidos(id,categoria_id,local,visitante) values($1,$2,$3,$4)',[id(m),id(c),l,v]);
 async function as(u,sql,args=[]){await db.query('begin');try{await db.query('set local role authenticated');await db.query("select set_config('request.jwt.claim.sub',$1,true)",[id(u)]);return await db.query(sql,args);}finally{await db.query('rollback');}}
 const save=(u,m)=>as(u,'select (apdb_save_result($1,80,70)).id',[id(m)]);
 const baseline={crossOrganizationResult:(await save(41,53)).rowCount===1,otherTeamResult:(await save(42,52)).rowCount===1,
  roleOnlySchedule:(await as(43,'select (apdb_admin_actor_for_category($1)).id',[id(21)])).rowCount===1,
  crossTournamentCorrection:(await as(41,"select (apdb_association_update_result($1,80,70,'jugado','audit')).id",[id(54)])).rowCount===1};
 assert.ok(Object.values(baseline).every(Boolean),'Baseline exploit no longer reproducible; review expectations');
 await db.query('begin');await db.query('set local role anon');const draft=await db.query('select id from torneos where id=$1',[id(12)]);await db.query('rollback');assert.equal(draft.rowCount,1);baseline.publicDraftVisible=true;
 const patch=path.join(repo,'supabase/patches/front-e-result-scope-review.sql');
 let fixed=null;
 if(fs.existsSync(patch)){
  await db.query(fs.readFileSync(patch,'utf8'));
  let negative=0;for(const fn of [()=>save(41,53),()=>save(42,52),()=>save(42,54),()=>save(43,51),()=>as(43,'select (apdb_admin_actor_for_category($1)).id',[id(21)]),()=>as(41,"select (apdb_association_update_result($1,80,70,'jugado','audit')).id",[id(54)])]){await assert.rejects(fn);negative++;}
  assert.equal((await save(42,51)).rowCount,1);assert.equal((await save(41,51)).rowCount,1);
  assert.equal((await as(41,'select (apdb_admin_actor_for_category($1)).id',[id(21)])).rowCount,1);
  await assert.rejects(()=>as(42,'select apdb_save_result($1,-1,70)',[id(51)]),/APDB_INVALID_SPORT_RESULT/);
  await assert.rejects(()=>as(42,'select apdb_save_result($1,70,70)',[id(51)]),/APDB_INVALID_SPORT_RESULT/);
  assert.equal((await as(41,"select (apdb_association_update_result($1,81,70,'jugado','audit')).id",[id(51)])).rowCount,1);
  await db.query('update app_users set active=false where id=$1',[id(42)]);
  await assert.rejects(()=>save(42,51),/APDB_AUTH_REQUIRED/);
  await db.query('update app_users set active=true where id=$1',[id(42)]);
  fixed={negative,positive:3,additionalNegative:3,authorizedCorrection:true};
 }
 // Actual PostgreSQL helper/RLS checks; no Storage HTTP or signed-URL claim.
 const own=await as(42,'select apdb_document_scope_allowed($1,$2,$3,$4,false) ok',[id(1),id(11),id(21),id(31)]);assert.equal(own.rows[0].ok,true);
 let docNegative=0;for(const scope of [[1,11,21,32],[2,12,22,34],[1,13,23,35]]){const r=await as(42,'select apdb_document_scope_allowed($1,$2,$3,$4,false) ok',scope.map(id));assert.equal(r.rows[0].ok,false);docNegative++;}
 // Populate both tenants and another team: empty-result assertions must not be vacuous.
 for(const [n,o,t,c,e] of [[1,1,11,21,31],[2,1,11,21,32],[3,2,12,22,34],[4,1,13,23,35]]){
  await db.query("insert into document_requirements(id,organizacion_id,torneo_id,categoria_id,nombre,scope) values($1,$2,$3,$4,'synthetic medical','player')",[id(60+n),id(o),id(t),id(c)]);
  await db.query("insert into team_players(id,organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre,nombre) values($1,$2,$3,$4,$5,'synthetic','synthetic')",[id(70+n),id(o),id(t),id(c),id(e)]);
  const storagePath='audit-'+(o===1?'a':'b')+'/2027/same-category/'+id(e)+'/jugadores/'+id(70+n)+'/'+id(60+n)+'/fixture.pdf';
  await db.query("insert into player_documents(id,player_id,requirement_id,organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre,storage_path) values($1,$2,$3,$4,$5,$6,$7,'synthetic',$8)",[id(80+n),id(70+n),id(60+n),id(o),id(t),id(c),id(e),storagePath]);
  await db.query("insert into storage.objects(bucket_id,name) values('documentos',$1)",[storagePath]);
 }
 assert.equal((await as(42,'select * from apdb_list_player_documents($1)',[id(21)])).rowCount,1);
 assert.equal((await as(41,'select * from apdb_list_player_documents($1)',[id(21)])).rowCount,2);
 for(const c of [22,23])assert.equal((await as(42,'select * from apdb_list_player_documents($1)',[id(c)])).rowCount,0);
 assert.equal((await as(42,'select * from storage.objects')).rowCount,1);
 assert.equal((await as(41,'select * from storage.objects')).rowCount,2);
 await assert.rejects(()=>as(42,"insert into storage.objects(bucket_id,name) values('documentos',$1)",['audit-b/2027/same-category/'+id(34)+'/jugadores/'+id(73)+'/'+id(63)+'/foreign.pdf']));
 assert.equal((await as(42,"update storage.objects set name='overwrite'")).rowCount,0);
 assert.equal((await as(42,'delete from storage.objects')).rowCount,0);
 await assert.rejects(()=>as(42,'select * from v_player_documents_admin'));
 for(const p of ['audit-b/2027/same-category/'+id(34)+'/fake/file.pdf','audit-a/2027/same-category/'+id(32)+'/fake/file.pdf','../escape','audit-a//bad']){const r=await as(42,"select apdb_storage_path_allowed($1,'read') ok",[p]);assert.equal(r.rows[0].ok,false);docNegative++;}
 await assert.rejects(()=>as(42,'update partidos set puntos_local=99 where id=$1',[id(51)]));
 const report={engine:run('postgres',['--version']).trim(),synthetic:true,baseline,fixed,documentNegative:docNegative,documentRows:{delegateOwn:1,associationOwn:2,foreignCategoriesDenied:2},storage:{delegateOwn:1,associationOwn:2,foreignInsertDenied:true,updateDenied:true,deleteDenied:true},privateViewDenied:true,directUpdateDenied:true,limitations:['auth.uid fixture; no GoTrue/JWT verification','Storage policy SQL only; no Storage HTTP','no remote state observed']};
 console.log(JSON.stringify(report,null,2));
 fs.mkdirSync(path.join(repo,'audit-output'),{recursive:true});fs.writeFileSync(path.join(repo,'audit-output/front-e-pg.json'),JSON.stringify(report,null,2));
})().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(async()=>{
 if(db)await db.end();if(started)run('pg_ctl',['-D',data,'-m','fast','-w','stop']);
 const actual=fs.realpathSync(tmp);assert.ok(actual.startsWith(fs.realpathSync(os.tmpdir())+path.sep)&&path.basename(actual).startsWith('apdb-front-e-'));fs.rmSync(actual,{recursive:true});
});
