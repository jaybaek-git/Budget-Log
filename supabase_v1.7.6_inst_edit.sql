-- 가계부 v1.7.6 — 할부 결제 총액·개월 수정
--  · fixed.inst_total: 처음 입력한 결제 총액 (기존 할부는 1회차 금액 + 월 납부액 × (n-1) 로 채움)
--  · update_installment: 총액·개월·이름·카테고리 바꾸면 월 납부액 다시 계산(나머지는 1회차), 이미 기록된 회차 금액·메모도 맞춰 고침,
--    개월이 줄면 넘치는 회차 기록은 지움
alter table public.fixed add column if not exists inst_total bigint;
update public.fixed f set inst_total = coalesce((select t.amount from tx t where t.fixed_id = f.id and t.fixed_month = f.start_month limit 1), f.amount)
                                     + f.amount * (f.inst_n - 1)
 where f.inst_n is not null and f.inst_total is null;

create or replace function public.add_installment(p_code text, p_total bigint, p_n int, p_cat text, p_sub text,
  p_at timestamptz, p_memo text, p_by text default null, p_no int default 1, p_replace uuid default null)
returns public.tx language plpgsql security definer set search_path = public as $$
declare f fixed; r tx; k date; per bigint; first bigint; d date := (coalesce(p_at, now()) at time zone 'Asia/Seoul')::date;
  ma date := date_trunc('month', d)::date; m0 date; cur date := _kst_month(); no int := greatest(coalesce(p_no, 1), 1);
begin
  perform _chk(p_code);
  if p_n < 2 or p_n > 60 then raise exception '할부 개월 수는 2~60'; end if;
  if no > p_n then raise exception '회차가 개월 수보다 커요'; end if;
  if p_replace is not null then delete from tx where id = p_replace and fixed_id is null; end if;
  per := p_total / p_n; first := p_total - per * (p_n - 1);
  m0 := (ma - make_interval(months => no - 1))::date;
  insert into fixed (kind, amount, cat, sub, day, memo, active, created_by, start_month, end_month, business_day, inst_n, inst_total)
  values ('out', per, p_cat, nullif(p_sub, ''), 31, nullif(p_memo, ''), true, nullif(p_by, ''),
          m0, (m0 + make_interval(months => p_n - 1))::date, false, p_n, p_total)
  returning * into f;
  insert into tx (kind, amount, cat, sub, at, memo, created_by, fixed_id, fixed_month)
  values ('out', case when no = 1 then first else per end, f.cat, f.sub, coalesce(p_at, now()), _fixed_memo(f, ma), nullif(p_by, ''), f.id, ma)
  returning * into r;
  k := (ma + interval '1 month')::date;
  while k <= cur and k <= f.end_month loop
    insert into tx (kind, amount, cat, sub, at, memo, created_by, fixed_id, fixed_month)
    values ('out', per, f.cat, f.sub, (_fixed_day(f, k) + time '09:00') at time zone 'Asia/Seoul', _fixed_memo(f, k), '자동', f.id, k);
    k := (k + interval '1 month')::date;
  end loop;
  perform _log(p_by, case when p_replace is null then 'add' else 'edit' end, to_char(d, 'MM/DD') || ' 💳 ' || coalesce(nullif(p_memo, ''), _cat(p_cat)->>'name') || ' '
    || _won(p_total) || ' ' || p_n || '개월 할부' || case when p_replace is null then '' else '로 변경' end
    || ' (' || no || '회차 ' || _won(r.amount) || ')', r.id);
  return r;
end $$;

create or replace function public.update_installment(p_code text, p_id uuid, p_total bigint, p_n int, p_cat text, p_sub text, p_memo text, p_by text default null)
returns public.fixed language plpgsql security definer set search_path = public as $$
declare f fixed; o fixed; per bigint; first bigint;
begin
  perform _chk(p_code);
  select * into o from fixed where id = p_id and inst_n is not null;
  if o.id is null then raise exception '할부 항목을 찾을 수 없어요'; end if;
  if p_n < 2 or p_n > 60 then raise exception '할부 개월 수는 2~60'; end if;
  if coalesce(p_total, 0) <= 0 then raise exception '결제 총액을 넣어 주세요'; end if;
  per := p_total / p_n; first := p_total - per * (p_n - 1);
  update fixed set amount = per, inst_n = p_n, inst_total = p_total, end_month = (start_month + make_interval(months => p_n - 1))::date,
                   cat = coalesce(p_cat, cat), sub = nullif(p_sub, ''), memo = nullif(p_memo, '')
   where id = p_id returning * into f;
  delete from tx where fixed_id = f.id and fixed_month > f.end_month;
  update tx t set amount = case when t.fixed_month = f.start_month then first else per end,
                  memo = _fixed_memo(f, t.fixed_month), cat = f.cat, sub = f.sub
   where t.fixed_id = f.id;
  perform _run_fixed(_kst_month(), true);
  perform _log(p_by, 'fixed', '💳 할부 변경 ' || coalesce(f.memo, _cat(f.cat)->>'name') || ' 총 ' || _won(p_total) || ' · ' || p_n || '개월 (월 ' || _won(per) || ')'
    || case when o.inst_total is distinct from p_total or o.inst_n <> p_n then ' ← ' || coalesce(_won(o.inst_total), '?') || ' · ' || o.inst_n || '개월' else '' end, null);
  return f;
end $$;

drop function if exists public.list_fixed(text);
create or replace function public.list_fixed(p_code text)
returns table (id uuid, kind text, amount bigint, cat text, sub text, day int, memo text, active bool,
               start_month date, end_month date, skipped bool, business_day bool, inst_n int, inst_total bigint)
language plpgsql security definer set search_path = public as $$
begin
  perform _chk(p_code);
  return query select f.id, f.kind, f.amount, f.cat, f.sub, f.day, f.memo, f.active, f.start_month, f.end_month,
    exists (select 1 from fixed_skip s where s.fixed_id = f.id and s.month = _kst_month()), f.business_day, f.inst_n, f.inst_total
    from fixed f order by f.inst_n nulls first, f.day, f.created_at;
end $$;
grant execute on function public.update_installment(text, uuid, bigint, int, text, text, text, text), public.list_fixed(text) to anon, authenticated;
notify pgrst, 'reload schema';
