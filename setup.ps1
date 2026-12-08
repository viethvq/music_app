$ErrorActionPreference = 'Stop'

Write-Host '=== ViệtHVQ Music - Khoi tao Windows & Android ===' -ForegroundColor Cyan

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error 'Khong tim thay lenh "flutter" trong PATH. Hay cai dat Flutter SDK (>= 3.47.0) truoc.'
    exit 1
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

# Sao luu cac file cau hinh hien co de tranh bi flutter create ghi de
$backupDir = Join-Path $env:TEMP ('viethvq_backup_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $backupDir | Out-Null
$preserve = @('pubspec.yaml', 'analysis_options.yaml', '.gitignore', 'README.md')
foreach ($f in $preserve) {
    if (Test-Path $f) { Copy-Item $f (Join-Path $backupDir $f) -Force }
}

Write-Host 'Dang tao thu muc windows/ va android/...' -ForegroundColor Yellow
flutter create --platforms=windows,android --org com.viethvq --project-name music_app .

foreach ($f in $preserve) {
    $bak = Join-Path $backupDir $f
    if (Test-Path $bak) { Copy-Item $bak $f -Force }
}
Remove-Item -Recurse -Force $backupDir -ErrorAction SilentlyContinue
if (Test-Path 'test\widget_test.dart') {
    Remove-Item 'test\widget_test.dart' -Force
}

# 1. Patch AndroidManifest.xml
$manifestPath = Join-Path $root 'android\app\src\main\AndroidManifest.xml'
if (Test-Path $manifestPath) {
    $xml = Get-Content -Raw -Encoding UTF8 $manifestPath

    if ($xml -notmatch 'xmlns:tools=') {
        $xml = $xml -replace '<manifest\s+xmlns:android="http://schemas\.android\.com/apk/res/android"',
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools"'
    }

    $perms = @(
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>',
        '<uses-permission android:name="android.permission.WAKE_LOCK"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>'
    )
    $missingPerms = ($perms | Where-Object { $xml -notmatch [regex]::Escape($_) }) -join "`n    "
    if ($missingPerms) {
        $xml = $xml -replace '(<application\b)', "    $missingPerms`n`n    `$1"
    }

    if ($xml -notmatch 'android:usesCleartextTraffic') {
        $xml = $xml -replace '(<application\b)', '$1 android:usesCleartextTraffic="true"'
    }

    if ($xml -notmatch 'android:label="ViệtHVQ Music"') {
        $xml = $xml -replace 'android:label="[^"]+"', 'android:label="ViệtHVQ Music"'
    }

    # MainActivity ke thua AudioServiceActivity (xem buoc 1b) -> giu android:name=".MainActivity"
    $xml = $xml -replace 'android:name="com\.ryanheise\.audioservice\.AudioServiceActivity"', 'android:name=".MainActivity"'

    if ($xml -notmatch 'com\.ryanheise\.audioservice\.AudioService"') {
        $serviceBlock = @'
        <service
            android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="true"
            tools:ignore="Instantiatable">
            <intent-filter>
                <action android:name="android.media.browse.MediaBrowserService" />
            </intent-filter>
        </service>
        <receiver
            android:name="com.ryanheise.audioservice.MediaButtonReceiver"
            android:exported="true"
            tools:ignore="Instantiatable">
            <intent-filter>
                <action android:name="android.intent.action.MEDIA_BUTTON" />
            </intent-filter>
        </receiver>
    </application>
'@
        $xml = $xml -replace '</application>', $serviceBlock
    }

    Set-Content -Encoding UTF8 -Path $manifestPath -Value $xml
    Write-Host 'Da cap nhat AndroidManifest.xml' -ForegroundColor Green
}

# 1b. MainActivity ke thua AudioServiceActivity + kenh tat toi uu pin + AudioFocus + quyen thong bao
$mainActivity = Join-Path $root 'android\app\src\main\kotlin\com\viethvq\music_app\MainActivity.kt'
if ((Test-Path $mainActivity) -and ((Get-Content -Raw -Encoding UTF8 $mainActivity) -notmatch 'setAudioFocus')) {
    $kt = @'
package com.viethvq.music_app

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var focusRequest: AudioFocusRequest? = null
    private val focusListener = AudioManager.OnAudioFocusChangeListener { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestNotificationPermissionIfNeeded()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isIgnoringBatteryOptimizations" -> result.success(isIgnoring())
                    "requestIgnoreBatteryOptimizations" -> result.success(requestIgnore())
                    "openAppSettings" -> result.success(openAppSettings())
                    "setAudioFocus" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(setAudioFocus(enabled))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_POST_NOTIFICATIONS
            )
        }
    }

    private fun setAudioFocus(enabled: Boolean): Boolean {
        return try {
            val am = applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (enabled) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val req = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                .build()
                        )
                        .setWillPauseWhenDucked(false)
                        .setOnAudioFocusChangeListener(focusListener)
                        .build()
                        .also { focusRequest = it }
                    am.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                } else {
                    @Suppress("DEPRECATION")
                    am.requestAudioFocus(
                        focusListener,
                        AudioManager.STREAM_MUSIC,
                        AudioManager.AUDIOFOCUS_GAIN
                    ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                }
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    focusRequest?.let { am.abandonAudioFocusRequest(it) }
                } else {
                    @Suppress("DEPRECATION")
                    am.abandonAudioFocus(focusListener)
                }
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun isIgnoring(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    @SuppressLint("BatteryLife")
    private fun requestIgnore(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            startActivity(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                    .setData(Uri.parse("package:$packageName"))
            )
            true
        } catch (e: Exception) {
            openAppSettings()
        }
    }

    private fun openAppSettings(): Boolean {
        return try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
            )
            true
        } catch (e: Exception) {
            false
        }
    }

    companion object {
        private const val CHANNEL = "com.viethvq.music_app/battery"
        private const val REQ_POST_NOTIFICATIONS = 1001
    }
}
'@
    Set-Content -Encoding UTF8 -Path $mainActivity -Value $kt
    Write-Host 'Da cap nhat MainActivity.kt' -ForegroundColor Green
}

