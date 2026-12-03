package ripe.komico.mihon

import android.webkit.CookieManager
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.util.concurrent.ConcurrentHashMap

/**
 * Thread-safe OkHttp3 CookieJar synchronized with Android WebView / flutter_inappwebview.
 * Cloudflare cf_clearance and session cookies written via syncCookies() are immediately
 * shared with all Mihon extensions executed through PathClassLoader.
 */
class SharedCookieJar : CookieJar {
    private val memoryStore = ConcurrentHashMap<String, MutableList<Cookie>>()

    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
        if (cookies.isEmpty()) return
        val hostKey = normalizeHost(url.host)
        val bucket = memoryStore.getOrPut(hostKey) { mutableListOf() }
        synchronized(bucket) {
            val now = System.currentTimeMillis()
            bucket.removeAll { it.expiresAt < now }
            for (cookie in cookies) {
                bucket.removeAll { it.name == cookie.name && it.domain == cookie.domain && it.path == cookie.path }
                if (cookie.expiresAt >= now) {
                    bucket.add(cookie)
                }
            }
        }
        try {
            val webViewCookies = CookieManager.getInstance()
            val urlString = url.toString()
            for (cookie in cookies) {
                webViewCookies.setCookie(urlString, cookie.toString())
            }
            webViewCookies.flush()
        } catch (_: Throwable) {
            // WebView CookieManager may not be initialized in headless unit tests.
        }
    }

    override fun loadForRequest(url: HttpUrl): List<Cookie> {
        val now = System.currentTimeMillis()
        val results = LinkedHashMap<String, Cookie>()

        // 1. Load from in-memory cookie store matching domain hierarchy.
        for ((_, cookies) in memoryStore) {
            synchronized(cookies) {
                cookies.removeAll { it.expiresAt < now }
                for (cookie in cookies) {
                    if (cookie.matches(url)) {
                        results["${cookie.name}@${cookie.domain}${cookie.path}"] = cookie
                    }
                }
            }
        }

        // 2. Merge live WebView CookieManager entries (picks up Cloudflare clearance).
        try {
            val rawHeader = CookieManager.getInstance().getCookie(url.toString())
            if (!rawHeader.isNullOrBlank()) {
                for (pair in rawHeader.split(";")) {
                    val trimmed = pair.trim()
                    val eqIdx = trimmed.indexOf('=')
                    if (eqIdx <= 0) continue
                    val name = trimmed.substring(0, eqIdx).trim()
                    val value = trimmed.substring(eqIdx + 1).trim()
                    val parsed = runCatching {
                        Cookie.Builder()
                            .name(name)
                            .value(value)
                            .domain(url.host)
                            .path("/")
                            .build()
                    }.getOrNull() ?: continue
                    results["${parsed.name}@${parsed.domain}${parsed.path}"] = parsed
                }
            }
        } catch (_: Throwable) {
            // Ignore when WebView is unavailable.
        }

        return results.values.toList()
    }

    /**
     * Synchronizes cookies extracted from flutter_inappwebview directly into both
     * OkHttp's memory store and Android's WebView CookieManager.
     */
    fun syncCookies(urlString: String, cookies: List<Map<String, Any?>>): Int {
        val httpUrl = urlString.toHttpUrlOrNull() ?: return 0
        val parsedList = mutableListOf<Cookie>()

        for (entry in cookies) {
            val name = entry["name"]?.toString()?.takeIf { it.isNotBlank() } ?: continue
            val value = entry["value"]?.toString() ?: ""
            val domainRaw = entry["domain"]?.toString()?.trimStart('.')?.takeIf { it.isNotBlank() } ?: httpUrl.host
            val path = entry["path"]?.toString()?.takeIf { it.isNotBlank() } ?: "/"
            val isSecure = entry["isSecure"] as? Boolean ?: httpUrl.isHttps
            val isHttpOnly = entry["isHttpOnly"] as? Boolean ?: false
            val expiresMs = (entry["expiresDate"] as? Number)?.toLong()

            val parsed = runCatching {
                val builder = Cookie.Builder()
                    .name(name)
                    .value(value)
                    .domain(domainRaw)
                    .path(path)
                if (isSecure) builder.secure()
                if (isHttpOnly) builder.httpOnly()
                if (expiresMs != null && expiresMs > 0L) {
                    builder.expiresAt(expiresMs)
                }
                builder.build()
            }.getOrNull() ?: continue
            parsedList.add(parsed)
        }

        saveFromResponse(httpUrl, parsedList)
        return parsedList.size
    }

    fun clearAll() {
        memoryStore.clear()
        try {
            val manager = CookieManager.getInstance()
            manager.removeAllCookies(null)
            manager.flush()
        } catch (_: Throwable) {
            // Ignore when WebView is unavailable.
        }
    }

    fun snapshotCount(): Int = memoryStore.values.sumOf { it.size }

    private fun normalizeHost(host: String): String = host.lowercase().trimStart('.')
}
