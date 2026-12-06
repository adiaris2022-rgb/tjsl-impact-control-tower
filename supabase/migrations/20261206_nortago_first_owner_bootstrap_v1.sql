-- One-time, authenticated first-owner bootstrap for NORTAGO Order staging.
-- The first registered owner supplies business/outlet names through auth user metadata.
begin;

alter table public.businesses
  add column if not exists name text;

create or replace function public.nortago_bootstrap_first_owner()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
declare
  v_user_id uuid := auth.uid();
  v_business_name text;
  v_outlet_name text;
  v_business_id uuid;
  v_outlet_id uuid;
begin
  if v_user_id is null then
    raise exception 'NORTAGO_AUTH_REQUIRED' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('nortago:first-owner-bootstrap', 0));

  if exists (select 1 from public.businesses) then
    raise exception 'NORTAGO_FIRST_OWNER_ALREADY_INITIALIZED' using errcode = '23505';
  end if;

  v_business_name := nullif(btrim(auth.jwt() -> 'user_metadata' ->> 'business_name'), '');
  v_outlet_name := coalesce(nullif(btrim(auth.jwt() -> 'user_metadata' ->> 'outlet_name'), ''), 'Outlet Utama');

  if v_business_name is null or length(v_business_name) > 120 then
    raise exception 'NORTAGO_BUSINESS_NAME_REQUIRED' using errcode = '22023';
  end if;
  if length(v_outlet_name) > 120 then
    raise exception 'NORTAGO_OUTLET_NAME_INVALID' using errcode = '22023';
  end if;

  insert into public.businesses(name) values (v_business_name)
  returning id into v_business_id;

  insert into public.business_users(business_id, user_id, role)
  values (v_business_id, v_user_id, 'OWNER');

  insert into public.otc_outlets(business_id, name, is_active)
  values (v_business_id, v_outlet_name, true)
  returning id into v_outlet_id;

  return jsonb_build_object(
    'business_id', v_business_id,
    'outlet_id', v_outlet_id,
    'business_name', v_business_name,
    'outlet_name', v_outlet_name,
    'role', 'OWNER'
  );
end;
$function$;

revoke all on function public.nortago_bootstrap_first_owner() from public, anon;
grant execute on function public.nortago_bootstrap_first_owner() to authenticated;

commit;
