-- APdB 2027 / PR #44 — PRE-INSTALL READ-ONLY GATE
-- SELECT ONLY. No migrations, locks, fixture changes, secrets, or data writes.
-- Run in the explicitly selected disposable/staging environment; never production.
--
-- Result meaning:
-- READY    = dependency already exists and access is compatible.
-- PENDING  = expected candidate migration has not been applied (NO-GO for release).
-- BLOCKED  = missing prerequisite or insecure privilege (NO-GO).
--
with dependencies(name, present, expected_before_install) as (
  values
   ('team_players table', to_regclass('public.team_players') is not null, true),
   ('eligibility history table', to_regclass('public.apdb_player_eligibility_events') is not null, false),
   ('roster scope predicate', to_regprocedure('public.apdb_document_access_allowed(uuid,uuid,uuid)') is not null, true),
   ('scoped roster RPC', to_regprocedure('public.apdb_list_team_players_for_documents(uuid)') is not null, false),
   ('eligibility decision RPC', to_regprocedure('public.apdb_set_player_eligibility(uuid,text,text)') is not null, false),
   ('eligibility read RPC', to_regprocedure('public.apdb_get_player_eligibility(uuid)') is not null, false),
   ('eligibility candidates RPC', to_regprocedure('public.apdb_list_player_eligibility_candidates(uuid)') is not null, false),
   ('referee eligibility RPC', to_regprocedure('public.apdb_get_referee_eligibility(uuid)') is not null, false),
   ('eligibility history RPC', to_regprocedure('public.apdb_get_player_eligibility_history(uuid)') is not null, false),
   ('secure sports read RPC', to_regprocedure('public.apdb_list_sports_admin(text,uuid)') is not null, true),
   ('secure playoff result RPC', to_regprocedure('public.apdb_set_playoff_result(uuid,integer,integer)') is not null, true),
   ('administrative onboarding RPC', to_regprocedure('public.apdb_ensure_tournament_category_teams(text,text,text,jsonb)') is not null, true)
)
select name, present, case
 when expected_before_install and present then 'READY'
 when expected_before_install and not present then 'BLOCKED'
 when not expected_before_install and present then 'READY'
 else 'PENDING'
end as state
from dependencies order by name;

with required(name,type) as (
 values ('id','uuid'), ('organizacion_id','uuid'), ('categoria_id','uuid'),
 ('equipo_id','uuid'), ('equipo_nombre','text'), ('nombre','text'),
 ('dni','text'), ('dorsal','text'), ('activo','boolean'),
 ('baja_solicitada','boolean'), ('baja_motivo','text'),
 ('baja_solicitada_por','text'), ('baja_solicitada_en','timestamp with time zone'),
 ('updated_at','timestamp with time zone')
)
select required.name, required.type as expected_type,
 coalesce(c.data_type,'MISSING') as actual_type,
 case when c.data_type=required.type then 'READY' else 'BLOCKED' end as state
from required left join information_schema.columns c
on c.table_schema='public' and c.table_name='team_players'
and c.column_name=required.name
order by required.name;

select c.relname as table_name,
 c.relrowsecurity as rls_enabled,
 has_table_privilege('anon',c.oid,'SELECT') as anon_select,
 has_table_privilege('authenticated',c.oid,'SELECT') as authenticated_select,
 case when c.relrowsecurity and not has_table_privilege('anon',c.oid,'SELECT')
 then 'READY' else 'REVIEW' end as state
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('team_players','player_documents','document_requirements')
and c.relkind='r'
order by c.relname;

select p.proname,
 pg_get_function_identity_arguments(p.oid) as signature,
 p.prosecdef as security_definer,
 has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
 has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_execute,
 case when has_function_privilege('anon',p.oid,'EXECUTE') then 'BLOCKED'
      when not has_function_privilege('authenticated',p.oid,'EXECUTE') then 'BLOCKED'
      else 'READY' end as state
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in (
 'apdb_document_access_allowed','apdb_list_team_players_for_documents',
 'apdb_list_team_documents','apdb_list_player_documents',
 'apdb_set_player_eligibility','apdb_get_player_eligibility',
 'apdb_list_player_eligibility_candidates','apdb_get_referee_eligibility',
 'apdb_get_player_eligibility_history',
 'apdb_list_sports_admin','apdb_set_playoff_result'
)
order by p.proname;

-- Compatibility and release checks NOT decided by schema existence:
-- 1. Inspect pg_get_functiondef(apdb_document_access_allowed) and verify
--    Association needs the intended review grant. Do NOT silently broaden it.
-- 2. JWT tests: anon denied; delegate sees only assigned team; foreign org empty;
--    Association without review grant denied; Association with grant sees all.
-- 3. Check document_requirements through a scoped RPC or explicit unavailable UI.
-- 4. Verify independent eligibility events are immutable, and prior decisions
--    become invalid after changes to roster scope.
-- 5. Backup/restore rehearsal and written deployment/rollback authorization.
