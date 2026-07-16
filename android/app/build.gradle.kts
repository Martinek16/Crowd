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
