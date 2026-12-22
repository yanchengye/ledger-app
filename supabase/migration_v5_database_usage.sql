-- 爱记账 v5 增量迁移：数据库容量查询（「我的 → 数据库容量」容量条）
-- 在 Supabase 控制台 → SQL Editor 中执行一次；可重复执行。
-- 完整 supabase/schema.sql 末尾也包含同样内容。
--
-- get_database_usage() 返回整个项目的数据库大小（pg_database_size）和配额。
-- 只允许已登录用户调用；容量条只在 App 内展示，不会写入数据库。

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
