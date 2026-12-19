\set ON_ERROR_STOP on
-- Run after the player SQL acceptance and its association review test.
create table public.document_events (
 id uuid primary key default gen_random_uuid(),
 team_document_id uuid references public.team_documents(id),
 event_type text not null, actor text, detail text, created_at timestamptz default now()
);
alter table public.document_events enable row level security;
-- The original team fixture has a single Norte Storage object with path matching the team-document record.
update public.team_documents
 set storage_path='apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/123-test.pdf',
     file_name='test.pdf',file_size=123,file_type='application/pdf'
 where id='a7000000-0000-4000-8000-000000000401';
\i supabase/migrations/20261219040000_apdb_review_team_document_rpc.sql
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000021',false);
set role authenticated;
select public.review_team_document('a7000000-0000-4000-8000-000000000401','aprobado','FORGED',null);
reset role;
do $$
begin
 if not exists (select 1 from public.team_documents
   where id='a7000000-0000-4000-8000-000000000401'
   and status='aprobado' and reviewed_by='Asociacion' and reviewed_at is not null) then
   raise exception 'ASSERT: team document reviewer attribution invalid';
 end if;
 if (select count(*) from public.document_events
     where team_document_id='a7000000-0000-4000-8000-000000000401'
       and actor='Asociacion')<>1 then
   raise exception 'ASSERT: missing team review audit';
 end if;
end; $$;
set role authenticated;
select public.review_team_document('a7000000-0000-4000-8000-000000000401','aprobado','FAKE',null);
reset role;
do $$
begin
 if (select count(*) from public.document_events
     where team_document_id='a7000000-0000-4000-8000-000000000401')<>1 then
   raise exception 'ASSERT: duplicated team review event';
 end if;
end; $$;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
set role authenticated;
do $$
begin
 begin
  perform public.review_team_document('a7000000-0000-4000-8000-000000000401',
   'rechazado','Asociacion','forged');
  raise exception 'ASSERT: delegate may review';
 exception when insufficient_privilege then null;
 end;
end; $$;
reset role;
update public.app_user_permissions set can_review_documents=false
 where user_id='a7000000-0000-4000-8000-000000000021';
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000021',false);
set role authenticated;
do $$
begin
 begin
  perform public.review_team_document('a7000000-0000-4000-8000-000000000401',
   'rechazado','Asociacion','revoked');
  raise exception 'ASSERT: revoked Association may review';
 exception when insufficient_privilege then null;
 end;
end; $$;
reset role;
update public.app_user_permissions set can_review_documents=true
 where user_id='a7000000-0000-4000-8000-000000000021';
set role authenticated;
do $$
begin
 begin
  perform public.review_team_document('a7000000-0000-4000-8000-000000000401',
   'observado','Asociacion','');
  raise exception 'ASSERT: missing observation accepted';
 exception when invalid_parameter_value then null;
 end;
end; $$;
reset role;
update public.team_documents set storage_path='nonexistent.pdf'
 where id='a7000000-0000-4000-8000-000000000401';
set role authenticated;
do $$
begin
 begin
  perform public.review_team_document('a7000000-0000-4000-8000-000000000401',
   'aprobado','Asociacion',null);
  raise exception 'ASSERT: missing file approved';
 exception when invalid_parameter_value then null;
 end;
end; $$;
reset role;
do $$
begin
 if has_function_privilege('anon','public.review_team_document(uuid,text,text,text)','EXECUTE')
 or not has_function_privilege('authenticated','public.review_team_document(uuid,text,text,text)','EXECUTE') then
  raise exception 'ASSERT: team review execution privileges invalid';
 end if;
end; $$;
select 'PASS: team document review only by Association; audit, revocation, idempotency' as result;
