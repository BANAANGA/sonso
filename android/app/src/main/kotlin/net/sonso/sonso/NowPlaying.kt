package net.sonso.sonso

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * What the room Sonso follows is playing, kept on the phone so the
 * notification, the lock screen and the home screen widget can show it and
 * control the speaker directly, also while the app is closed.
 *
 * Only Sonos speakers: the buttons send the same UPnP commands the app does.
 */
data class NowPlayingState(
    val ip: String,
    val room: String,
    val title: String,
    val artist: String,
    val art: String?,
    val playing: Boolean,
    val canSkip: Boolean,
    val volume: Int,
    val group: Boolean,
    val positionMs: Long,
    val durationMs: Long,
    /** When [positionMs] was true, in elapsed-realtime milliseconds. */
    val at: Long,
    /** Show the notification (the setting is on and there is a track). */
    val notify: Boolean,
    /** The phone's volume buttons change the room's volume. */
    val keys: Boolean = false,
) {
    val hasTrack get() = title.isNotEmpty() || artist.isNotEmpty()

    fun toJson(): String = JSONObject().apply {
        put("ip", ip); put("room", room); put("title", title); put("artist", artist)
        put("art", art ?: ""); put("playing", playing); put("canSkip", canSkip)
        put("volume", volume); put("group", group); put("positionMs", positionMs)
        put("durationMs", durationMs); put("notify", notify); put("keys", keys)
    }.toString()

    companion object {
        fun fromMap(m: Map<*, *>, at: Long): NowPlayingState? {
            val ip = m["ip"] as? String ?: return null
            return NowPlayingState(
                ip = ip,
                room = m["room"] as? String ?: "",
                title = m["title"] as? String ?: "",
                artist = m["artist"] as? String ?: "",
                art = (m["art"] as? String)?.takeIf { it.isNotEmpty() },
                playing = m["playing"] == true,
                canSkip = m["canSkip"] == true,
                volume = (m["volume"] as? Number)?.toInt() ?: 0,
                group = m["group"] == true,
                positionMs = (m["positionMs"] as? Number)?.toLong() ?: -1,
                durationMs = (m["durationMs"] as? Number)?.toLong() ?: -1,
                at = at,
                notify = m["notify"] == true,
                keys = m["keys"] == true,
            )
        }

        fun fromJson(s: String, at: Long): NowPlayingState? = try {
            val j = JSONObject(s)
            NowPlayingState(
                ip = j.getString("ip"),
                room = j.optString("room"),
                title = j.optString("title"),
                artist = j.optString("artist"),
                art = j.optString("art").takeIf { it.isNotEmpty() },
                playing = j.optBoolean("playing"),
                canSkip = j.optBoolean("canSkip"),
                volume = j.optInt("volume"),
                group = j.optBoolean("group"),
                // The saved position is stale: leave it out.
                positionMs = -1,
                durationMs = j.optLong("durationMs", -1),
                at = at,
                notify = j.optBoolean("notify"),
                keys = j.optBoolean("keys"),
            )
        } catch (e: Exception) {
            null
        }
    }
}

object NowPlaying {
    const val ACTION_PLAY_PAUSE = "net.sonso.sonso.PLAY_PAUSE"
    const val ACTION_NEXT = "net.sonso.sonso.NEXT"
    const val ACTION_PREVIOUS = "net.sonso.sonso.PREVIOUS"
    const val ACTION_REFRESH = "net.sonso.sonso.REFRESH"

    private const val PREFS = "now_playing"
    private const val KEY = "state"

    /** Network work, one thing at a time. */
    val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    var state: NowPlayingState? = null
        private set

    /** Set while the app runs: tells Flutter to read the speakers again. */
    @Volatile
    var onChanged: (() -> Unit)? = null

    private var artUrl: String? = null

    @Volatile
    var art: Bitmap? = null
        private set

    fun load(ctx: Context): NowPlayingState? {
        state?.let { return it }
        val s = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
        return s?.let { NowPlayingState.fromJson(it, now()) }?.also { state = it }
    }

