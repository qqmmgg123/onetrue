-- 清理早期「子午卯酉」默认践行：无 default: 来源标记的标题种子。
--
-- 背景：
-- - 目录快照现为 notes.default_catalog_snap（云端）；早期种子往往既无 default: 标记也无 snap。
-- - 本脚本用「无 default: 标记 + 旧默认标题」清这类条目。
-- - notes 表历史只有 updated_at，没有 created_at（同步按 updated_at）。
--
-- 用法：先跑预览 SELECT，确认后再跑 UPDATE。可按邮箱收窄。

-- ========== 预览 ==========
SELECT
  n.id,
  n.title,
  n.schedule_at,
  n.source_note_uuids,
  n.updated_at,
  u.email
FROM public.notes n
JOIN auth.users u ON u.id = n.owner_id
WHERE n.deleted_at IS NULL
  AND n.kind = 'practice'
  AND trim(n.title) IN ('子时打坐', '卯时打坐', '午时打坐', '酉时打坐')
  AND NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(COALESCE(n.source_note_uuids, '[]'::jsonb)) AS t(v)
    WHERE t.v LIKE 'default:%'
  )
  -- 只清某个账号时取消下一行注释：
  -- AND u.email = '290448666@qq.com'
ORDER BY u.email, n.title;

-- ========== 软删（执行前请确认预览结果）==========
UPDATE public.notes n
SET
  deleted_at = NOW(),
  updated_at = NOW()
FROM auth.users u
WHERE u.id = n.owner_id
  AND n.deleted_at IS NULL
  AND n.kind = 'practice'
  AND trim(n.title) IN ('子时打坐', '卯时打坐', '午时打坐', '酉时打坐')
  AND NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(COALESCE(n.source_note_uuids, '[]'::jsonb)) AS t(v)
    WHERE t.v LIKE 'default:%'
  );
  -- AND u.email = '290448666@qq.com';

-- ========== 可选：已打 default:ziwu-{zi,mao,wu,you} 且无云端 snap / 或 snap 与内容一致时可软删 ==========
-- UPDATE public.notes n
-- SET deleted_at = NOW(), updated_at = NOW()
-- WHERE n.deleted_at IS NULL
--   AND n.kind = 'practice'
--   AND EXISTS (
--     SELECT 1
--     FROM jsonb_array_elements_text(COALESCE(n.source_note_uuids, '[]'::jsonb)) AS t(v)
--     WHERE t.v IN (
--       'default:ziwu-zi',
--       'default:ziwu-mao',
--       'default:ziwu-wu',
--       'default:ziwu-you'
--     )
--   )
--   AND n.default_catalog_snap IS NULL;
