package com.flutify.music.flutify_app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.annotation.RequiresApi

/**
 * Live lyrics (Android 16+): a live notification next to the playback one,
 * with the current line on the lock screen and the piece being sung in the
 * status bar chip.
 *
 * The playback notification itself can't be a live one: the system doesn't
 * accept the media style for that.
 */
object LiveLyricsNotification {
    private const val ID = 0x4C4C
    private const val CHANNEL = "com.flutify.music.live_lyrics"
    private const val REQUEST_NOTIFICATIONS = 0x4C4C

    /** `NotificationCompat.EXTRA_REQUEST_PROMOTED_ONGOING`. */
    private const val EXTRA_PROMOTED = "android.requestPromotedOngoing"

    /** Swiped away: stays away until the next track. */
    private var dismissedTrack: String? = null
    private var shownTrack: String? = null
    private var asked = false

    private val supported get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA

    /**
     * The first Android 16 has the API but not the feature: it doesn't know
     * the permission, so it is never granted there.
     */
    private fun hasFeature(context: Context) = supported &&
        context.checkSelfPermission("android.permission.POST_PROMOTED_NOTIFICATIONS") ==
        PackageManager.PERMISSION_GRANTED

    fun status(context: Context): String = when {
        !hasFeature(context) -> "unsupported"
        allowed(context) -> "ready"
        else -> "blocked"
    }

    @RequiresApi(Build.VERSION_CODES.BAKLAVA)
    private fun canPost(manager: NotificationManager) =
        manager.areNotificationsEnabled() && manager.canPostPromotedNotifications()

    private fun allowed(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        return supported && canPost(manager)
    }

    /**
     * Asks for the notification permission first; once that is settled, opens
     * the system page for live notifications.
     */
    fun allow(activity: MainActivity) {
        if (!supported) return
        val granted = activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (!granted && !asked) {
            asked = true
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
            return
        }
        val pages = buildList {
            if (granted) add(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS)
            add(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        }
        for (page in pages) {
            try {
                activity.startActivity(Intent(page).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
                return
            } catch (_: ActivityNotFoundException) {
                // Not every phone has the page for live notifications
            }
        }
    }

    fun update(context: Context, args: Map<*, *>?) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (!supported || args == null) {
            shownTrack = null
            manager.cancel(ID)
            return
        }
        val track = args["trackId"] as? String ?: return
        if (track == dismissedTrack || !canPost(manager)) return
        dismissedTrack = null
        shownTrack = track
        manager.createNotificationChannel(
            // Not a low importance: phones can hide those on the lock screen
            NotificationChannel(CHANNEL, args["channelName"] as? String ?: "Lyrics", NotificationManager.IMPORTANCE_DEFAULT)
                .apply {
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                },
        )
        manager.notify(ID, build(context, args))
    }

    @RequiresApi(Build.VERSION_CODES.BAKLAVA)
    private fun build(context: Context, args: Map<*, *>): Notification {
        fun text(key: String) = (args[key] as? String).orEmpty()
        val song = text("song")
        val translation = text("translation")
        val builder = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle(text("line"))
            .setContentText(translation.ifEmpty { song })
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setTimeoutAfter((args["timeoutMs"] as? Number)?.toLong() ?: 60_000L)
            .setContentIntent(open(context))
            .setDeleteIntent(
                PendingIntent.getBroadcast(
                    context,
                    0,
                    Intent(context, LiveLyricsDismissReceiver::class.java),
                    PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            .addExtras(Bundle().apply { putBoolean(EXTRA_PROMOTED, true) })
        if (translation.isNotEmpty()) {
            builder.setStyle(Notification.BigTextStyle().bigText("$translation\n$song"))
        }
        val chip = text("chip")
        if (chip.isNotEmpty()) builder.setShortCriticalText(chip)
        return builder.build()
    }

    private fun open(context: Context): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }

    fun onDismissed() {
        dismissedTrack = shownTrack
    }
}

class LiveLyricsDismissReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = LiveLyricsNotification.onDismissed()
}
