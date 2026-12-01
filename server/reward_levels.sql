begin;
create table public.roadmap_reward_levels(level_no integer primary key check(level_no between 1 and 6),level_name text not null,min_xp integer not null check(min_xp>=0),monthly_cap integer not null check(monthly_cap between 0 and 100000));
insert into public.roadmap_reward_levels values(1,'새내기 캠퍼',0,1000),(2,'초보 탐험가',100,1500),(3,'베테랑 캠퍼',300,2000),(4,'전국 탐험가',700,2500),(5,'캠핑 마스터',1500,3000),(6,'로드맵 명예회원',3000,5000);
alter table public.roadmap_reward_levels enable row level security;
revoke all on public.roadmap_reward_levels from public,anon,authenticated;
grant select on public.roadmap_reward_levels to authenticated;
create policy roadmap_level_read on public.roadmap_reward_levels for select to authenticated using(true);
create table public.roadmap_level_place_credits(place_id uuid primary key,user_id uuid not null,credited_at timestamptz not null default now());
alter table public.roadmap_level_place_credits enable row level security;
revoke all on public.roadmap_level_place_credits from public,anon,authenticated;
grant select on public.roadmap_level_place_credits to authenticated;
create policy roadmap_place_credit_read on public.roadmap_level_place_credits for select to authenticated using(user_id=(select auth.uid()) or (select roadmap_rewards_private.is_reward_admin()));
insert into public.roadmap_level_place_credits(place_id,user_id,credited_at)
select id,owner_id,coalesce(approved_at,created_at,now()) from public.places where approval_status='approved' and request_type='new' and owner_id is not null on conflict do nothing;
create or replace function roadmap_rewards_private.credit_place() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.approval_status='approved' and new.request_type='new' and new.owner_id is not null and
 (tg_op='INSERT' or old.approval_status is distinct from new.approval_status) and
 roadmap_rewards_private.is_reward_admin() then
 insert into public.roadmap_level_place_credits(place_id,user_id) values(new.id,new.owner_id) on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function roadmap_rewards_private.credit_place() from public,anon,authenticated;
create trigger roadmap_level_place_approval after insert or update of approval_status on public.places for each row execute function roadmap_rewards_private.credit_place();
alter table public.roadmap_reward_requests drop constraint roadmap_reward_requests_status_check;
alter table public.roadmap_reward_requests add constraint roadmap_reward_requests_status_check check(status in ('pending','paid','rejected','approved_no_points'));
create or replace function public.roadmap_member_level(p_user uuid default null)
returns table(level_no integer,level_name text,xp bigint,approved_places bigint,approved_reviews bigint,monthly_cap integer,min_xp integer,next_xp integer)
language sql stable security invoker set search_path='' as $$
with member as (select coalesce(p_user,(select auth.uid())) uid where (select auth.uid()) is not null and (p_user is null or p_user=(select auth.uid()) or (select roadmap_rewards_private.is_reward_admin()))),
counts as (select (select count(*) from public.roadmap_level_place_credits c where c.user_id=member.uid) pc,(select count(distinct r.target_key) from public.roadmap_reward_requests r where r.user_id=member.uid and r.status in ('paid','approved_no_points')) rc from member),
score as (select pc*10+rc as xp,pc,rc from counts)
select l.level_no,l.level_name,s.xp,s.pc,s.rc,l.monthly_cap,l.min_xp,(select min(n.min_xp) from public.roadmap_reward_levels n where n.level_no>l.level_no) from score s cross join lateral(select * from public.roadmap_reward_levels z where z.min_xp<=s.xp order by z.level_no desc limit 1) l
$$;
revoke all on function public.roadmap_member_level(uuid) from public,anon;
grant execute on function public.roadmap_member_level(uuid) to authenticated;
create or replace function roadmap_rewards_private.configure_levels(p_enabled boolean,p_budget integer,p_caps integer[],p_thresholds integer[]) returns void language plpgsql security definer set search_path='' as $$
declare i integer;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if cardinality(p_caps) is distinct from 6 or cardinality(p_thresholds) is distinct from 6 or p_thresholds[1] is distinct from 0 or p_enabled is null or p_budget is null or p_budget<0 or p_budget>100000000 then raise exception '설정값을 확인하세요';end if;
 for i in 1..6 loop
 if p_caps[i] is null or p_caps[i]<0 or p_caps[i]>100000 or p_thresholds[i] is null or p_thresholds[i]<0 or (i>1 and (p_thresholds[i]<=p_thresholds[i-1] or p_caps[i]<p_caps[i-1])) then raise exception '승급 점수는 증가하고 월 한도는 낮아지지 않아야 합니다';end if;
 end loop;
 perform 1 from public.roadmap_reward_settings where id for update;
 for i in 1..6 loop update public.roadmap_reward_levels set monthly_cap=p_caps[i],min_xp=p_thresholds[i] where level_no=i;end loop;
 update public.roadmap_reward_settings set enabled=p_enabled,monthly_budget=p_budget where id;
