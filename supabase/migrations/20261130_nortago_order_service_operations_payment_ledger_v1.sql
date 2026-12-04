-- NORTAGO ORDER: service work tracking and verified payment collection ledger.
-- Service work status is separate from fulfillment/order status and payment status.
-- Customer checkout creates one REQUESTED work item per SERVICE order line.
-- Payment submissions are PENDING until an authorized business manager verifies them.

create table if not exists public.nortago_service_jobs (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.otc_orders(id) on delete cascade,
  order_item_id uuid not null references public.otc_order_items(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  outlet_id uuid not null references public.otc_outlets(id) on delete restrict,
  service_name_snapshot text not null,
  quantity integer not null check (quantity > 0),
  status text not null default 'REQUESTED'
    check (status in ('REQUESTED','ACCEPTED','IN_PROGRESS','WAITING_CUSTOMER','COMPLETED','DELIVERED','CANCELLED')),
  assigned_to uuid,
  scheduled_at timestamptz,
  due_at timestamptz,
  completion_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(order_item_id)
);
create index if not exists nortago_service_jobs_business_status_created_idx
  on public.nortago_service_jobs(business_id,status,created_at desc);
create index if not exists nortago_service_jobs_outlet_status_created_idx
  on public.nortago_service_jobs(outlet_id,status,created_at desc);

create table if not exists public.nortago_service_job_audit (
  id bigint generated always as identity primary key,
  service_job_id uuid not null references public.nortago_service_jobs(id) on delete cascade,
  order_id uuid not null references public.otc_orders(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  actor_user_id uuid not null,
  from_status text,
  to_status text not null,
  note text,
  created_at timestamptz not null default now()
);
create index if not exists nortago_service_job_audit_job_created_idx
  on public.nortago_service_job_audit(service_job_id,created_at desc);

create table if not exists public.nortago_order_payment_entries (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.otc_orders(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  outlet_id uuid not null references public.otc_outlets(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  method text not null check (method in ('CASH','BANK_TRANSFER','QRIS','OTHER')),
  reference text,
  status text not null default 'PENDING' check (status in ('PENDING','VERIFIED','REJECTED')),
  submitted_by uuid not null,
  reviewed_by uuid,
  reviewed_at timestamptz,
  verification_note text,
  created_at timestamptz not null default now(),
  check (
    (status='PENDING' and reviewed_by is null and reviewed_at is null)
    or (status in ('VERIFIED','REJECTED') and reviewed_by is not null and reviewed_at is not null)
  )
);
create index if not exists nortago_order_payment_entries_order_created_idx
  on public.nortago_order_payment_entries(order_id,created_at desc);
create index if not exists nortago_order_payment_entries_business_status_idx
  on public.nortago_order_payment_entries(business_id,status,created_at desc);

alter table public.nortago_service_jobs enable row level security;
alter table public.nortago_service_job_audit enable row level security;
alter table public.nortago_order_payment_entries enable row level security;
revoke all on table public.nortago_service_jobs,public.nortago_service_job_audit,public.nortago_order_payment_entries from public,anon,authenticated;
grant select on table public.nortago_service_jobs,public.nortago_service_job_audit,public.nortago_order_payment_entries to authenticated;

drop policy if exists nortago_service_jobs_business_read on public.nortago_service_jobs;
create policy nortago_service_jobs_business_read on public.nortago_service_jobs
for select to authenticated using (
  public.has_business_role(business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[])
);
drop policy if exists nortago_service_job_audit_business_read on public.nortago_service_job_audit;
create policy nortago_service_job_audit_business_read on public.nortago_service_job_audit
for select to authenticated using (
  public.has_business_role(business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[])
);
drop policy if exists nortago_order_payment_entries_business_read on public.nortago_order_payment_entries;
create policy nortago_order_payment_entries_business_read on public.nortago_order_payment_entries
for select to authenticated using (
  public.has_business_role(business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[])
);

-- Create work records automatically for service lines; products do not create jobs.
create or replace function public.nortago_create_service_job_for_order_item()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_order public.otc_orders%rowtype;
  v_product_type text;
begin
  select * into v_order from public.otc_orders where id=new.order_id;
  if not found then raise exception 'NORTAGO_SERVICE_JOB_ORDER_NOT_FOUND'; end if;
  if new.product_id is null then return new; end if;
  select product_type into v_product_type from public.otc_products
  where id=new.product_id and business_id=v_order.business_id;
  if v_product_type='SERVICE' then
    insert into public.nortago_service_jobs(
      order_id,order_item_id,business_id,outlet_id,service_name_snapshot,quantity,scheduled_at
    ) values (
      v_order.id,new.id,v_order.business_id,v_order.outlet_id,
      new.product_name_snapshot,new.quantity,v_order.scheduled_at
    ) on conflict(order_item_id) do nothing;
    insert into public.nortago_service_job_audit(
      service_job_id,order_id,business_id,actor_user_id,from_status,to_status,note
    )
    select j.id,j.order_id,j.business_id,
      coalesce(auth.uid(),'00000000-0000-0000-0000-000000000000'::uuid),
      null,'REQUESTED','Created automatically from customer checkout'
    from public.nortago_service_jobs j
    where j.order_item_id=new.id
      and not exists(select 1 from public.nortago_service_job_audit a where a.service_job_id=j.id);
  end if;
  return new;
end;
$$;
revoke all on function public.nortago_create_service_job_for_order_item() from public,anon,authenticated;
drop trigger if exists otc_order_items_create_service_job on public.otc_order_items;
create trigger otc_order_items_create_service_job
after insert on public.otc_order_items
for each row execute function public.nortago_create_service_job_for_order_item();

create or replace function public.nortago_update_service_job(
  p_service_job_id uuid,
  p_next_status text,
  p_assigned_to uuid default null,
  p_scheduled_at timestamptz default null,
  p_due_at timestamptz default null,
  p_note text default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_job public.nortago_service_jobs%rowtype;
  v_actor uuid:=auth.uid();
  v_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'NORTAGO_SERVICE_AUTH_REQUIRED'; end if;
  if p_next_status not in ('REQUESTED','ACCEPTED','IN_PROGRESS','WAITING_CUSTOMER','COMPLETED','DELIVERED','CANCELLED') then
    raise exception 'NORTAGO_SERVICE_STATUS_INVALID';
  end if;
  if p_note is not null and length(p_note)>500 then raise exception 'NORTAGO_SERVICE_NOTE_TOO_LONG'; end if;
  select * into v_job from public.nortago_service_jobs where id=p_service_job_id for update;
  if not found then raise exception 'NORTAGO_SERVICE_JOB_NOT_FOUND'; end if;
  if not public.has_business_role(v_job.business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[]) then
    raise exception 'NORTAGO_SERVICE_FORBIDDEN';
  end if;
  if p_assigned_to is not null and not exists(
    select 1 from public.business_users bu
    where bu.business_id=v_job.business_id and bu.user_id=p_assigned_to
      and bu.role in ('OWNER','PROGRAM_MANAGER','PARTNER','STAFF')
  ) then raise exception 'NORTAGO_SERVICE_ASSIGNEE_NOT_MEMBER'; end if;
  v_allowed:=case v_job.status
    when 'REQUESTED' then p_next_status in ('ACCEPTED','CANCELLED')
    when 'ACCEPTED' then p_next_status in ('IN_PROGRESS','CANCELLED')
    when 'IN_PROGRESS' then p_next_status in ('WAITING_CUSTOMER','COMPLETED','CANCELLED')
    when 'WAITING_CUSTOMER' then p_next_status in ('IN_PROGRESS','COMPLETED','CANCELLED')
    when 'COMPLETED' then p_next_status='DELIVERED'
    else false
  end;
  if not v_allowed then raise exception 'NORTAGO_SERVICE_TRANSITION_INVALID: % -> %',v_job.status,p_next_status; end if;
  update public.nortago_service_jobs set status=p_next_status,
    assigned_to=coalesce(p_assigned_to,assigned_to),
    scheduled_at=coalesce(p_scheduled_at,scheduled_at),
    due_at=coalesce(p_due_at,due_at),
    completion_note=case when p_next_status in ('COMPLETED','DELIVERED') then nullif(trim(p_note),'') else completion_note end,
    updated_at=now()
  where id=v_job.id;
  insert into public.nortago_service_job_audit(service_job_id,order_id,business_id,actor_user_id,from_status,to_status,note)
  values(v_job.id,v_job.order_id,v_job.business_id,v_actor,v_job.status,p_next_status,nullif(trim(p_note),''));
  return jsonb_build_object('service_job_id',v_job.id,'from_status',v_job.status,'to_status',p_next_status);
end;
$$;
revoke all on function public.nortago_update_service_job(uuid,text,uuid,timestamptz,timestamptz,text) from public,anon;
grant execute on function public.nortago_update_service_job(uuid,text,uuid,timestamptz,timestamptz,text) to authenticated;

-- Staff submit payment evidence as PENDING. Only Owner/Program Manager/Partner verifies it.
create or replace function public.nortago_submit_order_payment(
  p_order_id uuid,p_amount numeric,p_method text,p_reference text default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare v_order public.otc_orders%rowtype; v_id uuid; v_actor uuid:=auth.uid(); v_verified numeric(14,2);
begin
  if v_actor is null then raise exception 'NORTAGO_PAYMENT_AUTH_REQUIRED'; end if;
  if p_amount is null or p_amount<=0 or p_amount::text in ('NaN','Infinity','-Infinity') then raise exception 'NORTAGO_PAYMENT_AMOUNT_INVALID'; end if;
  if p_method not in ('CASH','BANK_TRANSFER','QRIS','OTHER') then raise exception 'NORTAGO_PAYMENT_METHOD_INVALID'; end if;
  if p_reference is not null and length(p_reference)>160 then raise exception 'NORTAGO_PAYMENT_REFERENCE_TOO_LONG'; end if;
  select * into v_order from public.otc_orders where id=p_order_id for update;
  if not found then raise exception 'NORTAGO_PAYMENT_ORDER_NOT_FOUND'; end if;
  if not public.has_business_role(v_order.business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[]) then raise exception 'NORTAGO_PAYMENT_FORBIDDEN'; end if;
  select coalesce(sum(amount),0) into v_verified from public.nortago_order_payment_entries
    where order_id=p_order_id and status in ('PENDING','VERIFIED');
  if v_verified+p_amount>v_order.total then raise exception 'NORTAGO_PAYMENT_EXCEEDS_ORDER_TOTAL'; end if;
  insert into public.nortago_order_payment_entries(order_id,business_id,outlet_id,amount,method,reference,submitted_by)
  values(v_order.id,v_order.business_id,v_order.outlet_id,p_amount,p_method,nullif(trim(p_reference),''),v_actor)
  returning id into v_id;
  return jsonb_build_object('payment_entry_id',v_id,'status','PENDING','amount',p_amount);
end;
$$;
revoke all on function public.nortago_submit_order_payment(uuid,numeric,text,text) from public,anon;
grant execute on function public.nortago_submit_order_payment(uuid,numeric,text,text) to authenticated;

create or replace function public.nortago_verify_order_payment(
  p_payment_entry_id uuid,p_decision text,p_note text default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_entry public.nortago_order_payment_entries%rowtype;
  v_actor uuid:=auth.uid();
  v_order_id uuid;
  v_total numeric(14,2);
  v_verified numeric(14,2);
  v_new_status text;
begin
  if v_actor is null then raise exception 'NORTAGO_PAYMENT_AUTH_REQUIRED'; end if;
  if p_decision not in ('VERIFIED','REJECTED') then raise exception 'NORTAGO_PAYMENT_DECISION_INVALID'; end if;
  if p_note is not null and length(p_note)>500 then raise exception 'NORTAGO_PAYMENT_NOTE_TOO_LONG'; end if;

  -- All payment mutations lock the parent order first. This avoids the
  -- entry->order / order->entry inversion that could deadlock concurrent
  -- submissions and verifications for the same order.
  select order_id into v_order_id
    from public.nortago_order_payment_entries
    where id=p_payment_entry_id;
  if not found then raise exception 'NORTAGO_PAYMENT_ENTRY_NOT_FOUND'; end if;

  select total into v_total
    from public.otc_orders
    where id=v_order_id
    for update;
  if not found then raise exception 'NORTAGO_PAYMENT_ORDER_NOT_FOUND'; end if;

  select * into v_entry
    from public.nortago_order_payment_entries
    where id=p_payment_entry_id
    for update;
  if not found or v_entry.order_id<>v_order_id then
    raise exception 'NORTAGO_PAYMENT_ENTRY_NOT_FOUND';
  end if;
  if not public.has_business_role(v_entry.business_id,array['OWNER','PROGRAM_MANAGER','PARTNER']::text[]) then
    raise exception 'NORTAGO_PAYMENT_VERIFY_FORBIDDEN';
  end if;
  if v_entry.status<>'PENDING' then raise exception 'NORTAGO_PAYMENT_ENTRY_ALREADY_DECIDED'; end if;

  update public.nortago_order_payment_entries set status=p_decision,
    reviewed_by=v_actor, reviewed_at=now(),
    verification_note=nullif(trim(p_note),'')
  where id=v_entry.id;

  select coalesce(sum(amount),0) into v_verified
    from public.nortago_order_payment_entries
    where order_id=v_entry.order_id and status='VERIFIED';
  if p_decision='VERIFIED' and v_verified>v_total then
    raise exception 'NORTAGO_PAYMENT_EXCEEDS_ORDER_TOTAL';
  end if;
  v_new_status:=case when v_verified>=v_total then 'PAID' else 'PENDING' end;
  update public.otc_orders set payment_status=v_new_status,updated_at=now()
    where id=v_entry.order_id;
  return jsonb_build_object('payment_entry_id',v_entry.id,'decision',p_decision,
    'verified_total',v_verified,'order_total',v_total,'payment_status',v_new_status);
end;
$$;
revoke all on function public.nortago_verify_order_payment(uuid,text,text) from public,anon;
grant execute on function public.nortago_verify_order_payment(uuid,text,text) to authenticated;

comment on table public.nortago_service_jobs is 'Operational work tracking for SERVICE order lines; independent from order fulfillment and payment.';
comment on table public.nortago_order_payment_entries is 'Append-oriented payment collection records; PENDING entries are not cash received and only verified entries affect otc_orders.payment_status.';

-- Customer receipt exposes aggregate collection state and service progress only;
-- it never exposes payment references, staff IDs, or internal verification notes.
create or replace function public.nortago_get_customer_receipt(p_receipt_token uuid)
returns jsonb language sql security definer
set search_path=pg_catalog,public,pg_temp
as $$
  select jsonb_build_object(
    'order',jsonb_build_object(
      'order_no',o.order_no,'customer_name',o.customer_name,
      'fulfillment_type',o.fulfillment_type,'status',o.status,
      'payment_status',o.payment_status,'payment_method',o.payment_method,
      'payment_option',o.payment_option,'payment_amount_due',o.payment_amount_due,
      'payment_balance_due',o.payment_balance_due,'scheduled_at',o.scheduled_at,
      'subtotal',o.subtotal,'delivery_fee',o.delivery_fee,'discount',o.discount,
      'total',o.total,'pickup_code',o.pickup_code,'created_at',o.created_at,
      'outlet_name',outlet.name
    ),
    'items',coalesce((
      select jsonb_agg(jsonb_build_object(
        'product_name_snapshot',i.product_name_snapshot,'unit_price',i.unit_price,
        'quantity',i.quantity,'line_total',i.line_total
      ) order by i.id) from public.otc_order_items i where i.order_id=o.id
    ),'[]'::jsonb),
    'payment_summary',jsonb_build_object(
      'verified_total',coalesce((select sum(p.amount) from public.nortago_order_payment_entries p
        where p.order_id=o.id and p.status='VERIFIED'),0),
      'pending_total',coalesce((select sum(p.amount) from public.nortago_order_payment_entries p
        where p.order_id=o.id and p.status='PENDING'),0),
      'remaining_due',greatest(0,o.total-coalesce((select sum(p.amount) from public.nortago_order_payment_entries p
        where p.order_id=o.id and p.status='VERIFIED'),0))
    ),
    'service_jobs',coalesce((
      select jsonb_agg(jsonb_build_object(
        'service_name',j.service_name_snapshot,'quantity',j.quantity,'status',j.status,
        'scheduled_at',j.scheduled_at,'due_at',j.due_at,'completion_note',j.completion_note
      ) order by j.created_at)
      from public.nortago_service_jobs j where j.order_id=o.id
    ),'[]'::jsonb)
  )
  from public.otc_orders o
  join public.otc_outlets outlet on outlet.id=o.outlet_id
  where o.receipt_access_token=p_receipt_token
  limit 1;
$$;
revoke all on function public.nortago_get_customer_receipt(uuid) from public;
grant execute on function public.nortago_get_customer_receipt(uuid) to anon,authenticated;

create or replace function public.nortago_update_service_job_details(
  p_service_job_id uuid,
  p_assigned_to uuid default null,
  p_scheduled_at timestamptz default null,
  p_due_at timestamptz default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $$
declare
  v_job public.nortago_service_jobs%rowtype;
  v_actor uuid:=auth.uid();
begin
  if v_actor is null then raise exception 'NORTAGO_SERVICE_AUTH_REQUIRED'; end if;
  select * into v_job from public.nortago_service_jobs where id=p_service_job_id for update;
  if not found then raise exception 'NORTAGO_SERVICE_JOB_NOT_FOUND'; end if;
  if not public.has_business_role(v_job.business_id,array['OWNER','PROGRAM_MANAGER','PARTNER','STAFF']::text[]) then
    raise exception 'NORTAGO_SERVICE_FORBIDDEN';
  end if;
  if p_assigned_to is not null and not exists(
    select 1 from public.business_users bu
    where bu.business_id=v_job.business_id and bu.user_id=p_assigned_to
      and bu.role in ('OWNER','PROGRAM_MANAGER','PARTNER','STAFF')
  ) then raise exception 'NORTAGO_SERVICE_ASSIGNEE_NOT_MEMBER'; end if;
  if p_scheduled_at is not null and p_due_at is not null and p_due_at<p_scheduled_at then
    raise exception 'NORTAGO_SERVICE_DUE_BEFORE_SCHEDULE';
  end if;
  update public.nortago_service_jobs set
    assigned_to=coalesce(p_assigned_to,assigned_to),
    scheduled_at=coalesce(p_scheduled_at,scheduled_at),
    due_at=coalesce(p_due_at,due_at),
    updated_at=now()
  where id=v_job.id;
  insert into public.nortago_service_job_audit(service_job_id,order_id,business_id,actor_user_id,from_status,to_status,note)
  values(v_job.id,v_job.order_id,v_job.business_id,v_actor,v_job.status,v_job.status,'SERVICE_DETAILS_UPDATED');
  return jsonb_build_object('service_job_id',v_job.id,'status',v_job.status,
    'assigned_to',coalesce(p_assigned_to,v_job.assigned_to),
    'scheduled_at',coalesce(p_scheduled_at,v_job.scheduled_at),
    'due_at',coalesce(p_due_at,v_job.due_at));
end;
$$;
revoke all on function public.nortago_update_service_job_details(uuid,uuid,timestamptz,timestamptz) from public,anon;
grant execute on function public.nortago_update_service_job_details(uuid,uuid,timestamptz,timestamptz) to authenticated;
