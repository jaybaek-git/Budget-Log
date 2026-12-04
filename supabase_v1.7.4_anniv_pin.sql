-- 가계부 v1.7.4 — 달력 위 D+일수 고정 표시(pin). 결혼기념일·예린 생일 기본 켬
alter table public.anniv add column if not exists pin bool not null default false;
update public.anniv set pin = true where kind = 'wedding' or name = '예린 생일';
create or replace function public.pin_anniv(p_code text, p_id uuid, p_pin bool) returns void
language plpgsql security definer set search_path = public as $$
begin perform _chk(p_code); update anniv set pin = coalesce(p_pin, false) where id = p_id; end $$;
grant execute on function public.pin_anniv(text, uuid, bool) to anon, authenticated;
notify pgrst, 'reload schema';
