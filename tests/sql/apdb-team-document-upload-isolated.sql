\set ON_ERROR_STOP on
create schema auth;
create schema storage;
create role authenticated nologin;
create role anon nologin;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema public,auth to authenticated,anon;
grant execute on function auth.uid() to authenticated,anon;
create table public.app_users (
 id uuid primary key, auth_user_id uuid, organizacion_id uuid,
 display_name text, role text, active boolean
);
create table public.app_user_permissions (
 user_id uuid, organizacion_id uuid, torneo_id uuid, categoria_id uuid,
 equipo_id uuid, can_load_documents boolean
);
create table public.organizaciones (id uuid primary key, slug text);
create table public.torneos (id uuid primary key, organizacion_id uuid, temporada text);
create table public.categorias (id uuid primary key, torneo_id uuid, nombre text);
create table public.equipos (id uuid primary key, categoria_id uuid);
create table public.document_requirements (
 id uuid primary key, organizacion_id uuid, torneo_id uuid,
 categoria_id uuid, activo boolean, scope text
);
create table public.team_documents (
 id uuid primary key, requirement_id uuid, organizacion_id uuid,
 torneo_id uuid, categoria_id uuid, equipo_id uuid, equipo_nombre text,
 uploaded_by text, storage_path text, file_name text, file_type text,
 file_size bigint, vencimiento date, status text, observacion text,
 reviewed_by text, reviewed_at timestamptz, updated_at timestamptz
);
create table storage.objects (
 bucket_id text, name text, owner_id text, metadata jsonb
);
-- Minimal synthetic equivalent of the private Storage path authorization contract.
-- The full scope/JWT policy is exercised in separate Supabase HTTP isolated tests.
create function public.apdb_storage_path_allowed(p_path text,p_operation text)
returns boolean language sql stable security definer as $$
  select p_operation = 'upload' and
    p_path like 'apdb-staging-sintetica/2027/femenino-staging/%' and
    auth.uid() is not null
$$;

insert into public.organizaciones values ('a7000000-0000-4000-8000-000000000001','apdb-staging-sintetica');
insert into public.torneos values ('a7000000-0000-4000-8000-000000000002','a7000000-0000-4000-8000-000000000001','2027');
insert into public.categorias values ('a7000000-0000-4000-8000-000000000003','a7000000-0000-4000-8000-000000000002','Femenino Staging');
insert into public.equipos values
 ('a7000000-0000-4000-8000-000000000011','a7000000-0000-4000-8000-000000000003'),
 ('a7000000-0000-4000-8000-000000000012','a7000000-0000-4000-8000-000000000003');
insert into public.document_requirements values
 ('a7000000-0000-4000-8000-000000000301','a7000000-0000-4000-8000-000000000001',
  'a7000000-0000-4000-8000-000000000002','a7000000-0000-4000-8000-000000000003',true,'team');
insert into public.team_documents(id,requirement_id,organizacion_id,torneo_id,categoria_id,equipo_id,equipo_nombre,status)
values
 ('a7000000-0000-4000-8000-000000000401','a7000000-0000-4000-8000-000000000301',
  'a7000000-0000-4000-8000-000000000001','a7000000-0000-4000-8000-000000000002',
  'a7000000-0000-4000-8000-000000000003','a7000000-0000-4000-8000-000000000011','Norte','pendiente'),
 ('a7000000-0000-4000-8000-000000000402','a7000000-0000-4000-8000-000000000301',
  'a7000000-0000-4000-8000-000000000001','a7000000-0000-4000-8000-000000000002',
  'a7000000-0000-4000-8000-000000000003','a7000000-0000-4000-8000-000000000012','Sur','pendiente');
insert into public.app_users values
 ('a7000000-0000-4000-8000-000000000021','a7000000-0000-4000-8000-000000000021','a7000000-0000-4000-8000-000000000001','Asociacion','asociacion',true),
 ('a7000000-0000-4000-8000-000000000022','a7000000-0000-4000-8000-000000000022','a7000000-0000-4000-8000-000000000001','Norte','delegado',true),
 ('a7000000-0000-4000-8000-000000000023','a7000000-0000-4000-8000-000000000023','a7000000-0000-4000-8000-000000000001','Sur','delegado',true);
