pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        val localProps = file("local.properties")
        if (localProps.exists()) {
            localProps.inputStream().use { properties.load(it) }
        }
        val sdk = properties.getProperty("flutter.sdk") ?: System.getenv("FLUTTER_ROOT")
        require(sdk != null) { "flutter.sdk not set in local.properties or FLUTTER_ROOT" }
        sdk
    }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.21" apply false
}

include(":app")

apply(from = "gradle/legacy-plugins-compat.gradle")
