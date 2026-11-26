-- REVIEW ONLY. Execute against a hosted target only after explicit authorization.
-- Returns schema/contracts and aggregate inconsistencies; no credentials or user rows.
begin transaction read only;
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
rollback;
