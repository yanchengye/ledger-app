# Supabase 配置与家庭共享说明

## 1. 建项目

到 [supabase.com](https://supabase.com) 用 GitHub 或邮箱注册，免费创建项目（Free 计划，不需要信用卡）：

| 免费额度（2026-12 官网） | |
|---|---|
| 数据库 | 500 MB |
| 出站流量 | 5 GB / 月 |
| 月活用户 | 50,000 |
| Realtime 并发 | 200 连接，100 消息/秒 |
| 活跃项目 | 2 |
| 休眠 | **7 天无活动暂停**（控制台点 Restore 可恢复，数据不丢，但免费用不了） |

家庭记账只有几千行数据，几百 KB，远远用不完。

## 2. 执行 schema

打开项目 → **SQL Editor** → New query → 粘贴 `supabase/schema.sql` 全文 → Run。会创建：

- `ledgers` 账本（personal / family），家庭账本的 `family_id` 就是它自己的 id
- `family_members` 成员（owner / member）
- `entries` 记录（金额 `amount_cents` 整数分、软删除 `deleted_at`、记账人 + 付款人）
- `invites` 邀请码（RLS 无策略，只能通过函数访问）
- RLS 策略：所有读写都按「是否账本拥有者 / 家庭是否含当前用户」判断
- 函数 `create_invite(uuid)`、`join_family(text)`：`SECURITY DEFINER`，生成 / 兑换 6 位邀请码（24 小时、一次性、只有账主能生成）
- 函数 `get_database_usage()`：返回整个项目的数据库已用字节数和配额，用于「我的 → 数据库容量」容量条（仅登录用户可调用）
- 把 `entries`、`family_members` 加入 `supabase_realtime` 发布

**注意**：`join_family` 返回的是 `ledgers` 行（`setof ledgers`）；客户端拿到后会用相同 id 在本地创建镜像账本。

## 3. 认证设置

- Authentication → Sign In / Providers → Email：保持开启。
- 建议关闭 **Confirm email**（这样注册后立即有会话，体验最顺）。
  如果保留，注册后需要去邮箱点确认链接再登录——界面会提示。
- 建议 Authentication → Rate Limits 保持默认即可。
- 不要启用「anonymous sign-ins」（本项目用邮箱 + 密码）。

## 4. 客户端配置

Supabase 项目 → Project Settings → API：

- `Project URL`
- `anon public` key（不是 service_role！）

打包时传入：

```powershell
flutter build apk --release --dart-define=SUPABASE_URL=https://xxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJ...
```

> 也支持写进一个 `--dart-define-from-file=env.json` 文件（key 为 `SUPABASE_URL`、`SUPABASE_ANON_KEY`）。
> 没传这两个值时 App 进入纯本地模式。

## 5. 为什么权限在数据库层

客户端只拿 anon key，理论上任何人都能直接调 REST API。权限若只写在 App 里，别人用自己的 anon key + 自己的 JWT 就能读别人的账本。所以在 Postgres 里用 RLS 强制：

```sql
create policy "entries_select" on public.entries
  for select using (public.can_access_ledger(ledger_id));
```

`can_access_ledger`、`is_family_member`、`is_ledger_owner` 都是 `security definer`，避免 RLS 在 `family_members` 上递归。

- **读**：只能读 `owner_id = auth.uid()` 的账本，或自己是成员的家庭账本。
- **新增记录**：必须是该账本的可访问者，且 `created_by = auth.uid()`（不能伪造记账人）。
- **改 / 删**：记录创建者本人，或账本拥有者（is_ledger_owner）。
- **邀请码**：`invites` 表 RLS 打开且没有策略 → 客户端直接查不到；只能通过 `create_invite` / `join_family` 两个函数。`join_family` 会锁住邀请码行并检查过期与撤销。

要验证权限，建议用两个真实邮箱账号在真机上走一遍（见 README 的验收清单）。

### 我的 → 数据库容量

「我的」页面「数据与同步」里的容量条读取 `get_database_usage()`：`used_bytes` 来自 PostgreSQL 的 `pg_database_size(current_database())`，是**整个 Supabase 项目数据库的大小**（所有账号、所有表共用，不是当前用户自己的账单大小）；`quota_bytes` 是配额，Free 套餐按 500 MB（`524288000` 字节）显示。配额只是一个展示用的值，套餐变化后在 SQL Editor 里 `create or replace function public.get_database_usage()` 改掉即可，不用重新发版。

如果 App 提示「数据库容量查询尚未启用」，说明线上数据库还没有这个函数：把最新的 `supabase/schema.sql` 全文（或末尾 `Database capacity` 这一段）在 SQL Editor 执行一次。函数不存在不影响记账、同步和删除家庭；容量条会在卡片内提示错误并提供「重试」。

## 6. 同步策略（客户端）

`app/lib/state/app_state.dart`：

1. 本地 SQLite 是显示的数据来源，所有操作先写本地（即时反应）。
2. 家庭账本里的记录在本地写 `sync_state = dirty`；700ms 防抖后 `syncNow()`：
   - 把 `dirty` 记录逐条 `upsert` 到云端（id 幂等），成功后标记 `synced`
   - 按 `updated_at` 增量拉取自己可访问的家庭账本记录（实际上传的是整表最新，量很小）
   - 拉取成员列表
3. 触发时机：写入记录、App 回到前台、手动下拉 / 「立即同步」、Realtime 收到 entries / family_members 变更。
4. 冲突：last-write-wins，本地 `updated_at` 大于远端时忽略远端（`applyRemoteEntry`）。
5. 免费项目休眠：App 内每 2 天发一次只读查询（`SupabaseCloudSync.heartbeat`）——**只是尽力而为**，没有官方保活承诺；真被暂停去控制台点 Restore。
6. 备份：免费档不能下载数据库备份 → 需要时自己在 SQL Editor 导出，或往后续加 CSV 导出。

## 7. 常见问题

| 问题 | 处理 |
|---|---|
| 注册后没登录 | 邮箱确认开着：去邮箱点确认链接再登录；或在控制台关掉 Confirm email |
| 一直「同步中」/ 报错 | 检查 URL、anon key 是否填对；手机是否访问得了 `*.supabase.co`（国内偶尔慢）；看 Supabase Logs |
| 加入时说邀请码无效 | 邀请码 24 小时过期、只能使用一次；账主重新「邀请家人」生成新码；必须是 6 位大写字母数字 |
| 改了但对方没马上看到 | 下拉刷新 / 回到前台会自动拉取；Realtime 在弱网可能断开 |
| 想清空账号数据 | Supabase → Table Editor 删 `entries`/`ledgers` 行；本地卸载 App 即清空 SQLite |

## 8. 未来可选的迁移

- 想保留 Flutter、换后端：`app/lib/sync/cloud_sync.dart` 是抽象接口，换一个实现即可。
- 想更省心：腾讯云开发 CloudBase（国内快）或 PocketBase 自建（Oracle 永久免费机）。
- 想数据完全自持：Supabase self-host（Docker Compose）或 PocketBase。schema.sql 的 SQL 基本可直接用。
