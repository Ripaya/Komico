package eu.kanade.tachiyomi.source

import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import okhttp3.Headers
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import rx.Observable
import java.io.IOException
import java.security.MessageDigest

interface Source {
    val id: Long
    val name: String
    val lang: String

    fun fetchMangaDetails(manga: SManga): Observable<SManga>
    fun fetchChapterList(manga: SManga): Observable<List<SChapter>>
    fun fetchPageList(chapter: SChapter): Observable<List<Page>>
}

interface CatalogueSource : Source {
    val supportsLatest: Boolean

    fun fetchPopularManga(page: Int): Observable<MangasPage>
    fun fetchSearchManga(page: Int, query: String, filters: FilterList): Observable<MangasPage>
    fun fetchLatestUpdates(page: Int): Observable<MangasPage>
    fun getFilterList(): FilterList = FilterList()
}

interface SourceFactory {
    fun createSources(): List<Source>
}

object KomicoNetworkRegistry {
    @Volatile
    var sharedClient: OkHttpClient = OkHttpClient.Builder().build()

    const val DEFAULT_USER_AGENT =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
}

class CloudflareChallengeException(
    val statusCode: Int,
    val targetUrl: String,
    message: String = "Cloudflare protection triggered (HTTP $statusCode)",
) : IOException(message)

abstract class HttpSource : CatalogueSource {
    abstract val baseUrl: String
    open val versionId: Int = 1

    override val id: Long by lazy {
        val key = "${name.lowercase()}/$lang/$versionId"
        val bytes = MessageDigest.getInstance("MD5").digest(key.toByteArray())
        (0..7).map { bytes[it].toLong() and 0xff shl 8 * (7 - it) }.reduce(Long::or) and Long.MAX_VALUE
    }

    open val client: OkHttpClient
        get() = KomicoNetworkRegistry.sharedClient

    open val headers: Headers by lazy { headersBuilder().build() }

    protected open fun headersBuilder(): Headers.Builder = Headers.Builder()
        .add("User-Agent", KomicoNetworkRegistry.DEFAULT_USER_AGENT)

    protected open fun popularMangaRequest(page: Int): Request =
        Request.Builder().url(baseUrl).headers(headers).build()

    protected open fun popularMangaParse(response: Response): MangasPage =
        MangasPage(emptyList(), false)

    protected open fun latestUpdatesRequest(page: Int): Request =
        Request.Builder().url(baseUrl).headers(headers).build()

    protected open fun latestUpdatesParse(response: Response): MangasPage =
        MangasPage(emptyList(), false)

    protected open fun searchMangaRequest(page: Int, query: String, filters: FilterList): Request =
        Request.Builder().url(baseUrl).headers(headers).build()

    protected open fun searchMangaParse(response: Response): MangasPage =
        MangasPage(emptyList(), false)

    protected open fun mangaDetailsRequest(manga: SManga): Request =
        Request.Builder().url(resolveUrl(manga.url)).headers(headers).build()

    protected open fun mangaDetailsParse(response: Response): SManga = SManga.create()

    protected open fun chapterListRequest(manga: SManga): Request =
        Request.Builder().url(resolveUrl(manga.url)).headers(headers).build()

    protected open fun chapterListParse(response: Response): List<SChapter> = emptyList()

    protected open fun pageListRequest(chapter: SChapter): Request =
        Request.Builder().url(resolveUrl(chapter.url)).headers(headers).build()

    protected open fun pageListParse(response: Response): List<Page> = emptyList()

    protected open fun imageUrlRequest(page: Page): Request =
        Request.Builder().url(resolveUrl(page.url)).headers(headers).build()

    protected open fun imageUrlParse(response: Response): String = ""

    override fun fetchPopularManga(page: Int): Observable<MangasPage> = Observable.fromCallable {
        executeChecked(popularMangaRequest(page)) { popularMangaParse(it) }
    }

    override fun fetchLatestUpdates(page: Int): Observable<MangasPage> = Observable.fromCallable {
        executeChecked(latestUpdatesRequest(page)) { latestUpdatesParse(it) }
    }

    override fun fetchSearchManga(page: Int, query: String, filters: FilterList): Observable<MangasPage> =
        Observable.fromCallable {
            executeChecked(searchMangaRequest(page, query, filters)) { searchMangaParse(it) }
        }

