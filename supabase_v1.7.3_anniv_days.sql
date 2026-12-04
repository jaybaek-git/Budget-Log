-- 가계부 v1.7.3 — 기념일 count_days: 태어난 날(=1일)부터 일수 표시. 첫 돌 전까지 50일 단위, 그 뒤 100일 단위 (앱에서 계산)
alter table public.anniv add column if not exists count_days bool not null default false;
update public.anniv set count_days = true where name = '예린 생일';
-- save_anniv 에 p_count_days 추가 (전체 정의는 DB 참고: v1.7 save_anniv + count_days)
