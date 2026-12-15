package com.muptimus.waveplayer

import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

data class Song(
    val title: String, val artist: String, val album: String,
    val videoId: String, val songHash: String, val exp: Long, val thumbnail: String
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("title", title); put("artist", artist); put("album", album)
        put("videoId", videoId); put("song_hash", songHash); put("exp", exp); put("thumbnail", thumbnail)
    }
    companion object {
        fun fromJson(o: JSONObject) = Song(
            o.optString("title", "بدون نام"), o.optString("artist", "خواننده‌ی نامشخص"),
            o.optString("album", ""), o.optString("videoId", ""),
            o.optString("song_hash", ""), o.optLong("exp", 0), o.optString("thumbnail", "")
        )
    }
}

object Api {
    private fun conn(url: String): HttpURLConnection =
        (URL(url).openConnection() as HttpURLConnection).apply {
            setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14) WavePlayer")
            connectTimeout = 20000; readTimeout = 30000
        }

    fun fetchSongs(): List<Song> {
        val text = conn("https://backend.1music.cc/").inputStream.bufferedReader().use { it.readText() }
        val arr: JSONArray = JSONObject(text).getJSONArray("music_list")
        return (0 until arr.length()).map { Song.fromJson(arr.getJSONObject(it)) }
    }

    /** Ask 1music.cc to prepare the stream, then poll until the file is ready on the CDN.
     *  [shouldContinue] lets the caller abandon a song the user already skipped past,
     *  instead of leaving a thread polling the backend for it. */
    fun resolveStream(song: Song, shouldContinue: () -> Boolean = { true }): String {
        val body = song.toJson().apply { put("request_format", "webm") }
        repeat(20) {
            if (!shouldContinue()) throw Exception("superseded")
            try {
                val c = conn("https://backend.1music.cc/preview/").apply {
                    requestMethod = "POST"; doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                }
                c.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
                val resp = c.inputStream.bufferedReader().use { it.readText() }
                val url = JSONObject(resp).optString("download_url", "")
                if (url.isNotEmpty()) {
                    repeat(20) {
                        if (!shouldContinue()) throw Exception("superseded")
                        try {
                            val head = conn(url).apply { requestMethod = "HEAD"; connectTimeout = 10000; readTimeout = 10000 }
                            if (head.responseCode == 200) return url
                        } catch (_: Exception) { }
                        Thread.sleep(2000)
                    }
                }
            } catch (_: Exception) { }
            Thread.sleep(2000)
        }
        throw Exception("stream not ready")
    }
}
