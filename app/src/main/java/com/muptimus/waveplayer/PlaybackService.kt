package com.muptimus.waveplayer

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Binder
import android.os.IBinder
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import kotlin.concurrent.thread

class PlaybackService : MediaSessionService() {

    inner class LocalBinder : Binder() { fun service() = this@PlaybackService }

    private var session: MediaSession? = null
    private lateinit var player: ExoPlayer

    var queue: List<Song> = emptyList(); private set
    var currentIndex: Int = -1; private set
    var shuffle = false
    var repeatMode = 0 // 0 off, 1 all, 2 one
    var loading = false; private set
    var lastError: String? = null; private set
    var listener: (() -> Unit)? = null
    @Volatile private var playGeneration = 0
    private var wantPlay = true

    val currentSong: Song? get() = queue.getOrNull(currentIndex)
    val isPlaying: Boolean get() = ::player.isInitialized && player.isPlaying
    val position: Long get() = if (::player.isInitialized) player.currentPosition else 0
    val duration: Long get() = if (::player.isInitialized) player.duration.coerceAtLeast(0) else 0

    override fun onCreate() {
        super.onCreate()
        player = ExoPlayer.Builder(this).build().apply {
            setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                true
            )
            setHandleAudioBecomingNoisy(true)
            addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) {
                    if (state == Player.STATE_ENDED) onEnded()
                    notifyUi()
                }
                override fun onIsPlayingChanged(isPlaying: Boolean) = notifyUi()
                override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                    // e.g. an expired stream link: say so instead of sitting paused silently.
                    loading = false; lastError = "پخش این آهنگ ممکن نشد"; notifyUi()
                }
            })
        }
        // Forwarding player so notification / lock-screen next & previous drive our queue.
        val forwarding = object : ForwardingPlayer(player) {
            override fun seekToNext() = step(1)
            override fun seekToNextMediaItem() = step(1)
            override fun seekToPrevious() = step(-1)
            override fun seekToPreviousMediaItem() = step(-1)
            override fun getAvailableCommands(): Player.Commands =
                super.getAvailableCommands().buildUpon()
                    .add(Player.COMMAND_SEEK_TO_NEXT).add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                    .add(Player.COMMAND_SEEK_TO_PREVIOUS).add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                    .build()
        }
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        setMediaNotificationProvider(
            androidx.media3.session.DefaultMediaNotificationProvider.Builder(this)
                .setNotificationId(1001)
                .build()
        )
        session = MediaSession.Builder(this, forwarding)
            .setSessionActivity(openApp)
            .build()
        // Without addSession the system never shows the media notification.
        addSession(session!!)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onBind(intent: Intent?): IBinder? =
        if (intent?.action == "local") LocalBinder() else super.onBind(intent)

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!player.isPlaying) stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        session?.run { player.release(); release() }
        session = null
        super.onDestroy()
    }

    private fun notifyUi() { listener?.invoke() }

    fun playQueue(songs: List<Song>, index: Int) {
        queue = songs
        playAt(index)
    }

    fun playAt(index: Int) {
        val song = queue.getOrNull(index) ?: return
        currentIndex = index
        val generation = ++playGeneration
        // Cut the previous song immediately instead of letting it play
        // while the next stream link is being resolved.
        player.stop()
        player.clearMediaItems()
        loading = true; wantPlay = true; lastError = null; notifyUi()
        thread {
            try {
                val url = Api.resolveStream(song) { generation == playGeneration }
                runOnMain {
                    if (generation != playGeneration) return@runOnMain
                    val item = MediaItem.Builder()
                        .setUri(url)
                        .setMediaMetadata(
                            MediaMetadata.Builder()
                                .setTitle(song.title).setArtist(song.artist).setAlbumTitle(song.album)
                                .apply { if (song.thumbnail.isNotEmpty()) setArtworkUri(Uri.parse(song.thumbnail)) }
                                .build()
                        ).build()
                    player.setMediaItem(item)
                    player.prepare()
                    if (wantPlay) player.play() else player.pause()
                    loading = false; notifyUi()
                }
            } catch (e: Exception) {
                runOnMain {
                    if (generation != playGeneration) return@runOnMain
                    loading = false; lastError = "پخش این آهنگ ممکن نشد"; notifyUi()
                }
            }
        }
    }

    private fun runOnMain(block: () -> Unit) {
        android.os.Handler(mainLooper).post(block)
    }

    fun toggle() {
        if (currentSong == null) return
        if (loading) { wantPlay = !wantPlay; notifyUi(); return }
        if (player.isPlaying) player.pause() else player.play()
        notifyUi()
    }

    fun seekTo(ms: Long) = player.seekTo(ms)

    fun step(dir: Int) {
        if (queue.isEmpty()) return
        val next = when {
            shuffle && queue.size > 1 -> {
                var r = queue.indices.random()
                if (r == currentIndex) r = (r + 1) % queue.size
                r
            }
            currentIndex < 0 -> 0
            else -> (currentIndex + dir + queue.size) % queue.size
        }
        playAt(next)
    }

    private fun onEnded() {
        when (repeatMode) {
            2 -> { player.seekTo(0); player.play() }
            1 -> step(1)
            else -> if (currentIndex < queue.size - 1 || shuffle) step(1) else notifyUi()
        }
    }
}
