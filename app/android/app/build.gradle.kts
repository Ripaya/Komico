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
            // Ignore malformed base64 dart-define entries.
        }
    }
    return null
}

val releaseChannel: String = (
    project.findProperty("KOMICO_CHANNEL")?.toString()
        ?: System.getenv("KOMICO_CHANNEL")
        ?: resolveDartDefine("KOMICO_CHANNEL")
        ?: "alpha"
).lowercase().let { if (it in setOf("alpha", "beta", "stable")) it else "alpha" }

val isAlphaChannel = releaseChannel == "alpha"
val isBetaChannel = releaseChannel == "beta"

// Optional gitignored local signing.properties at repository root.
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
    System.getenv("KOMICO_RELEASE_KEYSTORE_PATH")
        ?: project.findProperty("KOMICO_RELEASE_KEYSTORE_PATH")?.toString(),
)
val releaseStorePassword = System.getenv("KOMICO_RELEASE_KEYSTORE_PASSWORD")
    ?: project.findProperty("KOMICO_RELEASE_KEYSTORE_PASSWORD")?.toString()
val releaseKeyAlias = System.getenv("KOMICO_RELEASE_KEY_ALIAS")
    ?: project.findProperty("KOMICO_RELEASE_KEY_ALIAS")?.toString()
val releaseKeyPassword = System.getenv("KOMICO_RELEASE_KEY_PASSWORD")
    ?: project.findProperty("KOMICO_RELEASE_KEY_PASSWORD")?.toString()
val hasReleaseSigning = releaseKeystoreFile != null &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank()

val alphaKeystoreFile = resolveKeystoreFile(
    System.getenv("KOMICO_ALPHA_KEYSTORE_PATH")
        ?: project.findProperty("KOMICO_ALPHA_KEYSTORE_PATH")?.toString()
        ?: localSigningProps.getProperty("storeFile"),
)
val alphaStorePassword = System.getenv("KOMICO_ALPHA_KEYSTORE_PASSWORD")
    ?: project.findProperty("KOMICO_ALPHA_KEYSTORE_PASSWORD")?.toString()
    ?: localSigningProps.getProperty("storePassword")
val alphaKeyAlias = System.getenv("KOMICO_ALPHA_KEY_ALIAS")
    ?: project.findProperty("KOMICO_ALPHA_KEY_ALIAS")?.toString()
    ?: localSigningProps.getProperty("keyAlias")
val alphaKeyPassword = System.getenv("KOMICO_ALPHA_KEY_PASSWORD")
    ?: project.findProperty("KOMICO_ALPHA_KEY_PASSWORD")?.toString()
    ?: localSigningProps.getProperty("keyPassword")
val hasAlphaSigning = alphaKeystoreFile != null &&
    !alphaStorePassword.isNullOrBlank() &&
    !alphaKeyAlias.isNullOrBlank() &&
    !alphaKeyPassword.isNullOrBlank()

val resolvedVersionCode: Int = (
    project.findProperty("KOMICO_VERSION_CODE")?.toString()?.toIntOrNull()
        ?: System.getenv("KOMICO_VERSION_CODE")?.toIntOrNull()
        ?: flutter.versionCode
)

val resolvedVersionName: String = (
    project.findProperty("KOMICO_VERSION_NAME")?.toString()?.takeIf { it.isNotBlank() }
        ?: System.getenv("KOMICO_VERSION_NAME")?.takeIf { it.isNotBlank() }
        ?: flutter.versionName
)

android {
    namespace = "ripe.komico"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ripe.komico"
        minSdk = 24
        targetSdk = 36
        versionCode = resolvedVersionCode
        versionName = resolvedVersionName
        multiDexEnabled = true

        manifestPlaceholders["appAuthRedirectScheme"] = "ripe.komico"

        if (isAlphaChannel) {
            // Android applicationId segments disallow '-', so '.a_dev' isolates Alpha
            // side-by-side from Beta and Stable installations.
            applicationIdSuffix = ".a_dev"
            resValue("string", "app_name", "Komico Alpha")
        } else if (isBetaChannel) {
            resValue("string", "app_name", "Komico Beta")
        } else {
            resValue("string", "app_name", "Komico")
        }
    }

    buildFeatures {
        resValues = true
        buildConfig = true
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

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            // Beta and Stable share the Release signing keystore for seamless upgrades;
            // Alpha always uses its dedicated Alpha signing keystore.
            signingConfig = when {
                isAlphaChannel && hasAlphaSigning -> signingConfigs.getByName("alpha")
                !isAlphaChannel && hasReleaseSigning -> signingConfigs.getByName("release")
                else -> signingConfigs.getByName("debug")
            }
            if (isAlphaChannel && !resolvedVersionName.contains("alpha")) {
                versionNameSuffix = "-alpha"
            } else if (isBetaChannel && !resolvedVersionName.contains("beta")) {
                versionNameSuffix = "-beta"
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    packaging {
        resources {
            excludes += "META-INF/versions/9/OSGI-INF/MANIFEST.MF"
            excludes += "META-INF/DEPENDENCIES"
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Kotlin Coroutines + OkHttp3 + Jsoup + RxJava1 for Mihon Extension Bridge
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jsoup:jsoup:1.18.3")
    implementation("io.reactivex:rxjava:1.3.8")
    implementation("com.google.code.gson:gson:2.11.0")

    // Android Credential Manager for Passkeys
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
}

flutter {
    source = "../.."
}
