import com.android.build.api.instrumentation.AsmClassVisitorFactory
import com.android.build.api.instrumentation.ClassContext
import com.android.build.api.instrumentation.ClassData
import com.android.build.api.instrumentation.FramesComputationMode
import com.android.build.api.instrumentation.InstrumentationParameters
import com.android.build.api.instrumentation.InstrumentationScope
import org.objectweb.asm.ClassVisitor
import org.objectweb.asm.Label
import org.objectweb.asm.MethodVisitor
import org.objectweb.asm.Opcodes
import org.objectweb.asm.commons.ClassRemapper
import org.objectweb.asm.commons.SimpleRemapper
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.plugin.compose")
}

val signingProperties = Properties().apply {
    val config = rootProject.file("key.properties")
    if (config.exists()) config.inputStream().use { load(it) }
}
fun signingValue(env: String, property: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() } ?: signingProperties.getProperty(property)
val releaseStore = signingValue("ANDROID_KEYSTORE_PATH", "storeFile")
val releaseStorePassword = signingValue("ANDROID_KEYSTORE_PASSWORD", "storePassword")
val releaseAlias = signingValue("ANDROID_KEY_ALIAS", "keyAlias")
val releaseKeyPassword = signingValue("ANDROID_KEY_PASSWORD", "keyPassword")
val releaseSigningReady = listOf(releaseStore, releaseStorePassword, releaseAlias, releaseKeyPassword)
    .all { !it.isNullOrBlank() }

// Never silently ship a debug-signed or unsigned release when CI secrets are missing.
gradle.taskGraph.whenReady {
    if (allTasks.any { it.project == project && it.name.contains("Release", ignoreCase = true) }) {
        check(releaseSigningReady) { "Release signing is missing. See docs/build-and-signing.md." }
        check(rootProject.file(releaseStore!!).isFile) { "Release keystore does not exist." }
    }
}

// Flutter supports Android 7 (API 24) and later. Many TVs and TV boxes still
// run Android 6, all of them with 32-bit apps, and the 32-bit ARM engine is
// built for even older systems, so the build of that package alone passes
// flutifyMinSdk=23. The 64-bit engines really need Android 7: their packages
// must keep Flutter's own minimum.
val lowestSdk = providers.gradleProperty("flutifyMinSdk").orNull?.toInt()

/**
 * Lets Flutter's embedding run on Android 6: the few things it uses that came
 * with Android 7 go through Android6Compat and the classes beside it.
 */
abstract class FlutterForAndroid6 :
    AsmClassVisitorFactory<InstrumentationParameters.None> {
    override fun isInstrumentable(classData: ClassData) =
        classData.className.startsWith("io.flutter.")

    override fun createClassVisitor(
        classContext: ClassContext,
        nextClassVisitor: ClassVisitor,
    ): ClassVisitor {
        val app = "com/flutify/music/flutify_app"
        val compat = "$app/Android6Compat"
        val name = classContext.currentClassData.className
        val types = when {
            name.endsWith(".LocalizationPlugin") ->
                mapOf("android/os/LocaleList" to "$app/LocaleListCompat")
            ".AccessibilityBridge" in name -> mapOf(
                "java/util/function/Predicate" to "$app/PredicateCompat",
            )
            else -> emptyMap()
        }
        val remapped = ClassRemapper(nextClassVisitor, SimpleRemapper(types))
        // There were no mouse pointers to choose from
        val needsNewer = name.endsWith(".MouseCursorPlugin\$1")
        return object : ClassVisitor(Opcodes.ASM9, remapped) {
            override fun visitMethod(
                access: Int,
                name: String?,
                descriptor: String?,
                signature: String?,
                exceptions: Array<out String>?,
            ): MethodVisitor = object : MethodVisitor(
                Opcodes.ASM9,
                super.visitMethod(
                    access,
                    name,
                    descriptor,
                    signature,
                    exceptions,
                ),
            ) {
                override fun visitCode() {
                    super.visitCode()
                    if (!needsNewer || name != "activateSystemCursor") return
                    val go = Label()
                    visitFieldInsn(
                        Opcodes.GETSTATIC,
                        "android/os/Build\$VERSION",
                        "SDK_INT",
                        "I",
                    )
                    visitIntInsn(Opcodes.BIPUSH, 24)
                    visitJumpInsn(Opcodes.IF_ICMPGE, go)
                    visitInsn(Opcodes.RETURN)
                    visitLabel(go)
                    visitFrame(Opcodes.F_SAME, 0, null, 0, null)
                }

                override fun visitMethodInsn(
                    opcode: Int,
                    owner: String,
                    name: String,
                    descriptor: String,
                    isInterface: Boolean,
                ) {
                    if ("$owner.$name" !in newer) {
                        super.visitMethodInsn(
                            opcode,
                            owner,
                            name,
                            descriptor,
                            isInterface,
                        )
                        return
                    }
                    super.visitMethodInsn(
                        Opcodes.INVOKESTATIC,
                        compat,
                        name,
                        descriptor.replaceFirst("(", "(L$owner;"),
                        false,
                    )
                }
            }
        }
    }

    private companion object {
        const val NODE = "android/view/accessibility/AccessibilityNodeInfo"
        val newer = setOf(
            "android/content/res/Configuration.getLocales",
            "android/content/Context.getDataDir",
            "$NODE.setImportantForAccessibility",
            "$NODE.isImportantForAccessibility",
            "$NODE.setDrawingOrder",
            "$NODE.getDrawingOrder",
            "java/util/HashMap.getOrDefault",
        )
    }
}

if (lowestSdk != null && lowestSdk < 24) {
    androidComponents.onVariants { variant ->
        variant.instrumentation.transformClassesWith(
            FlutterForAndroid6::class.java,
            InstrumentationScope.ALL,
        ) {}
        variant.instrumentation.setAsmFramesComputationMode(
            FramesComputationMode.COPY_FRAMES,
        )
    }
}

android {
    namespace = "com.flutify.music.flutify_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.flutify.music.flutify_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = lowestSdk ?: flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (releaseSigningReady) {
                storeFile = rootProject.file(releaseStore!!)
                storePassword = releaseStorePassword
                keyAlias = releaseAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")

    // Native Android DRM playback: Media3 ExoPlayer + the device's Widevine
    // (audio only). WebView EME is unusable on some devices (createMediaKeys
    // never settles, confirmed on real hardware), so DRM tracks use the native
    // player on Android; the HLS/manifest/license reverse proxy still reuses
    // the Dart-side local loopback server.
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.11.1")
    implementation("androidx.media3:media3-datasource:1.11.1")
    // Connect "local audio device": opens the system output switcher (phone
    // speaker / Bluetooth / wired headphones), which handles each Android
    // version for us
    implementation("androidx.mediarouter:mediarouter:1.7.0")
    // Home-screen widgets: Glance (core ships GlanceTheme, automatic Material
    // You dynamic color on 31+) + Palette for cover dominant colors
    implementation("androidx.glance:glance-appwidget:1.1.1")
    implementation("androidx.palette:palette:1.0.0")
}
