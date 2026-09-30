// Standalone build: NOT included from android/settings.gradle.kts, so the app's
// Android build is untouched. Run with the app's Gradle wrapper:
//   android/gradlew -p tools/jvm-harness installDist
rootProject.name = "jvm-harness"

pluginManagement {
    repositories {
        gradlePluginPortal()
        mavenCentral()
    }
}

dependencyResolutionManagement {
    repositories {
        mavenCentral()
    }
}
