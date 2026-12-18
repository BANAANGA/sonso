package net.sonso.sonso

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import java.io.OutputStream
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit

/**
 * Plays the phone's sound on a speaker: records what other apps play
 * (Android's playback capture, Android 10 and later) and serves it as a live
 * WAV stream on the local network. The speaker fetches the stream itself.
 *
 * The address has a random part, so only the speaker that was given it can
 * listen. With nothing playing it sends silence, which keeps the speaker
 * connected. It stops by itself when the speaker stops listening.
 */
@android.annotation.TargetApi(Build.VERSION_CODES.Q)
class PhoneAudioService : Service() {
    companion object {
        const val EXTRA_RESULT = "result"
        const val EXTRA_DATA = "data"
        const val EXTRA_SPEAKER = "speaker"
        const val EXTRA_ROOM = "room"
        const val ACTION_STOP = "net.sonso.sonso.PHONE_AUDIO_STOP"

        private const val CHANNEL = "phone_audio"
        private const val NOTE = 2
        private const val RATE = 48000
        private const val FRAME_MS = 20
        private const val FRAME = RATE * 2 * 2 * FRAME_MS / 1000 // stereo, 16 bit

        /** The stream's address once it runs; null when stopped. */
        @Volatile
        var url: String? = null
            private set

        /** Told when the stream starts (with its address) or stops (null). */
        @Volatile
        var onState: ((String?) -> Unit)? = null

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, PhoneAudioService::class.java).setAction(ACTION_STOP))
        }

        /**
         * This phone's address on the network that reaches [speaker]. Off the
         * main thread: Android counts this as network use.
         */
        fun localAddressFor(speaker: String): String? {
            var found: String? = null
            val t = Thread { found = lookUp(speaker) }
            t.start()
            t.join(3000)
            return found
        }

        private fun lookUp(speaker: String): String? = try {
            DatagramSocket().use {
                it.connect(InetAddress.getByName(speaker), 1400)
                it.localAddress?.hostAddress?.takeIf { a -> a != "0.0.0.0" && !a.contains(':') }
            }
        } catch (e: Exception) {
            null
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var record: AudioRecord? = null
    private var server: ServerSocket? = null
    private val listeners = CopyOnWriteArrayList<ArrayBlockingQueue<ByteArray>>()
    private val buffer = ByteRingBuffer(FRAME * 10) // at most 200 ms behind
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile
    private var running = false

    /** When a speaker last listened; the stream stops when none does. */
    @Volatile
    private var lastListener = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            shutDown()
            return START_NOT_STICKY
        }
        if (running || intent == null) return START_NOT_STICKY
        val room = intent.getStringExtra(EXTRA_ROOM) ?: "the speaker"
        val speaker = intent.getStringExtra(EXTRA_SPEAKER) ?: return stopNow()
        // Shown at once, before anything else: Android requires it.
        val note = notification(room)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTE, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTE, note)
        }
        val data = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(EXTRA_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION") intent.getParcelableExtra(EXTRA_DATA)
        }
        val mpm = getSystemService(MediaProjectionManager::class.java)
        val p = data?.let { mpm.getMediaProjection(intent.getIntExtra(EXTRA_RESULT, 0), it) }
            ?: return stopNow()
        projection = p
        p.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                main.post { shutDown() }
            }
        }, main)
        try {
            start(p, speaker)
        } catch (e: Exception) {
            android.util.Log.w("Sonso", "Could not play the phone's sound", e)
            return stopNow()
        }
        return START_NOT_STICKY
    }

    private fun stopNow(): Int {
        shutDown()
        return START_NOT_STICKY
    }

    @SuppressLint("MissingPermission") // asked for before starting
    private fun start(p: MediaProjection, speaker: String) {
        val config = AudioPlaybackCaptureConfiguration.Builder(p)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(RATE)
            .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
            .build()
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT)
        val r = AudioRecord.Builder()
            .setAudioFormat(format)
            .setBufferSizeInBytes(maxOf(min, FRAME * 8))
            .setAudioPlaybackCaptureConfig(config)
            .build()
        record = r
        val host = localAddressFor(speaker) ?: throw IllegalStateException("no network")
        val token = ByteArray(12).also { SecureRandom().nextBytes(it) }
            .joinToString("") { "%02x".format(it) }
        val path = "/sonso-$token.wav"
        val s = ServerSocket(0)
        server = s
        running = true
        lastListener = System.currentTimeMillis()
        r.startRecording()
        locks(true)

        Thread({ capture(r) }, "sonso-capture").start()
        Thread({ pace() }, "sonso-pace").start()
        Thread({ accept(s, path) }, "sonso-serve").start()

        val address = "http://$host:${s.localPort}$path"
        url = address
        main.post { onState?.invoke(address) }
    }

    /** Reads what the phone plays into [buffer]. */
    private fun capture(r: AudioRecord) {
        val chunk = ByteArray(FRAME)
        while (running) {
            val n = r.read(chunk, 0, chunk.size)
            if (n > 0) buffer.write(chunk, n)
            else if (n < 0) Thread.sleep(FRAME_MS.toLong())
        }
    }

    /** Sends one frame every 20 ms: the sound, or silence when there is none. */
    private fun pace() {
        var next = System.nanoTime()
        // Start sending sound once 60 ms are in, so small hiccups in the
        // recording don't chop it up; send silence while there is none.
        var primed = false
        while (running) {
            val frame = ByteArray(FRAME)
            if (!primed && buffer.size() >= FRAME * 3) primed = true
            if (primed && buffer.read(frame) < FRAME) primed = false
            for (q in listeners) {
                if (!q.offer(frame)) {
                    q.clear() // a listener fell behind: skip ahead
                    q.offer(frame)
                }
            }
            if (listeners.isEmpty() && System.currentTimeMillis() - lastListener > 30_000) {
                main.post { shutDown() }
                return
            }
            next += FRAME_MS * 1_000_000L
            val wait = next - System.nanoTime()
            if (wait > 0) Thread.sleep(wait / 1_000_000, (wait % 1_000_000).toInt())
            else next = System.nanoTime() // fell behind: don't burst
        }
    }

    private fun accept(s: ServerSocket, path: String) {
        while (running) {
            val c = try {
                s.accept()
            } catch (e: Exception) {
                return
            }
            Thread({ serve(c, path) }, "sonso-listener").start()
        }
    }

    private fun serve(c: Socket, path: String) {
        c.use { sock ->
            try {
                sock.tcpNoDelay = true
                val reader = sock.getInputStream().bufferedReader()
                val request = reader.readLine() ?: return
                while (true) {
                    val line = reader.readLine() ?: break
                    if (line.isEmpty()) break
                }
                val parts = request.split(" ")
                val out = sock.getOutputStream()
                if (parts.size < 2 || parts[1].substringBefore('?') != path) {
                    out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
                    return
                }
                out.write(
                    ("HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\nCache-Control: no-cache\r\n" +
                        "Connection: close\r\nServer: Sonso\r\n\r\n").toByteArray(),
                )
                if (parts[0] == "HEAD") return
                out.write(wavHeader())
                out.flush()
                stream(out)
            } catch (e: Exception) {
                // The speaker went away.
            }
        }
    }

    private fun stream(out: OutputStream) {
        val q = ArrayBlockingQueue<ByteArray>(25) // half a second
        listeners.add(q)
        try {
            while (running) {
                val frame = q.poll(1, TimeUnit.SECONDS) ?: continue
                out.write(frame)
                lastListener = System.currentTimeMillis()
            }
        } finally {
            listeners.remove(q)
            lastListener = System.currentTimeMillis()
        }
    }

    /** A WAV header for a stream without an end. */
    private fun wavHeader(): ByteArray {
        val b = java.nio.ByteBuffer.allocate(44).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        val endless = 0x7FFFFFFF
        b.put("RIFF".toByteArray()); b.putInt(endless); b.put("WAVE".toByteArray())
        b.put("fmt ".toByteArray()); b.putInt(16); b.putShort(1); b.putShort(2)
        b.putInt(RATE); b.putInt(RATE * 4); b.putShort(4); b.putShort(16)
        b.put("data".toByteArray()); b.putInt(endless - 36)
        return b.array()
    }

    @SuppressLint("WakelockTimeout")
    @Suppress("DEPRECATION")
    private fun locks(on: Boolean) {
        if (on) {
            wifiLock = getSystemService(WifiManager::class.java)
                ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "sonso:phone-audio")
                ?.also { it.acquire() }
            wakeLock = getSystemService(PowerManager::class.java)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "sonso:phone-audio")
                ?.also { it.acquire() }
        } else {
            wifiLock?.takeIf { it.isHeld }?.release()
            wakeLock?.takeIf { it.isHeld }?.release()
            wifiLock = null
            wakeLock = null
        }
    }

    private fun shutDown() {
        running = false
        url = null
        try { record?.stop() } catch (e: Exception) {}
        record?.release()
        record = null
        try { server?.close() } catch (e: Exception) {}
        server = null
        listeners.clear()
        projection?.stop()
        projection = null
        locks(false)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        onState?.invoke(null)
    }

    override fun onDestroy() {
        if (running) shutDown()
        super.onDestroy()
    }

    private fun notification(room: String): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Phone sound on a speaker", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shown while this phone's sound plays on a speaker"
                    setShowBadge(false)
                },
            )
        }
        val stop = PendingIntent.getService(
            this, 0,
            Intent(this, PhoneAudioService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_sonso)
            .setContentTitle("Playing this phone on $room")
            .setContentText("Sound from your apps goes to the speaker, a few seconds late")
            .setContentIntent(MediaControls.openApp(this))
            .setOngoing(true)
            .setShowWhen(false)
            .addAction(
                Notification.Action.Builder(
                    android.graphics.drawable.Icon.createWithResource(this, R.drawable.ic_stop),
                    "Stop", stop,
                ).build(),
            )
            .build()
    }
}

/** A fixed-size byte FIFO that drops the oldest bytes when full. */
class ByteRingBuffer(private val size: Int) {
    private val data = ByteArray(size)
    private var start = 0
    private var count = 0

    @Synchronized
    fun size() = count

    @Synchronized
    fun write(src: ByteArray, n: Int) {
        for (i in 0 until n) {
            data[(start + count) % size] = src[i]
            if (count < size) count++ else start = (start + 1) % size
        }
    }

    /** Fills [dst] from the front; leaves the rest of it as it was. */
    @Synchronized
    fun read(dst: ByteArray): Int {
        // Whole sample frames only (4 bytes), so left and right never swap.
        val n = minOf(dst.size, count) / 4 * 4
        for (i in 0 until n) dst[i] = data[(start + i) % size]
        start = (start + n) % size
        count -= n
        return n
    }
}
