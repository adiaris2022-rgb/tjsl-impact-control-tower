-- Disposable CI only: model the separate customer-managed SET membership.
-- The automatic ADMIN membership created by PostgreSQL remains unchanged.
set session authorization nortago_order_migration_executor_ci;
grant nortago_order_lifecycle_owner to nortago_order_migration_executor_ci
  with set true, inherit false, admin false;
reset session authorization;
