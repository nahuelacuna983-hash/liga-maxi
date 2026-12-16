-- APdB 2027. Replaces the earlier evaluation RPC if present.
begin;
create or replace function public.apdb_list_result_change_logs_admin(p_limit integer default 120)
returns table (
  created_at timestamptz, accion text, actor text, torneo_nombre text,
  temporada text, categoria_nombre text, fase text, jornada integer, fecha date,
  local text, visitante text, puntos_local_anterior integer,
  puntos_visitante_anterior integer, estado_resultado_anterior text,
  puntos_local_nuevo integer, puntos_visitante_nuevo integer, estado_resultado_nuevo text
)
language plpgsql stable security definer
set search_path = ''
as $rpc$
declare
  uid uuid := auth.uid();
  actor_id uuid;
  org_id uuid;
  allowed_categories uuid[];
begin
  if uid is null or coalesce((auth.jwt()->>'is_anonymous')::boolean, false) then
    raise exception 'APDB_RESULT_HISTORY_DENIED' using errcode = '42501';
  end if;

  -- Same administrative roles and correction scope as APdB sports.
  select u.id, u.organizacion_id into actor_id, org_id
  from public.app_users u
  where u.auth_user_id = uid and u.active and u.role in ('asociacion','admin_general');

  select pg_catalog.array_agg(distinct c.id) into allowed_categories
  from public.app_user_permissions perm
  join public.torneos t on t.organizacion_id = perm.organizacion_id
  join public.categorias c on c.torneo_id = t.id
  where perm.user_id = actor_id and perm.organizacion_id = org_id
    and perm.can_view and perm.can_correct_results
    and perm.equipo_id is null and nullif(pg_catalog.btrim(perm.equipo_nombre),'') is null
    and (perm.torneo_id is null or perm.torneo_id = t.id)
    and (perm.categoria_id is null or perm.categoria_id = c.id)
    and t.temporada = '2027';

  if allowed_categories is null then
    raise exception 'APDB_RESULT_HISTORY_DENIED' using errcode = '42501';
  end if;

  return query
  select l.created_at, l.accion, l.actor, t.nombre, t.temporada, l.categoria_nombre,
         l.fase, l.jornada, l.fecha, l.local, l.visitante,
         l.puntos_local_anterior, l.puntos_visitante_anterior, l.estado_resultado_anterior,
         l.puntos_local_nuevo, l.puntos_visitante_nuevo, l.estado_resultado_nuevo
  from public.result_change_logs l
  join public.partidos m on m.id = l.partido_id and m.categoria_id = l.categoria_id
  join public.categorias c on c.id = m.categoria_id and c.torneo_id = l.torneo_id
  join public.torneos t on t.id = c.torneo_id and t.organizacion_id = org_id
  where c.id = any(allowed_categories)
  order by l.created_at desc, l.id desc
  limit least(120, greatest(1, coalesce(p_limit,120)));
end;
$rpc$;
revoke all on function public.apdb_list_result_change_logs_admin(integer) from public, anon, authenticated;
grant execute on function public.apdb_list_result_change_logs_admin(integer) to authenticated;
commit;
