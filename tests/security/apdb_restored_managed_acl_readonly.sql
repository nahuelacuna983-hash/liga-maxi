-- APdB 2027: diagnose Supabase managed-role restoration, READ ONLY.
-- Run ONLY on a disposable local copy of the authentic restored database.
-- Refuse hosted/server database by verifying the connection from the operator side,
-- including docker context and host. This script makes no changes.
\set ON_ERROR_STOP on

SELECT 'database_identity' AS check_name,
       current_database() AS object_name,
       current_user AS owner_name,
       current_setting('server_version') AS detail;

SELECT 'managed_role' AS check_name, rolname AS object_name,
       CASE WHEN rolcanlogin THEN 'LOGIN' ELSE 'NOLOGIN' END AS owner_name,
       CASE WHEN rolbypassrls THEN 'BYPASSRLS' ELSE 'RLS_ENFORCED' END AS detail
FROM pg_roles
WHERE rolname IN (
  'postgres', 'authenticator', 'anon', 'authenticated', 'service_role',
  'supabase_auth_admin', 'supabase_storage_admin', 'supabase_admin'
)
ORDER BY rolname;

SELECT 'schema_privileges' AS check_name,
       n.nspname AS object_name,
       r.rolname AS owner_name,
       concat('schema_owner=',pg_get_userbyid(n.nspowner),
         '; usage=',has_schema_privilege(r.oid,n.oid,'USAGE'),
         '; create=',has_schema_privilege(r.oid,n.oid,'CREATE')) AS detail
FROM pg_namespace n
CROSS JOIN pg_roles r
WHERE n.nspname IN ('public','auth','storage')
  AND r.rolname IN ('anon','authenticated','authenticator','supabase_auth_admin','supabase_storage_admin')
ORDER BY n.nspname,r.rolname;

SELECT 'managed_table_access' AS check_name,
       format('%I.%I',n.nspname,c.relname) AS object_name,
       r.rolname AS owner_name,
       concat('table_owner=',pg_get_userbyid(c.relowner),
         '; select=',has_table_privilege(r.oid,c.oid,'SELECT'),
         '; insert=',has_table_privilege(r.oid,c.oid,'INSERT'),
         '; update=',has_table_privilege(r.oid,c.oid,'UPDATE'),
         '; delete=',has_table_privilege(r.oid,c.oid,'DELETE'),
         '; rls=',c.relrowsecurity) AS detail
FROM pg_class c
JOIN pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN pg_roles r
WHERE ((n.nspname='storage' AND c.relname IN ('migrations','buckets','objects'))
    OR (n.nspname='auth' AND c.relname IN ('users','sessions','schema_migrations'))
    OR (n.nspname='public' AND c.relname IN ('team_players','document_requirements')))
  AND c.relkind IN ('r','p')
  AND r.rolname IN ('supabase_auth_admin','supabase_storage_admin','anon','authenticated')
ORDER BY object_name,r.rolname;

SELECT 'managed_function_access' AS check_name,
       p.oid::regprocedure::text AS object_name,
       pg_get_userbyid(p.proowner) AS owner_name,
       concat('anon_execute=',has_function_privilege('anon',p.oid,'EXECUTE'),
              '; authenticated_execute=',has_function_privilege('authenticated',p.oid,'EXECUTE'),
              '; security_definer=',p.prosecdef) AS detail
FROM pg_proc p
JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public'
  AND p.proname IN (
    'apdb_list_team_players_for_documents',
    'apdb_list_document_requirements_scoped',
    'apdb_set_player_eligibility')
ORDER BY object_name;

SELECT 'no_permission_changes_performed' AS check_name, 'READ_ONLY' AS object_name,
       current_user AS owner_name, 'NO_GO_UNTIL_MANAGED_ROLE_RESTORATION_VERIFIED' AS detail;
