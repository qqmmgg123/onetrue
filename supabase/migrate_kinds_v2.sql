-- Kind v2: thought / practice / insight. Deletes admonitions.
-- Aligns public-read RLS with schema_articles_public.sql (all non-deleted insight).

begin;

-- 1) Remove 谏言
delete from public.notes where kind = 'admonition';

-- 2) Rename kinds (safe if already migrated)
update public.notes set kind = 'thought' where kind = 'note';
update public.notes set kind = 'practice' where kind in ('memo', 'schedule');
update public.notes set kind = 'insight' where kind = 'article';

-- 3) Drop admonition policy / index
drop policy if exists notes_listed_admonitions_read on public.notes;
drop index if exists idx_notes_admonitions;

-- 4) Pin/complete indexes: memo → practice
drop index if exists idx_notes_owner_memo_pin;
drop index if exists idx_notes_owner_memo_done;
create index if not exists idx_notes_owner_practice_pin
  on public.notes(owner_id, pinned_at desc nulls last)
  where deleted_at is null and kind = 'practice';
create index if not exists idx_notes_owner_practice_done
  on public.notes(owner_id, completed_at asc nulls last)
  where deleted_at is null and kind = 'practice';

-- 5) Listed insights index (feed ordering helper)
drop index if exists idx_notes_listed;
create index if not exists idx_notes_listed
  on public.notes(listing_status, listed_at desc)
  where listing_status = 'listed' and deleted_at is null and kind = 'insight';

-- 6) Public read RLS for insight (match schema_articles_public)
drop policy if exists notes_listed_articles_read on public.notes;
create policy notes_listed_articles_read on public.notes
  for select
  to anon, authenticated
  using (
    deleted_at is null
    and kind = 'insight'
  );

drop policy if exists note_stats_listed_read on public.note_stats;
create policy note_stats_listed_read on public.note_stats
  for select
  to anon, authenticated
  using (
    exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  );

drop policy if exists note_stats_listed_update on public.note_stats;
create policy note_stats_listed_update on public.note_stats
  for update
  to anon, authenticated
  using (
    exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  )
  with check (
    exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  );

drop policy if exists note_stats_listed_insert on public.note_stats;
create policy note_stats_listed_insert on public.note_stats
  for insert
  to anon, authenticated
  with check (
    exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  );

drop policy if exists comments_public_read on public.article_comments;
create policy comments_public_read on public.article_comments
  for select to anon, authenticated
  using (
    deleted_at is null
    and exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  );

drop policy if exists comments_owner_insert on public.article_comments;
create policy comments_owner_insert on public.article_comments
  for insert to authenticated
  with check (
    author_id = auth.uid()
    and exists (
      select 1 from public.notes n
      where n.id = note_id
        and n.deleted_at is null
        and n.kind = 'insight'
    )
  );

-- 7) Availability RPC
create or replace function public.article_availability(p_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when n.id is null then 'missing'
    when n.deleted_at is not null then 'deleted'
    when n.kind = 'insight' then 'ok'
    else 'delisted'
  end
  from (select p_id as id) q
  left join public.notes n on n.id = q.id;
$$;

commit;
