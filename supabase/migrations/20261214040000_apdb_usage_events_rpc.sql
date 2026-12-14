begin;

alter table public.app_usage_events
  add column if not exists organizacion_id uuid,
  add column if not exists actor_auth_user_id uuid;

create or replace function public.apdb_record_usage_event(
  p_event_type text,
  p_area text default null,
  p_categoria_nombre text default null,
  p_equipo_nombre text default null,
  p_session_id text default null,
  p_device_type text default null,
  p_path text default null,
  p_user_agent text default null
)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'auth', 'pg_temp'
as $$
declare
  v_actor public.app_users%rowtype;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'autenticacion requerida' using errcode = '42501';
  end if;

  select * into v_actor
    from public.app_users
   where auth_user_id = auth.uid()
     and active;

  if not found then
    raise exception 'identidad sin autorizacion institucional' using errcode = '42501';
  end if;

  if nullif(btrim(coalesce(p_event_type, '')), '') is null then
    raise exception 'tipo de evento obligatorio' using errcode = '22023';
  end if;

  insert into public.app_usage_events (
    event_type, area, categoria_nombre, equipo_nombre, organizacion_id, actor_auth_user_id,
    user_role, user_label, session_id, device_type, path, user_agent
  ) values (
    btrim(p_event_type), p_area, p_categoria_nombre, p_equipo_nombre, v_actor.organizacion_id, auth.uid(),
    v_actor.role, v_actor.display_name, p_session_id, p_device_type, p_path, p_user_agent
  ) returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.apdb_list_usage_events_admin(
  p_since timestamptz default now() - interval '30 days',
  p_limit integer default 1000
)
returns table (
  created_at timestamptz,
  event_type text,
  area text,
  categoria_nombre text,
  equipo_nombre text,
  user_role text,
  user_label text,
  device_type text,
  session_id text,
  path text,
  user_agent text
)
language plpgsql
security definer
set search_path to 'public', 'auth', 'pg_temp'
as $$
declare
  v_actor public.app_users%rowtype;
  v_limit integer := least(greatest(coalesce(p_limit, 1000), 1), 1000);
begin
  if auth.uid() is null then
    raise exception 'autenticacion requerida' using errcode = '42501';
  end if;

  select * into v_actor
    from public.app_users
   where auth_user_id = auth.uid()
     and active
     and role in ('asociacion', 'admin_general');

  if not found then
    raise exception 'solo Asociacion puede consultar auditoria de uso' using errcode = '42501';
  end if;

  return query
  select e.created_at, e.event_type, e.area, e.categoria_nombre,
         e.equipo_nombre, e.user_role, e.user_label, e.device_type,
         e.session_id, e.path, e.user_agent
    from public.app_usage_events e
   where e.created_at >= coalesce(p_since, now() - interval '30 days')
     and e.organizacion_id = v_actor.organizacion_id
   order by e.created_at desc
   limit v_limit;
end;
$$;

revoke all on function public.apdb_record_usage_event(text,text,text,text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.apdb_record_usage_event(text,text,text,text,text,text,text,text) to authenticated;

revoke all on function public.apdb_list_usage_events_admin(timestamptz, integer) from public, anon, authenticated;
grant execute on function public.apdb_list_usage_events_admin(timestamptz, integer) to authenticated;

commit;
