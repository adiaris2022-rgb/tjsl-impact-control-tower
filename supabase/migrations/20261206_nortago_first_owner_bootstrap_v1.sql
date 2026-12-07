-- One-time first-owner bootstrap restricted to a private, pre-authorized email allowlist.
-- The allowlist entry is provisioned separately in staging and is never exposed in the repository.
begin;

alter table public.businesses add column if not exists name text;

create table if not exists private.nortago_first_owner_allowlist (
  email text primary key,
  created_at timestamptz not null default now()
);

revoke all on table private.nortago_first_owner_allowlist from public, anon, authenticated;

create or replace function public.nortago_bootstrap_first_owner()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, private, pg_temp
as $function$
declare
  v_user_id uuid := auth.uid();
  v_email text := lower(btrim(auth.jwt() ->> 'email'));
  v_business_id uuid;
  v_outlet_id uuid;
  v_allowlisted boolean;
begin
  if v_user_id is null or v_email is null then
    raise exception 'NORTAGO_AUTH_REQUIRED' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('nortago:first-owner-bootstrap', 0));

  if exists (select 1 from public.businesses) then
    raise exception 'NORTAGO_FIRST_OWNER_ALREADY_INITIALIZED' using errcode = '23505';
  end if;

  select exists (
    select 1 from private.nortago_first_owner_allowlist a where a.email = v_email
  ) into v_allowlisted;

  if not v_allowlisted then
    raise exception 'NORTAGO_FIRST_OWNER_NOT_AUTHORIZED' using errcode = '42501';
  end if;

  insert into public.businesses(name)
  values ('Kopi Empat Sekawan')
  returning id into v_business_id;

  insert into public.business_users(business_id, user_id, role)
  values (v_business_id, v_user_id, 'OWNER');

  insert into public.otc_outlets(business_id, name, is_active)
  values (v_business_id, 'Outlet Utama', true)
  returning id into v_outlet_id;

  delete from private.nortago_first_owner_allowlist where email = v_email;

  return jsonb_build_object(
    'business_id', v_business_id,
    'outlet_id', v_outlet_id,
    'business_name', 'Kopi Empat Sekawan',
    'outlet_name', 'Outlet Utama',
    'role', 'OWNER'
  );
end;
$function$;

revoke all on function public.nortago_bootstrap_first_owner() from public, anon;
grant execute on function public.nortago_bootstrap_first_owner() to authenticated;

commit;
