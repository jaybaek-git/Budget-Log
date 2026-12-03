-- 가계부 v1.5.6 — 할부도 고정지출에 포함 (고정지출 합계 = 고정 + 할부). 할부는 따로 모아서도 보여줌(앱)
create or replace function public.month_cat_totals(p_code text)
returns table (m date, cat text, out_sum bigint, in_sum bigint, fixed_sum bigint)
language plpgsql security definer set search_path = public as $$
begin
  perform _chk(p_code);
  return query
    select date_trunc('month', t.at at time zone 'Asia/Seoul')::date, t.cat,
           coalesce(sum(t.amount) filter (where t.kind = 'out'), 0)::bigint,
           coalesce(sum(t.amount) filter (where t.kind = 'in'), 0)::bigint,
           coalesce(sum(t.amount) filter (where t.kind = 'out' and t.fixed_id is not null), 0)::bigint
      from tx t group by 1, 2 order by 1, 2;
end $$;
notify pgrst, 'reload schema';
-- 데이터(12/04): 손으로 넣었던 할부 1회차 4건(아이폰 1/14, 네이버페이 1/3, 예린이 옷장 1/3, 쩡핸드폰 1/13)을 add_installment(p_replace)로 자동 할부 전환
