-- APdB 2027 player onboarding + private-document registration candidate.
-- Isolated PG17 acceptance required BEFORE hosted Staging deployment.
begin;

create or replace function public.apdb_player_team_write_allowed(
  p_organizacion_id uuid, p_torneo_id uuid, p_categoria_id uuid, p_equipo_id uuid
) returns boolean
language sql stable security definer
set search_path = public, auth, pg_temp
as $$
  select auth.uid() is not null and exists(
    select 1 from public.app_users u
    join public.app_user_permissions perm on perm.user_id=u.id
    join public.torneos t on t.id=p_torneo_id and t.organizacion_id=p_organizacion_id
    join public.categorias c on c.id=p_categoria_id and c.torneo_id=t.id
    join public.equipos e on e.id=p_equipo_id and e.categoria_id=c.id
    where u.auth_user_id=auth.uid() and u.active
      and u.organizacion_id=p_organizacion_id
      and perm.organizacion_id=p_organizacion_id
      and (perm.torneo_id is null or perm.torneo_id=p_torneo_id)
      and (perm.categoria_id is null or perm.categoria_id=p_categoria_id)
      and perm.can_load_documents and perm.can_view
      and (
        (u.role='delegado' and perm.equipo_id=p_equipo_id)
        or (u.role in ('asociacion','admin_general') and perm.equipo_id is null)
      )
  );
$$;

create or replace function public.add_team_player(
  p_organizacion_id uuid,
  p_torneo_id uuid,
  p_categoria_id uuid,
  p_equipo_id uuid,
  p_equipo_nombre text,
  p_nombre text,
  p_dni text,
  p_dorsal text,
  p_created_by text
) returns uuid
language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_org uuid;
  v_team_name text;
  v_id uuid;
begin
  if auth.uid() is null or p_torneo_id is null or p_categoria_id is null or p_equipo_id is null then
    raise exception 'sesion o alcance obligatorio ausente' using errcode='42501';
  end if;
  select t.organizacion_id,e.nombre into v_org,v_team_name
  from public.torneos t join public.categorias c on c.torneo_id=t.id
  join public.equipos e on e.categoria_id=c.id
  where t.id=p_torneo_id and c.id=p_categoria_id and e.id=p_equipo_id;
  if v_org is null or (p_organizacion_id is not null and p_organizacion_id<>v_org)
    or not public.apdb_player_team_write_allowed(v_org,p_torneo_id,p_categoria_id,p_equipo_id) then
    raise exception 'sin permiso para agregar jugador al equipo' using errcode='42501';
  end if;
  if p_nombre is null or length(trim(p_nombre))<3 or length(trim(p_nombre))>160
      or length(coalesce(p_dni,''))>25 or length(coalesce(p_dorsal,''))>8
      or (nullif(trim(coalesce(p_dni,'')),'') is not null and trim(p_dni) !~ '^[0-9]+$') then
    raise exception 'datos de jugador invalidos' using errcode='22023';
  end if;

  -- Serialize duplicate validation within this specific team.
  perform pg_advisory_xact_lock(hashtextextended(p_equipo_id::text,0));
  select id into v_id from public.team_players
  where categoria_id=p_categoria_id and equipo_id=p_equipo_id and activo
    and (
      (nullif(trim(coalesce(p_dni,'')),'') is not null and dni=trim(p_dni))
      or (lower(trim(nombre))=lower(trim(p_nombre))
         and coalesce(trim(dorsal),'')=coalesce(trim(p_dorsal),''))
    ) limit 1;
  if v_id is not null then
    raise exception 'jugador duplicado en el equipo' using errcode='23505';
  end if;

  insert into public.team_players(
    organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre,
    nombre,dni,dorsal,created_by
  ) values (
    v_org,p_torneo_id,p_categoria_id,p_equipo_id,v_team_name,
    trim(p_nombre),nullif(trim(coalesce(p_dni,'')),''),
    nullif(trim(coalesce(p_dorsal,'')),''),
    (select u.display_name from public.app_users u
     where u.auth_user_id=auth.uid() and u.active and u.organizacion_id=v_org limit 1)
  ) returning id into v_id;

  insert into public.player_documents(
    player_id,requirement_id,organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre
  )
  select v_id,r.id,v_org,p_torneo_id,p_categoria_id,p_equipo_id,v_team_name
  from public.document_requirements r
  where r.activo and r.scope='player' and r.organizacion_id=v_org
    and (r.torneo_id is null or r.torneo_id=p_torneo_id)
    and (r.categoria_id is null or r.categoria_id=p_categoria_id)
  on conflict (player_id,requirement_id) do nothing;
  return v_id;
end;
$$;

create or replace function public.apdb_player_document_upload_ready(p_document_id uuid)
returns boolean language plpgsql stable security definer
set search_path = public, auth, pg_temp
as $$
declare
  d public.player_documents%rowtype;
