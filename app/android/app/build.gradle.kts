import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

fun resolveDartDefine(key: String): String? {
    val rawDefines = project.findProperty("dart-defines")?.toString() ?: return null
    for (encoded in rawDefines.split(",")) {
        if (encoded.isBlank()) continue
        try {
            val decoded = String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
            val idx = decoded.indexOf('=')
            if (idx > 0 && decoded.substring(0, idx) == key) {
                return decoded.substring(idx + 1)
            }
        } catch (_: IllegalArgumentException) {
            // Ignore malformed base64 entries.
        }
    }
    return null
}

val releaseChannel: String = (
    project.findProperty("KOMARA_CHANNEL")?.toString()
        ?: System.getenv("KOMARA_CHANNEL")
        ?: resolveDartDefine("KOMARA_CHANNEL")
        ?: "alpha"
).lowercase().let { if (it in setOf("alpha", "beta", "stable")) it else "alpha" }

val isAlphaChannel = releaseChannel == "alpha"
val isBetaChannel = releaseChannel == "beta"

// Optional local signing.properties at repo root (ignored by git).
val localSigningProps = Properties().apply {
    val propsFile = rootProject.file("../../signing.properties")
    if (propsFile.exists()) {
        propsFile.inputStream().use { load(it) }
    }
}

fun resolveKeystoreFile(path: String?): File? {
    if (path.isNullOrBlank()) return null
    val candidates = listOf(
        file(path),
        rootProject.file(path),
        rootProject.file("../$path"),
        rootProject.file("../../$path"),
    )
    return candidates.firstOrNull { it.exists() }
}

val releaseKeystoreFile = resolveKeystoreFile(
    System.getenv("KOMARA_RELEASE_KEYSTORE_PATH")
        ?: project.findProperty("KOMARA_RELEASE_KEYSTORE_PATH")?.toString(),
)
val releaseStorePassword = System.getenv("KOMARA_RELEASE_KEYSTORE_PASSWORD")
    ?: project.findProperty("KOMARA_RELEASE_KEYSTORE_PASSWORD")?.toString()
val releaseKeyAlias = System.getenv("KOMARA_RELEASE_KEY_ALIAS")
    ?: project.findProperty("KOMARA_RELEASE_KEY_ALIAS")?.toString()
val releaseKeyPassword = System.getenv("KOMARA_RELEASE_KEY_PASSWORD")
    ?: project.findProperty("KOMARA_RELEASE_KEY_PASSWORD")?.toString()
val hasReleaseSigning = releaseKeystoreFile != null &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank()

val alphaKeystoreFile = resolveKeystoreFile(
    System.getenv("KOMARA_ALPHA_KEYSTORE_PATH")
        ?: project.findProperty("KOMARA_ALPHA_KEYSTORE_PATH")?.toString()
        ?: localSigningProps.getProperty("storeFile"),
)
val alphaStorePassword = System.getenv("KOMARA_ALPHA_KEYSTORE_PASSWORD")
    ?: project.findProperty("KOMARA_ALPHA_KEYSTORE_PASSWORD")?.toString()
    ?: localSigningProps.getProperty("storePassword")
val alphaKeyAlias = System.getenv("KOMARA_ALPHA_KEY_ALIAS")
    ?: project.findProperty("KOMARA_ALPHA_KEY_ALIAS")?.toString()
    ?: localSigningProps.getProperty("keyAlias")
val alphaKeyPassword = System.getenv("KOMARA_ALPHA_KEY_PASSWORD")
    ?: project.findProperty("KOMARA_ALPHA_KEY_PASSWORD")?.toString()
    ?: localSigningProps.getProperty("keyPassword")
val hasAlphaSigning = alphaKeystoreFile != null &&
    !alphaStorePassword.isNullOrBlank() &&
    !alphaKeyAlias.isNullOrBlank() &&
    !alphaKeyPassword.isNullOrBlank()

android {
    namespace = "ripe.komara"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ripe.komara"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    buildFeatures {
        resValues = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
        if (hasAlphaSigning) {
            create("alpha") {
                storeFile = alphaKeystoreFile
                storePassword = alphaStorePassword
                keyAlias = alphaKeyAlias
                keyPassword = alphaKeyPassword
            }
        }
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("github") {
            dimension = "distribution"
            if (isAlphaChannel) {
                // Note: Android applicationId segments do not allow '-', so '.a_dev' is used.
                applicationIdSuffix = ".a_dev"
                resValue("string", "app_name", "Komara Alpha")
            } else {
                resValue("string", "app_name", "Komara")
            }
        }
        create("playstore") {
            dimension = "distribution"
            if (isAlphaChannel) {
                applicationIdSuffix = ".clean.a_dev"
                resValue("string", "app_name", "Komara Alpha")
            } else {
                applicationIdSuffix = ".clean"
                resValue("string", "app_name", "Komara")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            // Beta and Stable share the same release signing key so users can upgrade
            // seamlessly between them; Alpha always uses its own separate signing key.
            signingConfig = when {
                isAlphaChannel && hasAlphaSigning -> signingConfigs.getByName("alpha")
                !isAlphaChannel && hasReleaseSigning -> signingConfigs.getByName("release")
                else -> signingConfigs.getByName("debug")
            }
            if (isAlphaChannel) {
                versionNameSuffix = "-alpha"
            } else if (isBetaChannel) {
                versionNameSuffix = "-beta"
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    packaging {
        resources {
            excludes += "META-INF/versions/9/OSGI-INF/MANIFEST.MF"
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
