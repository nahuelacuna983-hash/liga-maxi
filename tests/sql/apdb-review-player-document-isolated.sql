\set ON_ERROR_STOP on
-- Disposable PostgreSQL17 fixture: run AFTER apdb-player-circuit-isolated.sql.
alter table public.app_user_permissions
  add column can_review_documents boolean not null default false;
update public.app_user_permissions set can_review_documents=true
  where user_id='a7000000-0000-4000-8000-000000000021';
create table public.player_document_events(
 id uuid primary key default gen_random_uuid(),
 player_document_id uuid references public.player_documents(id) on delete cascade,
 event_type text not null,actor text not null, detail text,created_at timestamptz default now()
);
alter table public.player_document_events enable row level security;
-- Existing roster fixture only holds one player and one uploaded PDF.
\i supabase/migrations/20261219030000_apdb_review_player_document_rpc.sql
select set_config('apdb.test.reviewdoc',(select id::text from public.player_documents limit 1),false);
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000021',false);
set role authenticated;
select public.review_player_document(
 current_setting('apdb.test.reviewdoc')::uuid,'aprobado','FAKE CLIENT ACTOR',null
) as reviewed;
reset role;
do $$
begin
 if not exists(select 1 from public.player_documents
  where id=current_setting('apdb.test.reviewdoc')::uuid and status='aprobado'
   and reviewed_by='Asociacion' and reviewed_at is not null) then
   raise exception 'ASSERT: reviewer actor must be server-owned';
 end if;
 if (select count(*) from public.player_document_events where
  player_document_id=current_setting('apdb.test.reviewdoc')::uuid)<>1 then
   raise exception 'ASSERT: missing review event';
 end if;
end; $$;
-- Repetition must be idempotent.
set role authenticated;
select public.review_player_document(
 current_setting('apdb.test.reviewdoc')::uuid,'aprobado','FAKE',null
) as idempotent;
reset role;
do $$
begin
 if (select count(*) from public.player_document_events where
  player_document_id=current_setting('apdb.test.reviewdoc')::uuid)<>1 then
   raise exception 'ASSERT: idempotent request duplicated audit event';
 end if;
end; $$;
-- Authenticated delegate cannot overwrite approval even with a forged actor.
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
set role authenticated;
do $$
begin
 begin
  perform public.review_player_document(
   current_setting('apdb.test.reviewdoc')::uuid,'rechazado','Asociacion','prueba');
  raise exception 'ASSERT: delegate reviewed document';
 exception when insufficient_privilege then null;
 end;
end; $$;
reset role;
-- Association loses rights on revocation.
update public.app_user_permissions set can_review_documents=false
 where user_id='a7000000-0000-4000-8000-000000000021';
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000021',false);
set role authenticated;
do $$
begin
 begin
  perform public.review_player_document(
   current_setting('apdb.test.reviewdoc')::uuid,'rechazado','Asociacion','prueba');
  raise exception 'ASSERT: revoked association reviewed document';
 exception when insufficient_privilege then null;
 end;
end; $$;
reset role;
update public.app_user_permissions set can_review_documents=true
 where user_id='a7000000-0000-4000-8000-000000000021';
-- For observed and rejected decisions reason is mandatory.
set role authenticated;
do $$
begin
 begin
  perform public.review_player_document(
   current_setting('apdb.test.reviewdoc')::uuid,'observado','Asociacion',null);
  raise exception 'ASSERT: missing observation reason accepted';
 exception when invalid_parameter_value then null;
 end;
end; $$;
reset role;
-- Missing file cannot be approved.
update public.player_documents set storage_path='missing.pdf'
 where id=current_setting('apdb.test.reviewdoc')::uuid;
set role authenticated;
do $$
begin
 begin
  perform public.review_player_document(
   current_setting('apdb.test.reviewdoc')::uuid,'aprobado','Asociacion',null);
  raise exception 'ASSERT: absent Storage object approved';
 exception when invalid_parameter_value then null;
 end;
end; $$;
reset role;
do $$
begin
 if has_function_privilege('anon','public.review_player_document(uuid,text,text,text)','EXECUTE')
 or not has_function_privilege('authenticated','public.review_player_document(uuid,text,text,text)','EXECUTE') then
  raise exception 'ASSERT: invalid RPC grants';
 end if;
end; $$;
select 'PASS: association review, audit actor, cross-role denial and revocation' as result;
