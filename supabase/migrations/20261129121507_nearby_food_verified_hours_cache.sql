create table if not exists public.nearby_food_verified_hours (
 provider_key text primary key, name text not null, address text not null,
 opening_hours text, source_url text, source_label text not null,
 checked_at timestamptz not null default now(), expires_at timestamptz not null,
 check(length(provider_key) between 1 and 400),
 check(opening_hours is null or length(opening_hours) between 1 and 160)
);
alter table public.nearby_food_verified_hours enable row level security;
revoke all on public.nearby_food_verified_hours from anon, authenticated, public;
grant select, insert, update on public.nearby_food_verified_hours to service_role;