    override fun fetchMangaDetails(manga: SManga): Observable<SManga> = Observable.fromCallable {
        executeChecked(mangaDetailsRequest(manga)) { parsed ->
            mangaDetailsParse(parsed).apply {
                if (url.isBlank()) url = manga.url
                if (title.isBlank()) title = manga.title
                initialized = true
            }
        }
    }

    override fun fetchChapterList(manga: SManga): Observable<List<SChapter>> = Observable.fromCallable {
        executeChecked(chapterListRequest(manga)) { chapterListParse(it) }
    }

    override fun fetchPageList(chapter: SChapter): Observable<List<Page>> = Observable.fromCallable {
        executeChecked(pageListRequest(chapter)) { pageListParse(it) }
    }

    fun fetchImageUrl(page: Page): Observable<String> = Observable.fromCallable {
        if (!page.imageUrl.isNullOrBlank()) return@fromCallable page.imageUrl!!
        executeChecked(imageUrlRequest(page)) { imageUrlParse(it) }
    }

    protected fun resolveUrl(path: String): String {
        if (path.startsWith("http://") || path.startsWith("https://")) return path
        val normalizedBase = baseUrl.trimEnd('/')
        val normalizedPath = if (path.startsWith("/")) path else "/$path"
        return "$normalizedBase$normalizedPath"
    }

    private fun <T> executeChecked(request: Request, parser: (Response) -> T): T {
        client.newCall(request).execute().use { response ->
            if (response.code == 403 || response.code == 503) {
                val serverHeader = response.header("Server").orEmpty()
                val cfRay = response.header("CF-RAY")
                if (serverHeader.contains("cloudflare", ignoreCase = true) || !cfRay.isNullOrBlank() || response.code == 403 || response.code == 503) {
                    throw CloudflareChallengeException(response.code, request.url.toString())
                }
            }
            if (!response.isSuccessful) {
                throw IOException("HTTP ${response.code} for ${request.url}")
            }
            return parser(response)
        }
    }
}

abstract class ParsedHttpSource : HttpSource() {
    protected abstract fun popularMangaSelector(): String
    protected abstract fun popularMangaFromElement(element: Element): SManga
    protected open fun popularMangaNextPageSelector(): String? = null

    protected abstract fun latestUpdatesSelector(): String
    protected abstract fun latestUpdatesFromElement(element: Element): SManga
    protected open fun latestUpdatesNextPageSelector(): String? = null

    protected abstract fun searchMangaSelector(): String
    protected abstract fun searchMangaFromElement(element: Element): SManga
    protected open fun searchMangaNextPageSelector(): String? = null

    protected abstract fun mangaDetailsParse(document: Document): SManga
    protected abstract fun chapterListSelector(): String
    protected abstract fun chapterFromElement(element: Element): SChapter
    protected abstract fun pageListParse(document: Document): List<Page>
    protected abstract fun imageUrlParse(document: Document): String

    override fun popularMangaParse(response: Response): MangasPage {
        val doc = response.asJsoup()
        val mangas = doc.select(popularMangaSelector()).map { popularMangaFromElement(it) }
        val hasNext = popularMangaNextPageSelector()?.let { doc.select(it).isNotEmpty() } ?: false
        return MangasPage(mangas, hasNext)
    }

    override fun latestUpdatesParse(response: Response): MangasPage {
        val doc = response.asJsoup()
        val mangas = doc.select(latestUpdatesSelector()).map { latestUpdatesFromElement(it) }
        val hasNext = latestUpdatesNextPageSelector()?.let { doc.select(it).isNotEmpty() } ?: false
        return MangasPage(mangas, hasNext)
    }

    override fun searchMangaParse(response: Response): MangasPage {
        val doc = response.asJsoup()
        val mangas = doc.select(searchMangaSelector()).map { searchMangaFromElement(it) }
        val hasNext = searchMangaNextPageSelector()?.let { doc.select(it).isNotEmpty() } ?: false
        return MangasPage(mangas, hasNext)
    }

    override fun mangaDetailsParse(response: Response): SManga = mangaDetailsParse(response.asJsoup())

    override fun chapterListParse(response: Response): List<SChapter> =
        response.asJsoup().select(chapterListSelector()).map { chapterFromElement(it) }

    override fun pageListParse(response: Response): List<Page> = pageListParse(response.asJsoup())

    override fun imageUrlParse(response: Response): String = imageUrlParse(response.asJsoup())

    private fun Response.asJsoup(): Document {
        val html = body?.string().orEmpty()
        return Jsoup.parse(html, request.url.toString())
    }
}
