-- Candidate proposal; local tests only. Apply after 01 and 02.
begin;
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


commit;
