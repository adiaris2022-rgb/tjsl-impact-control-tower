-- Disposable CI only: verify the migration revoked its own temporary SET grant.
do $$
begin
  if exists (
    select 1
    from pg_auth_members m
    join pg_roles r on r.oid=m.member
    where m.roleid='nortago_order_lifecycle_owner'::regrole
      and r.rolname='nortago_order_migration_executor_ci'
      and m.set_option
  ) then
    raise exception 'NORTAGO_LIFECYCLE_OWNER_TEMPORARY_SET_MEMBERSHIP_REMAINS';
  end if;
  if not exists (
    select 1
    from pg_auth_members m
    join pg_roles r on r.oid=m.member
    where m.roleid='nortago_order_lifecycle_owner'::regrole
      and r.rolname='nortago_order_migration_executor_ci'
      and m.admin_option
      and not m.set_option
      and not m.inherit_option
  ) then
    raise exception 'NORTAGO_LIFECYCLE_OWNER_AUTOMATIC_ADMIN_MEMBERSHIP_WAS_CHANGED';
  end if;
end
$$;
