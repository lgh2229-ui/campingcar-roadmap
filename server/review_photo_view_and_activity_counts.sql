-- Live repair and read-only member activity summary. No monetary awards.
create or replace view public.reviews_view with (security_invoker=true) as
select id,place_id,author_id,author_name,status,body,created_at,photo_urls from public.reviews;
create or replace function public.roadmap_my_activity_counts()
returns table(approved_places bigint, photo_place_reviews bigint, photo_spot_reviews bigint)
language sql stable security invoker set search_path = ''
as $$
  select
    (select count(*) from public.places p where p.owner_id = (select auth.uid()) and p.approval_status='approved' and p.request_type='new'),
    (select count(distinct r.place_id) from public.reviews r join public.places p on p.id=r.place_id where r.author_id=(select auth.uid()) and p.approval_status='approved' and cardinality(r.photo_urls)>0 and length(trim(r.body))>0),
    (select count(distinct (r.activity,r.spot_key)) from public.activity_spot_reviews r where r.author_id=(select auth.uid()) and not r.is_hidden and cardinality(r.photo_urls)>0 and length(trim(r.body))>0)
$$;
revoke all on function public.roadmap_my_activity_counts() from public, anon;
grant execute on function public.roadmap_my_activity_counts() to authenticated;
notify pgrst, 'reload schema';
