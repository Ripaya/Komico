package ripe.komico.mihon

import com.google.gson.Gson
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga

/**
 * Serializes Mihon extension return types (SManga, MangasPage, SChapter, Page)
 * into deterministic JSON structures for the Flutter MethodChannel bridge.
 * Supports both shim-typed instances and reflective access for third-party APK classes.
 */
object MihonSerializer {
    private val gson = Gson()

    fun serializeMangasPage(result: Any?): String {
        if (result == null) {
            return gson.toJson(mapOf("mangas" to emptyList<Any>(), "hasNextPage" to false))
        }
        if (result is MangasPage) {
            return gson.toJson(
                mapOf(
                    "mangas" to result.mangas.map { mangaToMap(it) },
                    "hasNextPage" to result.hasNextPage,
                ),
            )
        }
        val mangasRaw = readProperty(result, "mangas") as? Iterable<*> ?: emptyList<Any>()
        val hasNext = readProperty(result, "hasNextPage") as? Boolean ?: false
        return gson.toJson(
            mapOf(
                "mangas" to mangasRaw.filterNotNull().map { reflectiveMangaToMap(it) },
                "hasNextPage" to hasNext,
            ),
        )
    }

    fun serializeManga(result: Any?): String {
        if (result == null) return "{}"
        val map = if (result is SManga) mangaToMap(result) else reflectiveMangaToMap(result)
        return gson.toJson(map)
    }

    fun serializeChapters(result: Any?): String {
        val list = (result as? Iterable<*>) ?: return "[]"
        val mapped = list.filterNotNull().map { item ->
            if (item is SChapter) {
                mapOf(
                    "url" to item.url,
                    "name" to item.name,
                    "dateUpload" to item.date_upload,
                    "chapterNumber" to item.chapter_number,
                    "scanlator" to item.scanlator,
                )
            } else {
                mapOf(
                    "url" to (readProperty(item, "url")?.toString() ?: ""),
                    "name" to (readProperty(item, "name")?.toString() ?: ""),
                    "dateUpload" to ((readProperty(item, "date_upload") as? Number)?.toLong() ?: 0L),
                    "chapterNumber" to ((readProperty(item, "chapter_number") as? Number)?.toFloat() ?: -1f),
                    "scanlator" to readProperty(item, "scanlator")?.toString(),
                )
            }
        }
        return gson.toJson(mapped)
    }

    fun serializePages(
        result: Any?,
        headers: Map<String, String> = emptyMap(),
        resolvedImageUrls: Map<Int, String> = emptyMap(),
    ): String {
        val list = (result as? Iterable<*>) ?: return "[]"
        val mapped = list.filterNotNull().mapIndexed { idx, item ->
            if (item is Page) {
                val imageUrl = resolvedImageUrls[idx]?.takeIf { it.isNotBlank() } ?: item.imageUrl
                buildMap<String, Any?> {
                    put("index", item.index)
                    put("url", item.url)
                    put("imageUrl", imageUrl)
                    if (headers.isNotEmpty()) put("headers", headers)
                }
            } else {
                val imageUrl = resolvedImageUrls[idx]?.takeIf { it.isNotBlank() }
                    ?: readProperty(item, "imageUrl")?.toString()
                buildMap<String, Any?> {
                    put("index", (readProperty(item, "index") as? Number)?.toInt() ?: idx)
                    put("url", readProperty(item, "url")?.toString() ?: "")
                    put("imageUrl", imageUrl)
                    if (headers.isNotEmpty()) put("headers", headers)
                }
            }
        }
        return gson.toJson(mapped)
    }

    fun toJson(value: Any?): String = gson.toJson(value)

    private fun mangaToMap(manga: SManga): Map<String, Any?> = mapOf(
        "url" to manga.url,
        "title" to manga.title,
        "artist" to manga.artist,
        "author" to manga.author,
        "description" to manga.description,
        "genre" to manga.genre,
        "status" to manga.status,
        "thumbnailUrl" to manga.thumbnail_url,
        "initialized" to manga.initialized,
    )

    private fun reflectiveMangaToMap(obj: Any): Map<String, Any?> = mapOf(
        "url" to (readProperty(obj, "url")?.toString() ?: ""),
        "title" to (readProperty(obj, "title")?.toString() ?: ""),
        "artist" to readProperty(obj, "artist")?.toString(),
        "author" to readProperty(obj, "author")?.toString(),
        "description" to readProperty(obj, "description")?.toString(),
        "genre" to readProperty(obj, "genre")?.toString(),
        "status" to ((readProperty(obj, "status") as? Number)?.toInt() ?: 0),
        "thumbnailUrl" to readProperty(obj, "thumbnail_url")?.toString(),
        "initialized" to (readProperty(obj, "initialized") as? Boolean ?: false),
    )

    private fun readProperty(target: Any, name: String): Any? {
        val clazz = target.javaClass
        val getterName = "get" + name.replaceFirstChar { it.uppercaseChar() }
        return try {
            clazz.getMethod(getterName).invoke(target)
        } catch (_: Throwable) {
            try {
                val field = clazz.getDeclaredField(name)
                field.isAccessible = true
                field.get(target)
            } catch (_: Throwable) {
                null
            }
        }
    }
}
