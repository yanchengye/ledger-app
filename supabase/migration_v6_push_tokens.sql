-- 爱记账 v6 增量迁移：华为推送设备 Token（HMS Push Kit）
-- 在 Supabase 控制台 → SQL Editor 中执行一次；可重复执行。
-- 完整 supabase/schema.sql 末尾也包含同样内容。
--
-- 说明：
--   * device_tokens 为每个已登录用户当前设备的华为推送 Token（可以在多台设备上同时登录）。
--   * RLS：所有人只能读写自己的 Token；Edge Function push-send 使用 service_role 读取
--     同一家庭其他成员的 Token 来发通知（service_role 绕过 RLS）。
--   * push-send 函数部署：见 docs/HUAWEI_PUSH.md。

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
