-- Staging tenant self-read policies and FK indexes for the isolated Order foundation.
drop policy if exists business_users_read_self on public.business_users;
create policy business_users_read_self on public.business_users for select to authenticated
using(user_id=(select auth.uid()));
drop policy if exists businesses_read_member on public.businesses;
create policy businesses_read_member on public.businesses for select to authenticated
using(public.has_business_role(id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[]));
create index if not exists otc_order_items_product_id_idx on public.otc_order_items(product_id);
create index if not exists otc_orders_partner_id_idx on public.otc_orders(partner_id);
create index if not exists otc_outlet_products_product_id_idx on public.otc_outlet_products(product_id);
create index if not exists otc_outlets_partner_id_idx on public.otc_outlets(partner_id);
create index if not exists nortago_order_payment_entries_outlet_idx on public.nortago_order_payment_entries(outlet_id);
create index if not exists nortago_order_status_audit_outlet_idx on public.nortago_order_status_audit(outlet_id);
create index if not exists nortago_service_job_audit_business_idx on public.nortago_service_job_audit(business_id);
create index if not exists nortago_service_job_audit_order_idx on public.nortago_service_job_audit(order_id);
create index if not exists nortago_service_jobs_order_idx on public.nortago_service_jobs(order_id);
create index if not exists outlet_subscriptions_plan_idx on public.outlet_subscriptions(plan_id);
create index if not exists outlet_subscriptions_pending_plan_idx on public.outlet_subscriptions(pending_plan_id);
create index if not exists subscription_events_business_idx on public.subscription_events(business_id);
create index if not exists subscription_events_invoice_idx on public.subscription_events(invoice_id);
create index if not exists subscription_events_subscription_idx on public.subscription_events(subscription_id);
create index if not exists subscription_invoices_business_idx on public.subscription_invoices(business_id);
create index if not exists subscription_invoices_plan_idx on public.subscription_invoices(plan_id);
create index if not exists subscription_invoices_subscription_idx on public.subscription_invoices(subscription_id);
create index if not exists subscription_payments_invoice_idx on public.subscription_payments(invoice_id);
