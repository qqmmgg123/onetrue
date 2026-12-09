-- 未排期践行 → 念头（念池）。践行必须带 schedule_at。
-- 用法：对生产库执行本脚本（或 python supabase/apply_schema.py 同类入口）。

UPDATE public.notes SET
  kind = 'thought',
  schedule_at = NULL,
  remind_at = NULL,
  recur_freq = '',
  recur_byday = NULL,
  recur_until = NULL,
  recur_count = NULL,
  remind_offset_min = 0,
  updated_at = NOW()
WHERE kind = 'practice'
  AND schedule_at IS NULL
  AND deleted_at IS NULL;
