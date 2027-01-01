package com.flutify.music.flutify_app

import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.view.accessibility.AccessibilityNodeInfo
import java.io.File
import java.util.Locale

/*
 * What Flutter's embedding uses of Android 7, for Android 6. Only the package
 * that also installs there calls this: its build puts these in place of the
 * originals (see FlutterForAndroid6 in build.gradle.kts).
 */

/** Each has the name of the original, and its object as the first argument. */
object Android6Compat {
    private val newer = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N

    @JvmStatic
    fun getLocales(config: Configuration): LocaleListCompat {
        if (newer) {
            val list = config.locales
            return LocaleListCompat(List(list.size()) { list[it] })
        }
        @Suppress("DEPRECATION")
        return LocaleListCompat(listOf(config.locale))
    }

    @JvmStatic
    fun getDataDir(context: Context): File =
        if (newer) context.dataDir else File(context.applicationInfo.dataDir)

    @JvmStatic
    fun setImportantForAccessibility(node: AccessibilityNodeInfo, important: Boolean) {
        if (newer) node.isImportantForAccessibility = important
    }

    @JvmStatic
    fun isImportantForAccessibility(node: AccessibilityNodeInfo): Boolean =
        !newer || node.isImportantForAccessibility

    @JvmStatic
    fun setDrawingOrder(node: AccessibilityNodeInfo, order: Int) {
        if (newer) node.drawingOrder = order
    }

    @JvmStatic
    fun getDrawingOrder(node: AccessibilityNodeInfo): Int = if (newer) node.drawingOrder else 0

    @JvmStatic
    fun getOrDefault(map: HashMap<Any?, Any?>, key: Any?, default: Any?): Any? =
        if (map.containsKey(key)) map[key] else default
}

/** The system's languages in order of preference, like LocaleList. */
class LocaleListCompat(private val locales: List<Locale>) {
    fun size(): Int = locales.size

    operator fun get(index: Int): Locale = locales[index]
}

/** java.util.function.Predicate */
fun interface PredicateCompat {
    fun test(value: Any?): Boolean
}
