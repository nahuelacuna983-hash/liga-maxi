select encode(sha256(convert_to(jsonb_build_object(
 'functions',(select jsonb_agg(row_to_json(x) order by x.signature) from (select p.oid::regprocedure::text signature,pg_get_functiondef(p.oid) definition,pg_get_userbyid(proowner) owner,proacl::text acl from pg_proc p where pronamespace='public'::regnamespace and (proname like 'apdb_%' or proname='get_current_app_user_permissions')) x),
 'policies',(select jsonb_agg(row_to_json(x) order by x.schemaname,x.tablename,x.policyname) from pg_policies x where schemaname in ('public','storage')),
 'relations',(select jsonb_agg(row_to_json(x) order by x.name) from (select c.oid::regclass::text name,c.relacl::text acl,c.relowner,c.relrowsecurity,c.relforcerowsecurity from pg_class c where relnamespace in ('public'::regnamespace,'storage'::regnamespace) and relkind in ('r','v')) x),
 'columns',(select jsonb_agg(row_to_json(x) order by x.rel,x.attnum) from (select attrelid::regclass::text rel,attnum,attname,atttypid,attnotnull,attacl::text acl from pg_attribute where attrelid in(select oid from pg_class where relnamespace in ('public'::regnamespace,'storage'::regnamespace)) and attnum>0 and not attisdropped) x),
 'assignments',(select coalesce(jsonb_agg(to_jsonb(p) order by p.id),'[]') from public.app_user_permissions p)
 )::text,'UTF8')),'hex');
