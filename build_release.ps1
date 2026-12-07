param(
    [ValidateSet('all', 'windows', 'android')]
    [string]$Target = 'all',
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error 'Khong tim thay lenh "flutter" trong PATH.'
    exit 1
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

if (-not (Test-Path 'windows') -or -not (Test-Path 'android')) {
    Write-Host 'Chua co thu muc windows/ hoac android/, dang chay setup.ps1...' -ForegroundColor Yellow
    & (Join-Path $root 'setup.ps1')
}

if (-not $SkipTests) {
    Write-Host '=== Kiem tra ma nguon & chay unit test ===' -ForegroundColor Cyan
    flutter analyze
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    flutter test
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$distDir = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $distDir | Out-Null

$dartDefines = @()
$oauthPath = @(
    (Join-Path $root 'packaging\gdrive_oauth.json'),
    (Join-Path $root 'packaging\gdrive_oauth.json.json')
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if ($oauthPath) {
    $oauthJson = Get-Content -Raw -Path $oauthPath | ConvertFrom-Json
    $oauthNode = if ($oauthJson.installed) { $oauthJson.installed } else { $oauthJson }
    if ($oauthNode.client_id) {
        $dartDefines += "--dart-define=GDRIVE_CLIENT_ID=$($oauthNode.client_id)"
    }
    if ($oauthNode.client_secret) {
        $dartDefines += "--dart-define=GDRIVE_CLIENT_SECRET=$($oauthNode.client_secret)"
    }
    Write-Host "Da nap Google Drive OAuth Client tu: $(Split-Path -Leaf $oauthPath)" -ForegroundColor Cyan
}

$pubPath = Join-Path $root 'packaging\gdrive_public.json'
if (Test-Path $pubPath) {
    $pubJson = Get-Content -Raw -Encoding UTF8 -Path $pubPath | ConvertFrom-Json
    $pubSources = @()
    if ($pubJson.sources) {
        $pubSources = @($pubJson.sources)
    } elseif ($pubJson.api_key -and $pubJson.folder_id) {
        $pubSources = @($pubJson)
    }
    if ($pubSources.Count -gt 0) {
        $jsonText = ConvertTo-Json -InputObject @($pubSources) -Depth 5 -Compress
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($jsonText))
        $dartDefines += "--dart-define=GDRIVE_PUBLIC_SOURCES_B64=$b64"
        Write-Host "Da nap $($pubSources.Count) kho Google Drive cong khai mac dinh tu: gdrive_public.json" -ForegroundColor Cyan
    }
    if ($pubJson.catalog_url) {
        $dartDefines += "--dart-define=GDRIVE_CATALOG_URL=$($pubJson.catalog_url)"
    }
}

if ($Target -eq 'all' -or $Target -eq 'windows') {
    Write-Host '=== Build Windows Release ===' -ForegroundColor Cyan
    flutter build windows --release @dartDefines
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $winOut = Join-Path $distDir 'windows-portable'
    if (Test-Path $winOut) { Remove-Item -Recurse -Force $winOut }
    Copy-Item -Recurse -Force (Join-Path $root 'build\windows\x64\runner\Release') $winOut
    Write-Host "Da xuat ban portable tai: $winOut" -ForegroundColor Green

    $iscc = Get-Command iscc -ErrorAction SilentlyContinue
    if (-not $iscc) {
        $candidates = @(
            'C:\Program Files (x86)\Inno Setup 7\ISCC.exe',
            'C:\Program Files\Inno Setup 7\ISCC.exe',
            (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
        )
        foreach ($p in $candidates) {
            if ($p -and (Test-Path $p)) { $iscc = Get-Item $p; break }
        }
    }
    if ($iscc) {
        Write-Host 'Dang dong goi file cai dat Setup.exe bang Inno Setup...' -ForegroundColor Yellow
        $iss = Join-Path $root 'packaging\windows\aurora_music.iss'
        & $iscc $iss
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    else {
        Write-Host 'Bo qua tao Setup.exe (chua cai Inno Setup 6). Ban van dung duoc ban portable trong dist\windows-portable.' -ForegroundColor DarkYellow
    }
}

if ($Target -eq 'all' -or $Target -eq 'android') {
    Write-Host '=== Build Android APK Release ===' -ForegroundColor Cyan
    flutter build apk --release @dartDefines
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $apkSrc = Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk'
    if (Test-Path $apkSrc) {
        $apkDst = Join-Path $distDir 'VietHVQMusic-1.0.0.apk'
        Copy-Item -Force $apkSrc $apkDst
        Write-Host "Da xuat APK tai: $apkDst" -ForegroundColor Green
    }
}

Write-Host ''
Write-Host "Hoan tat! Kiem tra thanh pham trong thu muc: $distDir" -ForegroundColor Green
