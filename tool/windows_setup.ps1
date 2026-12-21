<#
.SYNOPSIS
  在 Windows 上准备 ledger_app 的 Android / Windows 工程目录。

.DESCRIPTION
  1. 用 flutter create 生成缺失的 android / windows 平台文件（不会覆盖 lib/ 的代码）
  2. 给 Android 主 Manifest 补上 INTERNET 权限（release 包联网必需）
  3. 拉取 Dart 依赖
  4. 跑单元测试

  注意：本仓库是在 macOS 上写的，没有带 android/ windows/ 平台目录，所以第一次
  必须运行本脚本（或手动执行等价命令）。
#>
param(
    [switch]$NoTest
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$AppDir = Join-Path $Root "app"
$CoreDir = Join-Path $Root "packages\ledger_core"

function Require-Command($name) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        Write-Host "找不到 $name，请先安装 Flutter SDK 并加入 PATH（https://docs.flutter.dev/get-started/install/windows）" -ForegroundColor Red
        exit 1
    }
}

Require-Command flutter
Require-Command dart

Push-Location $AppDir
try {
    Write-Host "==> flutter create (android + windows platforms)" -ForegroundColor Cyan
    flutter create --platforms=android,windows --org com.yancy --project-name ledger_app .

    # Android release builds need the INTERNET permission in the main manifest.
    $manifest = Join-Path $AppDir "android\app\src\main\AndroidManifest.xml"
    if (Test-Path $manifest) {
        $text = Get-Content $manifest -Raw
        if ($text -notmatch 'android.permission.INTERNET') {
            $permission = '    <uses-permission android:name="android.permission.INTERNET" />'
            $text = $text -replace '(<manifest[^>]*>)', "`$1`n$permission"
            Set-Content -Path $manifest -Value $text -Encoding UTF8 -NoNewline
            Write-Host "    已给 AndroidManifest.xml 添加 INTERNET 权限" -ForegroundColor Green
        } else {
            Write-Host "    Manifest 已有 INTERNET 权限"
        }
    } else {
        Write-Host "    [warn] 没找到 $manifest" -ForegroundColor Yellow
    }

    # App display name: 爱记账 (Android launcher label + Windows window title)
    $appName = '爱记账'
    if (Test-Path $manifest) {
        $text = Get-Content $manifest -Raw
        if ($text -match 'android:label="ledger_app"') {
            $text = $text -replace 'android:label="ledger_app"', ('android:label="' + $appName + '"')
            Set-Content -Path $manifest -Value $text -Encoding UTF8 -NoNewline
            Write-Host "    已将安卓桌面名称设为：$appName" -ForegroundColor Green
        }
    }
    $winMain = Join-Path $AppDir "windows\runner\main.cpp"
    if (Test-Path $winMain) {
        $text = Get-Content $winMain -Raw
        if ($text -match 'L"ledger_app"') {
            $text = $text -replace 'L"ledger_app"', ('L"' + $appName + '"')
            Set-Content -Path $winMain -Value $text -Encoding UTF8 -NoNewline
            Write-Host "    已将 Windows 窗口标题设为：$appName" -ForegroundColor Green
        }
    }

    # flutter create adds a template widget_test that references a non-existent
    # MyApp widget; remove it if it is the untouched template.
    $widgetTest = Join-Path $AppDir "test\widget_test.dart"
    if (Test-Path $widgetTest) {
        if ((Get-Content $widgetTest -Raw) -match 'MyApp') {
            Remove-Item $widgetTest -Force
            Write-Host "    已删除 flutter create 生成的模板 widget_test.dart" -ForegroundColor Green
        }
    }

    Write-Host "==> flutter pub get" -ForegroundColor Cyan
    flutter pub get

    if (-not $NoTest) {
        Write-Host "==> 核心包单元测试" -ForegroundColor Cyan
        Push-Location $CoreDir
        dart pub get
        dart test
        Pop-Location
    }

    Write-Host ""
    Write-Host "完成。下一步：" -ForegroundColor Green
    Write-Host "  本地验证：            flutter run"
    Write-Host "  打 APK：              flutter build apk --release"
    Write-Host "  接入家庭共享（可选）： flutter build apk --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=..."
    Write-Host "  APK 在              build\app\outputs\flutter-apk\app-release.apk"
} finally {
    Pop-Location
}