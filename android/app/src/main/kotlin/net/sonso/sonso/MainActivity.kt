package net.sonso.sonso

import android.content.Intent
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
