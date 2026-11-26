-- REVIEW ONLY: future migration proposal, never applied to hosted services.
-- No historical tournament is automatically authorized for public disclosure.
begin;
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
commit;
