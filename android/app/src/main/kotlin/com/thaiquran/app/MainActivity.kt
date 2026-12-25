package com.thaiquran.app

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.KeyEvent
import androidx.activity.enableEdgeToEdge
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

class MainActivity : AudioServiceFragmentActivity() {
    private var channel: MethodChannel? = null
    private var mediaShareChannel: MethodChannel? = null
    private var systemVolumeChannel: MethodChannel? = null
    private var interceptVolumeKeys: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= 35) {
            enableEdgeToEdge()
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.thaiquran.app/key_events")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "setInputMode" -> {
                    val mode = call.argument<String>("mode")
                    interceptVolumeKeys = (mode == "bluetoothShutter")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        systemVolumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.thaiquran.app/system_volume")
        systemVolumeChannel?.setMethodCallHandler { call, result ->
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            when (call.method) {
                "getVolume" -> {
                    if (audioManager == null) {
                        result.success(1.0)
                    } else {
                        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val curVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                        val normalized = if (maxVol > 0) curVol.toDouble() / maxVol.toDouble() else 1.0
                        result.success(normalized.coerceIn(0.0, 1.0))
                    }
                }
                "setVolume" -> {
                    val vol = (call.argument<Double>("volume") ?: 1.0).coerceIn(0.0, 1.0)
                    if (audioManager != null) {
                        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        if (maxVol > 0) {
                            val target = if (vol <= 0.0) {
                                0
                            } else {
                                Math.round(vol * maxVol).toInt().coerceIn(1, maxVol)
                            }
                            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        }
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        mediaShareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.thaiquran.app/media_share")
        mediaShareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "encodeJpeg" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val quality = (call.argument<Int>("quality") ?: 95).coerceIn(10, 100)
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("invalid_args", "Missing image bytes", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val encoded = convertToJpegBytes(bytes, quality)
                            runOnUiThread { result.success(encoded) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("encode_failed", e.localizedMessage ?: "Failed to encode JPEG", null)
                            }
                        }
                    }.start()
                }
                "saveImage" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName") ?: "quran_share.jpg"
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("invalid_args", "Missing image bytes", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val isJpeg = fileName.endsWith(".jpg", ignoreCase = true) || fileName.endsWith(".jpeg", ignoreCase = true)
                            val payload = if (isJpeg) convertToJpegBytes(bytes, 95) else bytes
                            insertImageToMediaStore(payload, fileName, if (isJpeg) "image/jpeg" else "image/png")
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("save_failed", e.localizedMessage ?: "Failed to save image", null)
                            }
                        }
                    }.start()
                }
                "copyImage" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("invalid_args", "Missing image bytes", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val dir = File(cacheDir, "clipboard_share").apply { mkdirs() }
                            val file = File(dir, "quran_share_clipboard.png")
                            file.writeBytes(bytes)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                file
                            )
                            runOnUiThread {
                                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                if (clipboard == null) {
                                    result.error("clipboard_unavailable", "ClipboardManager unavailable", null)
                                    return@runOnUiThread
                                }
                                clipboard.setPrimaryClip(ClipData.newUri(contentResolver, "Thai Quran", uri))
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("copy_failed", e.localizedMessage ?: "Failed to copy image", null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun convertToJpegBytes(bytes: ByteArray, quality: Int): ByteArray {
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: throw IOException("Failed to decode image bytes")
        return try {
            ByteArrayOutputStream().use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
                out.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun insertImageToMediaStore(bytes: ByteArray, fileName: String, mimeType: String): Uri {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/ThaiQuran")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
        }

        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Failed to create MediaStore entry")

        try {
            resolver.openOutputStream(uri)?.use { stream ->
                stream.write(bytes)
                stream.flush()
            } ?: throw IOException("Failed to open MediaStore output stream")

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val publishValues = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                resolver.update(uri, publishValues, null, null)
            }
            return uri
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (!interceptVolumeKeys) {
            return super.onKeyDown(keyCode, event)
        }

        return when (keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_CAMERA,
            KeyEvent.KEYCODE_FOCUS,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_MEDIA_PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE,
            KeyEvent.KEYCODE_MEDIA_NEXT,
            KeyEvent.KEYCODE_MEDIA_PREVIOUS,
            KeyEvent.KEYCODE_SPACE,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_BUTTON_A,
            KeyEvent.KEYCODE_BUTTON_B -> {
                channel?.invokeMethod("keyClick", keyCode)
                true
            }
            else -> super.onKeyDown(keyCode, event)
        }
    }
}
