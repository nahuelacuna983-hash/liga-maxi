-- Read-only catalog assertions. Does not replace authorized acceptance of real RPC/HTTP calls.
begin transaction read only;
do $checks$ declare n integer; principal text; object_name text; begin
 if not exists(select 1 from pg_attribute where attrelid='public.torneos'::regclass and attname='public_visible' and atttypid='boolean'::regtype and attnotnull and not attisdropped) then raise exception 'APDB_POSTFLIGHT_VISIBILITY_COLUMN'; end if;
 select count(*) into n from pg_policies where schemaname='public' and policyname='efg_visibility_guard' and permissive='RESTRICTIVE'
 and tablename=any(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']);
 if n<>8 or exists(select 1 from unnest(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']) t
 where not exists(select 1 from pg_policies p where p.schemaname='public' and p.tablename=t and p.policyname='efg_visibility_guard' and p.permissive='RESTRICTIVE' and p.qual is not null)) then raise exception 'APDB_POSTFLIGHT_RESTRICTIVE_POLICIES'; end if;
 if exists(select 1 from public.torneos where public_visible) then raise exception 'APDB_POSTFLIGHT_UNAUTHORIZED_PUBLICATION'; end if;
 if exists(select 1 from public.match_schedules s join public.partidos p on p.id=s.partido_id where s.categoria_id<>p.categoria_id) then raise exception 'APDB_POSTFLIGHT_SCHEDULE_CATEGORY_DRIFT'; end if;
 if exists(select 1 from (select categoria_id,nombre from public.equipos group by categoria_id,nombre having count(*)>1) d) then raise exception 'APDB_POSTFLIGHT_AMBIGUOUS_TEAM_NAMES'; end if;
 foreach principal in array array['anon','authenticated'] loop
  if has_column_privilege(principal,'public.partidos','cargado_por','SELECT')
   or has_column_privilege(principal,'public.partidos','cargado_en','SELECT')
   or has_column_privilege(principal,'public.match_schedules','informado_por','SELECT')
   or has_column_privilege(principal,'public.match_schedules','informado_en','SELECT')
   or has_column_privilege(principal,'public.match_schedules','confirmado_por','SELECT')
   or has_column_privilege(principal,'public.match_schedules','confirmado_en','SELECT')
   or has_column_privilege(principal,'public.match_schedules','observacion','SELECT')
   or has_column_privilege(principal,'public.playoff_matches','observacion','SELECT') then raise exception 'APDB_POSTFLIGHT_INTERNAL_COLUMN_GRANT'; end if;
  if has_table_privilege(principal,'public.apdb_playoff_result_events','SELECT')
   or has_schema_privilege(principal,'apdb_release_backup','USAGE') then raise exception 'APDB_POSTFLIGHT_PRIVATE_BACKUP_OR_AUDIT'; end if;
 end loop;
 if not has_function_privilege('anon','public.apdb_sports_read_allowed(uuid,uuid)','EXECUTE') then raise exception 'APDB_POSTFLIGHT_PUBLIC_POLICY_HELPER'; end if;
 foreach object_name in array array[
 'public.apdb_save_result(uuid,integer,integer)',
 'public.apdb_association_update_result(uuid,integer,integer,text,text)',
 'public.apdb_admin_actor_for_category(uuid)',
 'public.apdb_ensure_tournament_category_teams(text,text,text,jsonb)',
 'public.apdb_upsert_playoff_match(jsonb)',
 'public.apdb_sports_scope_allowed(uuid,text,text,text)',
 'public.apdb_set_playoff_result(uuid,integer,integer)',
 'public.apdb_set_tournament_publication(uuid,boolean,text)',
 'public.apdb_list_sports_admin(text,uuid)'] loop
  if has_function_privilege('anon',object_name,'EXECUTE') or not has_function_privilege('authenticated',object_name,'EXECUTE') then raise exception 'APDB_POSTFLIGHT_RPC_GRANT: %',object_name; end if;
  if not (select prosecdef from pg_proc where oid=object_name::regprocedure) then raise exception 'APDB_POSTFLIGHT_DEFINER: %',object_name; end if;
 end loop;
 if not exists(select 1 from apdb_release_backup.efg_snapshot s where id='efg-v1' and post_fingerprint is not null and
 storage_policy_fingerprint=encode(sha256(convert_to(coalesce((select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname)::text from pg_policies x where x.schemaname='storage'),'[]'),'UTF8')),'hex')) then raise exception 'APDB_POSTFLIGHT_STORAGE_OR_SNAPSHOT'; end if;
end $checks$;
select 'APDB_CATALOG_POSTFLIGHT_PASS' as result;
rollback;
