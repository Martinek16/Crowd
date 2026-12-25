allprojects {
    repositories {
        google()
        mavenCentral()
    }
    // posthog_flutter 5.17.0 takes any posthog-android up to 4.0.0 and does not
    // compile with 4.0.0, so a clean machine could not build the app.
    configurations.all {
        resolutionStrategy.force("com.posthog:posthog-android:3.77.1")
    }
}

subprojects {
    afterEvaluate {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                val lv = languageVersion.orNull
                if (lv != null && lv < org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_8) {
                    languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_8)
                }
                val av = apiVersion.orNull
                if (av != null && av < org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_8) {
                    apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_8)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
