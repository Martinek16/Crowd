import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.crowd.lightshow"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.crowd.lightshow"
        minSdk = flutter.minSdkVersion // PostHog Android SDK requires minSdk >= 23
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Load keystore properties from file (not committed to VCS)
    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                // Fallback to debug signing for local development (key.properties absent).
                // Replace with release keystore before publishing to Play Store.
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    jvmToolchain(17)
}

flutter {
    source = "../.."
}

// §15.31 — an empty credential is silence, not an error.
//
// `String.fromEnvironment('SUPABASE_URL')` returns "" when the build was run
// without --dart-define-from-file. SupabaseService.init() then returns early,
// nothing throws, nothing warns, and the APK reads no remote config and
// uploads no telemetry for the rest of its life. 1.6.0+42 shipped that way:
// the whitening pulse ran on its Dart default and a whole field session was
// lost before anyone noticed.
//
// A release build is the only build that reaches a phone in the field, so it
// is the one that must refuse to exist without credentials. Only KEY NAMES are
// read and printed here — never a value.
gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any { t ->
        (t.name.startsWith("assemble") || t.name.startsWith("bundle")) &&
            t.name.contains("Release")
    }
    if (!buildingRelease) return@whenReady

    val raw: String = (project.findProperty("dart-defines") as String?) ?: ""
    val declared: List<String> = raw.split(",")
        .filter { it.isNotBlank() }
        .mapNotNull { entry: String ->
            try {
                String(Base64.getDecoder().decode(entry), Charsets.UTF_8)
            } catch (e: Exception) {
                null
            }
        }
        .map { decoded: String -> decoded.substringBefore('=') }

    // A DECLARED-BUT-EMPTY define passes a name check and reaches Dart as "",
    // which is a different silence from the one the name check catches. Only
    // key names are printed, never values — so this tests emptiness without
    // ever holding a value in a variable that could be logged.
    val empty: List<String> = raw.split(",")
        .filter { it.isNotBlank() }
        .mapNotNull { entry: String ->
            try {
                String(Base64.getDecoder().decode(entry), Charsets.UTF_8)
            } catch (e: Exception) {
                null
            }
        }
        .filter { decoded: String -> decoded.substringAfter('=', "").isBlank() }
        .map { decoded: String -> decoded.substringBefore('=') }

    // GIT_SHA joined the list on 2026-09-13: app_version + app_build identify a
    // RELEASE, not a BINARY, and two different binaries shipped as 1.6.1+43.
    val required = listOf("SUPABASE_URL", "SUPABASE_KEY", "GIT_SHA")
    val missing = required.filter { it !in declared } + required.filter { it in empty }
    if (missing.isNotEmpty()) {
        throw GradleException(
            "Release build is missing dart-defines: $missing\n" +
                "  (a name present with an empty value counts as missing)\n" +
                "  use scripts/build_apk.sh — it cannot omit GIT_SHA\n" +
                "  flutter build apk --release \\\n" +
                "    --dart-define-from-file=dart_defines/prod.json \\\n" +
                "    --dart-define=GIT_SHA=$(git rev-parse --short HEAD)\n" +
                "See docs/lighting/osnovni-efekt.md §15.31."
        )
    }
}

// Copy APK to Flutter's expected location after build
afterEvaluate {
    tasks.named("assembleDebug").configure {
        doLast {
            val apkFile = file("build/outputs/apk/debug/app-debug.apk")
            val flutterApkDir = file("../../build/app/outputs/flutter-apk")
            val flutterApkFile = file("$flutterApkDir/app-debug.apk")
            
            if (apkFile.exists()) {
                flutterApkDir.mkdirs()
                apkFile.copyTo(flutterApkFile, overwrite = true)
                println("Copied APK to Flutter location: ${flutterApkFile.absolutePath}")
            }
        }
    }
    
    tasks.named("assembleRelease").configure {
        doLast {
            val apkFile = file("build/outputs/apk/release/app-release.apk")
            val flutterApkDir = file("../../build/app/outputs/flutter-apk")
            val flutterApkFile = file("$flutterApkDir/app-release.apk")
            
            if (apkFile.exists()) {
                flutterApkDir.mkdirs()
                apkFile.copyTo(flutterApkFile, overwrite = true)
                println("Copied APK to Flutter location: ${flutterApkFile.absolutePath}")
            }
        }
    }
}
