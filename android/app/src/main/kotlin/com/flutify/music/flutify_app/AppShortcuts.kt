package com.flutify.music.flutify_app

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.util.Log

/**
 * Shortcuts shown on a long press of the app icon (Android 7.1+). Dart sends
 * the whole list; each one opens the app with its link, which then goes the
 * same way as a tapped `spotify:` link ([SpotifyLinkPlugin]).
 */
object AppShortcuts {
    /** Launchers show no more than this. */
    private const val MAX_SHOWN = 5

    fun update(context: Context, args: Map<*, *>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        // The system throws for a locked user, for example
        try {
            val entries = (entries(args["commands"]) + entries(args["recents"]))
                .distinctBy { it.first }
                .take(minOf(MAX_SHOWN, manager.maxShortcutCountPerActivity))
            manager.dynamicShortcuts = entries.mapIndexed { rank, (uri, label) ->
                ShortcutInfo.Builder(context, uri)
                    .setShortLabel(label)
                    .setIcon(Icon.createWithResource(context, icon(uri)))
                    .setRank(rank)
                    .setIntent(Intent(Intent.ACTION_VIEW, Uri.parse(uri), context, MainActivity::class.java))
                    .build()
            }
        } catch (e: RuntimeException) {
            Log.w("AppShortcuts", "update failed", e)
        }
    }

    private fun entries(raw: Any?): List<Pair<String, String>> = (raw as? List<*>).orEmpty().mapNotNull { item ->
        val map = item as? Map<*, *>
        val uri = map?.get("uri") as? String
        val label = (map?.get("label") as? String)?.trim()
        if (uri.isNullOrEmpty() || label.isNullOrEmpty()) null else uri to label
    }

    private fun icon(uri: String): Int = when (uri) {
        "flutify:resume" -> R.drawable.ic_shortcut_resume
        "flutify:search" -> R.drawable.ic_shortcut_search
        "flutify:likedSongs" -> R.drawable.ic_shortcut_liked
        else -> R.drawable.ic_shortcut_music
    }
}
