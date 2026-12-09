# Shorebird 热更新：打可热更的 release 包，或对已发布版本打 patch。
#
# 首次：
#   1) shorebird login
#   2) 在仓库根目录 shorebird init   （生成 shorebird.yaml + app_id）
#   3) .\build_shorebird.ps1 -Release [-Install] [-Publish]
#
# 日常小改（仅 Dart/Flutter UI，勿改原生）：
#   .\build_shorebird.ps1 -Patch
#   可选 staging 试发：.\build_shorebird.ps1 -Patch -Staging
#
# 注意：热更新只作用于「shorebird release」打出的那一版 APK。
# 用普通 flutter build apk 装的包收不到补丁。大版本/原生变更仍用 .\build_apk.ps1 -Publish
#
# 默认 --flutter-version=3.24.5（与本机已升级的 Flutter / Shorebird Android 最低版对齐）。
# 勿用 Shorebird 默认 latest（会拉到 3.5x，依赖与 Gradle 跨度过大）。

param(
    [switch]$Release,
    [switch]$Patch,
    [switch]$Staging,
    [switch]$Install,
    [switch]$Publish,
    [string]$Changelog = "",
    [switch]$AllowSkip,
    [string]$FlutterVersion = "3.24.5"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$shorebird = Join-Path $env:USERPROFILE ".shorebird\bin\shorebird.bat"
if (-not (Test-Path $shorebird)) {
    Write-Host "未找到 Shorebird CLI。请先安装：https://docs.shorebird.dev/getting-started/" -ForegroundColor Red
    exit 1
}

if (-not $Release -and -not $Patch) {
    Write-Host "用法：" -ForegroundColor Yellow
    Write-Host "  .\build_shorebird.ps1 -Release [-Install] [-Publish]"
    Write-Host "  .\build_shorebird.ps1 -Patch [-Staging]"
    exit 1
}

if (-not (Test-Path (Join-Path $PSScriptRoot "shorebird.yaml"))) {
    Write-Host "缺少 shorebird.yaml。请先在本目录执行：shorebird init" -ForegroundColor Red
    exit 1
}

Write-Host "==> bake env.local -> dart_defines.json" -ForegroundColor Cyan
python tool/bake_env.py
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$defines = Join-Path $PSScriptRoot "supabase\dart_defines.json"
$defineArg = "--dart-define-from-file=$defines"

if ($Release) {
    Write-Host "==> shorebird release android (artifact=apk, flutter=$FlutterVersion)" -ForegroundColor Cyan
    & $shorebird release android --artifact apk --flutter-version=$FlutterVersion -- $defineArg
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $apk = Join-Path $PSScriptRoot "build\app\outputs\flutter-apk\app-release.apk"
    if (-not (Test-Path $apk)) {
        # Shorebird 有时输出到不同路径，尽量找最新 apk
        $apk = Get-ChildItem -Path (Join-Path $PSScriptRoot "build") -Recurse -Filter "app-release.apk" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $apk -or -not (Test-Path $apk)) {
        Write-Host "未找到 app-release.apk，请到 Shorebird 输出目录手动取包" -ForegroundColor Yellow
    } else {
        Write-Host "APK: $apk" -ForegroundColor Green
        if ($Install) {
            $adb = Get-Command adb -ErrorAction SilentlyContinue
            if ($adb) {
                & adb install -r $apk
            } else {
                Write-Host "adb 不可用，跳过安装" -ForegroundColor Yellow
            }
        }
        if ($Publish) {
            Write-Host "==> publish APK + version.json to Qiniu" -ForegroundColor Cyan
            $pubArgs = @("tool/publish_apk.py", "--apk", $apk)
            if ($Changelog) { $pubArgs += @("--changelog", $Changelog) }
            if ($AllowSkip) { $pubArgs += "--no-force" } else { $pubArgs += "--force" }
            python @pubArgs
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    }
    Write-Host "Release 完成。之后日常 Dart 改动用: .\build_shorebird.ps1 -Patch" -ForegroundColor Green
}

if ($Patch) {
    Write-Host "==> shorebird patch android (flutter=$FlutterVersion)" -ForegroundColor Cyan
    $patchArgs = @("patch", "android", "--flutter-version=$FlutterVersion")
    if ($Staging) { $patchArgs += @("--track", "staging") }
    $patchArgs += @("--", $defineArg)
    & $shorebird @patchArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Patch 已上传。用户下次启动会后台下载，再冷启动后生效。" -ForegroundColor Green
}