end $$;
create or replace function public.roadmap_reward_configure_levels(p_enabled boolean,p_budget integer,p_caps integer[],p_thresholds integer[]) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.configure_levels(p_enabled,p_budget,p_caps,p_thresholds)$$;
revoke all on function roadmap_rewards_private.configure_levels(boolean,integer,integer[],integer[]),public.roadmap_reward_configure_levels(boolean,integer,integer[],integer[]) from public,anon;
grant execute on function roadmap_rewards_private.configure_levels(boolean,integer,integer[],integer[]),public.roadmap_reward_configure_levels(boolean,integer,integer[],integer[]) to authenticated;
create or replace function roadmap_rewards_private.decide(p_id uuid,p_pay boolean,p_reason text) returns integer language plpgsql security definer set search_path='' as $$
declare q public.roadmap_reward_requests%rowtype; cfg public.roadmap_reward_settings%rowtype; start_ timestamptz; member_used bigint; total_used bigint; valid_ boolean; photo_valid boolean; cap_ integer;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 select * into cfg from public.roadmap_reward_settings where id for update;
 select * into q from public.roadmap_reward_requests where id=p_id for update;
 if not found or q.status<>'pending' then raise exception '이미 처리되었거나 없는 요청입니다'; end if;
 if p_pay is false then
 if length(trim(coalesce(p_reason,'')))=0 then raise exception '미지급 사유를 입력하세요'; end if;
 update public.roadmap_reward_requests set status='rejected',reason=left(trim(p_reason),300),handled_at=now() where id=q.id;
 return 0;
 end if;
 if p_pay is true and not cfg.enabled then raise exception '포인트 지급 기능이 꺼져 있습니다';end if;
 if q.source_type='place_review' then
 select exists(select 1 from public.reviews r join public.places p on p.id=r.place_id where r.id=q.source_id and r.author_id=q.user_id and r.body=q.body and r.photo_urls=q.photo_urls and p.approval_status='approved' and q.target_key='place:'||p.id) into valid_;
 else
 select exists(select 1 from public.activity_spot_reviews r where r.id=q.source_id and r.author_id=q.user_id and r.body=q.body and r.photo_urls=q.photo_urls and not r.is_hidden and q.target_key='spot:'||r.activity||':'||r.spot_key) into valid_;
 end if;
 if not valid_ then raise exception '원본 리뷰가 삭제 또는 수정되었습니다. 지급할 수 없습니다';end if;
 select exists(select 1 from unnest(q.photo_urls) u(url) join storage.objects o on u.url='https://xlpwxkcxpxorrmkgzhft.supabase.co/storage/v1/object/public/place-photos/'||o.name where o.bucket_id='place-photos' and split_part(o.name,'/',1)=q.user_id::text) into photo_valid;
 if not photo_valid then raise exception '작성자가 올린 실제 사진을 확인할 수 없습니다';end if;
 if exists(select 1 from public.roadmap_reward_requests where user_id=q.user_id and target_key=q.target_key and status in ('paid','approved_no_points')) then raise exception '같은 대상의 리뷰를 이미 인정했습니다';end if;
 if p_pay is null then
   update public.roadmap_reward_requests set status='approved_no_points',reason='활동 인정 · 포인트 미지급',handled_at=now() where id=q.id;
   return 0;
 end if;
 select monthly_cap into cap_ from public.roadmap_member_level(q.user_id);
 if cap_ is null then raise exception '회원 레벨을 확인할 수 없습니다';end if;
 start_:=date_trunc('month',now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
 select coalesce(sum(delta),0) into total_used from public.roadmap_reward_ledger where delta>0 and created_at>=start_;
 select coalesce(sum(delta),0) into member_used from public.roadmap_reward_ledger where delta>0 and created_at>=start_ and user_id=q.user_id;
 if member_used+cfg.review_points>cap_ or total_used+cfg.review_points>cfg.monthly_budget then raise exception '월간 적립 한도 또는 전체 예산을 초과합니다';end if;
 insert into public.roadmap_reward_ledger(user_id,delta,reason,request_id,target_key,actor_id) values(q.user_id,cfg.review_points,'사진 리뷰 지급 · '||q.title,q.id,q.target_key,auth.uid());
 update public.roadmap_reward_requests set status='paid',reason='관리자 확인 후 지급',handled_at=now() where id=q.id;
 insert into public.notifications(user_id,title,body,kind,reference_id) values(q.user_id,'포인트 지급 완료',q.title||' 사진 리뷰 +'||cfg.review_points||'P','reward_result',q.id);
 return cfg.review_points;
end $$;

notify pgrst,'reload schema';
commit;