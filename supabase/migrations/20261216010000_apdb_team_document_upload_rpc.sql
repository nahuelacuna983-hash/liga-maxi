-- APdB 2027 staging candidate: authenticated team-document upload registration.
-- Do not apply on production. Requires isolated/JWT acceptance before hosted rollout.
begin;

create or replace function public.apdb_team_document_upload_ready(p_document_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_doc public.team_documents%rowtype;
begin
  if auth.uid() is null then return false; end if;

  select * into v_doc from public.team_documents where id = p_document_id;
  if not found or v_doc.organizacion_id is null or v_doc.torneo_id is null
      or v_doc.categoria_id is null or v_doc.equipo_id is null then
    return false;
  end if;

  return exists (
    select 1
    from public.app_users u
    join public.app_user_permissions p on p.user_id = u.id
    join public.torneos t on t.id = v_doc.torneo_id
    join public.categorias c on c.id = v_doc.categoria_id and c.torneo_id = t.id
    join public.equipos e on e.id = v_doc.equipo_id and e.categoria_id = c.id
    join public.document_requirements req on req.id = v_doc.requirement_id
    where u.auth_user_id = auth.uid() and u.active
      and u.organizacion_id = v_doc.organizacion_id
      and t.organizacion_id = v_doc.organizacion_id
      and req.organizacion_id = v_doc.organizacion_id
      and (req.torneo_id is null or req.torneo_id = v_doc.torneo_id)
      and (req.categoria_id is null or req.categoria_id = v_doc.categoria_id)
      and req.activo and req.scope = 'team'
      and p.organizacion_id = v_doc.organizacion_id and p.can_load_documents
      and (p.torneo_id is null or p.torneo_id = v_doc.torneo_id)
      and (p.categoria_id is null or p.categoria_id = v_doc.categoria_id)
      and (p.equipo_id is null or p.equipo_id = v_doc.equipo_id)
      and (
        (u.role = 'delegado' and p.equipo_id = v_doc.equipo_id)
        or (u.role in ('asociacion','admin_general') and p.equipo_id is null)
      )
  );
end;
$$;

create or replace function public.mark_team_document_uploaded(
  p_document_id uuid,
  p_file_name text,
  p_file_size bigint,
  p_file_type text,
  p_storage_path text,
  p_uploaded_by text,
  p_vencimiento date default null
)
returns uuid
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_doc public.team_documents%rowtype;
  v_obj storage.objects%rowtype;
  v_seg text[];
  v_mime text;
  v_size text;
begin
  if auth.uid() is null or not public.apdb_team_document_upload_ready(p_document_id) then
    raise exception 'sin permiso documental vigente' using errcode = '42501';
  end if;
  select * into v_doc from public.team_documents where id = p_document_id for update;
  if not found then raise exception 'documento inexistente' using errcode = '22023'; end if;

  if p_storage_path is null or length(p_storage_path) > 1024
     or p_storage_path like '%..%' or p_storage_path like '%//%'
     or p_file_name is null or length(trim(p_file_name)) = 0
     or p_file_name like '%/%' or position(chr(92) in p_file_name) > 0
     or p_file_size is null or p_file_size < 1 or p_file_size > 10485760
     or p_file_type not in ('application/pdf','image/jpeg','image/png')
     or (p_file_type = 'application/pdf' and lower(p_file_name) !~ '[.]pdf$')
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '[.](jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '[.]png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] !~ '^[0-9]+-[a-z0-9._-]+$'
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
) then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;

    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
) then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
)
     or (p_file_type = 'image/jpeg' and lower(p_file_name) !~ '\\.(jpg|jpeg)$')
     or (p_file_type = 'image/png' and lower(p_file_name) !~ '\\.png$') then
    raise exception 'archivo no permitido' using errcode = '22023';
  end if;

  v_seg := string_to_array(p_storage_path, '/');
  if coalesce(array_length(v_seg,1),0) <> 6
    or v_seg[4] <> v_doc.equipo_id::text
    or v_seg[5] <> v_doc.requirement_id::text
    or v_seg[6] <> substring(p_storage_path from '[^/]+$')
    or not public.apdb_storage_team_path_allowed(p_storage_path,'create') then
    raise exception 'ruta documental no autorizada' using errcode = '42501';
  end if;

  select * into v_obj from storage.objects
   where bucket_id = 'documentos' and name = p_storage_path
     and owner_id = auth.uid()::text;
  if not found then
    raise exception 'archivo no encontrado para la identidad autenticada' using errcode = '42501';
  end if;

  v_mime := v_obj.metadata->>'mimetype';
  v_size := v_obj.metadata->>'size';
  if v_mime is distinct from p_file_type
    or v_size !~ '^[0-9]+$'
    or v_size::bigint <> p_file_size then
    raise exception 'metadatos de archivo inconsistentes' using errcode = '22023';
  end if;

  update public.team_documents
     set uploaded_by = (select display_name from public.app_users
                        where auth_user_id = auth.uid() and active
                          and organizacion_id = v_doc.organizacion_id limit 1),
         storage_path = p_storage_path,
         file_name = p_file_name,
         file_type = p_file_type,
         file_size = p_file_size,
         vencimiento = p_vencimiento,
         status = 'pendiente',
         observacion = null,
         reviewed_by = null,
         reviewed_at = null,
         updated_at = now()
   where id = v_doc.id;
  return v_doc.id;
end;
$$;

revoke all on function public.apdb_team_document_upload_ready(uuid) from public, anon, authenticated;
grant execute on function public.apdb_team_document_upload_ready(uuid) to authenticated;
revoke all on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) from public, anon, authenticated;
grant execute on function public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date) to authenticated;
commit;
