# 华为推送（HMS Push Kit）部署说明

爱记账在华为/荣耀手机上接入华为 Push Kit：家人记了一笔后，其他成员即使没打开 App 也能收到通知。
非华为手机没有 HMS Core，收不到华为推送，继续使用“打开 App 时同步后弹本地通知”的原逻辑。

## 1. 已经配好的（仓库里）

- `app/pubspec.yaml`：`huawei_push: ^6.15.0+301` 插件。
- `app/android/app/build.gradle`：应用了 `com.huawei.agconnect` 插件（华为的 AGConnect Gradle 插件 1.9.6.301），
  并带上 `proguard-rules.pro`；华为 Maven 仓库已在 `settings.gradle.kts` / `build.gradle.kts` 里配置。
  （原来的 `build.gradle.kts` 换成了 Groovy 版 `build.gradle`，因为 Kotlin DSL 下 AGCP 插件会让 `android {}` 扩展解析失败。）
- `app/android/gradle/libs.versions.toml`：给 AGCP 插件读取 Android Gradle Plugin 版本用的最小 version catalog。
- `app/android/app/agconnect-services.json`：华为后台下载的配置文件，**含 client_secret，已 .gitignore，不要提交**。
- `app/lib/services/huawei_push_service.dart`：取华为推送 Token（`Huawei Push Kit` 的 `getToken`）。
- `AppState`：
  - 打开「家庭成员通知」开关且已登录 → 后台获取 Push Token 并写入云端 `device_tokens` 表；
  - 关闭开关 / 退出登录 → 删除本账号的这个 Token（离线时记下待删除标记，下次同步补删）；
  - 成功注册 Token 后，跳过“前台本地通知”，避免同一条更新弹两次；
  - 每次成功上传一笔家庭账本的账单改动后，调用 Edge Function `push-send` 通知其他成员。
- `supabase/migration_v6_push_tokens.sql`：新建 `device_tokens` 表 + RLS（只能读写自己的 Token）。
- `supabase/functions/push-send/index.ts`：Edge Function，验证调用者、只推送给“调用者自己所在家庭”的其他成员。

## 2. 你需要在 Supabase 做的

### 2.1 建表（SQL Editor）

把 `supabase/migration_v6_push_tokens.sql` 全文粘贴执行一次（可重复执行；完整 `supabase/schema.sql` 末尾也包含它）。

### 2.2 部署 Edge Function `push-send`

任选一种：

**A. 用 Supabase CLI（推荐，本机需安装 Node / Deno / Docker）**

```bash
cd <repo>
supabase login
supabase link --project-ref fcillijucgumbwshikzt
supabase functions deploy push-send --project-ref fcillijucgumbwshikzt
```

**B. 在 Supabase Dashboard 网页里创建**

1. 打开项目 → **Edge Functions** → **Deploy a new function** / **Create a new function**，名字必须是 `push-send`。
2. 把 `supabase/functions/push-send/index.ts` 的全部内容粘贴进去，保存并 Deploy。
3. 注意：Dashboard 编辑器默认生成的示例代码要整体替换掉。

### 2.3 配置 Edge Function 的 Secrets

Supabase Dashboard → **Project Settings → Edge Functions → Secrets**（或 `supabase secrets set ...`），新增三个：

| 名称 | 值来自哪里 |
|---|---|
| `PUSH_CLIENT_ID` | 华为 AppGallery Connect → 项目设置 → 常规 → **OAuth 2.0 客户端 ID（凭据）** 的 Client ID（你截图里显示的就是 `120416591`；不是 App ID，也不是 agconnect-services.json 里的 `client_id`） |
| `PUSH_CLIENT_SECRET` | 同一位置的 **Client Secret**（只放这里，不要发我/不要进 App） |
| `PUSH_PROJECT_ID` | 华为项目设置 → 常规 → **项目 ID**（`agconnect-services.json` 里的 `project_id`：`101653523866291949`） |

> 可选：`PUSH_API_BASE`、`PUSH_OAUTH_URL` 一般不用改。
> `SUPABASE_URL`、`SUPABASE_SERVICE_ROLE_KEY` 是 Supabase 自动提供的，无需手动配置。
> 注意：`PUSH_CLIENT_ID` 用的是你截图里「OAuth 2.0 客户端 ID（凭据）」那组 Client ID / Client Secret；若调用返回 client_id 无效，请到 AGC「项目设置 → 常规」重新核对并更新 Secret。

## 3. 验证步骤

1. 安装新 APK 到华为手机（这台电脑 debug keystore 的 SHA-256 指纹 `43:86:...:1B` 需要在 AGC 的「SHA256 证书指纹」里登记，不然取不到 Token）。
2. 登录 → 我的 → 打开「家庭成员通知」→ 允许通知权限。
3. 等几秒，在 Supabase Table Editor 的 `device_tokens` 里应出现这台手机的 Token（user_id 是你的账号）。
4. 用另一台华为手机/另一个账号在同一家庭里记一笔 → 这台手机应收到「家庭账本更新」通知，点击打开 App。
5. 若 `device_tokens` 里没有记录：看 Logcat 是否有 `HuaWeiPush` 日志（`getToken` 失败常见原因：签名指纹与后台登记不一致、没装 HMS Core、手机不是华为/荣耀）。
6. 若 Token 已写入但收不到通知：在 Supabase Dashboard → Edge Functions → push-send → Logs 里看报错；常见为 Secrets 未配置或 OAuth 客户端不对。

## 4. 限制

- **只覆盖华为/荣耀带 HMS Core 的设备**。小米/OPPO/vivo/三星等收不到；国内无 FCM。
- 通知权限被关、系统限制后台推送时也可能收不到；可在系统设置里允许通知。
- 当前是“本机上传成功后立即调 Edge Function”，若当时网络中断导致 upload 失败，那笔会在下次同步重试上传，届时也会再尝试推送。
- 同一个设备换了账号：旧账号的 Token 在退出登录时删除；若删除时离线，会在下次联网同步补删。