-- =====================================================================
--  가계부 v1.5 — 카드 할부: 총액·개월 입력 → 이번 달 납부액만 기록, 남은 회차는 매달 자동 기록
--  · 할부는 fixed 행(inst_n = 개월 수, start_month = 1회차 달, end_month = 마지막 달)으로 관리
--  · 첫 달에 나머지 원 단위를 붙임 (카드사 방식). 무이자 기준
--  · 기록 메모 끝에 "(할부 k/n)" → 통계에서 고정지출이 아니라 원래 카테고리 지출로 셈
-- =====================================================================
alter table public.fixed add column if not exists inst_n int;

create or replace function public._fixed_memo(f public.fixed, m date) returns text language sql stable set search_path = public as $$
  select coalesce(f.memo, _cat(f.cat)->>'name') || case when f.inst_n is null then '' else
    ' (할부 ' || ((extract(year from age(m, f.start_month)) * 12 + extract(month from age(m, f.start_month)))::int + 1) || '/' || f.inst_n || ')' end $$;

create or replace function public._run_fixed(p_month date default null, p_quiet bool default false) returns int
language plpgsql security definer set search_path = public as $$
declare f fixed; m date := coalesce(p_month, _kst_month()); n int := 0; tot bigint := 0;
begin
  for f in select * from fixed order by day loop
    continue when not _fixed_on(f, m);
    continue when exists (select 1 from tx where fixed_id = f.id and fixed_month = m)
               or exists (select 1 from fixed_skip where fixed_id = f.id and month = m);
    insert into tx (kind, amount, cat, sub, at, memo, created_by, fixed_id, fixed_month)
    values (f.kind, f.amount, f.cat, f.sub, (_fixed_day(f, m) + time '09:00') at time zone 'Asia/Seoul',
            _fixed_memo(f, m), '자동', f.id, m);
    n := n + 1; if f.kind = 'out' then tot := tot + f.amount; end if;
  end loop;
  if n > 0 and not p_quiet then
    perform _push('🔁 ' || extract(month from m) || '월 고정지출·할부 ' || n || '건 등록', '합계 ' || _won(tot) || ' (날짜가 안 된 건 예정으로 표시돼요)', 'fixed');
  end if;
  return n;
end $$;
revoke execute on function public._run_fixed(date, bool) from public, anon, authenticated;

-- 할부 등록: 1회차 기록 + 남은 회차 자동 기록 설정 (지난달 결제를 늦게 넣으면 이번 달까지 회차도 바로 채움)
create or replace function public.add_installment(p_code text, p_total bigint, p_n int, p_cat text, p_sub text,
  p_at timestamptz, p_memo text, p_by text default null)
returns public.tx language plpgsql security definer set search_path = public as $$
declare f fixed; r tx; k date; per bigint; first bigint; d date := (coalesce(p_at, now()) at time zone 'Asia/Seoul')::date;
  m0 date := date_trunc('month', d)::date; cur date := _kst_month();
begin
  perform _chk(p_code);
  if p_n < 2 or p_n > 60 then raise exception '할부 개월 수는 2~60'; end if;
  per := p_total / p_n; first := p_total - per * (p_n - 1);
  insert into fixed (kind, amount, cat, sub, day, memo, active, created_by, start_month, end_month, business_day, inst_n)
  values ('out', per, p_cat, nullif(p_sub, ''), extract(day from d)::int, nullif(p_memo, ''), true, nullif(p_by, ''),
          m0, (m0 + make_interval(months => p_n - 1))::date, false, p_n)
  returning * into f;
  insert into tx (kind, amount, cat, sub, at, memo, created_by, fixed_id, fixed_month)
  values ('out', first, f.cat, f.sub, coalesce(p_at, now()), _fixed_memo(f, m0), nullif(p_by, ''), f.id, m0)
  returning * into r;
  k := (m0 + interval '1 month')::date;
  while k <= cur and k <= f.end_month loop
    insert into tx (kind, amount, cat, sub, at, memo, created_by, fixed_id, fixed_month)
    values ('out', per, f.cat, f.sub, (_fixed_day(f, k) + time '09:00') at time zone 'Asia/Seoul', _fixed_memo(f, k), '자동', f.id, k);
    k := (k + interval '1 month')::date;
  end loop;
  perform _log(p_by, 'add', to_char(d, 'MM/DD') || ' 💳 ' || coalesce(nullif(p_memo, ''), _cat(p_cat)->>'name') || ' ' || _won(p_total)
    || ' ' || p_n || '개월 할부 (이번 달 ' || _won(first) || ')', r.id);
  return r;
