# 架构概览

> 应用显示名：**爱记账**（Dart 包名保持 `ledger_app`，只是工程标识，不影响桌面显示）。

```
┌──────────────────────── Flutter app (app/lib) ─────────────────────────┐
│ main.dart: AppShell — AppBackground + IndexedStack + 玻璃底部导航        │
│   ├ 启动：runApp(SplashHost) → LedgerSplash 品牌页（最小 900ms）        │
│   │   → startup.dart initializeApp()（通知/SQLite/会话/首次读取）        │
│   │   → 淡入 LedgerApp(AppShell)；失败时启动页显示原因                  │
│   ├ HomePage      首页（账本/月份切换、总览、按天列表）                    │
│   ├ StatsPage     统计（分类排行、成员支出）                              │
│   ├ FamilyPage    家庭共享（邀请码、成员、加入/创建）                      │
│   ├ MinePage      我的（账号、账本、同步状态）                            │
│   ├ AuthPage      邮箱登录/注册                                          │
│   └ AddEntryPage  记一笔（自定义数字键盘，新增/编辑）                     │
│                                                                        │
│ AppState (ChangeNotifier)  ← AppScope (InheritedNotifier)              │
│   ├ 读：流水、汇总、成员（来自 LedgerStore）                             │
│   └ 写：add/update/delete → 本地 SQLite → 防抖 → CloudSync.syncNow     │
└──────────────┬──────────────────────────────┬──────────────────────────┘
               │                              │
     packages/ledger_core (纯 Dart)        app/lib/sync (可选)
     ├ money.dart      金额分、键盘缓冲      ├ cloud_sync.dart 接口
     ├ models.dart     Ledger/Entry/Member  └ supabase_cloud_sync.dart
     ├ ledger_store.dart  SQLite 仓库           └ supabase (纯 Dart 客户端)
     ├ stats.dart      汇总/分类/成员合计
     ├ permissions.dart UI 侧的权限判断
     └ schema.dart     表结构
               │
        sqflite (Android) / SQLite
```

## 数据流

1. 页面只调用 `AppState`，不直接碰数据库或网络。
2. `AppState` 先写本地 SQLite，然后 `notifyListeners()` → 所有页面通过 `AppScope.of(context)` 自动重建。
3. 家庭账本且云端已配置/已登录时，本地记录标 `dirty`；700ms 防抖后 `syncNow()` 上传并拉取，之后标 `synced`。
4. 云端变更通过 Supabase Realtime 触发 `syncNow()`；冷启动 / 回前台 / 下拉刷新也会同步（不依赖 Realtime）。
5. 本地 SQLite 是现实来源；`permissions.dart` 的服务端镜像在 `supabase/schema.sql` 的 RLS 中再次强制。

## 关键实现决策

| 决策 | 说明 |
|---|---|
| 金额用整数分 | `amountCents`；输入是字符串 → `parseCents`；0.1 + 0.2 用整数相加 |
| 软删除 | `deleted_at`（毫秒）；删除后可撤销；同步到家庭其他设备 |
| 记账人 vs 付款人 | `createdBy`（谁记的，用于权限）/ `payerId`、`payerName`（谁付的钱，用于成员统计） |
| family_id == family ledger id | 让 `family_members.family_id` 直接外键到 `ledgers.id`，RLS 简单 |
| 权限集中 | 本地 `Permissions`，服务端 RLS（`is_family_member`/`is_family_owner`/`can_access_ledger` 均为 SECURITY DEFINER） |
| 邀请码 | 6 位 [A-HJ-NP-Z2-9]；`create_invite` 函数生成（只有 owner 可调），`join_family` 函数兑换（有效期/一次性检查，`for update` 防并发） |
| 认证 | 邮箱 + 密码（不花钱）；Supabase session JSON 存 SharedPreferences，启动时 `recoverSession` |
| 状态管理 | 没有用 provider：`InheritedNotifier` 自写 `AppScope`，零额外依赖 |
| 启动页 | 原生启动窗口（Android `launch_background.xml` + v31 `windowSplashScreen*`、Windows `win32_window.cpp` 暖色画刷）先显示奶油色 + 图标；Flutter 第一帧先画 `LedgerSplash`（`assets/brand/app_logo.png`），再异步加载数据并淡入主界面，不再黑屏 |

## 表（本地 SQLite / 云端 Postgres 一一对应）

SQLite（`schema.dart`）：`ledgers`、`entries`、`family_members`、`invite_codes`（本地缓存）、`app_meta`。 另有 `budgets`（月度/年度预算，schema v2）和 `asset_accounts`（个人资产/负债，schema v3）；其中 `asset_accounts` 只存本机；`budgets` 的个人账本行只在本机，家庭账本行会同步到云端 `ledger_budgets`（同一结构与 updated_at/dirty 字段）。新增 `avatar_cache`（本机缓存其他成员头像的 base64）。
Postgres（`supabase/schema.sql`）：`ledgers`、`entries`、`family_members`、`invites`，以及 v4 的 `profiles`（头像 base64）和 `ledger_budgets`（家庭共享月度/年度目标）。字段名相同，方便对照调试。

## 页面约定（给后续改动的人）

- 页面只返回 **body 内容**（除 AuthPage、AddEntryPage 自带 Scaffold）；AppShell 负责渐变背景、SafeArea、底部导航和 FAB 的位置。
- 页面用 `AppScope.of(context)` 读状态（会订阅）；异步回调里用 `AppScope.read(context)`（不订阅）。
- `AppState` 的公开成员即 API；新增页面方法时，记得 `notifyListeners()` 并同步更新 `Permissions` / RLS。
- 交互入口：首页 FAB（中间＋）→ AddEntryPage；列表项点按 → 操作菜单（编辑/删除，按 `canEditEntry`）。

## 待办（P1）

年度报告、自定义分类、密码找回、多家庭。另有：月度/年度预算（`budgets` 本地表，schema v2，按账本+期间保存，仅本机）、删除/退出账本（个人本地清除；家庭账主云端删除，成员退出；`ledgers_delete` RLS 仅 owner）、点击「我的」页昵称编辑（同步到 Supabase user metadata 与 `family_members.display_name`）。另有：收支日历（`calendar_page.dart`）、账单明细（`entries_page.dart`，首页「查看更多」和统计页入口）、CSV 导出/导入（`csv_export.dart`/`csv_import.dart` + `csv_transfer_page.dart`，分享面板/另存为/文件选择器使用 `share_plus`、`file_selector`）、家庭成员本地通知（`family_notifications.dart` + `family_change_detector.dart`，默认关闭、仅应用运行时、聚合为一条系统通知）、资产管理（仅本机）。详见根目录 `记账App方案.md`。
