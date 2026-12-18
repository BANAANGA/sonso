package net.sonso.sonso

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.view.View
import android.widget.RemoteViews

/**
 * Home screen widget: what the room Sonso follows is playing, with previous,
 * play/pause and next. Tapping the rest opens Sonso.
 */
class NowPlayingWidget : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
        val s = NowPlaying.load(ctx)
        render(ctx, manager, ids, s, NowPlaying.art)
        // Placed, or the half-hourly update: read the speaker for fresh news.
        if (s != null) {
            val pending = goAsync()
            NowPlaying.command(ctx, NowPlaying.ACTION_REFRESH) { pending.finish() }
        }
    }

    companion object {
        fun updateAll(ctx: Context, s: NowPlayingState?, art: Bitmap?) {
            val manager = AppWidgetManager.getInstance(ctx) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(ctx, NowPlayingWidget::class.java))
            if (ids.isNotEmpty()) render(ctx, manager, ids, s, art)
        }

        private fun render(
            ctx: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            s: NowPlayingState?,
            art: Bitmap?,
        ) {
            val v = RemoteViews(ctx.packageName, R.layout.widget_now_playing)
            val track = s != null && s.hasTrack
            v.setTextViewText(
                R.id.title,
                when {
                    s == null -> "Sonso"
                    track -> s.title.ifEmpty { s.artist }
                    else -> "Nothing playing"
                },
            )
            v.setTextViewText(
                R.id.subtitle,
                when {
                    s == null -> "Open Sonso to pick a room"
                    track && s.title.isNotEmpty() && s.artist.isNotEmpty() -> "${s.artist} · ${s.room}"
                    else -> s.room
                },
            )
            if (art != null) {
                v.setImageViewBitmap(R.id.art, art)
            } else {
                v.setImageViewResource(R.id.art, R.drawable.ic_music_note)
            }
            v.setImageViewResource(
                R.id.play,
                if (s?.playing == true) R.drawable.ic_pause else R.drawable.ic_play,
            )
            v.setContentDescription(R.id.play, if (s?.playing == true) "Pause" else "Play")
            val skip = if (s?.canSkip == true) View.VISIBLE else View.GONE
            v.setViewVisibility(R.id.previous, skip)
            v.setViewVisibility(R.id.next, skip)
            v.setViewVisibility(R.id.play, if (s == null) View.GONE else View.VISIBLE)

            v.setOnClickPendingIntent(R.id.root, MediaControls.openApp(ctx))
            v.setOnClickPendingIntent(R.id.play, MediaControls.broadcast(ctx, NowPlaying.ACTION_PLAY_PAUSE))
            v.setOnClickPendingIntent(R.id.next, MediaControls.broadcast(ctx, NowPlaying.ACTION_NEXT))
            v.setOnClickPendingIntent(R.id.previous, MediaControls.broadcast(ctx, NowPlaying.ACTION_PREVIOUS))
            manager.updateAppWidget(ids, v)
        }
    }
}
