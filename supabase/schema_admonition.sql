-- 谏言已下线：清理旧策略/索引。保留 profiles.is_admin 列（其它用途可能仍用）。

alter table public.profiles
  add column if not exists is_admin boolean not null default false;

drop policy if exists notes_listed_admonitions_read on public.notes;
drop index if exists idx_notes_admonitions;
