-- 爱记账 v4 增量迁移：头像（base64）+ 家庭共享月度/年度目标
-- 在 Supabase 控制台 → SQL Editor 中执行一次；可重复执行。
-- 完整 schema.sql 也已包含同样内容。


-- ======================================================================
-- v4 additions (safe to re-run on an existing project):
--   * public.profiles: each account's avatar as base64 text (shared with
--     the people who share a family with that user).
--   * public.ledger_budgets: monthly / yearly spending targets of family
--     ledgers, shared by all members (last write wins by updated_at).
-- ======================================================================

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  avatar_base64 text not null default '',
  updated_at bigint not null default 0
);

create table if not exists public.ledger_budgets (
  ledger_id uuid not null references public.ledgers(id) on delete cascade,
  period text not null check (period in ('month', 'year')),
  period_key text not null,
  amount_cents bigint check (amount_cents is null or amount_cents > 0),
  updated_at bigint not null,
  updated_by uuid references auth.users(id) on delete set null,
  primary key (ledger_id, period, period_key)
);

alter table public.profiles enable row level security;
alter table public.ledger_budgets enable row level security;

-- A user can read their own profile and the profiles of members they share
-- a family ledger with. The EXISTS runs as the caller; family_members select
-- policy allows a member to see the rows of families they belong to.
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select using (
    user_id = auth.uid()
    or exists (
      select 1
      from public.family_members me
      join public.family_members them on them.family_id = me.family_id
      where me.user_id = auth.uid() and them.user_id = profiles.user_id
    )
  );

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert with check (user_id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "budgets_select" on public.ledger_budgets;
create policy "budgets_select" on public.ledger_budgets
  for select using (public.can_access_ledger(ledger_id));

drop policy if exists "budgets_insert" on public.ledger_budgets;
create policy "budgets_insert" on public.ledger_budgets
  for insert with check (public.can_access_ledger(ledger_id));

drop policy if exists "budgets_update" on public.ledger_budgets;
create policy "budgets_update" on public.ledger_budgets
  for update using (public.can_access_ledger(ledger_id)) with check (public.can_access_ledger(ledger_id));

drop policy if exists "budgets_delete" on public.ledger_budgets;
create policy "budgets_delete" on public.ledger_budgets
  for delete using (public.is_family_owner(ledger_id));

grant select, insert, update, delete on table public.profiles to authenticated;
grant select, insert, update, delete on table public.ledger_budgets to authenticated;
grant all on table public.profiles, public.ledger_budgets to service_role;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'ledger_budgets'
  ) then
    alter publication supabase_realtime add table public.ledger_budgets;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'profiles'
  ) then
    alter publication supabase_realtime add table public.profiles;
  end if;
end $$;

-- ======================================================================
-- Database capacity (safe to re-run):
--   public.get_database_usage() returns the WHOLE project database size,
--   as reported by pg_database_size(current_database()), and the quota the
--   app's capacity bar is drawn against. Signed-in users only: the result is
--   project-wide, so anon/authenticated must not read it directly.
--
-- NOTE: the quota is informational and lives here so it can be changed
-- without shipping a new app. Supabase's Free plan includes 500 MB of
-- database per project (2026); update this value if the plan changes.
-- ======================================================================
create or replace function public.get_database_usage()
returns table (used_bytes bigint, quota_bytes bigint)
language sql
security definer
stable
set search_path = public
as $$
  select pg_database_size(current_database())::bigint,
         524288000::bigint -- 500 MiB (Supabase Free plan database allowance)
  where auth.uid() is not null;
$$;

revoke all on function public.get_database_usage() from public, anon;
grant execute on function public.get_database_usage() to authenticated;
