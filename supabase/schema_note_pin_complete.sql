-- 践行置顶 / 办结（幂等）。Apply after schema.sql.

alter table public.notes
  add column if not exists pinned_at timestamptz;

alter table public.notes
  add column if not exists completed_at timestamptz;

drop index if exists idx_notes_owner_memo_pin;
drop index if exists idx_notes_owner_memo_done;

create index if not exists idx_notes_owner_practice_pin
  on public.notes(owner_id, pinned_at desc nulls last)
  where deleted_at is null and kind = 'practice';

create index if not exists idx_notes_owner_practice_done
  on public.notes(owner_id, completed_at asc nulls last)
  where deleted_at is null and kind = 'practice';
