-- 가계부 v1.5.9 — 고정지출 합계에서 할부 다시 분리 (앱에서 '매달 나가는 돈 = 고정 + 할부'로 함께 보여줌)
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
                                           and coalesce(t.memo, '') !~ '\(할부 '), 0)::bigint
      from tx t group by 1, 2 order by 1, 2;
end $$;
notify pgrst, 'reload schema';
