-- 가계부 v1.7.5 — 🔍 검색 (전체 기간): 메모·세부항목·기록자 부분일치 + (앱이 카테고리 이름이 맞으면 p_cats로 전달)
create or replace function public.search_tx(p_code text, p_q text, p_cats text[] default null, p_kind text default null, p_limit int default 300)
returns setof public.tx language plpgsql security definer set search_path = public as $$
declare q text := '%' || replace(replace(replace(coalesce(trim(p_q), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
  perform _chk(p_code);
  if coalesce(trim(p_q), '') = '' and p_cats is null then return; end if;
  return query select * from tx t
   where (p_kind is null or t.kind = p_kind)
     and ( (coalesce(trim(p_q), '') <> '' and (t.memo ilike q or t.sub ilike q or t.created_by ilike q))
        or (p_cats is not null and t.cat = any(p_cats)) )
   order by t.at desc limit least(coalesce(p_limit, 300), 1000);
end $$;
create or replace function public.search_tx_sum(p_code text, p_q text, p_cats text[] default null, p_kind text default null)
returns table (n bigint, out_sum bigint, in_sum bigint, first_at timestamptz, last_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare q text := '%' || replace(replace(replace(coalesce(trim(p_q), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
  perform _chk(p_code);
  return query select count(*), coalesce(sum(t.amount) filter (where t.kind = 'out'), 0)::bigint, coalesce(sum(t.amount) filter (where t.kind = 'in'), 0)::bigint, min(t.at), max(t.at)
   from tx t where (p_kind is null or t.kind = p_kind)
     and ( (coalesce(trim(p_q), '') <> '' and (t.memo ilike q or t.sub ilike q or t.created_by ilike q))
        or (p_cats is not null and t.cat = any(p_cats)) );
end $$;
grant execute on function public.search_tx(text, text, text[], text, int), public.search_tx_sum(text, text, text[], text) to anon, authenticated;
notify pgrst, 'reload schema';
