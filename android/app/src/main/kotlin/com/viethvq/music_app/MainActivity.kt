package com.viethvq.music_app

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.media.audiofx.DynamicsProcessing
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

class MainActivity : AudioServiceActivity() {
    private var focusRequest: AudioFocusRequest? = null
    private val focusListener = AudioManager.OnAudioFocusChangeListener { }
    private var dynamicsProcessing: DynamicsProcessing? = null
    private var usbBitPerfectActive = false
    private var usbBitPerfectRate = 0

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
                    "openNotificationSettings" -> result.success(openNotificationSettings())
                    "areNotificationsEnabled" -> result.success(areNotificationsEnabled())
                    "requestNotificationPermission" -> {
                        requestNotificationPermissionIfNeeded()
                        result.success(true)
                    }
                    "setAudioFocus" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(setAudioFocus(enabled))
                    }
                    "getExitDiagnostics" -> result.success(getExitDiagnostics())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DSP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEqBands" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val raw = call.argument<List<*>>("bands") ?: emptyList<Double>()
                        val bands = raw.map { (it as? Number)?.toFloat() ?: 0f }
                        result.success(applyDynamicsEq(enabled, bands))
                    }
                    "configureUsbBitPerfect" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val sr = call.argument<Int>("sampleRate") ?: 44100
                        result.success(configureUsbBitPerfect(enabled, sr))
                    }
                    "getUsbDacStatus" -> result.success(getUsbDacStatus())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        try {
            dynamicsProcessing?.release()
            dynamicsProcessing = null
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun applyDynamicsEq(enabled: Boolean, bands: List<Float>): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return try {
            val hasGain = enabled && bands.any { abs(it) >= 0.1f }
            if (!hasGain) {
                dynamicsProcessing?.enabled = false
                return true
            }
            val dp = dynamicsProcessing ?: run {
                val cfg = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    true,
                    EQ_CUTOFFS.size,
                    false,
                    0,
                    false,
                    0,
                    true
                ).build()
                DynamicsProcessing(0, 0, cfg).also { dynamicsProcessing = it }
            }

            val eq = DynamicsProcessing.Eq(true, true, EQ_CUTOFFS.size)
            for (i in EQ_CUTOFFS.indices) {
                val gain = if (i < bands.size) bands[i].coerceIn(-12f, 12f) else 0f
                val band = DynamicsProcessing.EqBand(true, EQ_CUTOFFS[i], gain)
                eq.setBand(i, band)
            }
            dp.setPreEqAllChannelsTo(eq)

            val limiter = DynamicsProcessing.Limiter(
                true,
                true,
                0,
                2.0f,
                60.0f,
                4.0f,
                -1.0f,
                0.0f
            )
            dp.setLimiterAllChannelsTo(limiter)
            dp.enabled = true
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun findUsbOutputDevice(am: AudioManager): AudioDeviceInfo? {
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_USB_ACCESSORY
        }
    }

    private fun musicAttributes(): AudioAttributes =
        AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

    private fun getUsbDacStatus(): Map<String, Any> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return mapOf(
                "supported" to false,
                "connected" to false,
                "active" to false,
                "deviceName" to "",
                "sampleRate" to 0,
                "message" to "Yêu cầu Android 14 trở lên"
            )
        }
        return try {
            val am = applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val usb = findUsbOutputDevice(am)
                ?: return mapOf(
                    "supported" to true,
                    "connected" to false,
                    "active" to false,
                    "deviceName" to "",
                    "sampleRate" to 0,
                    "message" to "Chưa cắm USB DAC"
                )
            val attrs = am.getSupportedMixerAttributes(usb)
            val bitPerfectCount = attrs.count {
                it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
            }
            val name = usb.productName?.toString()?.trim().orEmpty().ifEmpty { "USB DAC" }
            mapOf(
                "supported" to true,
                "connected" to true,
                "active" to (usbBitPerfectActive && bitPerfectCount > 0),
                "deviceName" to name,
                "sampleRate" to usbBitPerfectRate,
                "message" to when {
                    bitPerfectCount == 0 -> "$name (DAC/hệ thống không báo chế độ Bit-Perfect)"
                    usbBitPerfectActive && usbBitPerfectRate > 0 ->
                        "$name · Bit-Perfect ${usbBitPerfectRate / 1000.0} kHz"
                    else -> "$name · Sẵn sàng Bit-Perfect"
                }
            )
        } catch (e: Exception) {
            mapOf(
                "supported" to true,
                "connected" to false,
                "active" to false,
                "deviceName" to "",
                "sampleRate" to 0,
                "message" to "Không đọc được trạng thái USB DAC"
            )
        }
    }

    private fun configureUsbBitPerfect(enabled: Boolean, sampleRate: Int): Map<String, Any> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            usbBitPerfectActive = false
            usbBitPerfectRate = 0
            return getUsbDacStatus()
        }
        return try {
            val am = applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val usb = findUsbOutputDevice(am)
            if (usb == null) {
                usbBitPerfectActive = false
                usbBitPerfectRate = 0
                return getUsbDacStatus()
            }
            val audioAttrs = musicAttributes()
            if (!enabled) {
                am.clearPreferredMixerAttributes(audioAttrs, usb)
                usbBitPerfectActive = false
                usbBitPerfectRate = 0
                return getUsbDacStatus()
            }
            val supported = am.getSupportedMixerAttributes(usb)
                .filter { it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT }
            if (supported.isEmpty()) {
                usbBitPerfectActive = false
                usbBitPerfectRate = 0
                return getUsbDacStatus()
            }
            val targetRate = if (sampleRate > 0) sampleRate else 44100
            val best = supported.minByOrNull { abs(it.format.sampleRate - targetRate) }
                ?: supported.first()
            val ok = am.setPreferredMixerAttributes(audioAttrs, usb, best)
            usbBitPerfectActive = ok
            usbBitPerfectRate = if (ok) best.format.sampleRate else 0
            getUsbDacStatus()
        } catch (_: Exception) {
            usbBitPerfectActive = false
            usbBitPerfectRate = 0
            getUsbDacStatus()
        }
    }

    private fun areNotificationsEnabled(): Boolean {
        return try {
            NotificationManagerCompat.from(this).areNotificationsEnabled()
        } catch (_: Exception) {
            true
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

    private fun openNotificationSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            openAppSettings()
        }
    }

    private fun getExitDiagnostics(): List<String> {
        val out = mutableListOf<String>()
        try {
            val notifEnabled = areNotificationsEnabled()
            val postGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.POST_NOTIFICATIONS
                ) == PackageManager.PERMISSION_GRANTED
            } else {
                true
            }
            var channelInfo = "n/a"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val ch = nm.getNotificationChannel("com.viethvq.channel.audio")
                channelInfo = if (ch == null) "missing" else "importance=${ch.importance}"
            }
            out.add(
                "env sdk=${Build.VERSION.SDK_INT} model=${Build.MANUFACTURER} ${Build.MODEL} " +
                    "batteryIgnored=${isIgnoring()} notifEnabled=$notifEnabled " +
                    "postGranted=$postGranted channel=$channelInfo"
            )
        } catch (e: Exception) {
            out.add("env error: $e")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US)
                val reasons = am.getHistoricalProcessExitReasons(packageName, 0, 5)
                for (info in reasons) {
                    val ts = fmt.format(Date(info.timestamp))
                    val pssMb = info.pss / 1024
                    val rssMb = info.rss / 1024
                    val desc = info.description ?: ""
                    out.add(
                        "exit ts=$ts reason=${reasonName(info.reason)}(${info.reason}) " +
                            "status=${info.status} importance=${info.importance} " +
                            "pss=${pssMb}MB rss=${rssMb}MB desc=$desc"
                    )
                }
            } catch (e: Exception) {
                out.add("exit query error: $e")
            }
        }
        return out
    }

    private fun reasonName(reason: Int): String = when (reason) {
        1 -> "EXIT_SELF"
        2 -> "SIGNALED"
        3 -> "LOW_MEMORY"
        4 -> "CRASH"
        5 -> "CRASH_NATIVE"
        6 -> "ANR"
        7 -> "INITIALIZATION_FAILURE"
        8 -> "PERMISSION_CHANGE"
        9 -> "EXCESSIVE_RESOURCE_USAGE"
        10 -> "USER_REQUESTED"
        11 -> "USER_STOPPED"
        12 -> "DEPENDENCY_DIED"
        13 -> "OTHER"
        14 -> "FREEZER"
        15 -> "PACKAGE_STATE_CHANGE"
        16 -> "PACKAGE_UPDATED"
        else -> "UNKNOWN"
    }

    private fun setAudioFocus(enabled: Boolean): Boolean {
        return try {
            val am = applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (enabled) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val req = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(musicAttributes())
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
        private const val DSP_CHANNEL = "com.viethvq.music_app/audio_dsp"
        private const val REQ_POST_NOTIFICATIONS = 1001
        private val EQ_CUTOFFS = floatArrayOf(
            45f, 90f, 180f, 355f, 710f, 1400f, 2800f, 5600f, 11200f, 20000f
        )
    }
}
