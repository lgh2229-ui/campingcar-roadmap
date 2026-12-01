begin;
create table public.roadmap_exchange_settings(id boolean primary key default true check(id),enabled boolean not null default false,unit_points integer not null default 5000 check(unit_points between 1000 and 100000));
insert into public.roadmap_exchange_settings(id) values(true);
create table public.roadmap_npay_exchanges(
 id uuid primary key,user_id uuid not null,amount integer not null check(amount>0),
 status text not null default 'pending' check(status in ('pending','issued','cancelled','rejected')),
 coupon_code text unique,reason text,created_at timestamptz not null default now(),handled_at timestamptz,handled_by uuid,
 check((status='issued')=(coupon_code is not null))
);
create unique index roadmap_npay_one_pending on public.roadmap_npay_exchanges(user_id) where status='pending';
create index roadmap_npay_member_history on public.roadmap_npay_exchanges(user_id,created_at desc);
alter table public.roadmap_exchange_settings enable row level security;
alter table public.roadmap_npay_exchanges enable row level security;
revoke all on public.roadmap_exchange_settings,public.roadmap_npay_exchanges from public,anon,authenticated;
grant select on public.roadmap_exchange_settings,public.roadmap_npay_exchanges to authenticated;
create policy roadmap_exchange_settings_read on public.roadmap_exchange_settings for select to authenticated using(true);
create policy roadmap_npay_read on public.roadmap_npay_exchanges for select to authenticated using(user_id=(select auth.uid()) or (select roadmap_rewards_private.is_reward_admin()));
create or replace function roadmap_rewards_private.exchange_configure(p_enabled boolean,p_unit integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_enabled is null or p_unit is null or p_unit<1000 or p_unit>100000 then raise exception '전환 설정을 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 update public.roadmap_exchange_settings set enabled=p_enabled,unit_points=p_unit where id;
end $$;
create or replace function roadmap_rewards_private.exchange_request(p_id uuid,p_amount integer) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); cfg public.roadmap_exchange_settings%rowtype; avail bigint; prior public.roadmap_npay_exchanges%rowtype;
begin
 if u is null or not exists(select 1 from public.profiles where id=u and phone_verified and account_status='active') then raise exception '정상 인증 회원만 신청할 수 있습니다';end if;
 if p_id is null or p_amount is null then raise exception '신청 금액을 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 select * into prior from public.roadmap_npay_exchanges where id=p_id;
 if found then
   if prior.user_id=u and prior.amount=p_amount then return prior.id;end if;
   raise exception '중복 요청입니다';
 end if;
 select * into cfg from public.roadmap_exchange_settings where id;
 if not cfg.enabled then raise exception '네이버페이 전환 준비 중입니다';end if;
 if p_amount<cfg.unit_points or p_amount%cfg.unit_points<>0 or p_amount>1000000 then raise exception '전환 단위를 확인하세요';end if;
 if exists(select 1 from public.roadmap_npay_exchanges where user_id=u and status='pending') then raise exception '진행 중인 전환 신청이 있습니다';end if;
 select coalesce(sum(delta),0) into avail from public.roadmap_reward_ledger where user_id=u;
 if avail<p_amount then raise exception '보유 포인트가 부족합니다';end if;
 insert into public.roadmap_npay_exchanges(id,user_id,amount) values(p_id,u,p_amount);
 insert into public.notifications(user_id,title,body,kind,reference_id)
 select user_id,'네이버페이 전환 신청',p_amount||'P 쿠폰 지급 요청','reward_exchange',p_id from roadmap_rewards_private.admins;
 return p_id;
