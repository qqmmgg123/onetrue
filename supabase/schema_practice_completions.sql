-- 重复践行「办结这一次」历史（幂等）。Apply after schema_note_pin_complete.sql.

alter table public.notes
  add column if not exists completed_occurrences jsonb not null default '[]'::jsonb;
