package com.muptimus.waveplayer

import android.Manifest
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import java.util.Locale
import kotlin.math.max

data class Song(val id: Long, val title: String, val artist: String, val album: String, val duration: Long, val uri: Uri)

class MainActivity : AppCompatActivity() {
    private var songs: List<Song> = emptyList()
    private var filtered: List<Song> = emptyList()
    private var currentIndex = -1
    private var player: MediaPlayer? = null
    private var shuffle = false
    private var repeat = false
    private val handler = Handler(Looper.getMainLooper())

    private lateinit var listView: ListView
    private lateinit var titleView: TextView
    private lateinit var artistView: TextView
    private lateinit var artView: ImageView
    private lateinit var seekBar: SeekBar
    private lateinit var timeView: TextView
    private lateinit var playButton: Button
    private lateinit var shuffleButton: Button
    private lateinit var repeatButton: Button
    private lateinit var countView: TextView

    private val bg = Color.parseColor("#0B0B18")
    private val card = Color.parseColor("#17172B")
    private val accent = Color.parseColor("#8B3DFF")
    private val accent2 = Color.parseColor("#FFD166")
    private val muted = Color.parseColor("#A7A7C3")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        buildUi()
        val perm = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE
        if (ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED) loadSongs()
        else ActivityCompat.requestPermissions(this, arrayOf(perm), 10)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) loadSongs()
        else countView.text = "برای نمایش آهنگ‌ها اجازه‌ی دسترسی به فایل‌های صوتی لازم است"
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun rounded(color: Int, radius: Int = 24): GradientDrawable =
        GradientDrawable().apply { setColor(color); cornerRadius = dp(radius).toFloat() }

    private fun text(s: String, size: Float, color: Int = Color.WHITE, bold: Boolean = false): TextView =
        TextView(this).apply {
            text = s; textSize = size; setTextColor(color)
            if (bold) setTypeface(typeface, Typeface.BOLD)
        }

    private fun controlButton(label: String, size: Int = 56): Button = Button(this).apply {
        text = label; textSize = 20f; setTextColor(Color.WHITE)
        background = rounded(card, 28)
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size)).apply { setMargins(dp(6), 0, dp(6), 0) }
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bg)
            setPadding(dp(18), dp(18), dp(18), dp(14))
        }

        root.addView(text("🎵  Wave Player", 28f, Color.WHITE, true))
        countView = text("در حال بارگذاری آهنگ‌ها…", 13f, muted)
        root.addView(countView)

        val search = EditText(this).apply {
            hint = "جست‌وجوی آهنگ یا خواننده…"
            setHintTextColor(muted); setTextColor(Color.WHITE); textSize = 15f
            background = rounded(card, 18)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(12); bottomMargin = dp(12) }
            addTextChangedListener(object : TextWatcher {
                override fun afterTextChanged(s: Editable?) {
                    val q = s?.toString()?.trim()?.lowercase(Locale.ROOT) ?: ""
                    filtered = if (q.isEmpty()) songs else songs.filter {
                        it.title.lowercase(Locale.ROOT).contains(q) || it.artist.lowercase(Locale.ROOT).contains(q)
                    }
                    listView.adapter = SongAdapter()
                }
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            })
        }
        root.addView(search)

        listView = ListView(this).apply {
            divider = null; dividerHeight = dp(8)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            setOnItemClickListener { _, _, pos, _ -> playSong(filtered[pos]) }
        }
        root.addView(listView)

        // Now playing card
        val nowCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(Color.parseColor("#241047"), Color.parseColor("#14142A")))
                .apply { cornerRadius = dp(28).toFloat() }
            setPadding(dp(18), dp(16), dp(18), dp(16))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(12) }
        }
        val topRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        artView = ImageView(this).apply {
            background = rounded(accent, 18)
            scaleType = ImageView.ScaleType.CENTER_CROP
            layoutParams = LinearLayout.LayoutParams(dp(64), dp(64))
        }
        topRow.addView(artView)
        val info = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleView = text("آهنگی انتخاب نشده", 17f, Color.WHITE, true).apply { maxLines = 1 }
        artistView = text("از لیست بالا یک آهنگ انتخاب کن", 13f, muted).apply { maxLines = 1 }
        info.addView(titleView); info.addView(artistView)
        topRow.addView(info)
        nowCard.addView(topRow)

        seekBar = SeekBar(this).apply {
            max = 1000
            progressDrawable?.setTint(accent2)
            thumb?.setTint(accent2)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(10) }
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(sb: SeekBar?, p: Int, fromUser: Boolean) {
                    if (fromUser) player?.let { it.seekTo((it.duration * p / 1000)) }
                }
                override fun onStartTrackingTouch(sb: SeekBar?) {}
                override fun onStopTrackingTouch(sb: SeekBar?) {}
            })
        }
        nowCard.addView(seekBar)
        timeView = text("0:00 / 0:00", 12f, muted).apply { gravity = Gravity.CENTER }
        nowCard.addView(timeView)

        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(8) }
        }
        shuffleButton = controlButton("🔀", 48).apply { setOnClickListener { shuffle = !shuffle; updateModeButtons() } }
        val prevButton = controlButton("⏮").apply { setOnClickListener { step(-1) } }
        playButton = Button(this).apply {
            text = "▶"; textSize = 26f; setTextColor(Color.WHITE)
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(accent, Color.parseColor("#5B2EE5")))
                .apply { cornerRadius = dp(36).toFloat() }
            layoutParams = LinearLayout.LayoutParams(dp(72), dp(72)).apply { setMargins(dp(6), 0, dp(6), 0) }
            setOnClickListener { togglePlay() }
        }
        val nextButton = controlButton("⏭").apply { setOnClickListener { step(1) } }
        repeatButton = controlButton("🔁", 48).apply { setOnClickListener { repeat = !repeat; updateModeButtons() } }
        controls.addView(shuffleButton); controls.addView(prevButton); controls.addView(playButton)
        controls.addView(nextButton); controls.addView(repeatButton)
        nowCard.addView(controls)
        root.addView(nowCard)

        setContentView(root)
        updateModeButtons()
    }

    private fun updateModeButtons() {
        shuffleButton.background = rounded(if (shuffle) accent else card, 24)
        repeatButton.background = rounded(if (repeat) accent else card, 24)
    }

    private fun loadSongs() {
        val list = mutableListOf<Song>()
        val projection = arrayOf(
            MediaStore.Audio.Media._ID, MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST, MediaStore.Audio.Media.ALBUM, MediaStore.Audio.Media.DURATION
        )
        contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, projection,
            "${MediaStore.Audio.Media.IS_MUSIC} != 0", null,
            "${MediaStore.Audio.Media.TITLE} ASC"
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                list.add(Song(id, c.getString(1) ?: "بدون نام", c.getString(2) ?: "خواننده‌ی نامشخص",
                    c.getString(3) ?: "", c.getLong(4),
                    ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)))
            }
        }
        songs = list; filtered = list
        countView.text = if (list.isEmpty()) "آهنگی روی گوشی پیدا نشد" else "${list.size} آهنگ روی گوشی"
        listView.adapter = SongAdapter()
    }

    inner class SongAdapter : BaseAdapter() {
        override fun getCount() = filtered.size
        override fun getItem(pos: Int) = filtered[pos]
        override fun getItemId(pos: Int) = filtered[pos].id
        override fun getView(pos: Int, convertView: View?, parent: ViewGroup?): View {
            val song = filtered[pos]
            val row = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                background = rounded(card, 20)
                setPadding(dp(14), dp(12), dp(14), dp(12))
            }
            val note = text("🎶", 20f).apply {
                gravity = Gravity.CENTER; background = rounded(Color.parseColor("#241047"), 16)
                layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            }
            row.addView(note)
            val info = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            info.addView(text(song.title, 15f, Color.WHITE, true).apply { maxLines = 1 })
            info.addView(text(song.artist, 12f, muted).apply { maxLines = 1 })
            row.addView(info)
            row.addView(text(fmt(song.duration), 12f, muted))
            return row
        }
    }

    private fun fmt(ms: Long): String {
        val s = max(0, ms / 1000)
        return String.format(Locale.ROOT, "%d:%02d", s / 60, s % 60)
    }

    private fun playSong(song: Song) {
        currentIndex = songs.indexOf(song)
        player?.release()
        player = MediaPlayer().apply {
            setDataSource(this@MainActivity, song.uri)
            setOnCompletionListener {
                if (repeat) { seekTo(0); start() } else step(1)
            }
            prepare(); start()
        }
        titleView.text = song.title
        artistView.text = song.artist
        playButton.text = "⏸"
        loadArt(song)
        tick()
    }

    private fun loadArt(song: Song) {
        artView.setImageDrawable(null)
        Thread {
            try {
                val r = MediaMetadataRetriever()
                r.setDataSource(this, song.uri)
                val bytes = r.embeddedPicture
                r.release()
                if (bytes != null) {
                    val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    runOnUiThread { artView.setImageBitmap(bmp) }
                }
            } catch (_: Exception) { }
        }.start()
    }

    private fun togglePlay() {
        val p = player
        if (p == null) {
            if (filtered.isNotEmpty()) playSong(filtered[0])
            return
        }
        if (p.isPlaying) { p.pause(); playButton.text = "▶" }
        else { p.start(); playButton.text = "⏸"; tick() }
    }

    private fun step(dir: Int) {
        if (songs.isEmpty()) return
        val next = when {
            shuffle && songs.size > 1 -> {
                var r = (0 until songs.size).random()
                if (r == currentIndex) r = (r + 1) % songs.size
                r
            }
            currentIndex < 0 -> 0
            else -> (currentIndex + dir + songs.size) % songs.size
        }
        playSong(songs[next])
    }

    private fun tick() {
        handler.removeCallbacksAndMessages(null)
        handler.post(object : Runnable {
            override fun run() {
                val p = player ?: return
                try {
                    if (p.duration > 0) seekBar.progress = (p.currentPosition * 1000 / p.duration)
                    timeView.text = "${fmt(p.currentPosition.toLong())} / ${fmt(p.duration.toLong())}"
                    if (p.isPlaying) handler.postDelayed(this, 500)
                } catch (_: Exception) { }
            }
        })
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        player?.release()
        super.onDestroy()
    }
}