end $$;

-- 고정 항목 변경 시 이번 달 기록 메모도 할부 회차 포함해서 갱신
create or replace function public.save_fixed(p_code text, p_id uuid, p_kind text, p_amount bigint, p_cat text, p_sub text,
  p_day int, p_memo text, p_start date, p_end date, p_active bool default true, p_by text default null, p_biz bool default null)
returns public.fixed language plpgsql security definer set search_path = public as $$
declare r fixed; m date := _kst_month(); c jsonb;
begin
  perform _chk(p_code);
  if p_id is null then
    insert into fixed (kind, amount, cat, sub, day, memo, active, created_by, start_month, end_month, business_day)
    values (coalesce(p_kind, 'out'), p_amount, p_cat, nullif(p_sub, ''), p_day, nullif(p_memo, ''), coalesce(p_active, true),
            nullif(p_by, ''), date_trunc('month', coalesce(p_start, m))::date, date_trunc('month', p_end)::date, coalesce(p_biz, false))
    returning * into r;
  else
    update fixed set kind = p_kind, amount = p_amount, cat = p_cat, sub = nullif(p_sub, ''), day = p_day, memo = nullif(p_memo, ''),
                     active = coalesce(p_active, true), start_month = date_trunc('month', coalesce(p_start, start_month, m))::date,
                     end_month = date_trunc('month', p_end)::date, business_day = coalesce(p_biz, business_day)
     where id = p_id returning * into r;
    update tx set kind = r.kind, amount = r.amount, cat = r.cat, sub = r.sub, memo = _fixed_memo(r, m),
                  at = (_fixed_day(r, m) + time '09:00') at time zone 'Asia/Seoul'
     where fixed_id = r.id and fixed_month = m and not (r.inst_n is not null and m = r.start_month);
    if not _fixed_on(r, m) then delete from tx where fixed_id = r.id and fixed_month = m; end if;
  end if;
  perform _run_fixed(m, true);
  c := _cat(r.cat);
  perform _log(p_by, 'fixed', case when r.inst_n is not null then '💳 할부 변경 ' else '🔁 고정 ' || case when p_id is null then '추가 ' else '변경 ' end end
    || coalesce(r.memo, c->>'name') || ' ' || _won(r.amount) || ' · 매달 ' || case when r.day >= 31 then '말일' else r.day || '일' end
    || case when r.business_day then '(영업일)' else '' end
    || coalesce(' · ~' || to_char(r.end_month, 'YY.MM'), ''), null);
  return r;
end $$;

drop function if exists public.list_fixed(text);
create or replace function public.list_fixed(p_code text)
returns table (id uuid, kind text, amount bigint, cat text, sub text, day int, memo text, active bool,
               start_month date, end_month date, skipped bool, business_day bool, inst_n int)
language plpgsql security definer set search_path = public as $$
begin
  perform _chk(p_code);
  return query select f.id, f.kind, f.amount, f.cat, f.sub, f.day, f.memo, f.active, f.start_month, f.end_month,
    exists (select 1 from fixed_skip s where s.fixed_id = f.id and s.month = _kst_month()), f.business_day, f.inst_n
    from fixed f order by f.inst_n nulls first, f.day, f.created_at;
end $$;

-- 고정지출 합계에서 할부는 뺌 (메모 끝 "(할부 k/n)")
create or replace function public.month_cat_totals(p_code text)
returns table (m date, cat text, out_sum bigint, in_sum bigint, fixed_sum bigint)
language plpgsql security definer set search_path = public as $$
begin
  perform _chk(p_code);
  return query
    select date_trunc('month', t.at at time zone 'Asia/Seoul')::date, t.cat,
           coalesce(sum(t.amount) filter (where t.kind = 'out'), 0)::bigint,
           coalesce(sum(t.amount) filter (where t.kind = 'in'), 0)::bigint,
           coalesce(sum(t.amount) filter (where t.kind = 'out' and t.fixed_id is not null
                                           and coalesce(t.memo, '') !~ '\(할부 [0-9]+/[0-9]+\)'), 0)::bigint
      from tx t group by 1, 2 order by 1, 2;
end $$;

grant execute on function public.add_installment(text, bigint, int, text, text, timestamptz, text, text),
  public.list_fixed(text), public.month_cat_totals(text) to anon, authenticated;
notify pgrst, 'reload schema';
