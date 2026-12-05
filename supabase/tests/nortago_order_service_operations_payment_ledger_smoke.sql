-- Service operations + payment collection ledger regression.
-- Disposable PostgreSQL only; fixtures are rolled back.
begin;
create or replace function auth.uid() returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
do $$
declare
  v_owner uuid:='00000000-0000-0000-0000-000000000101';
  v_staff uuid:='00000000-0000-0000-0000-000000000102';
  v_business uuid:=gen_random_uuid();
  v_outlet uuid:=gen_random_uuid();
  v_service uuid:=gen_random_uuid();
  v_key uuid:=gen_random_uuid();
  v_order jsonb;
  v_job public.nortago_service_jobs%rowtype;
  v_payment jsonb;
  v_verify jsonb;
  v_receipt jsonb;
  v_order_id uuid;
  v_job_id uuid;
  v_entry_id uuid;
begin
  perform set_config('request.jwt.claim.sub',v_owner::text,true);
  insert into public.businesses(id) values(v_business);
  insert into public.otc_outlets(id,business_id,name,is_active) values(v_outlet,v_business,'Service Ops Test',true);
  insert into public.business_users(business_id,user_id,role) values
    (v_business,v_owner,'OWNER'),(v_business,v_staff,'STAFF');
  insert into public.otc_products(id,business_id,name,base_price,is_active,product_type)
  values(v_service,v_business,'Repair Service',100000,true,'SERVICE');
  insert into public.otc_outlet_products(outlet_id,product_id,price,is_available,allow_full_payment,allow_dp,dp_type,dp_value)
  values(v_outlet,v_service,100000,true,true,true,'PERCENT',30);

  v_order:=public.nortago_create_customer_order_idempotent(
    v_outlet,v_key,'Customer Service Test','081234567890','TAKE_AWAY',
    jsonb_build_array(jsonb_build_object('product_id',v_service,'quantity',1)),
    'Cash',null,null,null,'DP'
  );
  select id into v_order_id from public.otc_orders where order_no=v_order->>'order_no';
  if v_order_id is null then raise exception 'SERVICE_ORDER_NOT_CREATED'; end if;
  select * into v_job from public.nortago_service_jobs where order_id=v_order_id;
  if not found or v_job.status<>'REQUESTED' then raise exception 'SERVICE_JOB_NOT_AUTO_CREATED'; end if;
  v_job_id:=v_job.id;
  perform public.nortago_update_service_job_details(
    v_job_id,v_staff,now()+interval '1 day',now()+interval '2 days'
  );
  if not exists(select 1 from public.nortago_service_jobs
    where id=v_job_id and assigned_to=v_staff
      and scheduled_at is not null and due_at>scheduled_at) then
    raise exception 'SERVICE_JOB_ASSIGNMENT_OR_SCHEDULE_NOT_SAVED';
  end if;

  -- Both RPCs must validate the merged persisted + incoming schedule values.
  begin
    perform public.nortago_update_service_job_details(
      v_job_id,null,null,now()+interval '12 hours'
    );
    raise exception 'SERVICE_DETAILS_ALLOWED_DUE_BEFORE_PERSISTED_SCHEDULE';
  exception when others then
    if sqlerrm<>'NORTAGO_SERVICE_DUE_BEFORE_SCHEDULE' then raise; end if;
  end;
  begin
    perform public.nortago_update_service_job(
      v_job_id,'ACCEPTED',null,now()+interval '3 days',null,'Invalid schedule change'
    );
    raise exception 'SERVICE_STATUS_RPC_ALLOWED_SCHEDULE_AFTER_PERSISTED_DUE';
  exception when others then
    if sqlerrm<>'NORTAGO_SERVICE_DUE_BEFORE_SCHEDULE' then raise; end if;
  end;

  v_payment:=public.nortago_get_customer_receipt((v_order->>'receipt_token')::uuid);
  if jsonb_array_length(v_payment->'service_jobs')<>1
     or v_payment->'service_jobs'->0->>'status'<>'REQUESTED'
     or (v_payment->'payment_summary'->>'verified_total')::numeric<>0
     or (v_payment->'payment_summary'->>'remaining_due')::numeric<>100000 then
    raise exception 'CUSTOMER_RECEIPT_SERVICE_OR_PAYMENT_SUMMARY_INVALID';
  end if;
  if (select count(*) from public.nortago_service_job_audit where service_job_id=v_job_id)<>2 then
    raise exception 'SERVICE_JOB_INITIAL_AND_DETAILS_AUDIT_MISSING';
  end if;

  -- Staff may progress work but cannot verify collected money.
  perform set_config('request.jwt.claim.sub',v_staff::text,true);
  perform public.nortago_update_service_job(v_job_id,'ACCEPTED',v_staff,null,null,'Accepted by technician');
  perform public.nortago_update_service_job(v_job_id,'IN_PROGRESS',null,null,null,'Work started');
  perform public.nortago_update_service_job(v_job_id,'WAITING_CUSTOMER',null,null,null,'Need customer approval');
  perform public.nortago_update_service_job(v_job_id,'IN_PROGRESS',null,null,null,'Customer approved');
  perform public.nortago_update_service_job(v_job_id,'COMPLETED',null,null,null,'Repair complete');
  perform public.nortago_update_service_job(v_job_id,'DELIVERED',null,null,null,'Handed to customer');
  if (select status from public.nortago_service_jobs where id=v_job_id)<>'DELIVERED' then
    raise exception 'SERVICE_JOB_FINAL_STATUS_INVALID';
  end if;
  if (select count(*) from public.nortago_service_job_audit where service_job_id=v_job_id)<>8 then
    raise exception 'SERVICE_JOB_AUDIT_TRANSITIONS_MISSING';
  end if;

  v_payment:=public.nortago_submit_order_payment(v_order_id,30000,'BANK_TRANSFER','TEST-DP-001');
  v_entry_id:=(v_payment->>'payment_entry_id')::uuid;
  if (select status from public.nortago_order_payment_entries where id=v_entry_id)<>'PENDING' then
    raise exception 'SUBMITTED_PAYMENT_MUST_REMAIN_PENDING';
  end if;
  begin
    perform public.nortago_verify_order_payment(v_entry_id,'VERIFIED','Staff cannot verify');
    raise exception 'STAFF_PAYMENT_VERIFICATION_WAS_ALLOWED';
  exception when others then
    if sqlerrm<>'NORTAGO_PAYMENT_VERIFY_FORBIDDEN' then raise; end if;
  end;
  if (select payment_status from public.otc_orders where id=v_order_id)<>'PENDING' then
    raise exception 'UNVERIFIED_PAYMENT_CHANGED_ORDER_PAYMENT_STATUS';
  end if;

  perform set_config('request.jwt.claim.sub',v_owner::text,true);
  v_verify:=public.nortago_verify_order_payment(v_entry_id,'REJECTED','Reference could not be confirmed');
  if (select status from public.nortago_order_payment_entries where id=v_entry_id)<>'REJECTED'
     or (select reviewed_by from public.nortago_order_payment_entries where id=v_entry_id)<>v_owner
     or (select reviewed_at from public.nortago_order_payment_entries where id=v_entry_id) is null
     or v_verify->>'payment_status'<>'PENDING'
     or (v_verify->>'verified_total')::numeric<>0 then
    raise exception 'REJECTED_PAYMENT_REVIEW_AUDIT_INVALID';
  end if;
  v_payment:=public.nortago_submit_order_payment(v_order_id,30000,'BANK_TRANSFER','TEST-DP-001');
  v_entry_id:=(v_payment->>'payment_entry_id')::uuid;
  v_verify:=public.nortago_verify_order_payment(v_entry_id,'VERIFIED','DP received and checked');
  if v_verify->>'payment_status'<>'PENDING' or (v_verify->>'verified_total')::numeric<>30000 then
    raise exception 'PARTIAL_DP_MUST_REMAIN_PENDING';
  end if;
  v_payment:=public.nortago_submit_order_payment(v_order_id,70000,'CASH','TEST-BALANCE-001');
  v_entry_id:=(v_payment->>'payment_entry_id')::uuid;
  v_verify:=public.nortago_verify_order_payment(v_entry_id,'VERIFIED','Balance received');
  if v_verify->>'payment_status'<>'PAID' or (v_verify->>'verified_total')::numeric<>100000 then
    raise exception 'FULL_VERIFIED_COLLECTION_MUST_MARK_PAID';
  end if;
  if (select payment_status from public.otc_orders where id=v_order_id)<>'PAID' then
    raise exception 'ORDER_PAYMENT_STATUS_NOT_RECONCILED';
  end if;
  v_receipt:=public.nortago_get_customer_receipt((v_order->>'receipt_token')::uuid);
  if (v_receipt->'payment_summary'->>'verified_total')::numeric<>100000
     or (v_receipt->'payment_summary'->>'remaining_due')::numeric<>0 then
    raise exception 'CUSTOMER_RECEIPT_VERIFIED_PAYMENT_SUMMARY_INVALID';
  end if;
  if (select status from public.otc_orders where id=v_order_id)<>'NEW' then
    raise exception 'PAYMENT_LEDGER_MUST_NOT_MUTATE_FULFILLMENT_STATUS';
  end if;

  begin
    perform public.nortago_update_service_job(v_job_id,'IN_PROGRESS',null,null,null,'Reopen delivered job');
    raise exception 'DELIVERED_SERVICE_JOB_WAS_REOPENED';
  exception when others then
    if position('NORTAGO_SERVICE_TRANSITION_INVALID' in sqlerrm)=0 then raise; end if;
  end;
end $$;
rollback;