    /** From Flutter, or after reading the speaker ourselves. */
    fun publish(ctx: Context, s: NowPlayingState?) {
        val app = ctx.applicationContext
        state = s
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().apply {
            if (s == null) remove(KEY) else putString(KEY, s.toJson())
        }.apply()
        main.post { show(app) }
        if (s?.art != artUrl) {
            artUrl = s?.art
            art = null
            val url = s?.art ?: return
            io.execute {
                val b = fetchArt(url)
                if (artUrl == url) {
                    art = b
                    main.post { show(app) }
                }
            }
        }
    }

    private fun show(ctx: Context) {
        MediaControls.update(ctx, state, art)
        NowPlayingWidget.updateAll(ctx, state, art)
    }

    /** A button in the notification, on the lock screen or in the widget. */
    fun command(ctx: Context, action: String, done: (() -> Unit)? = null) {
        val app = ctx.applicationContext
        val s = load(app)
        if (s == null) {
            done?.invoke()
            return
        }
        // Show the change at once; the speaker confirms it below.
        if (action == ACTION_PLAY_PAUSE) {
            publish(app, s.copy(playing = !s.playing, positionMs = position(s), at = now()))
        }
        io.execute {
            try {
                when (action) {
                    ACTION_PLAY_PAUSE -> if (s.playing) Sonos.pause(s.ip) else Sonos.play(s.ip)
                    ACTION_NEXT -> Sonos.next(s.ip)
                    ACTION_PREVIOUS -> Sonos.previous(s.ip)
                }
                if (action != ACTION_REFRESH) Thread.sleep(700)
                refreshNow(app)
            } finally {
                main.post { onChanged?.invoke() }
                done?.invoke()
            }
        }
    }

    fun seek(ctx: Context, toMs: Long) {
        val app = ctx.applicationContext
        val s = load(app) ?: return
        publish(app, s.copy(positionMs = toMs, at = now()))
        io.execute {
            Sonos.seek(s.ip, toMs)
            main.post { onChanged?.invoke() }
        }
    }

    fun setVolume(ctx: Context, volume: Int) {
        val app = ctx.applicationContext
        val s = load(app) ?: return
        val v = volume.coerceIn(0, 100)
        state = s.copy(volume = v)
        io.execute {
            Sonos.setVolume(s.ip, v, s.group)
            main.post { onChanged?.invoke() }
        }
    }

    /** Reads the speaker again (on [io]). */
    private fun refreshNow(ctx: Context) {
        val s = load(ctx) ?: return
        val fresh = Sonos.read(s.ip) ?: return
        publish(
            ctx,
            s.copy(
                title = fresh.title,
                artist = fresh.artist,
                art = fresh.art,
                playing = fresh.playing,
                canSkip = fresh.canSkip,
                positionMs = fresh.positionMs,
                durationMs = fresh.durationMs,
                at = now(),
                notify = s.notify && (fresh.title.isNotEmpty() || fresh.artist.isNotEmpty()),
            ),
        )
    }

    fun position(s: NowPlayingState): Long =
        if (s.positionMs < 0) -1
        else if (!s.playing) s.positionMs
        else s.positionMs + (now() - s.at)

    fun now() = android.os.SystemClock.elapsedRealtime()

    private fun fetchArt(url: String): Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 3000
        c.readTimeout = 5000
        val bytes = c.inputStream.use { it.readBytes() }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 384) sample *= 2
        BitmapFactory.decodeByteArray(
            bytes, 0, bytes.size,
            BitmapFactory.Options().apply { inSampleSize = sample },
        )
    } catch (e: Exception) {
        null
    }
}

/** The few UPnP commands the phone sends itself. */
object Sonos {
    private const val AV = "AVTransport"
    private const val AV_PATH = "/MediaRenderer/AVTransport/Control"

    class Reading(
        val title: String,
        val artist: String,
        val art: String?,
        val playing: Boolean,
        val canSkip: Boolean,
        val positionMs: Long,
        val durationMs: Long,
    )

    fun play(ip: String) = call(ip, AV, AV_PATH, "Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")
    fun pause(ip: String) = call(ip, AV, AV_PATH, "Pause", "<InstanceID>0</InstanceID>")
    fun next(ip: String) = call(ip, AV, AV_PATH, "Next", "<InstanceID>0</InstanceID>")
    fun previous(ip: String) = call(ip, AV, AV_PATH, "Previous", "<InstanceID>0</InstanceID>")

