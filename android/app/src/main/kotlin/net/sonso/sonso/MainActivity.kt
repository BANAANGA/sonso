package net.sonso.sonso

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Passes text shared to Sonso (e.g. a Spotify link) on to Flutter. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialShare: String? = null
    private var volume: MethodChannel? = null
    private var captureVolume = false
    private var nowPlaying: MethodChannel? = null
    private var askedForNotifications = false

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
        NowPlaying.onChanged = null
        nowPlaying = null
        super.cleanUpFlutterEngine(flutterEngine)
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