begin
  if auth.uid() is null then return false; end if;
  select * into d from public.player_documents where id=p_document_id;
  if not found or d.organizacion_id is null or d.torneo_id is null
     or d.categoria_id is null or d.equipo_id is null then return false; end if;
  return public.apdb_player_team_write_allowed(
    d.organizacion_id,d.torneo_id,d.categoria_id,d.equipo_id
  ) and exists(
    select 1 from public.team_players p
    join public.document_requirements r on r.id=d.requirement_id
    where p.id=d.player_id and p.activo
      and p.organizacion_id=d.organizacion_id and p.torneo_id=d.torneo_id
      and p.categoria_id=d.categoria_id and p.equipo_id=d.equipo_id
      and r.activo and r.scope='player' and r.organizacion_id=d.organizacion_id
      and (r.torneo_id is null or r.torneo_id=d.torneo_id)
      and (r.categoria_id is null or r.categoria_id=d.categoria_id)
  );
end;
$$;

-- The isolated baseline (20261125000000) defines this same seven-argument
-- function with RETURNS boolean. PostgreSQL cannot change a return type via
-- CREATE OR REPLACE; remove that legacy signature before installing RETURNS uuid.
-- The replacement below restores the explicit authenticated EXECUTE grant.
drop function if exists public.mark_player_document_uploaded(uuid,text,text,text,text,bigint,date);

create or replace function public.mark_player_document_uploaded(
  p_document_id uuid,
  p_uploaded_by text,
  p_storage_path text,
  p_file_name text,
  p_file_type text,
  p_file_size bigint,
  p_vencimiento date
) returns uuid language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
declare
  d public.player_documents%rowtype;
  v_path text[];
  v_obj storage.objects%rowtype;
begin
  if auth.uid() is null or not public.apdb_player_document_upload_ready(p_document_id) then
    raise exception 'sin permiso documental de jugador' using errcode='42501';
  end if;
  select * into d from public.player_documents where id=p_document_id for update;
  if not found then raise exception 'documento inexistente' using errcode='22023'; end if;
  if p_storage_path is null or length(p_storage_path)>1024
     or p_storage_path like '%..%' or p_storage_path like '%//%'
     or p_file_name is null or length(trim(p_file_name))=0
     or position('/' in p_file_name)>0 or position(chr(92) in p_file_name)>0
     or p_file_type not in ('application/pdf','image/jpeg','image/png')
     or (p_file_type='application/pdf' and right(lower(p_file_name),4)<>'.pdf')
     or (p_file_type='image/png' and right(lower(p_file_name),4)<>'.png')
     or (p_file_type='image/jpeg' and right(lower(p_file_name),4)<>'.jpg'
          and right(lower(p_file_name),5)<>'.jpeg')
     or p_file_size is null or p_file_size<1 or p_file_size>10485760 then
    raise exception 'archivo invalido' using errcode='22023';
  end if;
  v_path := string_to_array(p_storage_path,'/');
  if coalesce(array_length(v_path,1),0)<>8
     or v_path[4]<>d.equipo_id::text
     or v_path[5]<>'jugadores'
     or v_path[6]<>d.player_id::text
     or v_path[7]<>d.requirement_id::text
     or v_path[8] !~ '^[0-9]+-[a-z0-9._-]+$'
     or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta privada no autorizada' using errcode='42501';
  end if;
  select * into v_obj from storage.objects
   where bucket_id='documentos' and name=p_storage_path and owner_id=auth.uid()::text;
  if not found or v_obj.metadata->>'mimetype' is distinct from p_file_type
     or coalesce(v_obj.metadata->>'size','') !~ '^[0-9]+$'
     or (v_obj.metadata->>'size')::bigint<>p_file_size then
    raise exception 'objeto de Storage inexistente o incompatible' using errcode='42501';
  end if;
  update public.player_documents
    set storage_path=p_storage_path,file_name=p_file_name,file_type=p_file_type,file_size=p_file_size,
      vencimiento=p_vencimiento,status='pendiente',observacion=null,reviewed_by=null,
      reviewed_at=null,updated_at=now(),
      uploaded_by=(select u.display_name from public.app_users u
                   where u.auth_user_id=auth.uid() and u.active
                     and u.organizacion_id=d.organizacion_id limit 1)
    where id=d.id;
  return d.id;
end;
$$;

revoke all on function public.apdb_player_team_write_allowed(uuid,uuid,uuid,uuid) from public,anon,authenticated;
revoke all on function public.add_team_player(uuid,uuid,uuid,uuid,text,text,text,text,text) from public,anon,authenticated;
revoke all on function public.apdb_player_document_upload_ready(uuid) from public,anon,authenticated;
revoke all on function public.mark_player_document_uploaded(uuid,text,text,text,text,bigint,date) from public,anon,authenticated;
grant execute on function public.add_team_player(uuid,uuid,uuid,uuid,text,text,text,text,text) to authenticated;
grant execute on function public.apdb_player_document_upload_ready(uuid) to authenticated;
grant execute on function public.mark_player_document_uploaded(uuid,text,text,text,text,bigint,date) to authenticated;
commit;
