package net.sonso.sonso

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.MediaMetadata
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build

/**
 * The media notification and the lock screen controls for the room Sonso
 * follows. Its buttons talk to the speaker directly (see [NowPlaying]), so
 * they work with the app closed. The phone's volume buttons change the
 * room's volume through the session while it shows.
 */
object MediaControls {
    private const val CHANNEL = "playback"
    private const val NOTE = 1

    private var session: MediaSession? = null
    private var volume: VolumeProvider? = null

    fun update(ctx: Context, s: NowPlayingState?, art: Bitmap?) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (s == null || !s.notify || !s.hasTrack) {
            nm.cancel(NOTE)
            session?.isActive = false
            return
        }
        val session = session(ctx)
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, s.title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, s.artist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, s.room)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, s.durationMs)
                .apply { if (art != null) putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, art) }
                .build(),
        )
        var actions = PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE
        if (s.canSkip) {
            actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT or
                PlaybackState.ACTION_SKIP_TO_PREVIOUS
        }
        if (s.durationMs > 0) actions = actions or PlaybackState.ACTION_SEEK_TO
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(
                    if (s.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    if (s.positionMs >= 0) s.positionMs else PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                    if (s.playing) 1f else 0f,
                    s.at,
                )
                .build(),
        )
        val v = volume
        if (!s.keys) {
            if (v != null) {
                session.setPlaybackToLocal(
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build(),
                )
                volume = null
            }
        } else if (v == null) {
            val provider = object : VolumeProvider(VOLUME_CONTROL_ABSOLUTE, 100, s.volume) {
                override fun onSetVolumeTo(to: Int) {
                    currentVolume = to.coerceIn(0, 100)
                    NowPlaying.setVolume(ctx, currentVolume)
                }

                override fun onAdjustVolume(direction: Int) {
                    if (direction == 0) return
                    currentVolume = (currentVolume + direction * 3).coerceIn(0, 100)
                    NowPlaying.setVolume(ctx, currentVolume)
                }
            }
            volume = provider
            session.setPlaybackToRemote(provider)
        } else if (v.currentVolume != s.volume) {
            v.currentVolume = s.volume
        }
        session.isActive = true

        createChannel(nm)
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(ctx, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx).setPriority(Notification.PRIORITY_LOW)
        }
        val compact = mutableListOf<Int>()
        if (s.canSkip) {
            b.addAction(action(ctx, R.drawable.ic_skip_previous, "Previous", NowPlaying.ACTION_PREVIOUS))
            compact += 0
        }
        b.addAction(
            action(
                ctx,
                if (s.playing) R.drawable.ic_pause else R.drawable.ic_play,
                if (s.playing) "Pause" else "Play",
                NowPlaying.ACTION_PLAY_PAUSE,
            ),
        )
        compact += compact.size
        if (s.canSkip) {
            b.addAction(action(ctx, R.drawable.ic_skip_next, "Next", NowPlaying.ACTION_NEXT))
            compact += compact.size
        }
        b.setSmallIcon(R.drawable.ic_stat_sonso)
            .setContentTitle(s.title)
            .setContentText(s.artist)
            .setSubText(s.room)
            .setLargeIcon(art)
            .setContentIntent(openApp(ctx))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .setOngoing(false)
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(*compact.toIntArray()),
            )
        try {
            nm.notify(NOTE, b.build())
        } catch (e: SecurityException) {
            // Notifications are switched off for Sonso.
        }
    }

    private fun session(ctx: Context): MediaSession {
        session?.let { return it }
        val app = ctx.applicationContext
        return MediaSession(app, "Sonso").also {
            it.setCallback(object : MediaSession.Callback() {
                override fun onPlay() = toggle(true)
                override fun onPause() = toggle(false)
                override fun onSkipToNext() = NowPlaying.command(app, NowPlaying.ACTION_NEXT)
                override fun onSkipToPrevious() = NowPlaying.command(app, NowPlaying.ACTION_PREVIOUS)
                override fun onSeekTo(pos: Long) = NowPlaying.seek(app, pos)

                private fun toggle(play: Boolean) {
                    if (NowPlaying.load(app)?.playing != play) {
                        NowPlaying.command(app, NowPlaying.ACTION_PLAY_PAUSE)
                    }
                }
            })
            it.setSessionActivity(openApp(app))
            session = it
        }
    }

    private fun createChannel(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (nm.getNotificationChannel(CHANNEL) != null) return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "Playback", NotificationManager.IMPORTANCE_LOW).apply {
                description = "What your speakers play, with play, pause and skip"
                setShowBadge(false)
            },
        )
    }

    private fun action(ctx: Context, icon: Int, title: String, what: String) =
        Notification.Action.Builder(Icon.createWithResource(ctx, icon), title, broadcast(ctx, what))
            .build()

    fun broadcast(ctx: Context, what: String): PendingIntent = PendingIntent.getBroadcast(
        ctx,
        what.hashCode(),
        Intent(ctx, ControlReceiver::class.java).setAction(what),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun openApp(ctx: Context): PendingIntent = PendingIntent.getActivity(
        ctx,
        0,
        Intent(ctx, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

/** Buttons of the notification and the widget. */
class ControlReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val action = intent.action ?: return
        val pending = goAsync()
        NowPlaying.command(ctx, action) { pending.finish() }
    }
}
