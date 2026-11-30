-- NORTAGO ORDER isolated tenant foundation for dedicated staging.
-- This is intentionally NOT a recreation of the TJSL Impact Control Tower schema.
-- It supplies only the tenant contracts consumed by NORTAGO ORDER migrations.
-- Do not apply to a shared TJSL database or production without a separate design review.

begin;

create table if not exists public.businesses (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now()
);

create table if not exists public.business_users (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid not null,
  role text not null check (role in ('OWNER','PROGRAM_MANAGER','PARTNER','STAFF')),
  created_at timestamptz not null default now(),
  unique (business_id, user_id)
);

create index if not exists business_users_membership_lookup_idx
  on public.business_users (business_id, user_id, role);

create table if not exists public.tjsl_partners (
  id uuid primary key default gen_random_uuid()
);

alter table public.businesses enable row level security;
alter table public.business_users enable row level security;
alter table public.tjsl_partners enable row level security;

create or replace function public.has_business_role(
  p_business_id uuid,
  p_roles text[]
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $function$
  select exists (
    select 1
    from public.business_users bu
    where bu.business_id = p_business_id
      and bu.user_id = auth.uid()
      and bu.role = any(p_roles)
  );
$function$;

revoke all on function public.has_business_role(uuid, text[]) from public, anon;
grant execute on function public.has_business_role(uuid, text[]) to authenticated, service_role;

revoke all on public.businesses from public, anon, authenticated;
revoke all on public.business_users from public, anon, authenticated;
revoke all on public.tjsl_partners from public, anon, authenticated;

commit;
