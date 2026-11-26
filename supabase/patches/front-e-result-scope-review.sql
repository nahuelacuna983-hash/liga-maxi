-- REVIEW PATCH ONLY. Never auto-applied by migrations or staging differential.
-- Tested on a fresh local PG17 with synthetic identities. Requires separate backend approval.
begin;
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


commit;
