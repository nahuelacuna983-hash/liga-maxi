-- Restores the captured destination, never an assumed baseline. Keep access closed.
begin;
set local lock_timeout='5s';
do $rollback$ declare r record; item text; rel text; rolesql text; saved text[]; expected text; observed text; begin
 if current_setting('apdb.allow_rollback',true) is distinct from 'reviewed-closed-access' then raise exception 'APDB_ROLLBACK_APPROVAL_REQUIRED'; end if;
 select restoration,post_fingerprint into saved,expected from apdb_release_backup.efg_snapshot where id='efg-v1' for update;
 if saved is null then raise exception 'APDB_ROLLBACK_SNAPSHOT_MISSING'; end if;
 select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex') into observed;
 if observed is distinct from expected then raise exception 'APDB_ROLLBACK_SCHEMA_DRIFT'; end if;
 for r in select tablename,policyname from pg_policies where schemaname='public' and tablename=any(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']) loop execute format('drop policy %I on public.%I',r.policyname,r.tablename); end loop;
 foreach rel in array array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos'] loop
  for r in select distinct grantee from (select (aclexplode(coalesce(c.relacl,acldefault('r',c.relowner)))).grantee from pg_class c where c.oid=('public.'||rel)::regclass union select (aclexplode(a.attacl)).grantee from pg_attribute a where a.attrelid=('public.'||rel)::regclass and a.attacl is not null) roles loop
   rolesql:=case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end;
   execute format('revoke all on public.%I from %s',rel,rolesql);
   for item in select attname from pg_attribute where attrelid=('public.'||rel)::regclass and attnum>0 and not attisdropped loop execute format('revoke all(%I) on public.%I from %s',item,rel,rolesql); end loop;
  end loop;
 end loop;
 for r in select p.oid::regprocedure::text signature,x.grantee from pg_proc p cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x where p.pronamespace='public'::regnamespace and p.proname=any(array['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category','apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match']) loop
  execute format('revoke all on function %s from %s',r.signature,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end);
 end loop;
 foreach item in array saved loop execute item; end loop;
 drop function public.apdb_list_sports_admin(text,uuid);
drop function public.apdb_set_tournament_publication(uuid,boolean,text);
drop function public.apdb_set_playoff_result(uuid,integer,integer);
drop function public.apdb_sports_read_allowed(uuid,uuid);
drop function public.apdb_sports_scope_allowed(uuid,text,text,text);
 -- Keep publication flags, results, documents, backup and audit events for recovery.
end $rollback$;
commit;