'use strict';
// Generates review artifacts from the already tested candidate; never connects to a database.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const dir='supabase/candidates/staging-review';
const generated=fs.readdirSync(dir).find(f=>/^\d+_apdb_efg_staging_compatibility\.sql$/.test(f));if(!generated)throw Error('Create skeleton with supabase migration new first');
const tables="array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']";
const functions="array['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category','apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match']";
const additions=['apdb_sports_scope_allowed(uuid,text,text,text)','apdb_sports_read_allowed(uuid,uuid)','apdb_set_playoff_result(uuid,integer,integer)','apdb_set_tournament_publication(uuid,boolean,text)','apdb_list_sports_admin(text,uuid)'];
const fingerprint=`select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex')`;
fs.writeFileSync(dir+'/preflight-readonly.sql','begin transaction read only;\n'+fingerprint+' as approved_catalog_fingerprint;\n'+fs.readFileSync('supabase/candidates/front-g/00-preflight-readonly.sql','utf8').replace(/^begin transaction read only;\s*$/gmi,'').replace(/^rollback;\s*$/gmi,'')+`
select u.role,p.can_view,p.can_manage_tournaments,p.can_correct_results,p.can_load_results,
 p.can_load_documents,p.can_review_documents,p.can_manage_users,p.can_emergency_override,
 p.torneo_id is null as organization_wide,
 p.categoria_id is null as tournament_wide,p.equipo_id is null as not_team_restricted,count(*) assignments
from public.app_users u join public.app_user_permissions p on p.user_id=u.id where u.active
 group by u.role,p.can_view,p.can_manage_tournaments,p.can_correct_results,p.can_load_results,p.can_load_documents,p.can_review_documents,p.can_manage_users,p.can_emergency_override,(p.torneo_id is null),(p.categoria_id is null),(p.equipo_id is null);
rollback;\n`);
const guard=`do $guard$ declare observed text; begin
 if not exists(select 1 from pg_roles where rolname=current_user and (rolbypassrls or rolsuper)) then raise exception 'APDB_MIGRATION_OWNER_REVIEW_REQUIRED'; end if;
 if to_regnamespace('apdb_release_backup') is not null then raise exception 'APDB_BACKUP_NAMESPACE_COLLISION'; end if;
 if current_setting('server_version_num')::int/10000<>17 then raise exception 'APDB_REVIEW_PG_VERSION'; end if;
 ${fingerprint} into observed;
 if observed is distinct from current_setting('apdb.approved_fingerprint',true) then raise exception 'APDB_REVIEW_DRIFT_OR_NO_APPROVAL'; end if;
 if coalesce(current_setting('apdb.backup_receipt_sha256',true),'') !~ '^[a-f0-9]{64}$' then raise exception 'APDB_BACKUP_RECEIPT_REQUIRED'; end if;
 if exists(select 1 from pg_class where oid in(select ('public.'||x)::regclass from unnest(${tables}) x) and not relrowsecurity) then raise exception 'APDB_RLS_DISABLED'; end if;
 if exists(select 1 from pg_attribute where attrelid='public.torneos'::regclass and attname='public_visible' and not attisdropped)
 or to_regclass('public.apdb_playoff_result_events') is not null then raise exception 'APDB_ALREADY_OR_PARTIALLY_MIGRATED'; end if;
 ${additions.map(sig=>`if to_regprocedure('public.${sig}') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;`).join('\n')}
 if exists(select 1 from public.app_user_permissions p join public.app_users u on u.id=p.user_id where u.active and u.role in ('asociacion','admin_general') and (p.can_manage_tournaments or p.can_correct_results or p.can_load_results) and (not p.can_view or p.equipo_id is not null)) then raise exception 'APDB_ASSOCIATION_SCOPE_REVIEW_REQUIRED'; end if;
 if exists(select 1 from public.app_user_permissions p join public.app_users u on u.id=p.user_id where u.active and u.role='delegado' and p.can_load_results and (not p.can_view or p.torneo_id is null or p.categoria_id is null or p.equipo_id is null)) then raise exception 'APDB_DELEGATE_SCOPE_REVIEW_REQUIRED'; end if;
end $guard$;`;
const snapshot=`create schema if not exists apdb_release_backup;
revoke all on schema apdb_release_backup from public,anon,authenticated;
create table if not exists apdb_release_backup.efg_snapshot(id text primary key,restoration text[] not null,pre_fingerprint text not null,post_fingerprint text,storage_policy_fingerprint text not null,backup_receipt text not null,created_at timestamptz not null default now());
revoke all on apdb_release_backup.efg_snapshot from public,anon,authenticated;
do $snapshot$ declare commands text[]:='{}'; r record; rel text; role_name text; begin
 if exists(select 1 from apdb_release_backup.efg_snapshot where id='efg-v1') then raise exception 'APDB_SNAPSHOT_ALREADY_EXISTS'; end if;
 for r in select oid::regprocedure::text signature,pg_get_functiondef(oid) def,pg_get_userbyid(proowner) owner from pg_proc where pronamespace='public'::regnamespace and proname=any(${functions}) order by proname loop
  commands:=array_append(commands,r.def);commands:=array_append(commands,format('alter function %s owner to %I',r.signature,r.owner));
 end loop;
 for rel in select unnest(${tables}) loop
  -- Grant restoration is exact for all explicit table/column grantees, including PUBLIC.
  for r in select distinct grantee from (
   select (aclexplode(coalesce(c.relacl,acldefault('r',c.relowner)))).grantee from pg_class c where c.oid=('public.'||rel)::regclass
   union select (aclexplode(a.attacl)).grantee from pg_attribute a where a.attrelid=('public.'||rel)::regclass and a.attacl is not null
  ) roles loop
   role_name:=case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end;
   commands:=array_append(commands,format('revoke all on public.%I from %s',rel,role_name));
   for r in select attname from pg_attribute where attrelid=('public.'||rel)::regclass and attnum>0 and not attisdropped loop
    commands:=array_append(commands,format('revoke all(%I) on public.%I from %s',r.attname,rel,role_name));
   end loop;
  end loop;
  for r in select x.* from pg_class c cross join lateral aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x where c.oid=('public.'||rel)::regclass loop
   commands:=array_append(commands,format('grant %s on public.%I to %s%s',r.privilege_type,rel,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end,case when r.is_grantable then ' with grant option' else '' end));
  end loop;
  for r in select a.attname,x.* from pg_attribute a cross join lateral aclexplode(a.attacl) x where a.attrelid=('public.'||rel)::regclass and a.attacl is not null loop
   commands:=array_append(commands,format('grant %s(%I) on public.%I to %s%s',r.privilege_type,r.attname,rel,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end,case when r.is_grantable then ' with grant option' else '' end));
  end loop;
 end loop;
 for r in select p.oid::regprocedure::text signature,x.* from pg_proc p cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x where p.pronamespace='public'::regnamespace and p.proname=any(${functions}) loop
  commands:=array_append(commands,format('grant %s on function %s to %s%s',r.privilege_type,r.signature,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end,case when r.is_grantable then ' with grant option' else '' end));
 end loop;
 for r in select * from pg_policies where schemaname='public' and tablename=any(${tables}) order by tablename,policyname loop
  commands:=array_append(commands,format('create policy %I on public.%I as %s for %s to %s%s%s',r.policyname,r.tablename,r.permissive,r.cmd,(select string_agg(case when name='public' then 'PUBLIC' else quote_ident(name) end,',') from unnest(r.roles) name),case when r.qual is null then '' else ' using ('||r.qual||')' end,case when r.with_check is null then '' else ' with check ('||r.with_check||')' end));
 end loop;
 insert into apdb_release_backup.efg_snapshot values('efg-v1',commands,current_setting('apdb.approved_fingerprint'),null,
 encode(sha256(convert_to(coalesce((select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname)::text from pg_policies x where x.schemaname='storage'),'[]'),'UTF8')),'hex'),
 current_setting('apdb.backup_receipt_sha256'),now());
end $snapshot$;`;
const hardening=`-- Restrictive policies survive differently named permissive policies in the target.
do $policies$ declare rel text; predicate text; col text; begin
 foreach rel in array ${tables} loop
  predicate:=case rel when 'torneos' then 'public.apdb_sports_read_allowed(id)' when 'categorias' then 'public.apdb_sports_read_allowed(torneo_id,id)' when 'fixtures_publicos' then 'false' else 'exists(select 1 from public.categorias c where c.id=categoria_id and public.apdb_sports_read_allowed(c.torneo_id,c.id))' end;
  execute format('create policy efg_visibility_guard on public.%I as restrictive for select to anon,authenticated using (%s)',rel,predicate);
 end loop;
 foreach rel in array array['partidos','match_schedules','playoff_matches'] loop
  execute format('revoke select on public.%I from PUBLIC,anon,authenticated',rel);
  for col in select attname from pg_attribute where attrelid=('public.'||rel)::regclass and attnum>0 and not attisdropped loop
   execute format('revoke select(%I) on public.%I from PUBLIC,anon,authenticated',col,rel);
  end loop;
 end loop;
end $policies$;
`+fs.readFileSync('supabase/candidates/front-g/04-results-publication-reads.sql','utf8').split('\n').filter(line=>line.startsWith('grant select(')).map(line=>line.replace('to authenticated;','to anon,authenticated;')).join('\n')+`
revoke all on function public.apdb_ensure_tournament_category_teams(text,text,text,jsonb) from public,anon;
grant execute on function public.apdb_ensure_tournament_category_teams(text,text,text,jsonb) to authenticated;
-- Fix definer lookup order without changing signatures or privileges.
alter function public.apdb_save_result(uuid,integer,integer) set search_path=public,auth,pg_temp;
alter function public.apdb_association_update_result(uuid,integer,integer,text,text) set search_path=public,auth,pg_temp;
alter function public.apdb_admin_actor_for_category(uuid) set search_path=public,auth,pg_temp;
alter function public.apdb_upsert_playoff_match(jsonb) set search_path=public,auth,pg_temp;
`;

