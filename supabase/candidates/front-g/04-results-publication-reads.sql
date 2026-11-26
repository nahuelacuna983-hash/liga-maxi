-- Candidate proposal; never automatically applied to a hosted database.
begin;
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
commit;