    fun seek(ip: String, ms: Long) {
        val t = ms / 1000
        val clock = "%d:%02d:%02d".format(t / 3600, (t / 60) % 60, t % 60)
        call(ip, AV, AV_PATH, "Seek", "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>$clock</Target>")
    }

    fun setVolume(ip: String, v: Int, group: Boolean) {
        if (group) {
            call(ip, "GroupRenderingControl", "/MediaRenderer/GroupRenderingControl/Control",
                "SetGroupVolume", "<InstanceID>0</InstanceID><DesiredVolume>$v</DesiredVolume>")
        } else {
            call(ip, "RenderingControl", "/MediaRenderer/RenderingControl/Control",
                "SetVolume", "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>$v</DesiredVolume>")
        }
    }

    fun read(ip: String): Reading? {
        val transport = call(ip, AV, AV_PATH, "GetTransportInfo", "<InstanceID>0</InstanceID>") ?: return null
        val pos = call(ip, AV, AV_PATH, "GetPositionInfo", "<InstanceID>0</InstanceID>") ?: return null
        val state = tag(transport, "CurrentTransportState")
        val uri = unescape(tag(pos, "TrackURI"))
        val didl = unescape(tag(pos, "TrackMetaData"))
        val playing = state == "PLAYING" || state == "TRANSITIONING"
        if (uri.startsWith("x-sonos-htastream:")) {
            return Reading("TV", "", null, playing, false, -1, -1)
        }
        if (uri.startsWith("x-rincon-stream:")) {
            return Reading("Line-in", "", null, playing, false, -1, -1)
        }
        var title = unescape(tag(didl, "dc:title"))
        var artist = unescape(tag(didl, "dc:creator"))
        val stream = unescape(tag(didl, "r:streamContent"))
        if (stream.isNotEmpty()) {
            val parts = stream.split(" - ")
            if (parts.size >= 2) {
                artist = parts[0]
                title = parts.drop(1).joinToString(" - ")
            } else {
                title = stream
            }
        }
        var art: String? = unescape(tag(didl, "upnp:albumArtURI")).ifEmpty { null }
        if (art != null && art.startsWith("/")) art = "http://$ip:1400$art"
        val duration = clock(tag(pos, "TrackDuration"))
        return Reading(
            title, artist, art, playing,
            canSkip = duration > 0,
            positionMs = if (duration > 0) clock(tag(pos, "RelTime")) else -1,
            durationMs = duration,
        )
    }

    private fun clock(s: String): Long {
        val m = Regex("""^(\d+):(\d\d):(\d\d)""").find(s) ?: return -1
        val (h, mi, se) = m.destructured
        return ((h.toLong() * 60 + mi.toLong()) * 60 + se.toLong()) * 1000
    }

    private fun tag(xml: String, name: String): String =
        Regex("<$name(?:\\s[^>]*)?>(.*?)</$name>", RegexOption.DOT_MATCHES_ALL)
            .find(xml)?.groupValues?.get(1)?.trim() ?: ""

    private fun unescape(s: String) = s
        .replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"")
        .replace("&apos;", "'").replace("&amp;", "&")

    private fun call(ip: String, service: String, path: String, action: String, args: String): String? = try {
        val urn = "urn:schemas-upnp-org:service:$service:1"
        val body = "<?xml version=\"1.0\" encoding=\"utf-8\"?>" +
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" " +
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">" +
            "<s:Body><u:$action xmlns:u=\"$urn\">$args</u:$action></s:Body></s:Envelope>"
        val c = URL("http://$ip:1400$path").openConnection() as HttpURLConnection
        c.connectTimeout = 3000
        c.readTimeout = 4000
        c.requestMethod = "POST"
        c.doOutput = true
        c.setRequestProperty("Content-Type", "text/xml; charset=\"utf-8\"")
        c.setRequestProperty("SOAPACTION", "\"$urn#$action\"")
        // A fresh connection each time: Android silently sends a request
        // again over a stale kept-alive one, and "Next" must not skip twice.
        c.setRequestProperty("Connection", "close")
        c.outputStream.use { it.write(body.toByteArray()) }
        if (c.responseCode == 200) c.inputStream.bufferedReader().use { it.readText() } else null
    } catch (e: Exception) {
        null
    }
}
