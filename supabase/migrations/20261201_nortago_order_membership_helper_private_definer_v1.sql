-- Move membership lookup privilege elevation out of the exposed public API schema.
-- The public wrapper is SECURITY INVOKER; the private helper is not PostgREST-exposed.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;
create or replace function private.has_business_role_secure(p_business_id uuid,p_roles text[])
returns boolean language sql stable security definer
set search_path=pg_catalog,public,auth
as $fn$
 select exists(select 1 from public.business_users bu
   where bu.business_id=p_business_id and bu.user_id=auth.uid() and bu.role=any(p_roles));
$fn$;
revoke all on function private.has_business_role_secure(uuid,text[]) from public,anon;
grant execute on function private.has_business_role_secure(uuid,text[]) to authenticated,service_role;
create or replace function public.has_business_role(p_business_id uuid,p_roles text[])
returns boolean language sql stable security invoker
set search_path=pg_catalog,public,private
as $fn$ select private.has_business_role_secure(p_business_id,p_roles) $fn$;
revoke all on function public.has_business_role(uuid,text[]) from public,anon;
grant execute on function public.has_business_role(uuid,text[]) to authenticated,service_role;
