-- Serialize payment collection mutations on the parent order row first.
-- Submission already locks otc_orders before inserting a payment entry.
-- Verification must use the same lock order to prevent entry/order deadlocks.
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

  -- Read the parent key without locking, then acquire locks in canonical order.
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
