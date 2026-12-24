package com.flutify.music.flutify_app.superscreen

import android.view.Display
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RearDisplaysTest {
    private fun rear(
        manufacturer: String = "Xiaomi",
        isDefault: Boolean = false,
        flags: Int = Display.FLAG_PRESENTATION,
        presentation: Boolean = false,
    ) = RearDisplays.isRear(manufacturer, isDefault, flags, presentation)

    @Test
    fun aPublicDisplayOutsideThePresentationCategoryIsTheRearPanel() {
        assertTrue(rear())
        assertTrue(rear(manufacturer = "xiaomi"))
    }

    @Test
    fun otherDisplaysAreNot() {
        assertFalse("main display", rear(isDefault = true))
        assertFalse("HDMI or cast", rear(presentation = true))
        assertFalse("another app's display", rear(flags = Display.FLAG_PRIVATE))
        assertFalse("another maker", rear(manufacturer = "Google"))
    }
}
