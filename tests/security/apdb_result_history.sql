-- Disposable cluster ONLY. Driven by apdb_result_history.cjs.
create role anon;
create role authenticated;
create schema auth;
create function auth.uid() returns uuid language sql as
  $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql as
  $$select jsonb_build_object('is_anonymous',current_setting('test.anonymous',true)='yes')$$;
-- SCHEMA
alter table public.result_change_logs enable row level security;
alter default privileges grant execute on functions to anon,authenticated;
-- MIGRATION
begin;
create function public.f(n int) returns uuid language sql as $$select md5(n::text)::uuid$$;
insert into public.app_users(id,auth_user_id,organizacion_id,role,display_name)
values(f(1),f(2),f(3),'asociacion','A');
insert into public.torneos(id,organizacion_id,nombre,temporada)
values(f(10),f(3),'A','2027'),(f(11),f(3),'B','2027'),(f(12),f(4),'C','2027'),(f(13),f(3),'D','2026');
insert into public.categorias(id,torneo_id,nombre)
select f(n+10),f(n),'Cat' from generate_series(10,13) n;
insert into public.categorias(id,torneo_id,nombre) values(f(24),f(10),'Otra');
insert into public.partidos(id,categoria_id,local,visitante)
select f(n+10),f(n),'L','V' from generate_series(20,24) n;
insert into public.result_change_logs(partido_id,categoria_id,torneo_id,accion,created_at)
select f(30),f(20),f(10),n::text,'2027-01-01'::date+n from generate_series(1,125) n;
insert into public.result_change_logs(partido_id,categoria_id,torneo_id,accion,created_at)
values (f(34),f(24),f(10),'otra','2030-01-01'),(f(31),f(21),f(11),'B','2031-01-01'),
(f(32),f(22),f(12),'ajena','2032-01-01'),(f(33),f(23),f(13),'vieja','2033-01-01'),
(f(32),f(20),f(10),'partido falso','2034-01-01'),(f(30),f(20),f(12),'torneo falso','2035-01-01');
insert into public.app_user_permissions(user_id,organizacion_id,torneo_id,categoria_id,can_view,can_correct_results)
select f(1),f(3),f(10),f(20),true,true from generate_series(1,2);
create function public.expect_denied() returns void language plpgsql security invoker as $$
begin
  perform * from public.apdb_list_result_change_logs_admin();
  raise exception 'unexpected access for %',current_user;
exception when insufficient_privilege then null;
end $$;
do $$begin
  if has_table_privilege('authenticated','public.result_change_logs','select')
    or has_table_privilege('authenticated','public.v_result_change_logs_admin','select')
    or has_table_privilege('anon','public.result_change_logs','select')
    or has_table_privilege('anon','public.v_result_change_logs_admin','select')
    or has_function_privilege('anon','public.apdb_list_result_change_logs_admin(integer)','execute')
    then raise exception 'unexpected ACL'; end if;
end $$;
set local role anon;
select expect_denied();
reset role;
set local role authenticated;
select expect_denied();
select set_config('test.uid',f(2)::text,true);
do $$begin
  if (select count(*) from apdb_list_result_change_logs_admin(999)) <> 120
    or (select count(distinct accion) from apdb_list_result_change_logs_admin(null)) <> 120
    or (select accion from apdb_list_result_change_logs_admin(0)) <> '125'
    or exists(select from apdb_list_result_change_logs_admin() where accion !~ '^[0-9]+$')
    then raise exception 'category isolation, duplicates, order or limit'; end if;
end $$;
set local test.anonymous='yes';
select expect_denied();
set local test.anonymous='no';
reset role;
update app_user_permissions set categoria_id=null;
set local role authenticated;
do $$begin if (select accion from apdb_list_result_change_logs_admin(1)) <> 'otra' then raise exception 'tournament scope'; end if; end $$;
reset role;
update app_user_permissions set torneo_id=null;
set local role authenticated;
do $$begin if (select accion from apdb_list_result_change_logs_admin(1)) <> 'B' then raise exception 'org scope'; end if; end $$;
reset role;
update app_users set role='delegado';
set local role authenticated;
select expect_denied();
reset role;
update app_users set role='asociacion',active=false;
set local role authenticated;
select expect_denied();
reset role;
update app_users set active=true;
update app_user_permissions set can_view=false;
set local role authenticated;
select expect_denied();
reset role;
update app_user_permissions set can_view=true,can_correct_results=false;
set local role authenticated;
select expect_denied();
reset role;
update app_user_permissions set can_correct_results=true,equipo_id=f(50);
set local role authenticated;
select expect_denied();
reset role;
update app_user_permissions set equipo_id=null,organizacion_id=f(4);
set local role authenticated;
select expect_denied();
reset role;
delete from app_user_permissions;
set local role authenticated;
select expect_denied();
rollback;
