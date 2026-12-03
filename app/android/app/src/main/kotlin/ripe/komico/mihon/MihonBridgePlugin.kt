package ripe.komico.mihon

import android.app.Activity
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import eu.kanade.tachiyomi.source.CloudflareChallengeException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Flutter MethodChannel handler for `ripe.komico/mihon_bridge`.
 * Exposes Mihon APK discovery, PathClassLoader invocation, shared cookie sync,
 * and Android PackageInstaller APK handoff.
 */
class MihonBridgePlugin(
    private val context: Context,
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "ripe.komico/mihon_bridge"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val cookieJar = SharedCookieJar()
    private val loader = ExtensionLoader(context, cookieJar)
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listInstalledExtensions" -> {
                scope.launch {
                    try {
                        val extensions = withContext(Dispatchers.IO) {
                            loader.listInstalledExtensions().map { ext ->
                                mapOf(
                                    "pkgName" to ext.pkgName,
                                    "name" to ext.name,
                                    "lang" to ext.lang,
                                    "versionCode" to ext.versionCode,
                                    "versionName" to ext.versionName,
                                    "className" to ext.className,
                                    "isNsfw" to ext.isNsfw,
                                )
                            }
                        }
                        result.success(MihonSerializer.toJson(extensions))
                    } catch (e: Throwable) {
                        result.error("LIST_EXTENSIONS_ERROR", e.message ?: "Failed to list extensions", null)
                    }
                }
            }

            "callSource" -> {
                val pkgName = call.argument<String>("pkgName")
                val className = call.argument<String>("className")
                val method = call.argument<String>("method")
                val argsJson = call.argument<String>("argsJson") ?: "{}"

                if (pkgName.isNullOrBlank() || className.isNullOrBlank() || method.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "pkgName, className, and method are required", null)
                    return
                }

                scope.launch {
                    try {
                        val responseJson = loader.callSource(pkgName, className, method, argsJson)
                        result.success(responseJson)
                    } catch (cf: CloudflareChallengeException) {
                        result.error(
                            "CLOUDFLARE_CHALLENGE",
                            cf.message ?: "Cloudflare challenge required",
                            mapOf(
                                "statusCode" to cf.statusCode,
                                "targetUrl" to cf.targetUrl,
                            ),
                        )
                    } catch (e: Throwable) {
                        result.error("CALL_SOURCE_ERROR", e.message ?: e.javaClass.simpleName, null)
                    }
                }
            }

            "syncCookies" -> {
                val url = call.argument<String>("url")
                @Suppress("UNCHECKED_CAST")
                val cookies = call.argument<List<Map<String, Any?>>>("cookies") ?: emptyList()

                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "url is required for syncCookies", null)
                    return
                }

                try {
                    val syncedCount = cookieJar.syncCookies(url, cookies)
                    result.success(mapOf("synced" to syncedCount))
                } catch (e: Throwable) {
                    result.error("COOKIE_SYNC_ERROR", e.message ?: "Failed to sync cookies", null)
                }
            }

            "clearCookies" -> {
                cookieJar.clearAll()
                result.success(true)
            }

            "installExtensionApk" -> {
                val apkPath = call.argument<String>("apkPath")
                if (apkPath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "apkPath is required", null)
                    return
                }
                try {
                    val apkFile = File(apkPath).canonicalFile
                    val cacheRoot = context.cacheDir.canonicalFile
                    if (!apkFile.exists() || !apkFile.path.startsWith(cacheRoot.path + File.separator)) {
                        result.error("INVALID_PATH", "APK must reside inside application cache directory", null)
                        return
                    }
                    val contentUri = FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.fileprovider",
                        apkFile,
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(contentUri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.startActivity(intent)
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("INSTALL_APK_ERROR", e.message ?: "Failed to start PackageInstaller", null)
                }
            }

            "getBridgeDiagnostics" -> {
                scope.launch {
                    try {
                        val diagnostics = withContext(Dispatchers.IO) {
                            mapOf(
                                "channel" to CHANNEL_NAME,
                                "loadedSources" to loader.getLoadedSourceCount(),
                                "cookieEntries" to cookieJar.snapshotCount(),
                                "installedExtensions" to loader.listInstalledExtensions().size,
                            )
                        }
                        result.success(MihonSerializer.toJson(diagnostics))
                    } catch (e: Throwable) {
                        result.error("DIAGNOSTICS_ERROR", e.message ?: "Failed to read diagnostics", null)
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        loader.clearCache()
        scope.cancel()
    }
}