insert into public.app_user_permissions values
 ('a7000000-0000-4000-8000-000000000021','a7000000-0000-4000-8000-000000000001',
  'a7000000-0000-4000-8000-000000000002','a7000000-0000-4000-8000-000000000003',null,true),
 ('a7000000-0000-4000-8000-000000000022','a7000000-0000-4000-8000-000000000001',
  'a7000000-0000-4000-8000-000000000002','a7000000-0000-4000-8000-000000000003',
  'a7000000-0000-4000-8000-000000000011',true),
 ('a7000000-0000-4000-8000-000000000023','a7000000-0000-4000-8000-000000000001',
  'a7000000-0000-4000-8000-000000000002','a7000000-0000-4000-8000-000000000003',
  'a7000000-0000-4000-8000-000000000012',true);
insert into storage.objects values (
 'documentos',
 'apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/123-test.pdf',
 'a7000000-0000-4000-8000-000000000022',
 '{"mimetype":"application/pdf","size":"123"}'
);
alter table public.team_documents enable row level security;
alter table storage.objects enable row level security;

\i supabase/migrations/20261216010000_apdb_team_document_upload_rpc.sql

create or replace procedure assert_true(p_value boolean,p_label text)
language plpgsql as $$
begin
  if not coalesce(p_value,false) then raise exception 'ASSERT FAILED: %',p_label; end if;
end;
$$;
create or replace procedure assert_denied(p_user uuid, p_document uuid, p_label text)
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub',coalesce(p_user::text,''),true);
  if public.apdb_team_document_upload_ready(p_document) then
    raise exception 'ASSERT FAILED: %',p_label;
  end if;
end;
$$;
grant execute on procedure assert_true(boolean,text) to authenticated;
grant execute on procedure assert_denied(uuid,uuid,text) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
call assert_true(public.apdb_team_document_upload_ready('a7000000-0000-4000-8000-000000000401'),'north allowed');
call assert_denied('a7000000-0000-4000-8000-000000000022','a7000000-0000-4000-8000-000000000402','north denied south');
call assert_denied('a7000000-0000-4000-8000-000000000023','a7000000-0000-4000-8000-000000000401','south denied north');
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
select public.mark_team_document_uploaded(
 'a7000000-0000-4000-8000-000000000401','test.pdf',123,'application/pdf',
 'apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/123-test.pdf','forged actor',null);
reset role;
do $$
begin
  if not exists (select 1 from public.team_documents
   where id='a7000000-0000-4000-8000-000000000401'
     and file_name='test.pdf' and uploaded_by='Norte') then
    raise exception 'ASSERT FAILED: registered object or server-owned actor';
  end if;
end; $$;
set role authenticated;
do $$
begin
  begin
    perform public.mark_team_document_uploaded('a7000000-0000-4000-8000-000000000401',
      'wrong.pdf',123,'application/pdf',
      'apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/missing.pdf','Norte',null);
    raise exception 'ASSERT FAILED: nonexistent object accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
update public.app_users set active=false where role='delegado' and id='a7000000-0000-4000-8000-000000000022';
set role authenticated;
call assert_denied('a7000000-0000-4000-8000-000000000022','a7000000-0000-4000-8000-000000000401','revoked denied');
reset role;
update public.app_users set active=true where id='a7000000-0000-4000-8000-000000000022';
set role authenticated;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000021',false);
call assert_true(public.apdb_team_document_upload_ready('a7000000-0000-4000-8000-000000000401'),'association allowed');
reset role;
select set_config('request.jwt.claim.sub','',false);
call assert_true(not has_function_privilege('anon', 'public.apdb_team_document_upload_ready(uuid)','EXECUTE'),
 'anonymous EXECUTE denied on preflight');
call assert_true(not has_function_privilege('anon', 'public.mark_team_document_uploaded(uuid,text,bigint,text,text,text,date)','EXECUTE'),
 'anonymous EXECUTE denied on registration');
set role authenticated;
call assert_denied(null,'a7000000-0000-4000-8000-000000000401','missing JWT denied');
reset role;
select 'PASS: isolated PostgreSQL17 document upload RPC roles, ownership and registration' as result;
