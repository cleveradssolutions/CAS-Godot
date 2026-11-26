
plugins {
    id("com.android.library") version "8.13.2"
    id("org.jetbrains.kotlin.android") version "2.2.21"
}

val casSdkVersion = "4.8.3"
val godotVersion = "4.7.2.stable"

android {
    namespace = "com.cleveradssolutions.plugin.godot"
    compileSdk = 36

    defaultConfig {
        minSdk = 24

        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    setProperty("archivesBaseName", "CASGodot")
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    compileOnly("org.godotengine:godot:$godotVersion")
    compileOnly("com.cleveradssolutions:cas-sdk:$casSdkVersion")
}

val installDebugAar by tasks.registering(Copy::class) {
    dependsOn("assembleDebug")
    from(layout.buildDirectory.dir("outputs/aar")) {
        include("CASGodot-debug.aar")
    }
    into(rootProject.file("../../addons/cas_ai/bin/android/debug"))
}

val installReleaseAar by tasks.registering(Copy::class) {
    dependsOn("assembleRelease")
    from(layout.buildDirectory.dir("outputs/aar")) {
        include("CASGodot-release.aar")
    }
    into(rootProject.file("../../addons/cas_ai/bin/android/release"))
}

tasks.register("installDemoPlugin") {
    dependsOn(installDebugAar, installReleaseAar)
}
