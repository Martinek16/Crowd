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
        isCoreLibraryDesugaringEnabled = true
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

    val hasCompleteKeystore = keystorePropertiesFile.exists() &&
        listOf("keyAlias", "keyPassword", "storeFile", "storePassword").all { k ->
            !keystoreProperties.getProperty(k).isNullOrBlank()
        }

    signingConfigs {
        if (hasCompleteKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    // The field-trace AUDIO recorder exists in debug and profile builds only;
    // release compiles a stub that cannot record (AudioTrace.kt, both copies).
    sourceSets {
        getByName("debug").java.srcDir("src/audioTrace/kotlin")
        maybeCreate("profile").java.srcDir("src/audioTrace/kotlin")
        getByName("release").java.srcDir("src/audioTraceOff/kotlin")
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: run {
                // Fallback to debug signing for local development (key.properties absent).
                // Play Store AAB bundles refuse this in gradle.taskGraph.whenReady below.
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

// §15.31-b — GIT_SHA injection, DEBUG ONLY.
//
// A debug build has no --dart-define, so AppInfo.gitSha is 'nosha' and
// SessionEventLogger.start() refuses the session outright. That is correct for
// a binary that reaches the field and wrong for `flutter run`, which is how the
// app is started most of the time. Gradle already runs for debug, and it reads
// `dart-defines` late enough that a define added here still reaches the Dart
// compiler: FlutterPlugin.kt reads the property at :597, inside the
// `appProject.afterEvaluate` opened at :470, and hands it to the task at :695,
// which becomes `--DartDefines=` on the `flutter assemble` invocation
// (BaseFlutterTaskHelper.kt:128). This block runs during EVALUATION, before any
// afterEvaluate, so it is in time.
//
// Deliberately narrow:
//   * if GIT_SHA is already present, it is left alone — a value passed on the
//     command line always wins over one gradle derived;
//   * RELEASE is untouched. The guard below still crashes a release build that
//     lacks it, because the point of that guard is to refuse a hand-typed
//     build, and a gradle that silently filled it in would make the guard
//     decorative.
//
// No .git (source archive) writes 'nogit' rather than failing the build: a
// debug build must not become impossible because the tree was exported.
run {
    val requested: String = gradle.startParameter.taskNames.joinToString(" ")
    val isDebugOnly: Boolean =
        requested.contains("Debug", ignoreCase = true) &&
            !requested.contains("Release", ignoreCase = true)

    val rawDefines: String = (project.findProperty("dart-defines") as String?) ?: ""
    val alreadyHasGitSha: Boolean = rawDefines.split(",")
        .filter { it.isNotBlank() }
        .mapNotNull { entry: String ->
            try {
                String(Base64.getDecoder().decode(entry), Charsets.UTF_8)
            } catch (e: Exception) {
                null
            }
        }
        .any { decoded: String -> decoded.substringBefore('=') == "GIT_SHA" }

    if (isDebugOnly && !alreadyHasGitSha) {
        // The gradle root project is android/, so its parent is the repo root.
        val repoRoot = rootProject.projectDir.parentFile
        val hasGit = File(repoRoot, ".git").exists()

        // providers.exec, never ProcessBuilder: a process launched directly at
        // configuration time is exactly what the configuration cache forbids.
        val shortSha: String? =
            if (!hasGit) {
                null
            } else {
                val r = providers.exec {
                    workingDir = repoRoot
                    commandLine("git", "rev-parse", "--short", "HEAD")
                    isIgnoreExitValue = true
                }
                if (r.result.get().exitValue == 0) {
                    r.standardOutput.asText.get().trim().ifEmpty { null }
                } else {
                    null
                }
            }

        // The dirty marker is not optional: a bare SHA taken from a tree with
        // uncommitted changes names something that is not in the binary.
        val dirty: Boolean =
            if (!hasGit || shortSha == null) {
                false
            } else {
                providers.exec {
                    workingDir = repoRoot
                    commandLine("git", "diff", "--quiet")
                    isIgnoreExitValue = true
                }.result.get().exitValue != 0
            }

        val value: String =
            if (shortSha == null) "nogit" else shortSha + if (dirty) "-dirty" else ""
        val entry: String = Base64.getEncoder()
            .encodeToString("GIT_SHA=$value".toByteArray(Charsets.UTF_8))
        val merged: String = if (rawDefines.isBlank()) entry else "$rawDefines,$entry"

        // Which of the two applies is not a guess: a property Flutter passed
        // with -P is a real project property and must be set with setProperty;
        // if it was never passed, the property does not exist and setProperty
        // throws, so it goes in extraProperties — which findProperty also
        // consults, and which the real property would shadow if it existed.
        if (project.hasProperty("dart-defines")) {
            project.setProperty("dart-defines", merged)
            println("[git-sha] debug build: injected GIT_SHA=$value via setProperty")
        } else {
            project.extensions.extraProperties["dart-defines"] = merged
            println("[git-sha] debug build: injected GIT_SHA=$value via extraProperties")
        }
    }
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
    // Decide by what the build was ASKED for (`flutter build appbundle` requests
    // bundleRelease, `flutter build apk` assembleRelease), not by the task graph:
    // assembleRelease also runs bundleReleaseResources and the plugins'
    // bundleLib*Release tasks, which made every release APK look like a Play
    // Store bundle and fail here since issue-84.
    val buildingBundleRelease = gradle.startParameter.taskNames.any { n ->
        val name = n.substringAfterLast(':')
        name.startsWith("bundle") && name.contains("Release")
    }
    val buildingRelease = allTasks.any { t ->
        (t.name.startsWith("assemble") || t.name.startsWith("bundle")) &&
            t.name.contains("Release")
    }
    if (!buildingRelease) return@whenReady

    val requireReleaseSigning = buildingBundleRelease ||
        (project.findProperty("REQUIRE_RELEASE_SIGNING")?.toString()
            ?.equals("true", ignoreCase = true) == true) ||
        (System.getenv("REQUIRE_RELEASE_SIGNING")
            ?.equals("true", ignoreCase = true) == true)

    if (requireReleaseSigning) {
        val kpFile = rootProject.file("key.properties")
        if (!kpFile.exists()) {
            throw GradleException(
                "Release AAB / signed release build requires android/key.properties. " +
                    "Refusing to build Play Store bundle with debug signing keys."
            )
        }
        val kp = Properties().apply { kpFile.inputStream().use { load(it) } }
        val requiredSigningKeys = listOf("keyAlias", "keyPassword", "storeFile", "storePassword")
        val missingSigningKeys = requiredSigningKeys.filter { k ->
            kp.getProperty(k).isNullOrBlank()
        }
        if (missingSigningKeys.isNotEmpty()) {
            throw GradleException(
                "android/key.properties is missing required keys: $missingSigningKeys"
            )
        }
        val storePath = kp.getProperty("storeFile").orEmpty()
        if (!file(storePath).exists()) {
            throw GradleException(
                "Release keystore file referenced by android/key.properties does not exist: $storePath"
            )
        }
    }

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

    // Profile was missing, and the failure reads as a build failure when it is
    // not one: gradle assembles app-profile.apk perfectly, nothing copies it to
    // the path the flutter tool looks in, and the tool reports "Gradle build
    // failed to produce an .apk file". `flutter run --profile` — the only way
    // to get DevTools timeline and gfxinfo numbers off a real device — could
    // therefore never start.
    tasks.named("assembleProfile").configure {
        doLast {
            val apkFile = file("build/outputs/apk/profile/app-profile.apk")
            val flutterApkDir = file("../../build/app/outputs/flutter-apk")
            val flutterApkFile = file("$flutterApkDir/app-profile.apk")

            if (apkFile.exists()) {
                flutterApkDir.mkdirs()
                apkFile.copyTo(flutterApkFile, overwrite = true)
                println("Copied APK to Flutter location: ${flutterApkFile.absolutePath}")
            }
        }
    }
}

// Plain JVM unit tests for the platform-layer logic that does not need a device
// (src/test/kotlin). The torch camera picker is the first: a silent wrong-camera
// choice is exactly the class of bug that never shows up in a Dart test.
// Run: ./gradlew :app:testDebugUnitTest
dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    testImplementation("junit:junit:4.13.2")
}
