allprojects {
    repositories {
        google()
        mavenCentral()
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
