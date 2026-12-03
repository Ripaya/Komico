package ripe.komico.mihon

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import com.google.gson.Gson
import com.google.gson.reflect.TypeToken
import dalvik.system.PathClassLoader
import eu.kanade.tachiyomi.source.CatalogueSource
import eu.kanade.tachiyomi.source.CloudflareChallengeException
import eu.kanade.tachiyomi.source.HttpSource
import eu.kanade.tachiyomi.source.KomicoNetworkRegistry
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.SourceFactory
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Headers
import okhttp3.OkHttpClient
import rx.Observable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

data class InstalledExtensionInfo(
    val pkgName: String,
    val name: String,
    val lang: String,
    val versionCode: Long,
    val versionName: String,
    val className: String,
    val isNsfw: Boolean,
    val baseUrl: String?,
)

/**
 * Discovers installed Mihon / Tachiyomi extension APKs via PackageManager and executes
 * their Source/CatalogueSource implementations via PathClassLoader on Dispatchers.IO.
 */
class ExtensionLoader(
    private val context: Context,
    val cookieJar: SharedCookieJar,
) {
    companion object {
        const val EXTENSION_FEATURE = "tachiyomi.extension"
        const val METADATA_SOURCE_CLASS = "tachiyomi.extension.class"
        const val METADATA_NSFW = "tachiyomi.extension.nsfw"
    }

    private val gson = Gson()
    private val classLoaderCache = ConcurrentHashMap<String, PathClassLoader>()
    private val sourceInstanceCache = ConcurrentHashMap<String, Any>()

    val sharedOkHttpClient: OkHttpClient = OkHttpClient.Builder()
        .cookieJar(cookieJar)
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()
        .also { KomicoNetworkRegistry.sharedClient = it }

    fun listInstalledExtensions(): List<InstalledExtensionInfo> {
        val pm = context.packageManager
        val flags = PackageManager.GET_CONFIGURATIONS or PackageManager.GET_META_DATA
        val packages: List<PackageInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(flags.toLong()))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledPackages(flags)
        }

        val discovered = mutableListOf<InstalledExtensionInfo>()
        for (pkgInfo in packages) {
            val reqFeatures = pkgInfo.reqFeatures ?: continue
            val isExtension = reqFeatures.any { it.name == EXTENSION_FEATURE }
            if (!isExtension) continue

            val appInfo = pkgInfo.applicationInfo ?: continue
            val metaData = appInfo.metaData ?: continue
            val rawClasses = metaData.getString(METADATA_SOURCE_CLASS)?.trim() ?: continue
            val isNsfw = metaData.getInt(METADATA_NSFW, 0) == 1
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            val label = pm.getApplicationLabel(appInfo).toString()
                .removePrefix("Tachiyomi: ")
                .removePrefix("Mihon: ")
                .trim()
            val lang = extractLangFromPackage(pkgInfo.packageName)

            val classList = rawClasses.split(";").map { it.trim() }.filter { it.isNotEmpty() }
            for (rawClass in classList) {
                val fqcn = if (rawClass.startsWith(".")) "${pkgInfo.packageName}$rawClass" else rawClass
                discovered.add(
                    InstalledExtensionInfo(
                        pkgName = pkgInfo.packageName,
                        name = label,
                        lang = lang,
                        versionCode = versionCode,
                        versionName = pkgInfo.versionName ?: "1.0.0",
                        className = fqcn,
                        isNsfw = isNsfw,
                        baseUrl = null,
                    ),
                )
            }
        }
        return discovered.sortedBy { it.name.lowercase() }
    }

    suspend fun callSource(
        pkgName: String,
        className: String,
        method: String,
        argsJson: String,
    ): String = withContext(Dispatchers.IO) {
        val argsMap: Map<String, Any?> = try {
            val type = object : TypeToken<Map<String, Any?>>() {}.type
            gson.fromJson(argsJson, type) ?: emptyMap()
        } catch (_: Throwable) {
            emptyMap()
        }

        val source = loadOrGetSource(pkgName, className, argsMap["sourceIndex"] as? Number)

        try {
            when (method) {
                "getPopular" -> {
                    val page = (argsMap["page"] as? Number)?.toInt() ?: 1
                    val res = invokeObservable(source, "fetchPopularManga", arrayOf(Int::class.javaPrimitiveType!!), arrayOf(page))
                    MihonSerializer.serializeMangasPage(res)
                }
                "getLatest" -> {
                    val page = (argsMap["page"] as? Number)?.toInt() ?: 1
                    val res = invokeObservable(source, "fetchLatestUpdates", arrayOf(Int::class.javaPrimitiveType!!), arrayOf(page))
                    MihonSerializer.serializeMangasPage(res)
                }
                "search" -> {
                    val query = argsMap["query"]?.toString() ?: ""
                    val page = (argsMap["page"] as? Number)?.toInt() ?: 1
                    val filters = FilterList()
                    val res = invokeObservable(
                        source,
                        "fetchSearchManga",
                        arrayOf(Int::class.javaPrimitiveType!!, String::class.java, FilterList::class.java),
                        arrayOf(page, query, filters),
                    )
                    MihonSerializer.serializeMangasPage(res)
                }
                "getDetails" -> {
                    val manga = SManga.create().apply {
                        url = argsMap["seriesUrl"]?.toString() ?: ""
                        title = argsMap["title"]?.toString() ?: ""
                    }
                    val res = invokeObservable(source, "fetchMangaDetails", arrayOf(SManga::class.java), arrayOf(manga))
                    MihonSerializer.serializeManga(res)
                }
                "getChapters" -> {
                    val manga = SManga.create().apply {
                        url = argsMap["seriesUrl"]?.toString() ?: ""
                        title = argsMap["title"]?.toString() ?: ""
                    }
                    val res = invokeObservable(source, "fetchChapterList", arrayOf(SManga::class.java), arrayOf(manga))
                    MihonSerializer.serializeChapters(res)
                }
                "getPages" -> {
                    val chapter = SChapter.create().apply {
                        url = argsMap["chapterUrl"]?.toString() ?: ""
                        name = argsMap["chapterName"]?.toString() ?: ""
                    }
                    val res = invokeObservable(source, "fetchPageList", arrayOf(SChapter::class.java), arrayOf(chapter))
                    val resolvedImageUrls = resolveMissingImageUrls(source, res)
                    val headers = extractHeaders(source)
                    MihonSerializer.serializePages(res, headers, resolvedImageUrls)
                }
                "getBaseUrl" -> {
                    val baseUrl = when (source) {
                        is HttpSource -> source.baseUrl
                        else -> try {
                            source.javaClass.getMethod("getBaseUrl").invoke(source)?.toString() ?: ""
                        } catch (_: Throwable) {
                            ""
                        }
                    }
                    MihonSerializer.toJson(mapOf("baseUrl" to baseUrl))
                }
                else -> throw IllegalArgumentException("Unsupported Mihon bridge method: $method")
            }
        } catch (cf: CloudflareChallengeException) {
            throw cf
        } catch (t: Throwable) {
            val root = unwrapException(t)
            if (root is CloudflareChallengeException) throw root
            val msg = root.message.orEmpty()
            if (msg.contains("403") || msg.contains("503") || msg.contains("cloudflare", ignoreCase = true)) {
                val baseUrl = extractBaseUrl(source) ?: argsMap["seriesUrl"]?.toString() ?: ""
                throw CloudflareChallengeException(
                    statusCode = if (msg.contains("503")) 503 else 403,
                    targetUrl = baseUrl,
                    message = msg,
                )
            }
            throw root
        }
    }

    fun getLoadedSourceCount(): Int = sourceInstanceCache.size

    fun clearCache() {
        sourceInstanceCache.clear()
        classLoaderCache.clear()
    }

    private fun loadOrGetSource(pkgName: String, className: String, sourceIndex: Number?): Any {
        val cacheKey = "$pkgName::$className::${sourceIndex?.toInt() ?: 0}"
        sourceInstanceCache[cacheKey]?.let { return it }

        val pm = context.packageManager
        val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getApplicationInfo(pkgName, PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getApplicationInfo(pkgName, 0)
        }

        val loader = classLoaderCache.getOrPut(pkgName) {
            PathClassLoader(appInfo.sourceDir, appInfo.nativeLibraryDir, context.classLoader)
        }

        val clazz = Class.forName(className, false, loader)
        val instance = clazz.getDeclaredConstructor().newInstance()
            ?: throw IllegalStateException("Failed to instantiate $className from $pkgName")

        val resolved: Any = when (instance) {
            is SourceFactory -> {
                val sources = instance.createSources()
                val idx = (sourceIndex?.toInt() ?: 0).coerceIn(0, (sources.size - 1).coerceAtLeast(0))
                sources.getOrNull(idx) ?: throw IllegalStateException("SourceFactory returned empty list")
            }
            is CatalogueSource, is Source -> instance
            else -> {
                // Support third-party APKs compiled against external SourceFactory classloader.
                val factoryMethod = instance.javaClass.methods.firstOrNull { it.name == "createSources" && it.parameterCount == 0 }
                if (factoryMethod != null) {
                    val created = (factoryMethod.invoke(instance) as? List<*>)?.filterNotNull().orEmpty()
                    val idx = (sourceIndex?.toInt() ?: 0).coerceIn(0, (created.size - 1).coerceAtLeast(0))
                    created.getOrNull(idx) ?: instance
                } else {
                    instance
                }
            }
        }

        sourceInstanceCache[cacheKey] = resolved
        return resolved
    }

    private fun invokeObservable(
        target: Any,
        methodName: String,
        paramTypes: Array<Class<*>>,
        args: Array<Any>,
    ): Any? {
        val method = try {
            target.javaClass.getMethod(methodName, *paramTypes)
        } catch (_: NoSuchMethodException) {
            target.javaClass.methods.firstOrNull { it.name == methodName && it.parameterCount == args.size }
                ?: throw NoSuchMethodException("Method $methodName not found on ${target.javaClass.name}")
        }
        val raw = method.invoke(target, *args)
        if (raw is Observable<*>) {
            return raw.toBlocking().firstOrDefault(null)
        }
        // Reflective RxJava Observable support if APK bundled a different rx classloader.
        val toBlocking = raw?.javaClass?.methods?.firstOrNull { it.name == "toBlocking" && it.parameterCount == 0 }
        if (toBlocking != null) {
            val blocking = toBlocking.invoke(raw)
            val firstMethod = blocking?.javaClass?.methods?.firstOrNull { it.name == "first" && it.parameterCount == 0 }
            if (firstMethod != null) {
                return firstMethod.invoke(blocking)
            }
        }
        return raw
    }

    private fun resolveMissingImageUrls(source: Any, pagesResult: Any?): Map<Int, String> {
        val list = (pagesResult as? Iterable<*>)?.filterNotNull() ?: return emptyMap()
        val resolved = LinkedHashMap<Int, String>()
        list.forEachIndexed { idx, item ->
            val currentImg: String?
            val pageUrl: String
            if (item is Page) {
                currentImg = item.imageUrl
                pageUrl = item.url
            } else {
                currentImg = readReflectiveString(item, "imageUrl")
                pageUrl = readReflectiveString(item, "url").orEmpty()
            }
            if (currentImg.isNullOrBlank() && pageUrl.isNotBlank()) {
                val fetched = runCatching {
                    invokeObservable(source, "fetchImageUrl", arrayOf(item.javaClass), arrayOf(item))?.toString()
                }.getOrNull()
                if (!fetched.isNullOrBlank()) {
                    if (item is Page) {
                        item.imageUrl = fetched
                    }
                    resolved[idx] = fetched
                }
            }
        }
        return resolved
    }

    private fun extractHeaders(source: Any): Map<String, String> {
        val raw = when (source) {
            is HttpSource -> source.headers
            else -> runCatching { source.javaClass.getMethod("getHeaders").invoke(source) }.getOrNull()
        } ?: return emptyMap()
        if (raw is Headers) {
            val out = LinkedHashMap<String, String>()
            for (i in 0 until raw.size) {
                out[raw.name(i)] = raw.value(i)
            }
            return out
        }
        if (raw is Map<*, *>) {
            val out = LinkedHashMap<String, String>()
            for ((k, v) in raw) {
                if (k != null && v != null) out[k.toString()] = v.toString()
            }
            return out
        }
        return emptyMap()
    }

    private fun readReflectiveString(target: Any, propName: String): String? {
        val getter = "get" + propName.replaceFirstChar { it.uppercaseChar() }
        return runCatching { target.javaClass.getMethod(getter).invoke(target)?.toString() }
            .recoverCatching {
                val field = target.javaClass.getDeclaredField(propName)
                field.isAccessible = true
                field.get(target)?.toString()
            }
            .getOrNull()
    }

    private fun extractBaseUrl(source: Any): String? = when (source) {
        is HttpSource -> source.baseUrl
        else -> try {
            source.javaClass.getMethod("getBaseUrl").invoke(source)?.toString()
        } catch (_: Throwable) {
            null
        }
    }

    private fun unwrapException(t: Throwable): Throwable {
        var current = t
        while (current.cause != null && current.cause !== current) {
            if (current is CloudflareChallengeException) return current
            current = current.cause!!
        }
        return current
    }

    private fun extractLangFromPackage(pkgName: String): String {
        val parts = pkgName.split(".")
        val extIdx = parts.indexOf("extension")
        return if (extIdx >= 0 && extIdx + 1 < parts.size) parts[extIdx + 1] else "all"
    }
}
