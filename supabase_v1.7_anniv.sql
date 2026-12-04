-- 가계부 v1.7 — 기념일 (생일·결혼기념일 등), 음력 지원
--  · anniv: 이름, 이모지, 종류(birth/wedding/etc), 월·일, 음력 여부, 기준 연도(태어난 해·결혼한 해)
--  · 음력 기념일은 Edge Function 'lunar'(korean-lunar-calendar)로 양력 날짜를 미리 계산해 dates(jsonb {"2026":"2026-11-27",...})에 저장 (~2050)
--  · 결혼기념일(kind=wedding)은 앱에서 100일 단위(D+100, D+200…)와 N주년 표시 (결혼한 날 = 1일)
create table if not exists public.anniv (
  id uuid primary key default gen_random_uuid(),
  name text not null, emoji text default '🎂', kind text not null default 'birth',
  m int not null check (m between 1 and 12), d int not null check (d between 1 and 31),
  lunar bool not null default false, base_year int, dates jsonb, sort int default 0,
  created_at timestamptz default now(), created_by text);
alter table public.anniv enable row level security;
revoke all on public.anniv from anon, authenticated;

create or replace function public.list_anniv(p_code text) returns setof public.anniv
language plpgsql security definer set search_path = public as $$
begin perform _chk(p_code); return query select * from anniv order by sort, m, d; end $$;

create or replace function public.save_anniv(p_code text, p_id uuid, p_name text, p_emoji text, p_kind text, p_m int, p_d int,
  p_lunar bool, p_base_year int, p_dates jsonb, p_by text default null)
returns public.anniv language plpgsql security definer set search_path = public as $$
declare r anniv;
begin
  perform _chk(p_code);
  if p_id is null then
    insert into anniv (name, emoji, kind, m, d, lunar, base_year, dates, created_by)
    values (p_name, coalesce(nullif(p_emoji, ''), '🎂'), coalesce(p_kind, 'birth'), p_m, p_d, coalesce(p_lunar, false), p_base_year,
            case when p_lunar then p_dates end, nullif(p_by, '')) returning * into r;
  else
    update anniv set name = p_name, emoji = coalesce(nullif(p_emoji, ''), emoji), kind = coalesce(p_kind, kind), m = p_m, d = p_d,
      lunar = coalesce(p_lunar, false), base_year = p_base_year, dates = case when p_lunar then coalesce(p_dates, dates) end
     where id = p_id returning * into r;
  end if;
  perform _log(p_by, 'fixed', '🎉 기념일 ' || case when p_id is null then '추가 ' else '변경 ' end || r.name || ' '
    || case when r.lunar then '음력 ' else '' end || r.m || '/' || r.d, null);
  return r;
end $$;

create or replace function public.delete_anniv(p_code text, p_id uuid, p_by text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r anniv;
begin
  perform _chk(p_code);
  delete from anniv where id = p_id returning * into r;
  if r.id is not null then perform _log(p_by, 'fixed', '🎉 기념일 삭제 ' || r.name, null); end if;
end $$;

grant execute on function public.list_anniv(text), public.save_anniv(text, uuid, text, text, text, int, int, bool, int, jsonb, text),
  public.delete_anniv(text, uuid, text) to anon, authenticated;
notify pgrst, 'reload schema';
