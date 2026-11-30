begin;
create schema if not exists roadmap_rewards_private;
revoke all on schema roadmap_rewards_private from public,anon;
grant usage on schema roadmap_rewards_private to authenticated;
create table if not exists roadmap_rewards_private.admins(user_id uuid primary key);
insert into roadmap_rewards_private.admins select id from public.profiles where role='admin' and lower(username)='administrator' on conflict do nothing;
create or replace function roadmap_rewards_private.is_reward_admin() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from roadmap_rewards_private.admins where user_id=(select auth.uid()))$$;
revoke all on function roadmap_rewards_private.is_reward_admin() from public,anon;
grant execute on function roadmap_rewards_private.is_reward_admin() to authenticated;
create table if not exists public.roadmap_reward_settings(id boolean primary key default true check(id),enabled boolean not null default false,review_points integer not null default 10 check(review_points between 1 and 1000),monthly_member_cap integer not null default 3000 check(monthly_member_cap between 0 and 100000),monthly_budget integer not null default 30000 check(monthly_budget between 0 and 100000000));
insert into public.roadmap_reward_settings(id) values(true) on conflict do nothing;
create table if not exists public.roadmap_reward_requests(id uuid primary key default gen_random_uuid(),source_type text not null check(source_type in ('place_review','spot_review')),source_id uuid not null,user_id uuid not null,target_key text not null,title text not null,body text not null,photo_urls text[] not null,status text not null default 'pending' check(status in ('pending','paid','rejected')),reason text,created_at timestamptz not null default now(),updated_at timestamptz not null default clock_timestamp(),handled_at timestamptz,unique(source_type,source_id));
create table if not exists public.roadmap_reward_ledger(id bigint generated always as identity primary key,user_id uuid not null,delta integer not null check(delta<>0),reason text not null,request_id uuid unique references public.roadmap_reward_requests(id),target_key text,created_at timestamptz not null default now(),actor_id uuid not null);
create unique index if not exists roadmap_reward_once_per_target on public.roadmap_reward_ledger(user_id,target_key) where delta>0 and target_key is not null;
create index if not exists roadmap_reward_ledger_member_date on public.roadmap_reward_ledger(user_id,created_at desc);
alter table public.roadmap_reward_settings enable row level security;
alter table public.roadmap_reward_requests enable row level security;
alter table public.roadmap_reward_ledger enable row level security;
revoke all on public.roadmap_reward_settings,public.roadmap_reward_requests,public.roadmap_reward_ledger from public,anon,authenticated;
grant select on public.roadmap_reward_settings,public.roadmap_reward_requests,public.roadmap_reward_ledger to authenticated;
create policy reward_settings_read on public.roadmap_reward_settings for select to authenticated using (true);
create policy reward_requests_read on public.roadmap_reward_requests for select to authenticated using(user_id=(select auth.uid()) or (select roadmap_rewards_private.is_reward_admin()));
create policy reward_ledger_read on public.roadmap_reward_ledger for select to authenticated using(user_id=(select auth.uid()) or (select roadmap_rewards_private.is_reward_admin()));
create or replace function roadmap_rewards_private.enqueue_review() returns trigger language plpgsql security definer set search_path='' as $$
declare k text; t text; title_ text; request_ uuid;
begin
 if tg_table_name='reviews' then
  k:='place_review';t:='place:'||new.place_id;select name into title_ from public.places where id=new.place_id;
 else
  k:='spot_review';t:='spot:'||new.activity||':'||new.spot_key;title_:=new.spot_name;
  if new.is_hidden then return new; end if;
 end if;
 if coalesce(cardinality(new.photo_urls),0)=0 or length(trim(coalesce(new.body,'')))=0 then return new;end if;
 insert into public.roadmap_reward_requests(source_type,source_id,user_id,target_key,title,body,photo_urls)
 values(k,new.id,new.author_id,t,coalesce(title_,'장소'),new.body,new.photo_urls)
 on conflict(source_type,source_id) do nothing returning id into request_;
 if request_ is not null then
 insert into public.notifications(user_id,title,body,kind,reference_id)
 select user_id,'사진 리뷰 포인트 심사',coalesce(title_,'장소')||' · 내용과 사진 확인 후 지급','reward_review',request_ from roadmap_rewards_private.admins;
 end if;
 return new;
