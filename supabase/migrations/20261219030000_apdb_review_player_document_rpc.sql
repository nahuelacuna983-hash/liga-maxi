-- APdB 2027 | Auth-verified document review by Association only.
-- Candidate tested in disposable PG17; apply solely in isolated Staging.
begin;
-- The isolated baseline provides this exact signature as RETURNS boolean.
-- Remove it before replacing it with the audited UUID-returning RPC.
drop function if exists public.review_player_document(uuid,text,text,text);
create or replace function public.review_player_document(
  p_document_id uuid, p_status text, p_actor text, p_observacion text
) returns uuid
language plpgsql security definer
set search_path = public, auth, pg_temp
as $fn$
declare
  v_doc public.player_documents%rowtype;
  v_reviewer text;
  v_previous text;
  v_reason text := nullif(btrim(coalesce(p_observacion,'')),'');
begin
  if auth.uid() is null then
    raise exception 'Identidad autenticada obligatoria' using errcode='42501';
  end if;
  if p_status not in ('aprobado','observado','rechazado') or p_status is null then
    raise exception 'Estado de revision invalido' using errcode='22023';
  end if;
  if length(coalesce(p_observacion,''))>2000
     or (p_status in ('observado','rechazado') and v_reason is null) then
    raise exception 'Motivo obligatorio o demasiado largo' using errcode='22023';
  end if;
  select * into v_doc from public.player_documents
   where id=p_document_id for update;
  if not found then
    raise exception 'Documento inexistente o no autorizado' using errcode='42501';
  end if;
  -- The scope is derived from DB rows; never trust actor/organization/team from client.
  select u.display_name into v_reviewer
  from public.app_users u
  where u.auth_user_id=auth.uid()
    and u.active and u.role in ('asociacion','admin_general')
    and u.organizacion_id=v_doc.organizacion_id
    and exists (
      select 1 from public.app_user_permissions prm
      where prm.user_id=u.id
        and prm.organizacion_id=v_doc.organizacion_id
        and (prm.torneo_id is null or prm.torneo_id=v_doc.torneo_id)
        and (prm.categoria_id is null or prm.categoria_id=v_doc.categoria_id)
        and prm.equipo_id is null
        and prm.can_view and prm.can_review_documents
    )
    and exists (
      select 1 from public.team_players p
      join public.document_requirements r on r.id=v_doc.requirement_id
      join public.equipos e on e.id=v_doc.equipo_id
      join public.categorias c on c.id=v_doc.categoria_id
      join public.torneos t on t.id=v_doc.torneo_id
      where p.id=v_doc.player_id and p.activo
        and p.organizacion_id=v_doc.organizacion_id and p.torneo_id=v_doc.torneo_id
        and p.categoria_id=v_doc.categoria_id and p.equipo_id=v_doc.equipo_id
        and e.categoria_id=c.id and c.torneo_id=t.id
        and t.organizacion_id=v_doc.organizacion_id
        and r.activo and r.scope='player'
        and r.organizacion_id=v_doc.organizacion_id
        and (r.torneo_id is null or r.torneo_id=v_doc.torneo_id)
        and (r.categoria_id is null or r.categoria_id=v_doc.categoria_id)
    )
  limit 1;
  if v_reviewer is null then
    raise exception 'Solo Asociacion con permiso documental puede revisar este jugador'
      using errcode='42501';
  end if;
  if v_doc.storage_path is null or v_doc.file_name is null
    or v_doc.file_size is null or v_doc.file_size<1
    or not exists(
      select 1 from storage.objects o
      where o.bucket_id='documentos' and o.name=v_doc.storage_path
    ) then
    raise exception 'No existe archivo privado asociado para revisar'
      using errcode='22023';
  end if;
  if p_status='aprobado' and v_doc.vencimiento is not null
    and v_doc.vencimiento<current_date then
    raise exception 'Documento vencido: no se puede aprobar'
      using errcode='22023';
  end if;
  v_previous:=v_doc.status;
  if v_previous=p_status and
     coalesce(v_doc.observacion,'')=coalesce(v_reason,'') then
    return v_doc.id; -- repeated identical request is idempotent
  end if;
  update public.player_documents
  set status=p_status,observacion=v_reason,
      reviewed_by=v_reviewer,reviewed_at=now(),updated_at=now()
  where id=v_doc.id;
  insert into public.player_document_events(
    player_document_id,event_type,actor,detail
  ) values (
    v_doc.id,'revision',v_reviewer,
    left(format('%s -> %s; %s',
      coalesce(v_previous,'sin_estado'),p_status,coalesce(v_reason,'sin observacion')),2000)
  );
  return v_doc.id;
end;
$fn$;
revoke all on function public.review_player_document(uuid,text,text,text)
  from public,anon,authenticated;
grant execute on function public.review_player_document(uuid,text,text,text)
  to authenticated;
commit;
