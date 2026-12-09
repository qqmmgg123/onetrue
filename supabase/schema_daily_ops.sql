-- 全站「今日」运营日签（按上海日历日）。Apply after schema_social / profiles.is_admin.

create table if not exists public.daily_ops (
  day date primary key,
  fields jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);

alter table public.daily_ops enable row level security;

drop policy if exists daily_ops_select_authenticated on public.daily_ops;
create policy daily_ops_select_authenticated on public.daily_ops
  for select
  to authenticated
  using (true);

drop policy if exists daily_ops_admin_insert on public.daily_ops;
create policy daily_ops_admin_insert on public.daily_ops
  for insert
  to authenticated
  with check (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_admin = true
    )
  );

drop policy if exists daily_ops_admin_update on public.daily_ops;
create policy daily_ops_admin_update on public.daily_ops
  for update
  to authenticated
  using (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_admin = true
    )
  )
  with check (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_admin = true
    )
  );

drop policy if exists daily_ops_admin_delete on public.daily_ops;
create policy daily_ops_admin_delete on public.daily_ops
  for delete
  to authenticated
  using (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_admin = true
    )
  );