# 1c. Giu icon dieu khien nhac cua audio_service khoi bi R8 shrinkResources xoa
$keepXml = Join-Path $root 'android\app\src\main\res\raw\keep.xml'
if (-not (Test-Path $keepXml)) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $keepXml) | Out-Null
    $keepContent = @'
<?xml version="1.0" encoding="utf-8"?>
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/audio_service_*,@mipmap/ic_launcher" />
'@
    Set-Content -Encoding UTF8 -Path $keepXml -Value $keepContent
    Write-Host 'Da tao res/raw/keep.xml' -ForegroundColor Green
}

# 2. Patch minSdk >= 24 (yeu cau cua dart_smb2) va cau hinh ky release Android
$ktsPath = Join-Path $root 'android\app\build.gradle.kts'
$groovyPath = Join-Path $root 'android\app\build.gradle'
if (Test-Path $ktsPath) {
    $g = Get-Content -Raw -Encoding UTF8 $ktsPath
    $g = $g -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24'
    $g = $g -replace 'minSdk\s*=\s*\d+', 'minSdk = 24'

    if ($g -notmatch 'keystorePropertiesFile') {
        $g = "import java.util.Properties`nimport java.io.FileInputStream`n`n" + $g
        $propBlock = @'
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
'@
        $g = $g -replace 'android\s*\{', $propBlock

        $signBlock = @'
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
'@
        $g = $g -replace 'buildTypes\s*\{', $signBlock
        $g = $g -replace 'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
            'signingConfig = signingConfigs.getByName(if (keystorePropertiesFile.exists()) "release" else "debug")'
    }

    Set-Content -Encoding UTF8 -Path $ktsPath -Value $g
    Write-Host 'Da cap nhat build.gradle.kts (minSdk = 24 & release signing)' -ForegroundColor Green
} elseif (Test-Path $groovyPath) {
    $g = Get-Content -Raw -Encoding UTF8 $groovyPath
    $g = $g -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24'
    $g = $g -replace 'minSdk\s+flutter\.minSdkVersion', 'minSdk 24'
    Set-Content -Encoding UTF8 -Path $groovyPath -Value $g
    Write-Host 'Da dat minSdkVersion 24 trong build.gradle' -ForegroundColor Green
}

# 3. Tat Kotlin incremental cache de tranh loi khoa file tren Windows
$gradleProps = Join-Path $root 'android\gradle.properties'
if (Test-Path $gradleProps) {
    $gp = Get-Content -Raw -Encoding UTF8 $gradleProps
    if ($gp -notmatch 'kotlin\.incremental') {
        Add-Content -Encoding UTF8 -Path $gradleProps -Value "`nkotlin.incremental=false"
    }
}

# 4. Dat ten cua so Windows thanh ViệtHVQ Music
$winMain = Join-Path $root 'windows\runner\main.cpp'
if (Test-Path $winMain) {
    $cpp = Get-Content -Raw -Encoding UTF8 $winMain
    $cpp = $cpp -replace 'L"music_app"', 'L"Vi\u1ec7tHVQ Music"'
    Set-Content -Encoding UTF8 -Path $winMain -Value $cpp
    Write-Host 'Da dat tieu de cua so Windows' -ForegroundColor Green
}

Write-Host 'Dang tai cac package (flutter pub get)...' -ForegroundColor Yellow
flutter pub get

Write-Host ''
Write-Host 'Hoan tat! Ban co the chay:' -ForegroundColor Green
Write-Host '  Windows: flutter run -d windows'
Write-Host '  Android: flutter run -d android'
