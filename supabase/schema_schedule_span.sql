-- 践行时间段 / 全天 / 重复例外（轻量 JSON，对齐 Google「此活动」语义）
alter table public.notes
  add column if not exists schedule_end_at timestamptz;

alter table public.notes
  add column if not exists all_day boolean not null default false;

alter table public.notes
  add column if not exists recur_exceptions jsonb not null default '{}'::jsonb;
