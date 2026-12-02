package eu.kanade.tachiyomi.source.model

/**
 * Bundled Mihon / Tachiyomi extension-lib compatibility models.
 * Allows third-party Mihon extension APKs loaded via PathClassLoader to resolve
 * standard eu.kanade.tachiyomi.source.model symbols inside Komico.
 */
interface SManga {
    var url: String
    var title: String
    var artist: String?
    var author: String?
    var description: String?
    var genre: String?
    var status: Int
    var thumbnail_url: String?
    var initialized: Boolean

    companion object {
        const val UNKNOWN = 0
        const val ONGOING = 1
        const val COMPLETED = 2
        const val LICENSED = 3
        const val PUBLISHING_FINISHED = 4
        const val CANCELLED = 5
        const val ON_HIATUS = 6

        fun create(): SManga = SMangaImpl()
    }
}

class SMangaImpl : SManga {
    override var url: String = ""
    override var title: String = ""
    override var artist: String? = null
    override var author: String? = null
    override var description: String? = null
    override var genre: String? = null
    override var status: Int = SManga.UNKNOWN
    override var thumbnail_url: String? = null
    override var initialized: Boolean = false
}

interface SChapter {
    var url: String
    var name: String
    var date_upload: Long
    var chapter_number: Float
    var scanlator: String?

    companion object {
        fun create(): SChapter = SChapterImpl()
    }
}

class SChapterImpl : SChapter {
    override var url: String = ""
    override var name: String = ""
    override var date_upload: Long = 0L
    override var chapter_number: Float = -1f
    override var scanlator: String? = null
}

data class MangasPage(
    val mangas: List<SManga>,
    val hasNextPage: Boolean,
)

open class Page(
    val index: Int,
    val url: String = "",
    var imageUrl: String? = null,
)

open class Filter<T>(val name: String, var state: T)
class FilterList(val list: List<Filter<*>> = emptyList()) : List<Filter<*>> by list {
    constructor(vararg filters: Filter<*>) : this(filters.toList())
}
