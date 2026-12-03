-- 가계부 v1.5.8 — 할부 2회차부터는 매달 말일에 기록 (1회차는 결제한 날)
--  fixed.day = 31 → _fixed_date 가 그 달 말일로 맞춤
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
  insert into fixed (kind, amount, cat, sub, day, memo, active, created_by, start_month, end_month, business_day, inst_n)
  values ('out', per, p_cat, nullif(p_sub, ''), 31, nullif(p_memo, ''), true, nullif(p_by, ''),
          m0, (m0 + make_interval(months => p_n - 1))::date, false, p_n)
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
-- 기존 할부: 말일로 (2회차부터의 기록도 말일로 옮김)
update public.fixed set day = 31 where inst_n is not null;
update public.tx t set at = (_fixed_date(31, t.fixed_month) + time '09:00') at time zone 'Asia/Seoul'
  from public.fixed f where t.fixed_id = f.id and f.inst_n is not null and t.created_by = '자동';
notify pgrst, 'reload schema';
