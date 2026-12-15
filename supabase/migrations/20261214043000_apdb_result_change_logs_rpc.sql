begin;

create or replace function public.apdb_list_result_change_logs_admin(
  p_limit integer default 120
)
returns table (
  created_at timestamptz,
  accion text,
  actor text,
  torneo_nombre text,
  temporada text,
  categoria_nombre text,
  fase text,
  jornada integer,
  fecha date,
  local text,
  visitante text,
  puntos_local_anterior integer,
  puntos_visitante_anterior integer,
  estado_resultado_anterior text,
  puntos_local_nuevo integer,
  puntos_visitante_nuevo integer,
  estado_resultado_nuevo text
)
language plpgsql
security definer
set search_path to 'public', 'auth', 'pg_temp'
as $$
declare
  v_actor public.app_users%rowtype;
  v_limit integer := least(greatest(coalesce(p_limit, 120), 1), 120);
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
    raise exception 'solo Asociacion puede consultar historial de resultados' using errcode = '42501';
  end if;

  return query
  select rcl.created_at, rcl.accion, rcl.actor, t.nombre, t.temporada,
         rcl.categoria_nombre, rcl.fase, rcl.jornada, rcl.fecha,
         rcl.local, rcl.visitante, rcl.puntos_local_anterior,
         rcl.puntos_visitante_anterior, rcl.estado_resultado_anterior,
         rcl.puntos_local_nuevo, rcl.puntos_visitante_nuevo,
         rcl.estado_resultado_nuevo
    from public.result_change_logs rcl
    left join public.torneos t on t.id = rcl.torneo_id
   where t.organizacion_id = v_actor.organizacion_id
   order by rcl.created_at desc
   limit v_limit;
end;
$$;

revoke all on function public.apdb_list_result_change_logs_admin(integer) from public, anon, authenticated;
grant execute on function public.apdb_list_result_change_logs_admin(integer) to authenticated;

commit;
