// Adapted from hyperos-neon-pick-tuner (rear/RearDisplays.kt), MIT License,
// Copyright (c) 2026 AndreySkyFoxSidorov. See THIRD_PARTY_NOTICES.md.
// https://github.com/AndreySkyFoxSidorov/hyperos-neon-pick-tuner

package com.flutify.music.flutify_app.superscreen

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.util.DisplayMetrics
import android.view.Display

/** A display besides the main one. */
internal class OtherDisplay(
    val key: String,
    val display: Display,
    val name: String,
    val rear: Boolean,
) {
    val size: DisplayMetrics by lazy {
        DisplayMetrics().also {
            @Suppress("DEPRECATION")
            display.getRealMetrics(it)
        }
    }
}

/** Finds external displays and the rear display of a phone. */
internal object RearDisplays {
    /** There is at most one, and its display id may change: a fixed key. */
    const val REAR_KEY = "rear"

    fun manager(context: Context): DisplayManager =
        context.applicationContext.getSystemService(DisplayManager::class.java)

    /**
     * 1. Standard Android route: a display in DISPLAY_CATEGORY_PRESENTATION
     *    (HDMI, USB-C, cast).
     * 2. Xiaomi: any other public display is the rear panel. HyperOS does not
     *    list it as a presentation display, although it has the flag. It is
     *    also returned while it sleeps, since starting on it wakes it.
     */
    fun find(context: Context): List<OtherDisplay> {
        val manager = manager(context)
        val presentation = manager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)
            .map { it.displayId }
            .toSet()
        val found = mutableListOf<OtherDisplay>()
        for (display in manager.displays) {
            val external = display.displayId in presentation
            val rear = isRear(
                Build.MANUFACTURER,
                isDefault = display.displayId == Display.DEFAULT_DISPLAY,
                flags = display.flags,
                presentation = external,
            )
            if (display.displayId == Display.DEFAULT_DISPLAY || (!external && !rear)) continue
            if (rear && found.any { it.rear }) continue
            val name = display.name.orEmpty()
            var key = if (rear) REAR_KEY else "external:$name"
            if (found.any { it.key == key }) key += "#${display.displayId}"
            found += OtherDisplay(key, display, name, rear)
        }
        return found
    }

    fun isRear(
        manufacturer: String,
        isDefault: Boolean,
        flags: Int,
        presentation: Boolean,
    ): Boolean = manufacturer.equals("Xiaomi", ignoreCase = true) &&
        !isDefault &&
        !presentation &&
        flags and Display.FLAG_PRIVATE == 0
}
