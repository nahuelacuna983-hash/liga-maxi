-- Generated review proposal; no base migrations and no automatic remote execution.
begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
do $guard$ declare observed text; begin
 if not exists(select 1 from pg_roles where rolname=current_user and (rolbypassrls or rolsuper)) then raise exception 'APDB_MIGRATION_OWNER_REVIEW_REQUIRED'; end if;
 if to_regnamespace('apdb_release_backup') is not null then raise exception 'APDB_BACKUP_NAMESPACE_COLLISION'; end if;
 if current_setting('server_version_num')::int/10000<>17 then raise exception 'APDB_REVIEW_PG_VERSION'; end if;
 select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex') into observed;
 if observed is distinct from current_setting('apdb.approved_fingerprint',true) then raise exception 'APDB_REVIEW_DRIFT_OR_NO_APPROVAL'; end if;
 if coalesce(current_setting('apdb.backup_receipt_sha256',true),'') !~ '^[a-f0-9]{64}$' then raise exception 'APDB_BACKUP_RECEIPT_REQUIRED'; end if;
 if exists(select 1 from pg_class where oid in(select ('public.'||x)::regclass from unnest(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']) x) and not relrowsecurity) then raise exception 'APDB_RLS_DISABLED'; end if;
 if exists(select 1 from pg_attribute where attrelid='public.torneos'::regclass and attname='public_visible' and not attisdropped)
 or to_regclass('public.apdb_playoff_result_events') is not null then raise exception 'APDB_ALREADY_OR_PARTIALLY_MIGRATED'; end if;
 if to_regprocedure('public.apdb_sports_scope_allowed(uuid,text,text,text)') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;
if to_regprocedure('public.apdb_sports_read_allowed(uuid,uuid)') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;
if to_regprocedure('public.apdb_set_playoff_result(uuid,integer,integer)') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;
if to_regprocedure('public.apdb_set_tournament_publication(uuid,boolean,text)') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;
if to_regprocedure('public.apdb_list_sports_admin(text,uuid)') is not null then raise exception 'APDB_NEW_FUNCTION_COLLISION'; end if;
 if exists(select 1 from public.app_user_permissions p join public.app_users u on u.id=p.user_id where u.active and u.role in ('asociacion','admin_general') and (p.can_manage_tournaments or p.can_correct_results or p.can_load_results) and (not p.can_view or p.equipo_id is not null)) then raise exception 'APDB_ASSOCIATION_SCOPE_REVIEW_REQUIRED'; end if;
 if exists(select 1 from public.app_user_permissions p join public.app_users u on u.id=p.user_id where u.active and u.role='delegado' and p.can_load_results and (not p.can_view or p.torneo_id is null or p.categoria_id is null or p.equipo_id is null)) then raise exception 'APDB_DELEGATE_SCOPE_REVIEW_REQUIRED'; end if;
end $guard$;
create schema if not exists apdb_release_backup;
revoke all on schema apdb_release_backup from public,anon,authenticated;
create table if not exists apdb_release_backup.efg_snapshot(id text primary key,restoration text[] not null,pre_fingerprint text not null,post_fingerprint text,storage_policy_fingerprint text not null,backup_receipt text not null,created_at timestamptz not null default now());
revoke all on apdb_release_backup.efg_snapshot from public,anon,authenticated;
do $snapshot$ declare commands text[]:='{}'; r record; rel text; role_name text; begin
 if exists(select 1 from apdb_release_backup.efg_snapshot where id='efg-v1') then raise exception 'APDB_SNAPSHOT_ALREADY_EXISTS'; end if;
 for r in select oid::regprocedure::text signature,pg_get_functiondef(oid) def,pg_get_userbyid(proowner) owner from pg_proc where pronamespace='public'::regnamespace and proname=any(array['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category','apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match']) order by proname loop
  commands:=array_append(commands,r.def);commands:=array_append(commands,format('alter function %s owner to %I',r.signature,r.owner));
 end loop;
 for rel in select unnest(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']) loop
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
 for r in select p.oid::regprocedure::text signature,x.* from pg_proc p cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x where p.pronamespace='public'::regnamespace and p.proname=any(array['apdb_save_result','apdb_association_update_result','apdb_admin_actor_for_category','apdb_ensure_tournament_category_teams','apdb_upsert_playoff_match']) loop
  commands:=array_append(commands,format('grant %s on function %s to %s%s',r.privilege_type,r.signature,case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end,case when r.is_grantable then ' with grant option' else '' end));
 end loop;
 for r in select * from pg_policies where schemaname='public' and tablename=any(array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos']) order by tablename,policyname loop
  commands:=array_append(commands,format('create policy %I on public.%I as %s for %s to %s%s%s',r.policyname,r.tablename,r.permissive,r.cmd,(select string_agg(case when name='public' then 'PUBLIC' else quote_ident(name) end,',') from unnest(r.roles) name),case when r.qual is null then '' else ' using ('||r.qual||')' end,case when r.with_check is null then '' else ' with check ('||r.with_check||')' end));
 end loop;
 insert into apdb_release_backup.efg_snapshot values('efg-v1',commands,current_setting('apdb.approved_fingerprint'),null,
 encode(sha256(convert_to(coalesce((select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname)::text from pg_policies x where x.schemaname='storage'),'[]'),'UTF8')),'hex'),
 current_setting('apdb.backup_receipt_sha256'),now());
end $snapshot$;
-- REVIEW PATCH ONLY. Never auto-applied by migrations or staging differential.
-- Tested on a fresh local PG17 with synthetic identities. Requires separate backend approval.

create or replace function public.apdb_sports_scope_allowed(p_category uuid,p_action text,p_home text default null,p_away text default null)
returns boolean language sql stable security definer set search_path=public,auth,pg_temp
as $$
 select exists(
  select 1 from public.app_users u
  join public.app_user_permissions p on p.user_id=u.id
  join public.categorias c on c.id=p_category
  join public.torneos t on t.id=c.torneo_id
  where u.auth_user_id=auth.uid() and u.active and p.can_view
    and u.organizacion_id=t.organizacion_id and p.organizacion_id=t.organizacion_id
    and (p.torneo_id is null or p.torneo_id=t.id)
    and (p.categoria_id is null or p.categoria_id=c.id)
    and (
      (u.role in ('asociacion','admin_general') and p.equipo_id is null and (
        (p_action='manage' and p.can_manage_tournaments)
        or (p_action='correct' and p.can_correct_results)
        or (p_action='load' and (p.can_load_results or p.can_correct_results))
      ))
      or (u.role='delegado' and p_action='load' and p.can_load_results
        and p.torneo_id=t.id and p.categoria_id=c.id and p.equipo_id is not null
        and exists(select 1 from public.equipos e where e.id=p.equipo_id and e.categoria_id=c.id
          and e.activo and e.nombre in (p_home,p_away)
          -- Current matches store names; deny ambiguous duplicate team names.
          and (select count(*) from public.equipos same where same.categoria_id=c.id and same.nombre=e.nombre)=1))
    )
 );
$$;
revoke all on function public.apdb_sports_scope_allowed(uuid,text,text,text) from public,anon;
grant execute on function public.apdb_sports_scope_allowed(uuid,text,text,text) to authenticated;

create or replace function public.apdb_save_result(
  p_match_id uuid, p_home_score integer, p_away_score integer
)
returns public.partidos language plpgsql security definer
set search_path = public, auth as $$
declare actor public.app_users; target public.partidos; allowed boolean;
begin
  select * into actor from public.app_users
    where auth_user_id = auth.uid() and active for update;
  if actor.id is null then raise exception 'APDB_AUTH_REQUIRED'; end if;
  select * into target from public.partidos where id = p_match_id for update;
  if target.id is null then raise exception 'APDB_MATCH_NOT_FOUND'; end if;
  allowed := public.apdb_sports_scope_allowed(target.categoria_id,'load',target.local,target.visitante);
  if p_home_score is null or p_away_score is null or p_home_score<0 or p_away_score<0 or p_home_score=p_away_score then
    raise exception 'APDB_INVALID_SPORT_RESULT';
  end if;
  if not allowed then raise exception 'APDB_RESULT_FORBIDDEN'; end if;
  if target.estado_resultado <> 'pendiente' then raise exception 'APDB_RESULT_ALREADY_SET'; end if;
  update public.partidos set puntos_local = p_home_score,
    puntos_visitante = p_away_score, estado_resultado = 'jugado',
    cargado_por = actor.id::text, cargado_en = now(), updated_at = now()
    where id = p_match_id returning * into target;
  return target;
end;
$$;
revoke all on function public.apdb_save_result(uuid, integer, integer) from public, anon;
grant execute on function public.apdb_save_result(uuid, integer, integer) to authenticated;


create or replace function public.apdb_association_update_result(
  p_match_id uuid, p_home_score integer, p_away_score integer,
  p_result_state text, p_action text
)
returns public.partidos language plpgsql security definer
set search_path = public, auth as $$
declare actor public.app_users; target public.partidos; updated public.partidos;
begin
  select * into actor from public.app_users
    where auth_user_id = auth.uid() and active
    and role in ('asociacion', 'admin_general') for update;
  if actor.id is null then raise exception 'APDB_ASSOCIATION_REQUIRED'; end if;
  select p.* into target from public.partidos p
    join public.categorias c on c.id = p.categoria_id
    join public.torneos t on t.id = c.torneo_id
    where p.id = p_match_id and t.organizacion_id = actor.organizacion_id
    for update;
  if target.id is null then raise exception 'APDB_MATCH_FORBIDDEN'; end if;
  if not public.apdb_sports_scope_allowed(target.categoria_id,'correct') then raise exception 'APDB_CORRECTION_FORBIDDEN'; end if;
  if p_result_state is null or p_result_state not in ('pendiente','jugado','administrativo_sin_puntos','resolucion_local','resolucion_visitante') then raise exception 'APDB_INVALID_RESULT_STATE'; end if;
  if p_result_state='pendiente' and (p_home_score is not null or p_away_score is not null) then raise exception 'APDB_INVALID_PENDING_RESULT'; end if;
  if p_result_state<>'pendiente' and (p_home_score is null or p_away_score is null or p_home_score<0 or p_away_score<0) then raise exception 'APDB_INVALID_SPORT_RESULT'; end if;
  if p_result_state = 'jugado' and (p_home_score is null or p_away_score is null or p_home_score = p_away_score) then
    raise exception 'APDB_INVALID_SPORT_RESULT';
  end if;
  if p_result_state = 'administrativo_sin_puntos' and (p_home_score <> 0 or p_away_score <> 0) then
    raise exception 'APDB_INVALID_ADMIN_RESULT';
  end if;
  if p_result_state = 'resolucion_local' and (p_home_score <> 20 or p_away_score <> 0) then
    raise exception 'APDB_INVALID_ADMIN_RESULT';
  end if;
  if p_result_state = 'resolucion_visitante' and (p_home_score <> 0 or p_away_score <> 20) then
    raise exception 'APDB_INVALID_ADMIN_RESULT';
  end if;
  update public.partidos set puntos_local = p_home_score,
    puntos_visitante = p_away_score, estado_resultado = p_result_state,
    cargado_por = actor.id::text, cargado_en = now(), updated_at = now()
    where id = p_match_id returning * into updated;
  insert into public.result_change_logs
    (partido_id, categoria_id, torneo_id, categoria_nombre, jornada, fecha, local, visitante,
     puntos_local_anterior, puntos_visitante_anterior, estado_resultado_anterior,
     cargado_por_anterior, cargado_en_anterior, puntos_local_nuevo, puntos_visitante_nuevo,
     estado_resultado_nuevo, cargado_por_nuevo, cargado_en_nuevo, accion, actor, origen, detalle)
  select target.id, target.categoria_id, c.torneo_id, c.nombre, target.jornada, target.fecha,
    target.local, target.visitante, target.puntos_local, target.puntos_visitante,
    target.estado_resultado, target.cargado_por, target.cargado_en, updated.puntos_local,
    updated.puntos_visitante, updated.estado_resultado, updated.cargado_por, updated.cargado_en,
    coalesce(nullif(p_action, ''), 'asociacion_update'), actor.id::text, 'apdb_association_rpc', '{}'::jsonb
  from public.categorias c where c.id = target.categoria_id;
  return updated;
end;
$$;
revoke all on function public.apdb_association_update_result(uuid, integer, integer, text, text) from public, anon;
grant execute on function public.apdb_association_update_result(uuid, integer, integer, text, text) to authenticated;


create or replace function public.apdb_admin_actor_for_category(p_categoria_id uuid)
returns public.app_users
language plpgsql
security definer
set search_path = public, auth
as $$
declare actor public.app_users;
begin
  select u.* into actor
  from public.app_users u
  join public.categorias c on c.id = p_categoria_id
  join public.torneos t on t.id = c.torneo_id and t.organizacion_id = u.organizacion_id
  where u.auth_user_id = auth.uid()
    and u.active
    and u.role in ('asociacion', 'admin_general')
  for update of u;
  if actor.id is null or not public.apdb_sports_scope_allowed(p_categoria_id,'manage') then
    raise exception 'actor not authorized for category' using errcode = '42501';
  end if;
  return actor;
end;
$$;

revoke all on function public.apdb_admin_actor_for_category(uuid) from public, anon;
grant execute on function public.apdb_admin_actor_for_category(uuid) to authenticated;



-- REVIEW ONLY: future migration proposal, never applied to hosted services.
-- No historical tournament is automatically authorized for public disclosure.

alter table public.torneos add column if not exists public_visible boolean not null default false;
create or replace function public.apdb_sports_read_allowed(p_tournament uuid,p_category uuid default null)
returns boolean language sql stable security definer set search_path=public,auth,pg_temp
as $$
 select exists(select 1 from public.torneos t where t.id=p_tournament and (
  (t.public_visible and t.estado in ('publicado','en_juego','finalizado'))
  or exists(select 1 from public.app_users u join public.app_user_permissions p on p.user_id=u.id
    where u.auth_user_id=auth.uid() and u.active and u.role in ('asociacion','admin_general')
      and u.organizacion_id=t.organizacion_id and p.organizacion_id=t.organizacion_id and p.can_view and p.equipo_id is null
      and (p.torneo_id is null or p.torneo_id=t.id)
      and (p_category is null or p.categoria_id is null or p.categoria_id=p_category))
 ));
$$;
revoke all on function public.apdb_sports_read_allowed(uuid,uuid) from public;
grant execute on function public.apdb_sports_read_allowed(uuid,uuid) to anon,authenticated;

drop policy if exists torneos_isolated_public_read on public.torneos;
create policy torneos_isolated_public_read on public.torneos for select to anon,authenticated
 using(public.apdb_sports_read_allowed(id));
drop policy if exists categorias_isolated_public_read on public.categorias;
create policy categorias_isolated_public_read on public.categorias for select to anon,authenticated
 using(public.apdb_sports_read_allowed(torneo_id,id));
-- Dependent rows inherit the category boundary; never match a category by name.
do $$ declare relation_name text; begin
 foreach relation_name in array array['equipos','fechas','partidos','match_schedules','playoff_matches'] loop
 execute format('drop policy if exists %I on public.%I',relation_name||'_isolated_public_read',relation_name);
 execute format('create policy %I on public.%I for select to anon,authenticated using (exists(select 1 from public.categorias c where c.id=categoria_id and public.apdb_sports_read_allowed(c.torneo_id,c.id)))',relation_name||'_isolated_public_read',relation_name);
 end loop;
end $$;
-- Unscoped JSON archive: no safe tenant mapping. Preserve rows, deny application reads.
drop policy if exists fixtures_publicos_isolated_public_read on public.fixtures_publicos;
revoke select on public.fixtures_publicos from anon,authenticated;
-- Organization directory remains public (id/name/slug); it contains no tournament content.
-- Public clients cannot fetch actor identifiers or internal notes from sports tables.
revoke select on public.partidos,public.match_schedules,public.playoff_matches from anon;
grant select(id,categoria_id,fecha_id,fase,orden,local,visitante,puntos_local,puntos_visitante,estado_resultado,jornada,fecha,libre,created_at,updated_at) on public.partidos to anon;
grant select(id,partido_id,categoria_id,categoria_nombre,jornada,local,visitante,fecha_partido,hora,cancha,estado,created_at,updated_at) on public.match_schedules to anon;
grant select(id,categoria_id,categoria_nombre,fase,llave,titulo,orden,partido_numero,fecha,local,visitante,puntos_local,puntos_visitante,estado,created_at,updated_at) on public.playoff_matches to anon;

-- Candidate proposal; local tests only. Apply after 01 and 02.

create or replace function public.apdb_ensure_tournament_category_teams(
  p_tournament_name text,
  p_season text,
  p_category_name text,
  p_team_names jsonb
)
returns table (
  tournament_id uuid,
  category_id uuid,
  team_ids uuid[]
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_user public.app_users%rowtype;
  v_tournament public.torneos%rowtype;
  v_category public.categorias%rowtype;
  v_team_name text;
  v_team_id uuid;
  v_team_ids uuid[] := '{}';
begin
  perform pg_advisory_xact_lock(hashtextextended(coalesce(p_tournament_name, '') || E'|' || coalesce(p_season, '') || E'|' || coalesce(p_category_name, ''), 2027));
  select u.* into v_user
  from public.app_users u
  where u.auth_user_id = auth.uid()
    and u.active
    and u.role in ('admin_general', 'asociacion')
    and exists (
      select 1 from public.app_user_permissions p
      where p.user_id = u.id
        and p.organizacion_id = u.organizacion_id
        and p.can_manage_tournaments
        and p.can_view
    )
  limit 1;

  if v_user.id is null then
    raise exception using errcode = '42501', message = 'identidad sin permiso para administrar torneos';
  end if;
  if nullif(trim(p_tournament_name), '') is null or nullif(trim(p_category_name), '') is null then
    raise exception using errcode = '22023', message = 'torneo y categoria son obligatorios';
  end if;
  if jsonb_typeof(p_team_names) <> 'array' or jsonb_array_length(p_team_names) < 2 then
    raise exception using errcode = '22023', message = 'se requieren al menos dos equipos';
  end if;

  select t.* into v_tournament
  from public.torneos t
  where t.organizacion_id = v_user.organizacion_id
    and t.nombre = trim(p_tournament_name)
    and t.temporada = trim(p_season)
  for update;

  if v_tournament.id is null and not exists(
    select 1 from public.app_user_permissions p where p.user_id=v_user.id
    and p.organizacion_id=v_user.organizacion_id and p.can_view and p.can_manage_tournaments
    and p.torneo_id is null and p.categoria_id is null and p.equipo_id is null
  ) then raise exception 'APDB_NEW_TOURNAMENT_FORBIDDEN' using errcode='42501'; end if;
  if v_tournament.id is null then
    insert into public.torneos (organizacion_id, nombre, temporada, estado)
    values (v_user.organizacion_id, trim(p_tournament_name), trim(p_season), 'borrador')
    returning * into v_tournament;
  end if;

  select c.* into v_category
  from public.categorias c
  where c.torneo_id = v_tournament.id
    and c.nombre = trim(p_category_name)
  for update;

  if not exists(select 1 from public.app_user_permissions p
    where p.user_id=v_user.id and p.organizacion_id=v_user.organizacion_id
    and p.can_view and p.can_manage_tournaments and p.equipo_id is null
    and (p.torneo_id is null or p.torneo_id=v_tournament.id)
    and (p.categoria_id is null or (v_category.id is not null and p.categoria_id=v_category.id))
  ) then raise exception 'APDB_ADMIN_SCOPE_FORBIDDEN' using errcode='42501'; end if;
  if v_category.id is null then
    insert into public.categorias (torneo_id, nombre, estado)
    values (v_tournament.id, trim(p_category_name), 'borrador')
    returning * into v_category;
  end if;

  for v_team_name in select distinct trim(value) from jsonb_array_elements_text(p_team_names) value
  loop
    if v_team_name = '' then continue; end if;
    select e.id into v_team_id
    from public.equipos e
    where e.categoria_id = v_category.id and e.nombre = v_team_name
    for update;
    if v_team_id is null then
      insert into public.equipos (categoria_id, nombre, activo)
      values (v_category.id, v_team_name, true)
      returning id into v_team_id;
    end if;
    v_team_ids := array_append(v_team_ids, v_team_id);
    v_team_id := null;
  end loop;

  if coalesce(array_length(v_team_ids, 1), 0) < 2 then
    raise exception using errcode = '22023', message = 'los equipos validos son insuficientes';
  end if;
  return query select v_tournament.id, v_category.id, v_team_ids;
end;
$$;

create or replace function public.apdb_upsert_playoff_match(p_payload jsonb)
returns public.playoff_matches
language plpgsql
security definer
set search_path = public, auth
as $$
declare actor public.app_users; target public.playoff_matches; existing public.playoff_matches; v_category_id uuid := (p_payload->>'categoria_id')::uuid;
begin
  actor := public.apdb_admin_actor_for_category(v_category_id);
  if p_payload->>'puntos_local' is not null or p_payload->>'puntos_visitante' is not null
    or coalesce(p_payload->>'estado','pendiente') <> 'pendiente' then
    raise exception 'APDB_USE_PLAYOFF_RESULT_RPC' using errcode='42501';
  end if;
  if nullif(p_payload->>'fase','') is null or nullif(p_payload->>'llave','') is null then
    raise exception 'playoff phase and key are required' using errcode = '22023';
  end if;
  select * into existing
    from public.playoff_matches
   where playoff_matches.categoria_id = v_category_id
     and fase = p_payload->>'fase'
     and llave = p_payload->>'llave'
     and partido_numero = coalesce((p_payload->>'partido_numero')::integer, 1)
   for update;
  if existing.id is not null and existing.puntos_local is not null and existing.puntos_visitante is not null
     and (existing.puntos_local is distinct from (p_payload->>'puntos_local')::integer
       or existing.puntos_visitante is distinct from (p_payload->>'puntos_visitante')::integer
       or existing.local is distinct from p_payload->>'local'
       or existing.visitante is distinct from p_payload->>'visitante') then
    raise exception 'playoff match already has an immutable result' using errcode = '55000';
  end if;
  insert into public.playoff_matches (categoria_id, categoria_nombre, fase, llave, titulo, orden, partido_numero,
    fecha, local, visitante, puntos_local, puntos_visitante, estado, observacion, cargado_por, cargado_en, updated_at)
  values (v_category_id, p_payload->>'categoria_nombre', p_payload->>'fase', p_payload->>'llave',
    p_payload->>'titulo', coalesce((p_payload->>'orden')::integer,0), coalesce((p_payload->>'partido_numero')::integer,1),
    nullif(p_payload->>'fecha','')::date, p_payload->>'local', p_payload->>'visitante',
    (p_payload->>'puntos_local')::integer, (p_payload->>'puntos_visitante')::integer,
    coalesce(nullif(p_payload->>'estado',''),'pendiente'), p_payload->>'observacion', actor.display_name, now(), now())
  on conflict (categoria_id, fase, llave, partido_numero) do update set
    titulo=excluded.titulo, orden=excluded.orden, fecha=excluded.fecha, local=excluded.local,
    visitante=excluded.visitante, puntos_local=excluded.puntos_local, puntos_visitante=excluded.puntos_visitante,
    estado=excluded.estado, observacion=excluded.observacion, cargado_por=excluded.cargado_por,
    cargado_en=excluded.cargado_en, updated_at=now()
  returning * into target;
  return target;
end;
$$;

revoke all on function public.apdb_upsert_playoff_match(jsonb) from public, anon;
grant execute on function public.apdb_upsert_playoff_match(jsonb) to authenticated;



-- Candidate proposal; never automatically applied to a hosted database.

-- Assigned delegates retain private sporting read access to their category.
-- This does not publish drafts or grant result/document write permissions.
create or replace function public.apdb_sports_read_allowed(p_tournament uuid,p_category uuid default null)
returns boolean language sql stable security definer set search_path=public,auth,pg_temp as $$
 select exists(select 1 from public.torneos t where t.id=p_tournament and (
  (t.public_visible and t.estado in ('publicado','en_juego','finalizado'))
  or exists(select 1 from public.app_users u join public.app_user_permissions p on p.user_id=u.id
   where u.auth_user_id=auth.uid() and u.active and p.can_view
   and u.organizacion_id=t.organizacion_id and p.organizacion_id=t.organizacion_id
   and ((u.role in ('asociacion','admin_general') and p.equipo_id is null
     and (p.torneo_id is null or p.torneo_id=t.id)
     and (p_category is null or p.categoria_id is null or p.categoria_id=p_category))
    or (u.role='delegado' and p.torneo_id=t.id and p.categoria_id is not null and p.equipo_id is not null
     and (p_category is null or p.categoria_id=p_category)
     and exists(select 1 from public.equipos e join public.categorias c on c.id=e.categoria_id
       where e.id=p.equipo_id and e.activo and c.id=p.categoria_id and c.torneo_id=t.id)))
  )
 ));
$$;
create table if not exists public.apdb_playoff_result_events (
 id uuid primary key default gen_random_uuid(), partido_id uuid not null,
 categoria_id uuid not null, actor_id uuid not null, before_result jsonb not null,
 after_result jsonb not null, created_at timestamptz not null default now()
);
alter table public.apdb_playoff_result_events enable row level security;
revoke all on public.apdb_playoff_result_events from public,anon,authenticated;

create or replace function public.apdb_set_playoff_result(p_match_id uuid,p_home_score integer,p_away_score integer)
returns public.playoff_matches language plpgsql security definer set search_path=public,auth,pg_temp
as $$
declare target public.playoff_matches; changed public.playoff_matches; actor public.app_users; action text;
begin
 select * into actor from public.app_users where auth_user_id=auth.uid() and active and role in ('asociacion','admin_general');
 if actor.id is null then raise exception 'APDB_ASSOCIATION_REQUIRED' using errcode='42501'; end if;
 select * into target from public.playoff_matches where id=p_match_id for update;
 if target.id is null then raise exception 'APDB_PLAYOFF_NOT_FOUND'; end if;
 action := case when target.puntos_local is null and target.puntos_visitante is null then 'load' else 'correct' end;
 if not public.apdb_sports_scope_allowed(target.categoria_id,action) then raise exception 'APDB_PLAYOFF_RESULT_FORBIDDEN' using errcode='42501'; end if;
 if p_home_score is null or p_away_score is null or p_home_score<0 or p_away_score<0 then raise exception 'APDB_INVALID_SPORT_RESULT'; end if;
 -- Draw policy is a competition rule; retain existing aggregate-series compatibility.
 update public.playoff_matches set puntos_local=p_home_score,puntos_visitante=p_away_score,
 estado='jugado',cargado_por=actor.id::text,cargado_en=now(),updated_at=now()
 where id=target.id returning * into changed;
 insert into public.apdb_playoff_result_events(partido_id,categoria_id,actor_id,before_result,after_result)
 values(target.id,target.categoria_id,actor.id,to_jsonb(target),to_jsonb(changed));
 return changed;
end;
$$;
revoke all on function public.apdb_set_playoff_result(uuid,integer,integer) from public,anon;
grant execute on function public.apdb_set_playoff_result(uuid,integer,integer) to authenticated;

-- Only explicit organization-wide or tournament-wide managers may publish a whole tournament.
create or replace function public.apdb_set_tournament_publication(p_tournament uuid,p_public boolean,p_state text)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
begin
 if p_public is null or p_state is null or p_state not in ('borrador','activo','publicado','en_juego','finalizado')
 or (p_public and p_state not in ('publicado','en_juego','finalizado')) then raise exception 'APDB_PUBLICATION_STATE_INVALID'; end if;
 if not exists(select 1 from public.torneos t join public.app_users u on u.organizacion_id=t.organizacion_id
 join public.app_user_permissions p on p.user_id=u.id and p.organizacion_id=t.organizacion_id
 where t.id=p_tournament and u.auth_user_id=auth.uid() and u.active and u.role in ('asociacion','admin_general')
 and p.can_view and p.can_manage_tournaments and p.equipo_id is null and p.categoria_id is null
 and (p.torneo_id is null or p.torneo_id=t.id)) then raise exception 'APDB_PUBLICATION_FORBIDDEN' using errcode='42501'; end if;
 update public.torneos set public_visible=p_public,estado=p_state where id=p_tournament;
end;
$$;
revoke all on function public.apdb_set_tournament_publication(uuid,boolean,text) from public,anon;
grant execute on function public.apdb_set_tournament_publication(uuid,boolean,text) to authenticated;

-- Safe projections for logged-in users too; login alone never reveals internal notes.
revoke select on public.partidos,public.match_schedules,public.playoff_matches from authenticated;
grant select(id,categoria_id,fecha_id,fase,orden,local,visitante,puntos_local,puntos_visitante,estado_resultado,jornada,fecha,libre,created_at,updated_at) on public.partidos to authenticated;
grant select(id,partido_id,categoria_id,categoria_nombre,jornada,local,visitante,fecha_partido,hora,cancha,estado,created_at,updated_at) on public.match_schedules to authenticated;
grant select(id,categoria_id,categoria_nombre,fase,llave,titulo,orden,partido_numero,fecha,local,visitante,puntos_local,puntos_visitante,estado,created_at,updated_at) on public.playoff_matches to authenticated;

create or replace function public.apdb_list_sports_admin(p_kind text,p_category uuid)
returns jsonb language plpgsql stable security definer set search_path=public,auth,pg_temp as $$
declare result jsonb;
begin
 if not exists(select 1 from public.categorias c join public.torneos t on t.id=c.torneo_id
 join public.app_users u on u.organizacion_id=t.organizacion_id
 join public.app_user_permissions p on p.user_id=u.id and p.organizacion_id=t.organizacion_id
 where c.id=p_category and u.auth_user_id=auth.uid() and u.active and u.role in ('asociacion','admin_general')
 and p.can_view and p.equipo_id is null and (p.torneo_id is null or p.torneo_id=t.id)
 and (p.categoria_id is null or p.categoria_id=c.id)) then raise exception 'APDB_SPORTS_READ_FORBIDDEN' using errcode='42501'; end if;
 if p_kind not in ('partidos','match_schedules','playoff_matches') or p_kind is null then raise exception 'APDB_SPORTS_KIND_INVALID'; end if;
 execute format('select coalesce(jsonb_agg(to_jsonb(r)),''[]''::jsonb) from public.%I r where categoria_id=$1',p_kind) into result using p_category;
 return result;
end;
$$;
revoke all on function public.apdb_list_sports_admin(text,uuid) from public,anon;
grant execute on function public.apdb_list_sports_admin(text,uuid) to authenticated;

-- Restrictive policies survive differently named permissive policies in the target.
do $policies$ declare rel text; predicate text; col text; begin
 foreach rel in array array['torneos','categorias','equipos','fechas','partidos','match_schedules','playoff_matches','fixtures_publicos'] loop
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
grant select(id,categoria_id,fecha_id,fase,orden,local,visitante,puntos_local,puntos_visitante,estado_resultado,jornada,fecha,libre,created_at,updated_at) on public.partidos to anon,authenticated;
grant select(id,partido_id,categoria_id,categoria_nombre,jornada,local,visitante,fecha_partido,hora,cancha,estado,created_at,updated_at) on public.match_schedules to anon,authenticated;
grant select(id,categoria_id,categoria_nombre,fase,llave,titulo,orden,partido_numero,fecha,local,visitante,puntos_local,puntos_visitante,estado,created_at,updated_at) on public.playoff_matches to anon,authenticated;
revoke all on function public.apdb_ensure_tournament_category_teams(text,text,text,jsonb) from public,anon;
grant execute on function public.apdb_ensure_tournament_category_teams(text,text,text,jsonb) to authenticated;
-- Fix definer lookup order without changing signatures or privileges.
alter function public.apdb_save_result(uuid,integer,integer) set search_path=public,auth,pg_temp;
alter function public.apdb_association_update_result(uuid,integer,integer,text,text) set search_path=public,auth,pg_temp;
alter function public.apdb_admin_actor_for_category(uuid) set search_path=public,auth,pg_temp;
alter function public.apdb_upsert_playoff_match(jsonb) set search_path=public,auth,pg_temp;

do $post$ declare value text; begin select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex') into value; update apdb_release_backup.efg_snapshot set post_fingerprint=value where id='efg-v1'; end $post$;
-- Read-only catalog assertions. Does not replace authorized acceptance of real RPC/HTTP calls.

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

commit;
