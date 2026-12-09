-- 默认践行目录快照：存在 notes 上，跨端可判「相对目录是否手改」。
-- Apply after schema.sql（或 python supabase/apply_schema.py）

alter table public.notes
  add column if not exists default_catalog_snap jsonb;
