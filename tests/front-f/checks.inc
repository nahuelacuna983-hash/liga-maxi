 const names=['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category'];
 const catalog=()=>db.query("select proname,pg_get_function_identity_arguments(oid) args,pg_get_function_result(oid) result,proacl::text acl from pg_proc where pronamespace='public'::regnamespace and proname=any($1) order by proname",[names]);
 const before=(await catalog()).rows;
 const policies=()=>db.query('select * from pg_policies order by schemaname,tablename,policyname');
 const policyBefore=(await policies()).rows;
 const patch=fs.readFileSync(path.join(repo,'supabase/patches/front-e-result-scope-review.sql'),'utf8');
 await db.query(patch);await db.query(patch);
 assert.deepEqual((await catalog()).rows,before);assert.deepEqual((await policies()).rows,policyBefore);
 let positive=0,negative=0;
 for(const [state,home,away] of [['jugado',81,70],['administrativo_sin_puntos',0,0],['resolucion_local',20,0],['resolucion_visitante',0,20],['pendiente',null,null]]){
  const r=await as(41,'select (apdb_association_update_result($1,$2,$3,$4,$5)).estado_resultado state',[id(51),home,away,state,'synthetic']);assert.equal(r.rows[0].state,state);positive++;
 }
 const schedule=(u,c,m)=>as(u,'select (apdb_upsert_match_schedule($1::jsonb)).partido_id',[JSON.stringify({categoria_id:id(c),partido_id:id(m),categoria_nombre:'Same category',fecha_partido:'2027-03-10',hora:'20:00',estado:'pendiente'})]);
 assert.equal((await schedule(41,21,51)).rows[0].partido_id,id(51));positive++;
 for(const args of [[41,22,53],[41,23,54],[42,21,51],[43,21,51],[41,21,53]]){await assert.rejects(()=>schedule(...args));negative++;}
 const playoff=(u,c)=>as(u,'select (apdb_upsert_playoff_match($1::jsonb)).categoria_id',[JSON.stringify({categoria_id:id(c),categoria_nombre:'Same category',fase:'final',llave:'1',partido_numero:1,local:'Own',visitante:'Other',estado:'pendiente'})]);
 assert.equal((await playoff(41,21)).rows[0].categoria_id,id(21));positive++;
 for(const args of [[41,22],[41,23],[42,21],[43,21]]){await assert.rejects(()=>playoff(...args));negative++;}
 // Fresh empty category in the authorized tournament; exact category permission.
 await db.query("insert into categorias(id,torneo_id,nombre) values($1,$2,'New fixture')",[id(24),id(11)]);
 await db.query('insert into app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,can_manage_tournaments) values($1,$2,$3,$4,true)',[id(41),id(1),id(11),id(24)]);
 const fixture=(u,c)=>as(u,"select apdb_publish_fixture($1,'{}'::jsonb,$2::jsonb) n",[id(c),JSON.stringify([{local:'Own',visitante:'Other',jornada:1,fecha:'2027-03-10'}])]);
 assert.equal((await fixture(41,24)).rows[0].n,1);positive++;
 for(const args of [[41,22],[41,23],[42,24],[43,24]]){await assert.rejects(()=>fixture(...args));negative++;}
 // Historical category-only delegate fixture is intentionally incompatible.
 await db.query('update app_user_permissions set equipo_id=null where user_id=$1',[id(42)]);
 await assert.rejects(()=>save(42,51),/APDB_RESULT_FORBIDDEN/);negative++;
 // Separate entry point does not call the patched helper: probe scope on existing A2.
 const onboarding=await as(41,'select * from apdb_ensure_tournament_category_teams($1,$2,$3,$4::jsonb)',['A2','2027','Same category',JSON.stringify(['Own','New unauthorized team'])]);
 assert.equal(onboarding.rows[0].tournament_id,id(13));assert.equal(onboarding.rows[0].team_ids.length,2);assert.ok(onboarding.rows[0].team_ids.includes(id(35)));
 await db.query('update app_user_permissions set can_manage_tournaments=false where user_id=$1',[id(41)]);
 await assert.rejects(()=>playoff(41,21));negative++;
 const report={synthetic:true,engine:run('postgres',['--version']).trim(),rpcSignaturesAndGrantsUnchanged:true,rlsPoliciesUnchanged:true,patchRepeatApplication:true,positive,negative,administrativeOnboardingOutsideAssignedTournament:true,correctionOnlyAssociationDeniedPlayoffs:true,remoteState:'not observed',catalog:before};
 fs.mkdirSync(path.join(repo,'audit-output'),{recursive:true});fs.writeFileSync(path.join(repo,'audit-output/front-f-compatibility.json'),JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