end $$;
revoke all on function roadmap_rewards_private.enqueue_review() from public,anon,authenticated;
create trigger roadmap_reward_place_review after insert on public.reviews for each row execute function roadmap_rewards_private.enqueue_review();
create trigger roadmap_reward_spot_review after insert on public.activity_spot_reviews for each row execute function roadmap_rewards_private.enqueue_review();
create or replace function roadmap_rewards_private.configure(p_enabled boolean,p_member_cap integer,p_budget integer) returns void language plpgsql security definer set search_path='' as $$
begin if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다'; end if;
update public.roadmap_reward_settings set enabled=p_enabled,monthly_member_cap=p_member_cap,monthly_budget=p_budget where id;
end $$;
create or replace function roadmap_rewards_private.decide(p_id uuid,p_pay boolean,p_reason text) returns integer language plpgsql security definer set search_path='' as $$
declare q public.roadmap_reward_requests%rowtype; cfg public.roadmap_reward_settings%rowtype; start_ timestamptz; member_used bigint; total_used bigint; valid_ boolean; photo_valid boolean;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 select * into cfg from public.roadmap_reward_settings where id for update;
 select * into q from public.roadmap_reward_requests where id=p_id for update;
 if not found or q.status<>'pending' then raise exception '이미 처리되었거나 없는 요청입니다'; end if;
 if not p_pay then
 if length(trim(coalesce(p_reason,'')))=0 then raise exception '미지급 사유를 입력하세요'; end if;
 update public.roadmap_reward_requests set status='rejected',reason=left(trim(p_reason),300),handled_at=now() where id=q.id;
 return 0;
 end if;
 if not cfg.enabled then raise exception '포인트 지급 기능이 꺼져 있습니다';end if;
 if q.source_type='place_review' then
 select exists(select 1 from public.reviews r join public.places p on p.id=r.place_id where r.id=q.source_id and r.author_id=q.user_id and r.body=q.body and r.photo_urls=q.photo_urls and p.approval_status='approved' and q.target_key='place:'||p.id) into valid_;
 else
 select exists(select 1 from public.activity_spot_reviews r where r.id=q.source_id and r.author_id=q.user_id and r.body=q.body and r.photo_urls=q.photo_urls and not r.is_hidden and q.target_key='spot:'||r.activity||':'||r.spot_key) into valid_;
 end if;
 if not valid_ then raise exception '원본 리뷰가 삭제 또는 수정되었습니다. 지급할 수 없습니다';end if;
 select exists(select 1 from unnest(q.photo_urls) u(url) join storage.objects o on u.url='https://xlpwxkcxpxorrmkgzhft.supabase.co/storage/v1/object/public/place-photos/'||o.name where o.bucket_id='place-photos' and split_part(o.name,'/',1)=q.user_id::text) into photo_valid;
 if not photo_valid then raise exception '작성자가 올린 실제 사진을 확인할 수 없습니다';end if;
 if exists(select 1 from public.roadmap_reward_ledger where user_id=q.user_id and target_key=q.target_key and delta>0) then raise exception '같은 대상의 리뷰에 이미 지급했습니다';end if;
 start_:=date_trunc('month',now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
 select coalesce(sum(delta),0) into total_used from public.roadmap_reward_ledger where delta>0 and created_at>=start_;
 select coalesce(sum(delta),0) into member_used from public.roadmap_reward_ledger where delta>0 and created_at>=start_ and user_id=q.user_id;
 if member_used+cfg.review_points>cfg.monthly_member_cap or total_used+cfg.review_points>cfg.monthly_budget then raise exception '월간 적립 한도 또는 전체 예산을 초과합니다';end if;
 insert into public.roadmap_reward_ledger(user_id,delta,reason,request_id,target_key,actor_id) values(q.user_id,cfg.review_points,'사진 리뷰 지급 · '||q.title,q.id,q.target_key,auth.uid());
 update public.roadmap_reward_requests set status='paid',reason='관리자 확인 후 지급',handled_at=now() where id=q.id;
 insert into public.notifications(user_id,title,body,kind,reference_id) values(q.user_id,'포인트 지급 완료',q.title||' 사진 리뷰 +'||cfg.review_points||'P','reward_result',q.id);
 return cfg.review_points;
end $$;
create or replace function roadmap_rewards_private.debit(p_user uuid,p_amount integer,p_reason text,p_token uuid) returns void language plpgsql security definer set search_path='' as $$
declare balance_ bigint;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_amount is null or p_amount<=0 or length(trim(coalesce(p_reason,'')))=0 or p_token is null then raise exception '차감 금액과 사유를 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 if exists(select 1 from public.roadmap_reward_ledger where delta<0 and target_key='debit:'||p_token::text) then return;end if;
 select coalesce(sum(delta),0) into balance_ from public.roadmap_reward_ledger where user_id=p_user;
 if balance_<p_amount then raise exception '보유 포인트를 초과합니다';end if;
 insert into public.roadmap_reward_ledger(user_id,delta,reason,target_key,actor_id) values(p_user,-p_amount,left(trim(p_reason),300),'debit:'||p_token::text,auth.uid());
end $$;
create or replace function public.roadmap_reward_configure(p_enabled boolean,p_member_cap integer,p_budget integer) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.configure(p_enabled,p_member_cap,p_budget)$$;
create or replace function public.roadmap_reward_decide(p_id uuid,p_pay boolean,p_reason text) returns integer language sql security invoker set search_path='' as $$select roadmap_rewards_private.decide(p_id,p_pay,p_reason)$$;
create or replace function public.roadmap_reward_debit(p_user uuid,p_amount integer,p_reason text,p_token uuid) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.debit(p_user,p_amount,p_reason,p_token)$$;
create or replace function public.roadmap_reward_balance(p_user uuid default null) returns table(balance bigint,earned bigint,spent bigint,month_earned bigint) language sql stable security invoker set search_path='' as $$
select coalesce(sum(delta),0),coalesce(sum(delta) filter(where delta>0),0),coalesce(-sum(delta) filter(where delta<0),0),coalesce(sum(delta) filter(where delta>0 and created_at>=date_trunc('month',now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul'),0) from public.roadmap_reward_ledger where user_id=coalesce(p_user,(select auth.uid())) and ((p_user is null or p_user=(select auth.uid())) or (select roadmap_rewards_private.is_reward_admin()))$$;
revoke all on function roadmap_rewards_private.configure(boolean,integer,integer),roadmap_rewards_private.decide(uuid,boolean,text),roadmap_rewards_private.debit(uuid,integer,text,uuid),public.roadmap_reward_configure(boolean,integer,integer),public.roadmap_reward_decide(uuid,boolean,text),public.roadmap_reward_debit(uuid,integer,text,uuid),public.roadmap_reward_balance(uuid) from public,anon;
grant execute on function roadmap_rewards_private.configure(boolean,integer,integer),roadmap_rewards_private.decide(uuid,boolean,text),roadmap_rewards_private.debit(uuid,integer,text,uuid),public.roadmap_reward_configure(boolean,integer,integer),public.roadmap_reward_decide(uuid,boolean,text),public.roadmap_reward_debit(uuid,integer,text,uuid),public.roadmap_reward_balance(uuid) to authenticated;
notify pgrst,'reload schema';
commit;