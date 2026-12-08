begin;
alter table public.vehicle_market_listings drop constraint vehicle_market_toilet_type_check;
alter table public.vehicle_market_listings add constraint vehicle_market_toilet_type_check check (toilet_type in ('none','cassette','black','waterless'));
commit;
