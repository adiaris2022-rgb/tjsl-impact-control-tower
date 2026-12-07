-- Disposable PostgreSQL CI fixture: model the managed Supabase migration executor.
-- This is not applied to Supabase staging or production.
do $$
begin
  if not exists (select 1 from pg_roles where rolname='nortago_order_migration_executor_ci') then
    create role nortago_order_migration_executor_ci
      nologin noinherit createrole nosuperuser nocreatedb noreplication nobypassrls;
  end if;
end
$$;

grant usage on schema public to nortago_order_migration_executor_ci with grant option;
grant usage on schema auth to nortago_order_migration_executor_ci;
grant usage on schema private to nortago_order_migration_executor_ci with grant option;
grant execute on function private.has_business_role_secure(uuid,text[])
  to nortago_order_migration_executor_ci with grant option;
grant create on schema public to nortago_order_migration_executor_ci with grant option;

alter table public.otc_orders owner to nortago_order_migration_executor_ci;
alter table public.otc_outlets owner to nortago_order_migration_executor_ci;
alter table public.otc_order_items owner to nortago_order_migration_executor_ci;
alter table public.nortago_order_status_audit owner to nortago_order_migration_executor_ci;

alter function public.nortago_update_order_status(uuid,text,text)
  owner to nortago_order_migration_executor_ci;

grant execute on function public.has_business_role(uuid,text[])
  to nortago_order_migration_executor_ci with grant option;

-- Create the dedicated NOLOGIN role as the non-superuser CREATEROLE executor.
-- PostgreSQL 17 automatically gives its creator an ADMIN membership with SET
-- and INHERIT disabled (the platform-owned grant in hosted Supabase).
set session authorization nortago_order_migration_executor_ci;
create role nortago_order_lifecycle_owner
  nologin noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
reset session authorization;
-- Prove the non-superuser CREATEROLE executor can create and drop a role it creates.
set session authorization nortago_order_migration_executor_ci;
create role nortago_order_migration_create_probe
  nologin noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
drop role nortago_order_migration_create_probe;
reset session authorization;

-- Diagnostic evidence for any pre-existing owner-role membership in the disposable database.
select rolname, oid
from pg_roles
where rolname='nortago_order_lifecycle_owner';

select
  member::regrole as member_role,
  roleid::regrole as granted_role,
  admin_option,
  inherit_option,
  set_option
from pg_auth_members
where member=(select oid from pg_roles where rolname='nortago_order_lifecycle_owner')
   or roleid=(select oid from pg_roles where rolname='nortago_order_lifecycle_owner')
order by 1,2;
