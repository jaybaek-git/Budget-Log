-- 가계부 v1.5.2 — 할부 중도 완납: 고른 날짜에 남은 회차 합계를 한 건으로 기록, 그 뒤 자동 기록은 끝
--  · 그 날짜보다 뒤에 잡힌(예정) 회차는 지우고, 할부 항목(fixed)도 지움 (지난 회차 기록은 그대로)
--  · 완납 기록 메모: "<메모> (할부 완납 k~n/n)"
create or replace function public.payoff_installment(p_code text, p_id uuid, p_at timestamptz default null, p_by text default null)
returns public.tx language plpgsql security definer set search_path = public as $$
declare f fixed; r tx; v_at timestamptz := coalesce(p_at, now()); kmax int; left_n int; amt bigint; nm text;
begin
  perform _chk(p_code);
  select * into f from fixed where id = p_id and inst_n is not null;
  if f.id is null then raise exception '할부 항목을 찾을 수 없어요'; end if;
  select coalesce(max((extract(year from age(fixed_month, f.start_month)) * 12 + extract(month from age(fixed_month, f.start_month)))::int + 1), 0)
    into kmax from tx where fixed_id = f.id and tx.at <= v_at;
  left_n := f.inst_n - kmax;
  if left_n <= 0 then raise exception '이미 다 갚은 할부예요'; end if;
  amt := f.amount * left_n;
  nm := coalesce(f.memo, _cat(f.cat)->>'name');
  delete from tx where fixed_id = f.id and tx.at > v_at;
  update tx set fixed_id = null where fixed_id = f.id;
  delete from fixed_skip where fixed_id = f.id;
  delete from fixed where id = f.id;
  insert into tx (kind, amount, cat, sub, at, memo, created_by)
  values ('out', amt, f.cat, f.sub, v_at, nm || ' (할부 완납 ' || (kmax + 1) || case when left_n > 1 then '~' || f.inst_n else '' end || '/' || f.inst_n || ')', nullif(p_by, ''))
  returning * into r;
  perform _log(p_by, 'add', to_char(v_at at time zone 'Asia/Seoul', 'MM/DD') || ' 💳 ' || nm || ' 할부 완납 ' || _won(amt) || ' (남은 ' || left_n || '회)', r.id);
  return r;
end $$;
grant execute on function public.payoff_installment(text, uuid, timestamptz, text) to anon, authenticated;

-- 할부 완납 기록도 고정지출 합계에서 제외 (원래 fixed_id 가 없으니 이미 제외됨) — 변경 없음
notify pgrst, 'reload schema';
