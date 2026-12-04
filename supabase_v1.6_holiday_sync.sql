-- 가계부 v1.6 — 공휴일 자동 업데이트 (매달 1번 구글 '대한민국의 휴일' 캘린더에서 새 공휴일만 추가)
--  · 직접 넣은(월력요항) 날짜는 건드리지 않음. 구글에서 온 날짜(src='google')만 추가·이름 갱신·삭제(구글에서 빠지면)
--  · 올해 ~ 2년 뒤까지만, DESCRIPTION 이 '공휴일'인 것만 (기념일 제외)
--  · 이름 정리: "쉬는 날 X" → "대체공휴일(X)", 새해첫날 → 신정, 크리스마스 → 성탄절
alter table public.holidays add column if not exists src text not null default 'manual';
alter table public.app_state add column if not exists hol_req bigint, add column if not exists hol_synced timestamptz, add column if not exists hol_added int;

create or replace function public._holiday_request() returns void language plpgsql security definer set search_path = public, net as $$
begin
  update app_state set hol_req = net.http_get('https://calendar.google.com/calendar/ical/ko.south_korea%23holiday%40group.v.calendar.google.com/public/basic.ics');
end $$;

create or replace function public._holiday_sync() returns int language plpgsql security definer set search_path = public, net as $$
declare c text; n int := 0; y int := extract(year from now() at time zone 'Asia/Seoul');
begin
  select r.content into c from net._http_response r join app_state s on r.id = s.hol_req where r.status_code = 200 limit 1;
  if c is null then return -1; end if;
  with ev as (select unnest(string_to_array(c, 'BEGIN:VEVENT')) e),
  p as (select to_date(substring(e from 'DTSTART;VALUE=DATE:(\d{8})'), 'YYYYMMDD') d,
               trim(substring(e from 'SUMMARY:([^\r\n]*)')) nm, substring(e from 'DESCRIPTION:([^\\\r\n]*)') ds
          from ev where e like '%DTSTART;VALUE=DATE:%'),
  q as (select distinct on (d) d,
          case when nm like '쉬는 날 %' then '대체공휴일(' || substr(nm, 6) || ')' when nm = '새해첫날' then '신정'
               when nm = '크리스마스' then '성탄절' else nm end nm
          from p where ds = '공휴일' and extract(year from d) between y and y + 2 order by d, nm),
  del as (delete from holidays h where h.src = 'google' and extract(year from h.d) between y and y + 2 and not exists (select 1 from q where q.d = h.d)),
  ins as (insert into holidays (d, name, src) select d, nm, 'google' from q on conflict (d) do update set name = excluded.name
            where holidays.src = 'google' returning (xmax = 0) is_new)
  select count(*) filter (where is_new) into n from ins;
  update app_state set hol_synced = now(), hol_added = n;
  return n;
end $$;
revoke execute on function public._holiday_request(), public._holiday_sync() from public, anon, authenticated;

select cron.schedule('budget-log-holiday-req',  '0 19 1 * *',  'select public._holiday_request()');
select cron.schedule('budget-log-holiday-sync', '15 19 1 * *', 'select public._holiday_sync()');
