package net.sonso.sonso

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Passes text shared to Sonso (e.g. a Spotify link) on to Flutter. */
class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_RECORD = 8
        private const val REQUEST_CAPTURE = 9
    }

    private var channel: MethodChannel? = null
    private var initialShare: String? = null
    private var volume: MethodChannel? = null
    private var captureVolume = false
    private var nowPlaying: MethodChannel? = null
    private var askedForNotifications = false
    private var phoneAudio: MethodChannel? = null
    private var pendingStart: MethodChannel.Result? = null
    private var startSpeaker = ""
    private var startRoom = ""

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialShare = sharedText(intent)
        volume = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonso/volume").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "capture") {
                    captureVolume = call.arguments == true
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        nowPlaying = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonso/nowplaying").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    val m = call.arguments as? Map<*, *>
                    val s = if (m == null) {
                        NowPlaying.load(this)?.copy(notify = false)
                    } else {
                        NowPlayingState.fromMap(m, NowPlaying.now())
                    }
                    if (s?.notify == true) askForNotifications()
                    NowPlaying.publish(this, s)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        NowPlaying.onChanged = { nowPlaying?.invokeMethod("changed", null) }
        phoneAudio = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonso/phoneaudio").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    "url" -> result.success(PhoneAudioService.url)
                    "stop" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) PhoneAudioService.stop(this)
                        result.success(null)
                    }
                    "start" -> startPhoneAudio(call.arguments as? Map<*, *>, result)
                    else -> result.notImplemented()
                }
            }
        }
        PhoneAudioService.onState = { url ->
            pendingStart?.let { p ->
                pendingStart = null
                p.success(if (url == null) mapOf("error" to "failed") else mapOf("url" to url))
            }
            phoneAudio?.invokeMethod("state", url)
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonso/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "initial") {
                    result.success(initialShare)
                    initialShare = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        PhoneAudioService.onState = null
        phoneAudio = null
        NowPlaying.onChanged = null
        nowPlaying = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Plays the phone's sound on a speaker: asks for the recording
     * permission, then Android's own "start recording" consent, then starts
     * [PhoneAudioService]. Answers Flutter with the stream's address or why
     * it did not start.
     */
    private fun startPhoneAudio(args: Map<*, *>?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(mapOf("error" to "old-android"))
            return
        }
        pendingStart?.success(mapOf("error" to "cancelled"))
        pendingStart = result
        startSpeaker = args?.get("speaker") as? String ?: ""
        startRoom = args?.get("room") as? String ?: ""
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_RECORD)
        } else {
            askToCapture()
        }
    }

    private fun askToCapture() {
        val mpm = getSystemService(MediaProjectionManager::class.java)
        val ask = if (Build.VERSION.SDK_INT >= 34) {
            // The whole phone: sharing one app would leave the others out.
            mpm.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
        } else {
            mpm.createScreenCaptureIntent()
        }
        @Suppress("DEPRECATION")
        startActivityForResult(ask, REQUEST_CAPTURE)
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        @Suppress("DEPRECATION")
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code != REQUEST_RECORD) return
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            askToCapture()
        } else {
            pendingStart?.success(mapOf("error" to "no-permission"))
            pendingStart = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(code: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(code, resultCode, data)
        if (code != REQUEST_CAPTURE) return
        if (resultCode != RESULT_OK || data == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            pendingStart?.success(mapOf("error" to "declined"))
            pendingStart = null
            return
        }
        startForegroundService(
            Intent(this, PhoneAudioService::class.java)
                .putExtra(PhoneAudioService.EXTRA_RESULT, resultCode)
                .putExtra(PhoneAudioService.EXTRA_DATA, data)
                .putExtra(PhoneAudioService.EXTRA_SPEAKER, startSpeaker)
                .putExtra(PhoneAudioService.EXTRA_ROOM, startRoom),
        )
        // The service answers through PhoneAudioService.onState.
    }

    /** Android 13 and later ask once before Sonso may show its notification. */
    private fun askForNotifications() {
        if (askedForNotifications || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        askedForNotifications = true
        val prefs = getSharedPreferences("now_playing", MODE_PRIVATE)
        if (prefs.getBoolean("asked", false)) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        prefs.edit().putBoolean("asked", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
    }

    /** Sends the phone's volume buttons to Flutter while it asks for them. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val up = event.keyCode == KeyEvent.KEYCODE_VOLUME_UP
        val down = event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
        if (captureVolume && (up || down)) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                volume?.invokeMethod("key", if (up) 1 else -1)
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        sharedText(intent)?.let { channel?.invokeMethod("shared", it) }
    }

    private fun sharedText(i: Intent?): String? =
        if (i?.action == Intent.ACTION_SEND && i.type == "text/plain") {
            i.getStringExtra(Intent.EXTRA_TEXT)
        } else {
            null
        }
}