end $$;
create or replace function roadmap_rewards_private.exchange_cancel(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception '로그인이 필요합니다';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 update public.roadmap_npay_exchanges set status='cancelled',reason='회원 신청 취소',handled_at=now(),handled_by=auth.uid() where id=p_id and user_id=auth.uid() and status='pending';
 if not found then raise exception '취소 가능한 신청이 아닙니다';end if;
end $$;
create or replace function roadmap_rewards_private.exchange_decide(p_id uuid,p_issue boolean,p_code text,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare q public.roadmap_npay_exchanges%rowtype; code_ text; balance_ bigint;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_issue is null then raise exception '처리 방법을 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 select * into q from public.roadmap_npay_exchanges where id=p_id for update;
 if not found or q.status<>'pending' then raise exception '이미 처리되었거나 없는 신청입니다';end if;
 if p_issue then
  code_:=upper(regexp_replace(trim(coalesce(p_code,'')),'[[:space:]-]','','g'));
  if code_ !~ '^[A-Z0-9]{8,40}$' then raise exception '실제 발급된 쿠폰번호를 입력하세요';end if;
  if exists(select 1 from public.roadmap_npay_exchanges where coupon_code=code_) then raise exception '이미 지급한 쿠폰입니다';end if;
  select coalesce(sum(delta),0) into balance_ from public.roadmap_reward_ledger where user_id=q.user_id;
  if balance_<q.amount then raise exception '잔액이 부족합니다';end if;
  insert into public.roadmap_reward_ledger(user_id,delta,reason,target_key,actor_id) values(q.user_id,-q.amount,'네이버페이 포인트 전환','npay:'||q.id,auth.uid());
  update public.roadmap_npay_exchanges set status='issued',coupon_code=code_,reason='관리자 쿠폰 지급',handled_at=now(),handled_by=auth.uid() where id=q.id;
 else
  if length(trim(coalesce(p_reason,'')))=0 then raise exception '반려 사유를 입력하세요';end if;
  update public.roadmap_npay_exchanges set status='rejected',reason=left(trim(p_reason),300),handled_at=now(),handled_by=auth.uid() where id=q.id;
 end if;
 insert into public.notifications(user_id,title,body,kind,reference_id) values(q.user_id,case when p_issue then '네이버페이 쿠폰 지급' else '네이버페이 전환 반려' end,case when p_issue then '내 포인트에서 지급된 쿠폰을 확인하세요.' else '보류된 포인트가 해제되었습니다.' end,'reward_result',q.id);
end $$;
create or replace function public.roadmap_exchange_configure(p_enabled boolean,p_unit integer) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.exchange_configure(p_enabled,p_unit)$$;
create or replace function public.roadmap_exchange_request(p_id uuid,p_amount integer) returns uuid language sql security invoker set search_path='' as $$select roadmap_rewards_private.exchange_request(p_id,p_amount)$$;
create or replace function public.roadmap_exchange_cancel(p_id uuid) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.exchange_cancel(p_id)$$;
create or replace function public.roadmap_exchange_decide(p_id uuid,p_issue boolean,p_code text,p_reason text) returns void language sql security invoker set search_path='' as $$select roadmap_rewards_private.exchange_decide(p_id,p_issue,p_code,p_reason)$$;
revoke all on function roadmap_rewards_private.exchange_configure(boolean,integer),roadmap_rewards_private.exchange_request(uuid,integer),roadmap_rewards_private.exchange_cancel(uuid),roadmap_rewards_private.exchange_decide(uuid,boolean,text,text),public.roadmap_exchange_configure(boolean,integer),public.roadmap_exchange_request(uuid,integer),public.roadmap_exchange_cancel(uuid),public.roadmap_exchange_decide(uuid,boolean,text,text) from public,anon;
grant execute on function roadmap_rewards_private.exchange_configure(boolean,integer),roadmap_rewards_private.exchange_request(uuid,integer),roadmap_rewards_private.exchange_cancel(uuid),roadmap_rewards_private.exchange_decide(uuid,boolean,text,text),public.roadmap_exchange_configure(boolean,integer),public.roadmap_exchange_request(uuid,integer),public.roadmap_exchange_cancel(uuid),public.roadmap_exchange_decide(uuid,boolean,text,text) to authenticated;
create or replace function public.roadmap_reward_balance(p_user uuid default null) returns table(balance bigint,earned bigint,spent bigint,month_earned bigint) language sql stable security invoker set search_path='' as $$
select coalesce(sum(delta),0)-(select coalesce(sum(amount),0) from public.roadmap_npay_exchanges where user_id=coalesce(p_user,(select auth.uid())) and status='pending' and ((p_user is null or p_user=(select auth.uid())) or (select roadmap_rewards_private.is_reward_admin()))),coalesce(sum(delta) filter(where delta>0),0),coalesce(-sum(delta) filter(where delta<0),0),coalesce(sum(delta) filter(where delta>0 and created_at>=date_trunc('month',now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul'),0) from public.roadmap_reward_ledger where user_id=coalesce(p_user,(select auth.uid())) and ((p_user is null or p_user=(select auth.uid())) or (select roadmap_rewards_private.is_reward_admin()))$$;
create or replace function roadmap_rewards_private.debit(p_user uuid,p_amount integer,p_reason text,p_token uuid) returns void language plpgsql security definer set search_path='' as $$
declare balance_ bigint;
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_amount is null or p_amount<=0 or length(trim(coalesce(p_reason,'')))=0 or p_token is null then raise exception '차감 금액과 사유를 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 if exists(select 1 from public.roadmap_reward_ledger where delta<0 and target_key='debit:'||p_token::text) then return;end if;
 select coalesce(sum(delta),0)-(select coalesce(sum(amount),0) from public.roadmap_npay_exchanges where user_id=p_user and status='pending') into balance_ from public.roadmap_reward_ledger where user_id=p_user;
 if balance_<p_amount then raise exception '사용 가능한 포인트를 초과합니다';end if;
 insert into public.roadmap_reward_ledger(user_id,delta,reason,target_key,actor_id) values(p_user,-p_amount,left(trim(p_reason),300),'debit:'||p_token::text,auth.uid());
end $$;
notify pgrst,'reload schema';
commit;