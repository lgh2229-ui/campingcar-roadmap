begin;
create table roadmap_rewards_private.npay_coupon_stock(
 id uuid primary key default gen_random_uuid(),amount integer not null check(amount in (2000,5000,10000)),
 code text not null unique,expires_on date not null,created_at timestamptz not null default now(),
 created_by uuid not null,exchange_id uuid unique references public.roadmap_npay_exchanges(id),
 issued_at timestamptz,check((exchange_id is null)=(issued_at is null))
);
alter table roadmap_rewards_private.npay_coupon_stock enable row level security;
revoke all on roadmap_rewards_private.npay_coupon_stock from public,anon,authenticated;
create or replace function roadmap_rewards_private.npay_stock_add(p_amount integer,p_code text,p_expires date) returns void
language plpgsql security definer set search_path='' as $$
declare c text;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_amount is null or p_amount not in (2000,5000,10000) or p_expires is null or p_expires <= (now() at time zone 'Asia/Seoul')::date then raise exception '쿠폰 금액과 유효기간을 확인하세요';end if;
 c:=upper(regexp_replace(trim(coalesce(p_code,'')),'[[:space:]-]','','g'));
 if c !~ '^[A-Z0-9]{8,40}$' then raise exception '실제 구매한 쿠폰번호를 입력하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 if exists(select 1 from public.roadmap_npay_exchanges where coupon_code=c) then raise exception '이미 지급된 쿠폰입니다';end if;
 insert into roadmap_rewards_private.npay_coupon_stock(amount,code,expires_on,created_by) values(p_amount,c,p_expires,auth.uid());
end $$;
create or replace function roadmap_rewards_private.npay_stock_status() returns table(amount integer,available bigint)
language sql stable security definer set search_path='' as $$
select a.amount,case when roadmap_rewards_private.is_reward_admin() then count(s.id) else least(count(s.id),1) end
from (values(2000),(5000),(10000)) a(amount) left join roadmap_rewards_private.npay_coupon_stock s on s.amount=a.amount and s.exchange_id is null and s.expires_on>(now() at time zone 'Asia/Seoul')::date
where (select auth.uid()) is not null group by a.amount order by a.amount
$$;
create or replace function roadmap_rewards_private.exchange_request(p_id uuid,p_amount integer) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); cfg public.roadmap_exchange_settings%rowtype; avail bigint; prior public.roadmap_npay_exchanges%rowtype; coupon roadmap_rewards_private.npay_coupon_stock%rowtype; member_id text;
begin
 if u is null then raise exception '로그인이 필요합니다';end if;
 select username into member_id from public.profiles where id=u and phone_verified and account_status='active';
 if not found then raise exception '정상 인증 회원만 신청할 수 있습니다';end if;
 if p_id is null or p_amount is null or p_amount not in (2000,5000,10000) then raise exception '전환 금액을 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 select * into prior from public.roadmap_npay_exchanges where id=p_id;
 if found then
  if prior.user_id=u and prior.amount=p_amount and prior.status='issued' then return prior.id;end if;
  raise exception '이미 처리되었거나 중복된 요청입니다';
 end if;
 select * into cfg from public.roadmap_exchange_settings where id;
 if not cfg.enabled then raise exception '네이버페이 전환 준비 중입니다';end if;
 if exists(select 1 from public.roadmap_npay_exchanges where user_id=u and status='pending') then raise exception '기존 진행 중인 신청을 먼저 취소하세요';end if;
 select coalesce(sum(delta),0) into avail from public.roadmap_reward_ledger where user_id=u;
 if avail<p_amount then raise exception '보유 포인트가 부족합니다';end if;
 select * into coupon from roadmap_rewards_private.npay_coupon_stock where amount=p_amount and exchange_id is null and expires_on>(now() at time zone 'Asia/Seoul')::date order by expires_on,created_at,id limit 1 for update;
 if not found then raise exception '해당 금액의 쿠폰이 소진되었습니다. 포인트는 차감되지 않습니다';end if;
 insert into public.roadmap_npay_exchanges(id,user_id,amount,status,coupon_code,reason,handled_at) values(p_id,u,p_amount,'issued',coupon.code,'자동 쿠폰 지급',now());
 update roadmap_rewards_private.npay_coupon_stock set exchange_id=p_id,issued_at=now() where id=coupon.id;
 insert into public.roadmap_reward_ledger(user_id,delta,reason,target_key,actor_id) values(u,-p_amount,'네이버페이 포인트 전환','npay:'||p_id,u);
 insert into public.notifications(user_id,title,body,kind,reference_id)
 select user_id,'네이버페이 자동 전환','회원 아이디: '||coalesce(member_id,'회원')||' · 전환 금액: '||p_amount||'원','reward_exchange',p_id from roadmap_rewards_private.admins;
 return p_id;
end $$;
create or replace function public.roadmap_npay_stock_add(p_amount integer,p_code text,p_expires date) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.npay_stock_add(p_amount,p_code,p_expires)$$;
create or replace function public.roadmap_npay_stock_status() returns table(amount integer,available bigint) language sql stable security invoker set search_path='' as $$select * from roadmap_rewards_private.npay_stock_status()$$;
revoke all on function roadmap_rewards_private.npay_stock_add(integer,text,date),roadmap_rewards_private.npay_stock_status(),public.roadmap_npay_stock_add(integer,text,date),public.roadmap_npay_stock_status() from public,anon;
grant execute on function roadmap_rewards_private.npay_stock_add(integer,text,date),roadmap_rewards_private.npay_stock_status(),public.roadmap_npay_stock_add(integer,text,date),public.roadmap_npay_stock_status() to authenticated;
-- Retire the manual payout RPC; old pending requests can still be cancelled by their owner.
revoke execute on function public.roadmap_exchange_decide(uuid,boolean,text,text),roadmap_rewards_private.exchange_decide(uuid,boolean,text,text) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;