-- Enforce service schedule/due ordering against the merged persisted + incoming values.
-- Additive repair: preserve the existing RPC signatures, ACLs, and transition rules.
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
  v_effective_scheduled_at timestamptz;
  v_effective_due_at timestamptz;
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
  v_effective_scheduled_at:=coalesce(p_scheduled_at,v_job.scheduled_at);
  v_effective_due_at:=coalesce(p_due_at,v_job.due_at);
  if v_effective_scheduled_at is not null and v_effective_due_at is not null
     and v_effective_due_at<v_effective_scheduled_at then
    raise exception 'NORTAGO_SERVICE_DUE_BEFORE_SCHEDULE';
  end if;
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
  v_effective_scheduled_at timestamptz;
  v_effective_due_at timestamptz;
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
  v_effective_scheduled_at:=coalesce(p_scheduled_at,v_job.scheduled_at);
  v_effective_due_at:=coalesce(p_due_at,v_job.due_at);
  if v_effective_scheduled_at is not null and v_effective_due_at is not null
     and v_effective_due_at<v_effective_scheduled_at then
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
