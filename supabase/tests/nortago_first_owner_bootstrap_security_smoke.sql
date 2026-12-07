-- First-owner bootstrap privilege and allowlist boundary checks.
-- Runs only against disposable CI PostgreSQL and rolls back all fixtures.
begin;

do $verify$
declare
  v_definer boolean;
  v_email text;
begin
  select prosecdef into v_definer
  from pg_proc where oid='public.nortago_bootstrap_first_owner()'::regprocedure;
  if not coalesce(v_definer,false) then
    raise exception 'First-owner bootstrap must be SECURITY DEFINER';
  end if;
  if has_function_privilege('anon','public.nortago_bootstrap_first_owner()','execute') then
    raise exception 'anon must not execute first-owner bootstrap';
  end if;
  if not has_function_privilege('authenticated','public.nortago_bootstrap_first_owner()','execute') then
    raise exception 'authenticated must execute first-owner bootstrap';
  end if;
  if has_table_privilege('authenticated','private.nortago_first_owner_allowlist','select') then
    raise exception 'authenticated must not read first-owner allowlist';
  end if;
  if has_schema_privilege('anon','private','usage') then
    raise exception 'anon must not access private schema';
  end if;

  insert into private.nortago_first_owner_allowlist(email) values ('owner-bootstrap-smoke@nortago.invalid');
  if not exists(select 1 from private.nortago_first_owner_allowlist where email='owner-bootstrap-smoke@nortago.invalid') then
    raise exception 'Allowlist fixture was not created';
  end if;
end
$verify$;

rollback;
