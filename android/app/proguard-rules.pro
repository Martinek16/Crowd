# Flutter specific
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Crowd app plugins
-keep class com.crowd.lightshow.** { *; }
-keep class com.crowd.lightshow.AudioReactivePlugin { *; }
-keep class com.crowd.lightshow.AudioCaptureService { *; }
-keep class com.crowd.lightshow.WifiAwarePlugin { *; }
-keep class com.crowd.lightshow.BlePlugin { *; }
-keep class com.crowd.lightshow.DeviceStatePlugin { *; }
-keep class com.crowd.lightshow.BeatClickPlayer { *; }

# Readable line numbers in release stack traces & native crash reporting
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Sentry Android / NDK keep rules
-keep class io.sentry.** { *; }
-dontwarn io.sentry.**

# ONNX Runtime (beat model): its native code builds these classes by name, so the
# shrinker sees no use and strips their constructors. The first result would fail.
-keep class ai.onnxruntime.** { *; }

# WiFi Aware
-keep class android.net.wifi.aware.** { *; }

# Suppress missing Play Core classes (not used — deferred components disabled)
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.SplitInstallException
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManager
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManagerFactory
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest$Builder
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest
-dontwarn com.google.android.play.core.splitinstall.SplitInstallSessionState
-dontwarn com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
-dontwarn com.google.android.play.core.tasks.OnFailureListener
-dontwarn com.google.android.play.core.tasks.OnSuccessListener
-dontwarn com.google.android.play.core.tasks.Task