const bodies=[1,2,3,4].map(n=>{const f=fs.readdirSync('supabase/candidates/front-g').find(f=>f.startsWith('0'+n+'-'));return fs.readFileSync('supabase/candidates/front-g/'+f,'utf8').replace(/^begin;\s*$/gmi,'').replace(/^commit;\s*$/gmi,'');}).join('\n');
let migration='-- Generated review proposal; no base migrations and no automatic remote execution.\nbegin;\nset local lock_timeout=\'5s\';\nset local statement_timeout=\'60s\';\n'+guard+'\n'+snapshot+'\n'+bodies+'\n'+hardening+`\ndo $post$ declare value text; begin ${fingerprint} into value; update apdb_release_backup.efg_snapshot set post_fingerprint=value where id='efg-v1'; end $post$;\ncommit;\n`;
const postflight=fs.readFileSync(dir+'/postflight-readonly.sql','utf8').replace(/^begin transaction read only;\s*$/gmi,'').replace(/^rollback;\s*$/gmi,'');
migration=migration.replace(/\ncommit;\n$/, '\n'+postflight+'\ncommit;\n');
fs.writeFileSync(dir+'/'+generated,migration);
const rollback=`-- Restores the captured destination, never an assumed baseline. Keep access closed.
begin;
set local lock_timeout='5s';
do $rollback$ declare r record; item text; rel text; rolesql text; saved text[]; expected text; observed text; begin
 if current_setting('apdb.allow_rollback',true) is distinct from 'reviewed-closed-access' then raise exception 'APDB_ROLLBACK_APPROVAL_REQUIRED'; end if;
 select restoration,post_fingerprint into saved,expected from apdb_release_backup.efg_snapshot where id='efg-v1' for update;
 if saved is null then raise exception 'APDB_ROLLBACK_SNAPSHOT_MISSING'; end if;
 ${fingerprint} into observed;
 if observed is distinct from expected then raise exception 'APDB_ROLLBACK_SCHEMA_DRIFT'; end if;
 for r in select tablename,policyname from pg_policies where schemaname='public' and tablename=any(${tables}) loop execute format('drop policy %I on public.%I',r.policyname,r.tablename); end loop;
 foreach rel in array ${tables} loop
  for r in select distinct grantee from (select (aclexplode(coalesce(c.relacl,acldefault('r',c.relowner)))).grantee from pg_class c where c.oid=('public.'||rel)::regclass union select (aclexplode(a.attacl)).grantee from pg_attribute a where a.attrelid=('public.'||rel)::regclass and a.attacl is not null) roles loop
   rolesql:=case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end;
   execute format('revoke all on public.%I from %s',rel,rolesql);
   for item in select attname from pg_attribute where attrelid=('public.'||rel)::regclass and attnum>0 and not attisdropped loop execute format('revoke all(%I) on public.%I from %s',item,rel,rolesql); end loop;
  end loop;
 end loop;
 for r in select p.oid::regprocedure::text signature,x.grantee from pg_proc p cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x where p.pronamespace='public'::regnamespace and p.proname=any(${functions}) loop
  execute format('revoke all on function %s from %s',r.signature,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end);
 end loop;
 foreach item in array saved loop execute item; end loop;
 ${additions.slice().reverse().map(sig=>`drop function public.${sig};`).join('\n')}
 -- Keep publication flags, results, documents, backup and audit events for recovery.
end $rollback$;
commit;`;
fs.writeFileSync(dir+'/rollback.sql',rollback);
fs.writeFileSync(dir+'/fingerprint-query.sql',fingerprint+';\n');
fs.writeFileSync(dir+'/source-manifest.json',JSON.stringify({migration:generated,sourceCandidate:'de2e4ccc097a4f718535d7e163cb990b784ce2d9',sha256:crypto.createHash('sha256').update(migration).digest('hex'),mode:'review-only; explicit preflight fingerprint and backup receipt required'},null,2)+'\n');
module.exports={fingerprint,tables,functions,additions};
