 const rehearsal=require('../../tools/front-g/local-rehearsal.cjs');
 await db.query(fs.readFileSync(path.join(repo,'supabase/candidates/front-g/00-preflight-readonly.sql'),'utf8'));
 const saved=await rehearsal.snapshot(db);await rehearsal.apply(db);
 await db.query("insert into apdb_playoff_result_events(partido_id,categoria_id,actor_id,before_result,after_result) values($1,$2,$3,'{}','{}')",[id(99),id(21),id(41)]);
 await rehearsal.rollback(db,saved);
 assert.deepEqual(await rehearsal.snapshot(db),saved);
 assert.equal((await db.query('select count(*)::int n from partidos')).rows[0].n,4);
 assert.equal((await db.query('select count(*)::int n from apdb_playoff_result_events')).rows[0].n,1);
 await rehearsal.apply(db);await rehearsal.apply(db);
 let positive=0,negative=0;
 const ok=async(fn)=>{const r=await fn();positive++;return r;};
 const deny=async(fn,pattern)=>{try {await assert.rejects(fn,pattern);} catch(e){e.message='Negative check '+negative+': '+e.message;throw e;}negative++;};
 const onboard=(u,t,c='Same category')=>as(u,'select * from apdb_ensure_tournament_category_teams($1,$2,$3,$4::jsonb)',[t,'2027',c,JSON.stringify(['Own','New synthetic'])]);
 assert.equal((await ok(()=>onboard(41,'A'))).rows[0].tournament_id,id(11));
 for(const args of [[41,'A2'],[41,'B'],[43,'A'],[42,'A'],[41,'New tournament'],[41,'A','Unassigned category']])await deny(()=>onboard(...args),/42501|FORBIDDEN|sin permiso/);
 for(const [u,flag,tor,cat] of [[44,'can_manage_tournaments',null,null],[45,'can_manage_tournaments',11,null],[46,'can_correct_results',11,21],[47,'can_manage_tournaments',11,21],[48,'can_load_results',11,21]]){
  await db.query("insert into app_users(id,auth_user_id,organizacion_id,display_name,role) values($1,$1,$2,'synthetic','asociacion')",[id(u),id(1)]);
  await db.query('insert into app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,'+flag+') values($1,$2,$3,$4,true)',[id(u),id(1),tor?id(tor):null,cat?id(cat):null]);
 }
 await ok(()=>onboard(44,'New tournament','New category'));await ok(()=>onboard(45,'A','New category'));await deny(()=>onboard(45,'A2'),/FORBIDDEN/);
 const structure=(u,c,extra={})=>as(u,'select * from apdb_upsert_playoff_match($1::jsonb)',[JSON.stringify({categoria_id:id(c),fase:'final',llave:'new',local:'Own',visitante:'Other',estado:'pendiente',...extra})]);
 await ok(()=>structure(47,21));await deny(()=>structure(46,21),/authorized/);await deny(()=>structure(47,22),/authorized/);await deny(()=>structure(47,23),/authorized/);
 await deny(()=>structure(47,21,{puntos_local:80,puntos_visitante:70}),/USE_PLAYOFF_RESULT/);
 for(const [p,c] of [[91,21],[92,22],[93,23]])await db.query("insert into playoff_matches(id,categoria_id,fase,llave,local,visitante,puntos_local,puntos_visitante,estado) values($1,$2,'final','persisted','Own','Other',80,70,'jugado')",[id(p),id(c)]);
 const result=(u,p,h=81,a=71)=>as(u,'select * from apdb_set_playoff_result($1,$2,$3)',[id(p),h,a]);
 const corrected=await ok(()=>result(46,91));assert.equal(corrected.rows[0].local,'Own');assert.equal(corrected.rows[0].llave,'persisted');assert.equal(corrected.rows[0].puntos_local,81);
 for(const [u,p] of [[47,91],[48,91],[46,92],[46,93],[42,91],[43,91]])await deny(()=>result(u,p),/FORBIDDEN|REQUIRED/);
 await deny(()=>result(46,91,-1,71),/INVALID/);
 await db.query('update playoff_matches set puntos_local=null,puntos_visitante=null where id=$1',[id(91)]);await ok(()=>result(48,91));
 const audit=await as(46,'select apdb_set_playoff_result($1,81,71); select count(*)::int n from apdb_playoff_result_events',[id(91)]).catch(e=>e);
 // Direct reads of audit table intentionally denied; event insertion checked as owner below.
 assert.ok(audit instanceof Error);negative++;
 await db.query('begin');
 try {
  await db.query('set local role authenticated');await db.query("select set_config('request.jwt.claim.sub',$1,true)",[id(46)]);
  await db.query('select apdb_set_playoff_result($1,81,71)',[id(91)]);
  await db.query('reset role');
  const event=await db.query('select actor_id,after_result from apdb_playoff_result_events where partido_id=$1',[id(91)]);assert.equal(event.rowCount,1);assert.equal(event.rows[0].actor_id,id(46));assert.equal(event.rows[0].after_result.puntos_local,81);positive++;
 } finally {await db.query('rollback');}
 const signature=await db.query("select pg_get_function_identity_arguments(oid) args from pg_proc where proname='apdb_set_playoff_result'");assert.ok(!signature.rows[0].args.includes('json'));positive++;
 const publish=(u,t,vis,state)=>as(u,'select apdb_set_tournament_publication($1,$2,$3)',[id(t),vis,state]);
 await ok(()=>publish(45,11,true,'publicado'));
 for(const args of [[41,11,true,'publicado'],[45,12,true,'publicado'],[45,13,true,'publicado'],[43,11,true,'publicado'],[45,11,true,'borrador']])await deny(()=>publish(...args),/FORBIDDEN|INVALID/);
 const metadata=(u,c)=>as(u,"select apdb_list_sports_admin('partidos',$1)",[id(c)]);
 await ok(()=>metadata(41,21));for(const args of [[41,22],[41,23],[42,21],[43,21]])await deny(()=>metadata(...args),/FORBIDDEN/);
 await deny(()=>as(41,'select cargado_por from partidos'),/permission denied/);
 async function anon(sql,args=[]){await db.query('begin');try{await db.query('set local role anon');return await db.query(sql,args);}finally{await db.query('rollback');}}
 await db.query("update torneos set estado='borrador',public_visible=false");
 assert.equal((await anon('select id from torneos')).rowCount,0);negative++;
 assert.equal((await as(41,'select id from torneos')).rowCount,1);positive++;
 assert.equal((await as(42,'select id from torneos')).rowCount,1);positive++;
 assert.equal((await as(42,'select id from categorias')).rows[0].id,id(21));positive++;
 assert.equal((await as(42,'select id from partidos where categoria_id=$1',[id(22)])).rowCount,0);negative++;
 await db.query("update torneos set estado='finalizado',public_visible=true where id=$1",[id(12)]);
 assert.equal((await anon('select id from torneos')).rowCount,1);positive++;
 assert.equal((await anon('select id from partidos')).rowCount,1);positive++;
 await deny(()=>anon('select cargado_por from partidos'),/permission denied/);
 await ok(()=>save(42,51));await deny(()=>save(42,52),/FORBIDDEN/);await deny(()=>save(41,53),/FORBIDDEN/);
