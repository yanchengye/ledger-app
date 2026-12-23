-- 家庭记账 App · Supabase schema
-- 在 Supabase 控制台 → SQL Editor 里整体执行一次。
--
-- 设计要点
-- 1. 所有金额都是「分」的整数（amount_cents），> 0。
-- 2. 删除是软删除（deleted_at），方便家庭成员同步删除。
-- 3. 权限全部由 RLS 在数据库层强制，客户端只是缓存。
-- 4. 邀请码只能通过 SECURITY DEFINER 函数生成和兑换，客户端读不到 invites 表。

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------- tables
create table if not exists public.ledgers (
  id uuid primary key,
  kind text not null check (kind in ('personal', 'family')),
  name text not null,
  owner_id uuid not null references auth.users(id) on delete cascade,
  family_id uuid,
  created_at bigint not null,
  updated_at bigint not null,
  deleted_at bigint
);

create table if not exists public.family_members (
  family_id uuid not null references public.ledgers(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null default '',
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at bigint not null,
  primary key (family_id, user_id)
);

create table if not exists public.entries (
  id uuid primary key,
  ledger_id uuid not null references public.ledgers(id) on delete cascade,
  created_by uuid not null references auth.users(id),
  payer_id uuid not null,
  payer_name text not null default '',
  type text not null check (type in ('expense', 'income')),
  amount_cents bigint not null check (amount_cents > 0),
  category text not null,
  note text not null default '',
  occurred_at bigint not null,
  created_at bigint not null,
  updated_at bigint not null,
  deleted_at bigint
);

create index if not exists entries_ledger_occurred_idx
  on public.entries (ledger_id, occurred_at desc);
create index if not exists entries_updated_idx on public.entries (updated_at);

create table if not exists public.invites (
  code text primary key,
  family_id uuid not null references public.ledgers(id) on delete cascade,
  created_by uuid not null references auth.users(id),
  expires_at bigint not null,
  used_at bigint,
  revoked boolean not null default false
);

-- ------------------------------------------------------- helper functions
-- SECURITY DEFINER avoids recursive RLS on family_members.
create or replace function public.is_family_member(p_family uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.family_members m
    where m.family_id = p_family and m.user_id = auth.uid()
  );
$$;

create or replace function public.is_family_owner(p_family uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.ledgers l
    where l.id = p_family and l.owner_id = auth.uid()
  );
$$;

create or replace function public.is_ledger_owner(p_ledger uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.ledgers l
    where l.id = p_ledger and l.owner_id = auth.uid()
  );
$$;

create or replace function public.can_access_ledger(p_ledger uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.ledgers l
    where l.id = p_ledger
      and (
        l.owner_id = auth.uid()
        or (l.family_id is not null and public.is_family_member(l.family_id))
      )
  );
$$;

-- -------------------------------------------------------------- RLS: ledgers
alter table public.ledgers enable row level security;

drop policy if exists "ledgers_select" on public.ledgers;
create policy "ledgers_select" on public.ledgers
  for select using (
    owner_id = auth.uid()
    or (family_id is not null and public.is_family_member(family_id))
  );

drop policy if exists "ledgers_insert" on public.ledgers;
create policy "ledgers_insert" on public.ledgers
  for insert with check (owner_id = auth.uid());

drop policy if exists "ledgers_update" on public.ledgers;
create policy "ledgers_update" on public.ledgers
  for update using (
    owner_id = auth.uid()
    or public.is_family_owner(family_id)
  ) with check (
    owner_id = auth.uid()
    or public.is_family_owner(family_id)
  );

-- Only the owner may permanently delete the ledger row. Entries, members
-- and invites reference ledgers with ON DELETE CASCADE, so dissolving a
-- family removes all of its child rows in one statement.
drop policy if exists "ledgers_delete" on public.ledgers;
create policy "ledgers_delete" on public.ledgers
  for delete using (owner_id = auth.uid());

-- ---------------------------------------------------- RLS: family_members
alter table public.family_members enable row level security;

drop policy if exists "members_select" on public.family_members;
create policy "members_select" on public.family_members
  for select using (
    user_id = auth.uid()
    or public.is_family_member(family_id)
    or public.is_family_owner(family_id)
  );

-- An owner bootstrapping a brand-new family inserts their own owner row.
drop policy if exists "members_insert_owner" on public.family_members;
create policy "members_insert_owner" on public.family_members
  for insert with check (
    user_id = auth.uid()
    and role = 'owner'
    and public.is_family_owner(family_id)
  );

drop policy if exists "members_update_owner" on public.family_members;
create policy "members_update_owner" on public.family_members
  for update using (public.is_family_owner(family_id) or user_id = auth.uid());

-- Owner may remove members; a member may remove their own row (leave).
drop policy if exists "members_delete" on public.family_members;
create policy "members_delete" on public.family_members
  for delete using (
    user_id = auth.uid()
    or public.is_family_owner(family_id)
  );

-- ------------------------------------------------------------- RLS: entries
alter table public.entries enable row level security;

drop policy if exists "entries_select" on public.entries;
create policy "entries_select" on public.entries
  for select using (public.can_access_ledger(ledger_id));

drop policy if exists "entries_insert" on public.entries;
create policy "entries_insert" on public.entries
  for insert with check (
    public.can_access_ledger(ledger_id)
    and created_by = auth.uid()
  );

-- Edit/delete: creator, or the family owner.
drop policy if exists "entries_update" on public.entries;
create policy "entries_update" on public.entries
  for update using (
    public.can_access_ledger(ledger_id)
    and (
      created_by = auth.uid()
      or public.is_ledger_owner(ledger_id)
    )
  ) with check (public.can_access_ledger(ledger_id));

drop policy if exists "entries_delete" on public.entries;
create policy "entries_delete" on public.entries
  for delete using (
    public.can_access_ledger(ledger_id)
    and (
      created_by = auth.uid()
      or public.is_ledger_owner(ledger_id)
    )
  );

-- -------------------------------------------------------------- RLS: invites
alter table public.invites enable row level security;
-- No policies: invites are only reachable through the SECURITY DEFINER
-- functions below, never directly.

-- ---------------------------------------------------------- invite functions
create or replace function public.create_invite(p_family_id uuid)
returns table (code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text;
  v_alphabet text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_i int;
  v_family uuid;
begin
  -- p_family_id is the ledger row id of a family ledger
  select l.family_id into v_family
  from public.ledgers l
  where l.id = p_family_id and l.owner_id = auth.uid();

  if v_family is null then
    raise exception '只有账主可以生成邀请码';
  end if;

  loop
    v_code := '';
    for v_i in 1..6 loop
      v_code := v_code || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.invites i where i.code = v_code);
  end loop;

  -- one active invite per family: revoke older ones
  update public.invites set revoked = true
   where family_id = p_family_id and used_at is null and not revoked;

  insert into public.invites (code, family_id, created_by, expires_at)
  values (v_code, p_family_id, auth.uid(),
          (extract(epoch from now()) * 1000)::bigint + 24 * 3600 * 1000);

  return query select v_code;
end;
$$;

create or replace function public.join_family(p_code text)
returns setof public.ledgers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invite public.invites%rowtype;
  v_ledger public.ledgers%rowtype;
  v_now bigint := (extract(epoch from now()) * 1000)::bigint;
begin
  if auth.uid() is null then
    raise exception '请先登录';
  end if;

  select * into v_invite from public.invites
  where code = upper(trim(p_code))
  for update;

  if v_invite.code is null or v_invite.revoked or v_invite.expires_at <= v_now then
    raise exception '邀请码无效或已过期';
  end if;

  select * into v_ledger from public.ledgers where id = v_invite.family_id;
  if v_ledger.id is null then
    raise exception '家庭账本不存在';
  end if;

  insert into public.family_members (family_id, user_id, display_name, role, joined_at)
  values (v_ledger.id, auth.uid(),
          coalesce((auth.jwt() -> 'user_metadata' ->> 'display_name'), split_part(auth.jwt() ->> 'email', '@', 1)),
          'member', v_now)
  on conflict (family_id, user_id) do nothing;

  update public.invites
     set used_at = case when used_at is null then v_now else used_at end
   where code = v_invite.code;

  return next v_ledger;
end;
$$;

-- Allow signed-in users to call the RPCs.
revoke all on function public.create_invite(uuid) from public, anon;
revoke all on function public.join_family(text) from public, anon;
grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.join_family(text) to authenticated;

-- Table privileges: Supabase projects created with the newer defaults do not
-- automatically expose tables in public to the API roles. RLS still decides
-- which rows each signed-in user may read or write. Invites remain reachable
-- only through the two SECURITY DEFINER functions above.
grant usage on schema public to authenticated;
grant select, insert, update, delete on table public.ledgers to authenticated;
grant select, insert, update, delete on table public.family_members to authenticated;
grant select, insert, update, delete on table public.entries to authenticated;
revoke all on table public.invites from public, anon, authenticated;
-- Server-side tools (SQL/dashboard/admin API) use service_role; it bypasses
-- RLS but still needs table privileges in projects with the newer defaults.
grant all on table public.ledgers, public.family_members, public.entries, public.invites
  to service_role;

-- Realtime: publish changes on entries and family_members.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

-- Adding a table that is already published raises 42710, and this script
-- needs to be safe to re-run (for example after an error or a schema update).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'entries'
  ) then
    alter publication supabase_realtime add table public.entries;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'family_members'
  ) then
    alter publication supabase_realtime add table public.family_members;
  end if;
end $$;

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

-- ======================================================================
-- v6 additions (safe to re-run on an existing project):
--   * public.device_tokens: Huawei Push Kit device tokens per signed-in user
--     (owner-only RLS; the push-send Edge Function reads them with the
--     service_role key to notify other family members).
-- ======================================================================

create table if not exists public.device_tokens (
  token text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  platform text not null default 'huawei',
  updated_at bigint not null default 0
);

create index if not exists device_tokens_user_idx on public.device_tokens (user_id);

alter table public.device_tokens enable row level security;

drop policy if exists "device_tokens_select_own" on public.device_tokens;
create policy "device_tokens_select_own" on public.device_tokens
  for select using (user_id = auth.uid());

drop policy if exists "device_tokens_insert_own" on public.device_tokens;
create policy "device_tokens_insert_own" on public.device_tokens
  for insert with check (user_id = auth.uid());

drop policy if exists "device_tokens_update_own" on public.device_tokens;
create policy "device_tokens_update_own" on public.device_tokens
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "device_tokens_delete_own" on public.device_tokens;
create policy "device_tokens_delete_own" on public.device_tokens
  for delete using (user_id = auth.uid());

grant select, insert, update, delete on table public.device_tokens to authenticated;
grant all on table public.device_tokens to service_role;
