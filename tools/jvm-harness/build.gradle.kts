// Runs the REAL native DSP (android/.../AudioReactivePlugin.kt, unchanged) on
// the JVM: WAV in, the same feature JSONL the phone's golden file run writes.
//
// The plugin is compiled from the app's own source files (sourceSets below),
// against the full android.jar and flutter.jar as compile-only APIs, so the
// app code is not edited or narrowed in any way.
//
// At runtime a file run touches a handful of Android classes: Handler, Looper
// and AudioTimestamp (field initialisers), Log (end-of-file message), and
// Context / AudioManager / PowerManager (the periodic telemetry event, which
// does not reach the feature trace). Those are small runtime-only shims in
// src/shim/java, packed into android-shim.jar and put AHEAD of android.jar on
// the runtime classpath. Everything else Android (AudioRecord, AudioTrack,
// MethodChannel …) sits on paths a file run never executes; android.jar stays
// on the runtime classpath only so the JVM can resolve the types, and any stub
// it would actually execute throws "Stub!", which fails the run loudly instead
// of silently diverging.
import java.util.Properties

plugins {
    kotlin("jvm") version "2.2.20"
    application
}

val appDir = rootDir.resolve("../../android")
val localProps = Properties().apply {
    appDir.resolve("local.properties").takeIf { it.isFile }?.inputStream()?.use { load(it) }
}
val sdkDir = System.getenv("ANDROID_HOME") ?: localProps.getProperty("sdk.dir")
    ?: error("Android SDK not found: set ANDROID_HOME or android/local.properties sdk.dir")
val flutterDir = System.getenv("FLUTTER_ROOT") ?: localProps.getProperty("flutter.sdk")
    ?: error("Flutter SDK not found: set FLUTTER_ROOT or android/local.properties flutter.sdk")
val androidJar = file("$sdkDir/platforms/android-36/android.jar")
val flutterJar = file("$flutterDir/bin/cache/artifacts/engine/android-arm/flutter.jar")

val pluginSrc = appDir.resolve("app/src/main/kotlin")
val traceOffSrc = appDir.resolve("app/src/audioTraceOff/kotlin")

sourceSets {
    main {
        kotlin {
            srcDir(pluginSrc)
            srcDir(traceOffSrc)
            // Only the DSP files. The other plugins (BLE, Wi-Fi Aware, …) are
            // not part of the audio path and would need their own APIs.
            include(
                "com/crowd/lightshow/AudioReactivePlugin.kt",
                "com/crowd/lightshow/HarmonicBranch.kt",
                "com/crowd/lightshow/WavFileSource.kt",
                "com/crowd/lightshow/OctaveDemotion.kt",
                "com/crowd/lightshow/AudioTrace.kt",
                // The real service needs androidx.core; a compile-only stand-in
                // lives in src/main/kotlin (never run by a file capture).
                "com/crowd/lightshow/AudioCaptureServiceStub.kt",
                "com/crowd/lightshow/Harness.kt",
            )
        }
    }
}

val shim: SourceSet = sourceSets.create("shim")

val shimJar by tasks.registering(Jar::class) {
    archiveBaseName.set("android-shim")
    from(shim.output)
}

dependencies {
    compileOnly(files(androidJar, flutterJar))
    "shimCompileOnly"(files(androidJar))
    // Order matters: the shims must win over android.jar's "Stub!" classes.
    runtimeOnly(files(shimJar))
    runtimeOnly(files(flutterJar, androidJar))
}

// Built with JDK 21 (Android Studio's JBR), bytecode for Java 11, so the
// launcher also runs on the JDK 11 that is first on PATH on this machine.
kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11) }
}

java {
    sourceCompatibility = JavaVersion.VERSION_11
    targetCompatibility = JavaVersion.VERSION_11
}

application {
    mainClass.set("com.crowd.lightshow.HarnessKt")
    applicationName = "jvm-harness"
}
