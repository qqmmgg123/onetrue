-- 感悟封面缩略图 / 头像缩略图（列表用；原图仍用 cover_url / avatar_url）
-- Apply after schema.sql / schema_social.sql

alter table public.notes
  add column if not exists cover_thumb_url text not null default '';

alter table public.profiles
  add column if not exists avatar_thumb_url text not null default '';
