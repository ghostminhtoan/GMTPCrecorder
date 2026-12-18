package com.gmtpc.gmtpc_recorder

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.util.DisplayMetrics
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.gmtpc.recorder/native"
        private const val REQUEST_MEDIA_PROJECTION = 9001
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingStartArgs: Map<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        pendingResult = result
                        pendingStartArgs = call.arguments as? Map<String, Any?>
                        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                        @Suppress("DEPRECATION")
                        startActivityForResult(mgr.createScreenCaptureIntent(), REQUEST_MEDIA_PROJECTION)
                    }
                    "pauseRecording" -> {
                        val intent = Intent(this, ScreenRecordService::class.java).apply {
                            action = ScreenRecordService.ACTION_PAUSE
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "resumeRecording" -> {
                        val intent = Intent(this, ScreenRecordService::class.java).apply {
                            action = ScreenRecordService.ACTION_RESUME
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "stopRecording" -> {
                        val intent = Intent(this, ScreenRecordService::class.java).apply {
                            action = ScreenRecordService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "playWavBytes" -> {
                        val bytes = call.argument<ByteArray>("wavBytes")
                        if (bytes != null && bytes.size > 44) {
                            playPcmFromWav(bytes)
                        }
                        result.success(true)
                    }
                    "requestPermissions" -> {
                        val perms = mutableListOf(
                            Manifest.permission.RECORD_AUDIO,
                            Manifest.permission.CAMERA
                        )
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            perms.add(Manifest.permission.POST_NOTIFICATIONS)
                        }
                        val missing = perms.filter {
                            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
                        }
                        if (missing.isNotEmpty()) {
                            ActivityCompat.requestPermissions(this, missing.toTypedArray(), 9002)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gmtpc/updater")
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_PATH", "APK path is empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${packageName}.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun playPcmFromWav(wav: ByteArray) {
        Thread {
            try {
                val pcmLen = wav.size - 44
                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(48000)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                            .build()
                    )
                    .setBufferSizeInBytes(pcmLen.coerceAtLeast(4096))
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
                track.write(wav, 44, pcmLen)
                track.play()
            } catch (_: Exception) {
            }
        }.start()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_MEDIA_PROJECTION) {
            val res = pendingResult
            val args = pendingStartArgs
            pendingResult = null
            pendingStartArgs = null
            if (resultCode == Activity.RESULT_OK && data != null && args != null) {
                val metrics = DisplayMetrics()
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay.getRealMetrics(metrics)
                val w = (args["width"] as? Int) ?: metrics.widthPixels
                val h = (args["height"] as? Int) ?: metrics.heightPixels
                val serviceIntent = Intent(this, ScreenRecordService::class.java).apply {
                    action = ScreenRecordService.ACTION_START
                    putExtra(ScreenRecordService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(ScreenRecordService.EXTRA_DATA, data)
                    putExtra(ScreenRecordService.EXTRA_OUTPUT_PATH, args["outputPath"] as? String)
                    putExtra(ScreenRecordService.EXTRA_WIDTH, w)
                    putExtra(ScreenRecordService.EXTRA_HEIGHT, h)
                    putExtra(ScreenRecordService.EXTRA_DPI, metrics.densityDpi)
                    putExtra(ScreenRecordService.EXTRA_FPS, (args["fps"] as? Int) ?: 30)
                    putExtra(ScreenRecordService.EXTRA_BITRATE, (args["bitrate"] as? Int) ?: 6000000)
                    putExtra(ScreenRecordService.EXTRA_RECORD_MIC, (args["recordMic"] as? Boolean) ?: true)
                    putExtra(ScreenRecordService.EXTRA_HEVC, (args["useHevc"] as? Boolean) ?: false)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
                res?.success(true)
            } else {
                res?.success(false)
            }
        }
    }
}
