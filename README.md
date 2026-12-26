# 爱记账 · ledger-app

仓库：<https://github.com/yanchengye/ledger-app>

「爱记账」是一个「3 秒记一笔」的个人 + 家庭共享记账 App。Flutter（Android / Windows 桌面包）+ 可选 Supabase 同步。
视觉风格：暖橙 → 青蓝渐变底、毛玻璃大圆角卡片、青色主色 + 红色支出。

> 当前状态：**MVP 源码已就绪**（本地记账可用；家庭共享接入 Supabase 后可用）。
> 源码在 Mac 上编写，尚未在 Flutter 上编译；按下面步骤在 Windows 上打包即可。

## 目录

```
app/                       Flutter 应用源码
  lib/main.dart            入口 + 底部玻璃导航（首页/统计/＋/家庭/我的）
  lib/theme/               配色、玻璃卡片、背景渐变
  lib/state/app_state.dart 全应用状态（ChangeNotifier）+ AppScope
  lib/sync/                云端同步接口 + Supabase 实现
  lib/ui/pages/            首页、记一笔、统计、家庭共享、我的、登录
  lib/ui/widgets/          分类图标等
  pubspec.yaml
packages/ledger_core/      纯 Dart 核心包：金额、模型、SQLite、统计、权限 + 单元测试
supabase/schema.sql        Supabase 表结构 + RLS + 邀请码函数（在 SQL Editor 执行）
prototype/                 三屏 HTML 视觉原型（index.html、截图）
docs/                      配置与架构文档
记账App方案.md              产品与技术方案（含第 10–12 章）
```

## 在 Windows 上打包安卓 APK

前提：已装 Flutter（含 Dart）、Android Studio（Android SDK + 一台模拟器或真机）。以下命令在 `app/` 目录执行。

```powershell
# 1. 生成 android / windows 平台目录（只做一次；会补上缺失的平台文件，不动 lib/）
flutter create --platforms=android,windows --org com.yancy --project-name ledger_app .

# 2. 拉依赖
flutter pub get

# 3. 先跑一次不接云端，验证本地记账流程
flutter run
```

打一个可直接安装的 APK：

```powershell
flutter build apk --release
# 产物：build\app\outputs\flutter-apk\app-release.apk
# 发到家人手机上，允许「安装未知来源应用」即可装上（不上架）
```

> App 显示名称是「爱记账」：`tool/windows_setup.ps1` 会自动把 `AndroidManifest.xml` 的 `android:label` 和 Windows 窗口标题从 `ledger_app` 改成「爱记账」。
> 若手动执行 `flutter create`，记得自己改这两处（`android/app/src/main/AndroidManifest.xml` 的 `android:label`、`windows/runner/main.cpp` 里的 `L"ledger_app"`）。
> 想省事也可以 `flutter build apk --split-per-abi` 打出 arm64 单包，体积更小。

### 接入家庭共享（Supabase）

