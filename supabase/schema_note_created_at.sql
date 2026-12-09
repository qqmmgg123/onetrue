-- notes.created_at：创建时间（与 updated_at 分离，便于审计）。
-- Apply after schema.sql（或 python supabase/apply_schema.py）

alter table public.notes
  add column if not exists created_at timestamptz;

-- 老行用 updated_at 近似回填；仍空则用 now()
update public.notes
set created_at = coalesce(updated_at, now())
where created_at is null;

alter table public.notes
  alter column created_at set default now();

alter table public.notes
  alter column created_at set not null;
