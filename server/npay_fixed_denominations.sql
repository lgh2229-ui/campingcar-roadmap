begin;
update public.roadmap_exchange_settings set unit_points=2000 where id;
create or replace function roadmap_rewards_private.exchange_configure(p_enabled boolean,p_unit integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not roadmap_rewards_private.is_reward_admin() then raise exception '관리자 권한이 필요합니다';end if;
 if p_enabled is null or p_unit is null or p_unit<>2000 then raise exception '전환 설정을 확인하세요';end if;
 perform 1 from public.roadmap_reward_settings where id for update;
 update public.roadmap_exchange_settings set enabled=p_enabled,unit_points=2000 where id;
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
 if p_amount not in (2000,5000,10000) then raise exception '전환 금액은 2,000P, 5,000P, 10,000P 중에서 선택하세요';end if;
 if exists(select 1 from public.roadmap_npay_exchanges where user_id=u and status='pending') then raise exception '진행 중인 전환 신청이 있습니다';end if;
 select coalesce(sum(delta),0) into avail from public.roadmap_reward_ledger where user_id=u;
 if avail<p_amount then raise exception '보유 포인트가 부족합니다';end if;
 insert into public.roadmap_npay_exchanges(id,user_id,amount) values(p_id,u,p_amount);
 insert into public.notifications(user_id,title,body,kind,reference_id)
 select user_id,'네이버페이 전환 신청',p_amount||'P 쿠폰 지급 요청','reward_exchange',p_id from roadmap_rewards_private.admins;
 return p_id;
end $$;

notify pgrst,'reload schema';
commit;