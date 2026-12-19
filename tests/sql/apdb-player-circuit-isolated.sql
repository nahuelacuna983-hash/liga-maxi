\set ON_ERROR_STOP on
-- Apply after existing team-document isolated fixture, using same disposable DB.
alter table public.equipos add column nombre text;
update public.equipos set nombre=case when id='a7000000-0000-4000-8000-000000000011' then 'Equipo Sintetico Norte' else 'Equipo Sintetico Sur' end;
alter table public.app_user_permissions add column can_view boolean not null default true;
create table public.team_players (
 id uuid primary key default gen_random_uuid(),
 organizacion_id uuid, torneo_id uuid, categoria_id uuid, equipo_id uuid,
 equipo_nombre text not null, nombre text not null, dni text, dorsal text,
 activo boolean not null default true, created_by text
);
create table public.player_documents (
 id uuid primary key default gen_random_uuid(),
 player_id uuid not null references public.team_players(id),
 requirement_id uuid not null,
 organizacion_id uuid,torneo_id uuid,categoria_id uuid,equipo_id uuid,
 equipo_nombre text not null, uploaded_by text,
 storage_path text,file_name text,file_type text,file_size bigint,
 vencimiento date,status text not null default 'pendiente',
 observacion text,reviewed_by text,reviewed_at timestamptz,
 updated_at timestamptz default now(),
 unique(player_id,requirement_id)
);
alter table public.team_players enable row level security;
alter table public.player_documents enable row level security;
insert into public.document_requirements(
  id,organizacion_id,torneo_id,categoria_id,activo,scope
) values (
 'a7000000-0000-4000-8000-000000000302',
 'a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000002',
 'a7000000-0000-4000-8000-000000000003',true,'player'
);
\i supabase/migrations/20261219020000_apdb_player_onboarding_rpc_candidate.sql

set role authenticated;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
select public.add_team_player(
 null,'a7000000-0000-4000-8000-000000000002',
 'a7000000-0000-4000-8000-000000000003',
 'a7000000-0000-4000-8000-000000000011',
 'spoofed team','Jugador Prueba Norte','12345678','15','spoofed actor'
) as created_player;
reset role;
do $$
begin
 if (select count(*) from public.team_players)<>1 then
   raise exception 'ASSERT: expected exactly one synthetic player';
 end if;
 if (select count(*) from public.player_documents)<>1 then
   raise exception 'ASSERT: missing generated player requirement row';
 end if;
 if (select created_by from public.team_players limit 1)<>'Norte' then
   raise exception 'ASSERT: creator spoofed from frontend';
 end if;
end;
$$;
select set_config('apdb.test.player_doc_id',(select id::text from public.player_documents limit 1),false);

set role authenticated;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
do $$
begin
 begin
  perform public.add_team_player(
    null,'a7000000-0000-4000-8000-000000000002',
    'a7000000-0000-4000-8000-000000000003',
    'a7000000-0000-4000-8000-000000000012',
    'Sur','Jugador Intruso','88888888','9','Norte');
  raise exception 'ASSERT: unauthorized cross team player inserted';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.add_team_player(
    null,'a7000000-0000-4000-8000-000000000002',
    'a7000000-0000-4000-8000-000000000003',
    'a7000000-0000-4000-8000-000000000011',
    'Norte','Jugador Prueba Norte','12345678','15','Norte');
  raise exception 'ASSERT: duplicate player inserted';
 exception when unique_violation then null;
 end;
end;
$$;
select public.apdb_player_document_upload_ready(
 current_setting('apdb.test.player_doc_id')::uuid
) as north_ready;
reset role;
insert into storage.objects(bucket_id,name,owner_id,metadata)
select 'documentos',
'apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/jugadores/'
 || p.id || '/a7000000-0000-4000-8000-000000000302/1700000000000-prueba.pdf',
'a7000000-0000-4000-8000-000000000022',
'{"mimetype":"application/pdf","size":"123"}'::jsonb
from public.team_players p;
select set_config('apdb.test.player_path',(select name from storage.objects where name like '%jugadores/%' limit 1),false);

select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
set role authenticated;
select public.mark_player_document_uploaded(
 current_setting('apdb.test.player_doc_id')::uuid,
 'falsificado',
 (select name from storage.objects where name like '%jugadores/%' limit 1),
 'prueba.pdf','application/pdf',123,null
) as marked;
reset role;
do $$
begin
 if not exists(select 1 from public.player_documents
               where file_name='prueba.pdf' and uploaded_by='Norte' and status='pendiente') then
   raise exception 'ASSERT: valid player file registration missing';
 end if;
end;
$$;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000023',false);
set role authenticated;
do $$
begin
 if public.apdb_player_document_upload_ready(current_setting('apdb.test.player_doc_id')::uuid) then
   raise exception 'ASSERT: Sur can edit Norte document';
 end if;
end;
$$;
reset role;
select set_config('request.jwt.claim.sub','a7000000-0000-4000-8000-000000000022',false);
update public.app_user_permissions set can_load_documents=false where user_id='a7000000-0000-4000-8000-000000000022';
set role authenticated;
do $$
begin
 if public.apdb_player_document_upload_ready(current_setting('apdb.test.player_doc_id')::uuid) then
   raise exception 'ASSERT: revoked player write accepted';
 end if;
end;
$$;
reset role;
do $$
begin
 if has_function_privilege('anon','public.add_team_player(uuid,uuid,uuid,uuid,text,text,text,text,text)','EXECUTE')
 or has_function_privilege('anon','public.mark_player_document_uploaded(uuid,text,text,text,text,bigint,date)','EXECUTE') then
   raise exception 'ASSERT: anon execute granted';
 end if;
end;
$$;
select 'PASS: player admission, requirement, private object registration and negative grants' as verdict;