1. 到 [supabase.com](https://supabase.com) 注册，创建一个免费项目（无需信用卡）。
2. 打开项目 → **SQL Editor** → 把 `supabase/schema.sql` 全文粘贴执行（建表 + RLS + 邀请码函数）。
3. **Authentication → URL Configuration** 不用改；**Providers → Email** 保持开启。
   - 为了注册后立即登录，建议关掉 **Confirm email**（Authentication → Sign In / Providers → Email → Confirm email 关闭）。
   - 如果保留邮箱确认，注册后会提示去邮箱点确认链接，然后回来登录。
4. **Project Settings → API** 复制 `Project URL` 和 `anon public` key。
5. 打包时传入（或写进 `--dart-define-from-file`）：

```powershell
flutter run --dart-define=SUPABASE_URL=https://xxxxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJhbGciOi...
flutter build apk --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

没有配置这两个值时，App 自动进入**纯本地模式**：个人账本正常用，家庭共享入口会提示需要先配置并登录。

6. 使用流程：家庭 → 创建家庭账本 → 邀请家人（生成 6 位邀请码，24 小时有效）→ 家人在「家庭共享 → 输入邀请码加入」输入 → 第二个账号进入家庭账本；一方记一笔，另一方最多 2 秒内看到（Realtime），冷启动 / 回到前台 / 下拉刷新也会增量拉取。

详见 [docs/SUPABASE_SETUP.md](docs/SUPABASE_SETUP.md)。

## 核心规则（已实现并有单测）

| 规则 | 位置 |
|---|---|
| 金额全部用整数「分」，输入字符串解析，0.1+0.2 不出错；范围 0.01–9,999,999.99 | `packages/ledger_core/lib/src/money.dart` |
| 软删除（`deleted_at`），支持撤销 | `ledger_store.dart` / `app_state.dart` |
| 记账人 `createdBy` 与付款人 `payerId` 分开 | `models.dart` |
| 权限：成员可新增；只能改删自己记的；账主可管理全部；个人账本绝不对家人可见（RLS 同样实现） | `permissions.dart` + `schema.sql` |
| 邀请码 6 位、无歧义字符、24 小时过期、撤销 | `ids.dart` / `schema.sql` |
| 统计：支出/收入/结余、分类排行、成员支出 | `stats.dart` |

## 运行测试

纯 Dart 核心包（本机无需 Flutter）：

```bash
cd packages/ledger_core
dart pub get
dart test        # 25 个测试：金额、键盘、统计、权限、邀请码、SQLite 仓库、同步冲突
```

> 本地 `pubspec.yaml` 里的 `hooks.user_defines.sqlite3.source: system` 让测试用系统 SQLite，避免第一次下载二进制失败。Windows 上也适用（系统自带 winsqlite3）。
> 正式 App 里用的是 `sqflite` 插件自带的 SQLite，不受此影响。

## 已知限制 / 下一步
- 收支日历：首页「收支日历 ›」进入，按月显示每天支出/收入，点某天看当日明细，可编辑账单。
- 账单明细：首页「查看更多」/「统计」页的账单明细入口进入；支持本月/本年/全部、收支类型、分类和关键词筛选，可编辑/删除。
- 家庭成员通知：我的 → 数据与同步 的开关（默认关闭）。开启后，应用运行期间家庭成员记一笔、修改或删除账单、或新成员加入时，本机会发系统通知（聚合为一条）；Android 13+ 首次开启会请求通知权限，Windows 走系统 Toast。本地生成，无推送服务器，应用未运行时不会提醒。
- 应用名称自定义：我的 → 应用名称，可改成任意 12 字以内的名字；应用内标题/关于页/导出 CSV 文件名/Windows 窗口标题立即跟随并持久化（本机）。Android 桌面图标沿用安装后的标签：勾选「在桌面创建带新名字的快捷方式」会请求桌面固定一个以新名字命名的快捷方式（Android 8+，需桌面支持）；应用内「我的 → 应用名称」也提供恢复默认「爱记账」。
- 账本改名、忘记密码仍无界面。


- 头像（我的页点击头像 → 选择图片/移除）：图片在本机裁剪成 256×256 JPEG 并转成 base64 文本；登录后上传到 Supabase `profiles` 表（user_id + avatar_base64），仅本人和同家庭成员可读；家庭页的成员列表/头像堆叠和首页头像会显示。离线时保存本机，下次同步重试。
- 家庭目标：家庭账本的月度/年度预算改为家庭共享目标，保存在云端 `ledger_budgets` 表（同一账本+期间一条，按 updated_at 后写覆盖）；首页显示「家庭共同目标 · 全家人共享同步」，家庭任一成员修改/清除后，其他成员同步时（Realtime / 回前台 / 下拉刷新）会更新。个人账本预算仍只存本机。
- 数据库容量（我的 → 数据与同步 → 数据库容量）：读取 Supabase `get_database_usage()` 返回的整个项目数据库大小，显示已用/配额进度条；只读，需先执行更新后的 schema。
- 年度报告、自定义分类尚未实现。CSV 导出 / 导入（我的 → 数据与同步 → 导入导出）：导出当前账本本月/本年/全部账单为 UTF-8（带 BOM）CSV，列为 日期,时间,类型,分类,金额(元),备注,付款人；Android 走系统分享面板保存/发送，Windows 弹出「另存为」。导入只接受同样表头的 UTF-8 CSV（≤5 MB），先预览，重复（同一分钟+类型+金额+分类+备注+付款人）或格式错误的行跳过，对不上的分类归入「其他/其他收入」，导入到当前账本。月度/年度预算：首页预算卡片可设置、修改或清除目标；个人账本按月份/年份只保存在本机，家庭账本的目标是全家共享并同步到云端；支出进度与超支提示按当前所选月份/年份统计。
- 资产管理（我的 → 资产管理）：用户手动填写现金、银行存款、基金、股票、黄金、房产、车辆、首饰、应收款或其他资产，以及信用卡、贷款、应付款或其他负债；自动汇总总资产、总负债与净资产。数据只存本机 SQLite（schema v3 的 `asset_accounts` 表），不参与云端同步，也不与账本收支/预算联动。
- 邀请是 6 位邀请码手输（微信内点链接打不开 App，所以不做深链）。
- 实时同步是「尽力而为」：主路径是冷启动 / 回前台 / 下拉刷新时增量拉取；Realtime 只是加速。
- 免费 Supabase 项目 7 天无活动会被暂停：App 每 2 天发一次只读心跳；被暂停到控制台点 Restore 即可（数据不丢）。
- 没有做密码找回（Supabase 邮件重置可后续补）。
- 没有 Android 原生工程文件（Mac 上没装 Flutter）：首次 `flutter create --platforms=android,windows .` 会生成。

## 许可

私有项目，仅作者与家人使用。
