begin transaction read only;
select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex') as approved_catalog_fingerprint;
-- REVIEW ONLY. Execute against a hosted target only after explicit authorization.
-- Returns schema/contracts and aggregate inconsistencies; no credentials or user rows.

select version();
select proname,pg_get_function_identity_arguments(oid) arguments,pg_get_function_result(oid) result,
 pg_get_userbyid(proowner) owner,proacl,pg_get_functiondef(oid) definition
from pg_proc where pronamespace='public'::regnamespace and proname in (
 'apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category',
 'apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match',
 'apdb_document_scope_allowed','apdb_storage_path_allowed');
select schemaname,tablename,policyname,roles,cmd,qual,with_check from pg_policies
where schemaname in ('public','storage') order by schemaname,tablename,policyname;
select table_name,grantee,privilege_type from information_schema.role_table_grants
where table_schema='public' and grantee in ('anon','authenticated') order by table_name,grantee,privilege_type;
select table_name,column_name,grantee,privilege_type from information_schema.role_column_grants
where table_schema='public' and grantee in ('anon','authenticated') order by table_name,column_name,grantee;
select estado,count(*) from public.torneos group by estado;
select count(*) as schedules_with_wrong_category from public.match_schedules s
join public.partidos p on p.id=s.partido_id where s.categoria_id<>p.categoria_id;
select count(*) as duplicate_team_names from (
 select categoria_id,nombre from public.equipos group by categoria_id,nombre having count(*)>1
) duplicates;
select count(*) as delegates_with_incomplete_sports_scope from public.app_users u
join public.app_user_permissions p on p.user_id=u.id
where u.active and u.role='delegado' and p.can_load_results
and (p.torneo_id is null or p.categoria_id is null or p.equipo_id is null);
select count(*) as orphan_permission_scopes from public.app_user_permissions p
left join public.torneos t on t.id=p.torneo_id
left join public.categorias c on c.id=p.categoria_id
left join public.equipos e on e.id=p.equipo_id
where (p.torneo_id is not null and (t.id is null or t.organizacion_id<>p.organizacion_id))
or (p.categoria_id is not null and (c.id is null or (p.torneo_id is not null and c.torneo_id<>p.torneo_id)))
or (p.equipo_id is not null and (e.id is null or (p.categoria_id is not null and e.categoria_id<>p.categoria_id)));

select u.role,p.can_view,p.can_manage_tournaments,p.can_correct_results,p.can_load_results,
 p.can_load_documents,p.can_review_documents,p.can_manage_users,p.can_emergency_override,
 p.torneo_id is null as organization_wide,
 p.categoria_id is null as tournament_wide,p.equipo_id is null as not_team_restricted,count(*) assignments
from public.app_users u join public.app_user_permissions p on p.user_id=u.id where u.active
 group by u.role,p.can_view,p.can_manage_tournaments,p.can_correct_results,p.can_load_results,p.can_load_documents,p.can_review_documents,p.can_manage_users,p.can_emergency_override,(p.torneo_id is null),(p.categoria_id is null),(p.equipo_id is null);
rollback;
