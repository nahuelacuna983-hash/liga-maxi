\set ON_ERROR_STOP on

-- Disposable-only round trip. The snapshot is metadata, never document data.
create temp table document_rpc_relation_snapshot as
select c.relname, c.relacl::text as relacl, c.reloptions::text[] as reloptions,
       (select coalesce(string_agg(format('%s:%s:%s',x.grantee,x.privilege_type,x.is_grantable),',' order by x.grantee,x.privilege_type,x.is_grantable),'')
          from aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x) as effective_acl
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('v_team_documents_admin','v_player_documents_admin');

create temp table document_rpc_function_snapshot as
select p.oid::regprocedure::text as signature,
       pg_get_functiondef(p.oid) as definition,
       p.proacl::text as proacl
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('apdb_list_team_documents','apdb_list_player_documents');

create temp table document_rpc_restore_commands(command text not null);
create temp table document_rpc_revoke_commands(command text not null);

-- Generate exact ACL restoration statements for both relations and functions.
do $snapshot$
declare r record; role_sql text;
begin
  for r in
    select c.relname, x.grantee, x.privilege_type, x.is_grantable
    from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    cross join lateral aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x
    where n.nspname='public' and c.relname in ('v_team_documents_admin','v_player_documents_admin')
      and c.relacl is not null
  loop
    role_sql := case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end;
    insert into document_rpc_revoke_commands values(format('revoke all on public.%I from %s',r.relname,role_sql));
    insert into document_rpc_restore_commands values(format('grant %s on public.%I to %s%s',r.privilege_type,r.relname,role_sql,case when r.is_grantable then ' with grant option' else '' end));
  end loop;
  for r in
    select p.oid::regprocedure::text signature,x.grantee,x.privilege_type,x.is_grantable
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x
    where n.nspname='public' and p.proname in ('apdb_list_team_documents','apdb_list_player_documents')
      and p.proacl is not null
  loop
    role_sql := case when r.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(r.grantee)) end;
    insert into document_rpc_revoke_commands values(format('revoke all on function %s from %s',r.signature,role_sql));
    insert into document_rpc_restore_commands values(format('grant %s on function %s to %s%s',r.privilege_type,r.signature,role_sql,case when r.is_grantable then ' with grant option' else '' end));
  end loop;
end $snapshot$;

\ir ../../supabase/migrations/20261126000000_apdb_secure_document_rpc.sql

do $installed$
begin
  if to_regprocedure('public.apdb_list_team_documents(uuid)') is null
     or to_regprocedure('public.apdb_list_player_documents(uuid)') is null then
    raise exception 'APDB_DOCUMENT_RPC_INSTALL_FAILED';
  end if;
  if not has_function_privilege('authenticated','public.apdb_list_team_documents(uuid)','EXECUTE')
     or has_function_privilege('anon','public.apdb_list_team_documents(uuid)','EXECUTE') then
    raise exception 'APDB_DOCUMENT_RPC_PRIVILEGE_FAILED';
  end if;
  if not has_function_privilege('authenticated','public.apdb_list_player_documents(uuid)','EXECUTE')
     or has_function_privilege('anon','public.apdb_list_player_documents(uuid)','EXECUTE') then
    raise exception 'APDB_PLAYER_DOCUMENT_RPC_PRIVILEGE_FAILED';
  end if;
  if (select count(*) from team_documents) <> 2 or (select count(*) from player_documents) <> 2 then
    raise exception 'APDB_DOCUMENT_DATA_CHANGED';
  end if;
end $installed$;

-- Roll back only objects introduced by this installation and restore captured ACL/options.
do $rollback$
declare r record; option text; command text;
begin
  for r in select c.command from document_rpc_revoke_commands c loop execute r.command; end loop;
  execute 'revoke all on public.v_team_documents_admin from public,anon,authenticated';
  execute 'revoke all on public.v_player_documents_admin from public,anon,authenticated';
  execute 'revoke all on function public.apdb_list_team_documents(uuid) from public,anon,authenticated';
  execute 'revoke all on function public.apdb_list_player_documents(uuid) from public,anon,authenticated';
  for r in select c.command from document_rpc_restore_commands c loop execute r.command; end loop;
  execute 'alter view public.v_team_documents_admin reset (security_invoker,security_barrier)';
  execute 'alter view public.v_player_documents_admin reset (security_invoker,security_barrier)';
  for r in select relname,reloptions from document_rpc_relation_snapshot loop
    foreach option in array coalesce(r.reloptions,'{}') loop
      if option like 'security_invoker=%' or option like 'security_barrier=%' then
        execute format('alter view public.%I set (%s)',r.relname,option);
      end if;
    end loop;
  end loop;
  if not exists(select 1 from document_rpc_function_snapshot where signature='public.apdb_list_team_documents(uuid)') then execute 'drop function public.apdb_list_team_documents(uuid)'; end if;
  if not exists(select 1 from document_rpc_function_snapshot where signature='public.apdb_list_player_documents(uuid)') then execute 'drop function public.apdb_list_player_documents(uuid)'; end if;
  for r in select definition from document_rpc_function_snapshot loop execute r.definition; end loop;
end $rollback$;

do $verified$
begin
  raise notice 'APDB_DOCUMENT_ACL_DIAGNOSTIC team_before=% current=% player_before=% current=%',
    (select relacl from document_rpc_relation_snapshot where relname='v_team_documents_admin'),
    (select relacl::text from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='v_team_documents_admin'),
    (select relacl from document_rpc_relation_snapshot where relname='v_player_documents_admin'),
    (select relacl::text from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='v_player_documents_admin');
  if (select (select coalesce(string_agg(format('%s:%s:%s',x.grantee,x.privilege_type,x.is_grantable),',' order by x.grantee,x.privilege_type,x.is_grantable),'') from aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='v_team_documents_admin') is distinct from (select effective_acl from document_rpc_relation_snapshot where relname='v_team_documents_admin') then raise exception 'APDB_TEAM_VIEW_ACL_NOT_RESTORED'; end if;
  if (select (select coalesce(string_agg(format('%s:%s:%s',x.grantee,x.privilege_type,x.is_grantable),',' order by x.grantee,x.privilege_type,x.is_grantable),'') from aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='v_player_documents_admin') is distinct from (select effective_acl from document_rpc_relation_snapshot where relname='v_player_documents_admin') then
    raise exception 'APDB_PLAYER_VIEW_ACL_NOT_RESTORED before=% current=%',
      (select effective_acl from document_rpc_relation_snapshot where relname='v_player_documents_admin'),
      (select (select coalesce(string_agg(format('%s:%s:%s',x.grantee,x.privilege_type,x.is_grantable),',' order by x.grantee,x.privilege_type,x.is_grantable),'') from aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='v_player_documents_admin');
  end if;
  if (select reloptions from pg_class where relname='v_team_documents_admin') is distinct from (select reloptions from document_rpc_relation_snapshot where relname='v_team_documents_admin') or (select reloptions from pg_class where relname='v_player_documents_admin') is distinct from (select reloptions from document_rpc_relation_snapshot where relname='v_player_documents_admin') then raise exception 'APDB_DOCUMENT_VIEW_OPTIONS_NOT_RESTORED'; end if;
  if (select count(*) from team_documents) <> 2 or (select count(*) from player_documents) <> 2 then raise exception 'APDB_DOCUMENT_DATA_NOT_PRESERVED'; end if;
  raise notice 'APDB_DOCUMENT_RPC_ROUNDTRIP_OK';
end $verified$;
