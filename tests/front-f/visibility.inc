 await db.query(fs.readFileSync(path.join(repo,'supabase/patches/front-e-result-scope-review.sql'),'utf8'));
 const patch=fs.readFileSync(path.join(repo,'supabase/patches/front-f-public-visibility-review.sql'),'utf8');
 await db.query(patch);await db.query(patch);
 async function anon(sql,args=[]){await db.query('begin');try{await db.query('set local role anon');return await db.query(sql,args);}finally{await db.query('rollback');}}
 let positive=0,negative=0;
 const scopes=[[11,21,31,51],[12,22,34,53],[13,23,35,54]];
 for(const [t,c,e,m] of scopes){
  await db.query('insert into fechas(categoria_id,numero) values($1,1)',[id(c)]);
  await db.query("insert into match_schedules(partido_id,categoria_id,local,visitante,observacion) values($1,$2,'Own','Other','private note')",[id(m),id(c)]);
  await db.query("insert into playoff_matches(categoria_id,fase,llave,local,visitante,observacion) values($1,'final','1','Own','Other','private note')",[id(c)]);
 }
 const tables=['categorias','equipos','fechas','partidos','match_schedules','playoff_matches'];
 // State alone is never publication consent. Draft remains hidden even if flag is true.
 for(const state of ['borrador','activo','publicado','en_juego','finalizado','unknown']){
  for(const visible of [false,true]){
   await db.query('update torneos set estado=$1,public_visible=$2 where id=$3',[state,visible,id(12)]);
   const expected=visible&&['publicado','en_juego','finalizado'].includes(state)?1:0;
   assert.equal((await anon('select id from torneos where id=$1',[id(12)])).rowCount,expected);
   expected?positive++:negative++;
   for(const table of tables){const col=table==='categorias'?'id':'categoria_id';assert.equal((await anon('select id from '+table+' where '+col+'=$1',[id(22)])).rowCount,expected);expected?positive++:negative++;}
  }
 }
 await db.query("update torneos set estado='borrador',public_visible=false");
 assert.equal((await as(41,'select id from torneos')).rowCount,1);positive++;
 assert.equal((await as(41,'select id from categorias')).rowCount,1);positive++;
 assert.equal((await as(42,'select id from torneos')).rowCount,0);negative++;
 assert.equal((await as(43,'select id from torneos')).rowCount,0);negative++;
 for(const table of tables){const col=table==='categorias'?'id':'categoria_id';assert.equal((await as(41,'select id from '+table+' where '+col+'=any($1)',[[id(22),id(23)]])).rowCount,0);negative++;}
 await db.query("update torneos set estado='publicado',public_visible=true where id=$1",[id(12)]);
 await assert.rejects(()=>anon('select cargado_por from partidos'),/permission denied/);negative++;
 await assert.rejects(()=>anon('select observacion from match_schedules'),/permission denied/);negative++;
 await assert.rejects(()=>anon('select observacion from playoff_matches'),/permission denied/);negative++;
 await db.query("insert into fixtures_publicos(categoria,data) values('Same category','{}')");
 await assert.rejects(()=>anon('select * from fixtures_publicos'),/permission denied/);negative++;
 await assert.rejects(()=>as(41,'select * from fixtures_publicos'),/permission denied/);negative++;
 // Actual current public projection is incompatible: must be updated before integration.
 await assert.rejects(()=>anon('select id,cargado_por,cargado_en from partidos'),/permission denied/);
 assert.equal((await anon('select id,nombre,slug from organizaciones')).rowCount,2);positive++;
 assert.equal((await save(42,51)).rowCount,1);positive++;
 await assert.rejects(()=>save(42,52),/APDB_RESULT_FORBIDDEN/);negative++;
 const report={synthetic:true,sportsPatchComposed:true,positive,negative,states:['borrador','activo','publicado','en_juego','finalizado','unknown'],explicitPublicationRequired:true,dependentTables:tables,anonymousInternalColumnsDenied:true,unscopedArchiveDenied:true,ownScopedAdminPreserved:true,currentFrontendProjectionNeedsUpdate:true,patchRepeatApplication:true,remoteState:'not observed'};
 fs.mkdirSync(path.join(repo,'audit-output'),{recursive:true});fs.writeFileSync(path.join(repo,'audit-output/front-f-visibility.json'),JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
