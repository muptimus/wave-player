package com.muptimus.waveplayer

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread
import kotlin.math.max

class MainActivity : AppCompatActivity() {

    private var service: PlaybackService? = null
    private var songs: List<Song> = emptyList()
    private var filtered: List<Song> = emptyList()
    private var favorites: MutableList<Song> = mutableListOf()
    private var tab = 0 // 0 all, 1 favorites
    private val handler = Handler(Looper.getMainLooper())
    private val artCache = ConcurrentHashMap<String, Bitmap>()

    private lateinit var listView: ListView
    private lateinit var countView: TextView
    private lateinit var tabAll: Button
    private lateinit var tabFav: Button
    // mini player
    private lateinit var miniCard: LinearLayout
    private lateinit var miniTitle: TextView
    private lateinit var miniArtist: TextView
    private lateinit var miniArt: ImageView
    private lateinit var miniPlay: Button
    private lateinit var miniProgress: ProgressBar
    // now playing
    private lateinit var nowOverlay: LinearLayout
    private lateinit var nowArt: ImageView
    private lateinit var nowTitle: TextView
    private lateinit var nowArtist: TextView
    private lateinit var nowSeek: SeekBar
    private lateinit var nowTime: TextView
    private lateinit var nowPlay: Button
    private lateinit var shuffleBtn: Button
    private lateinit var repeatBtn: Button
    private lateinit var favBtn: Button

    private val bg = Color.parseColor("#0B0B18")
    private val card = Color.parseColor("#17172B")
    private val accent = Color.parseColor("#8B3DFF")
    private val accent2 = Color.parseColor("#FFD166")
    private val muted = Color.parseColor("#A7A7C3")

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            service = (binder as PlaybackService.LocalBinder).service()
            service?.listener = { runOnUiThread { refreshPlayerUi() } }
            refreshPlayerUi()
        }
        override fun onServiceDisconnected(name: ComponentName?) { service = null }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        loadFavorites()
        buildUi()
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 20)

        val intent = Intent(this, PlaybackService::class.java).setAction("local")
        startService(intent)
        bindService(intent, connection, Context.BIND_AUTO_CREATE)
        loadSongs()
        tick()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        try { unbindService(connection) } catch (_: Exception) { }
        super.onDestroy()
    }

    // ---------- favorites ----------
    private fun favKey(s: Song) = s.title + "|" + s.artist
    private fun isFav(s: Song) = favorites.any { favKey(it) == favKey(s) }
    private fun loadFavorites() {
        val raw = getSharedPreferences("wave", MODE_PRIVATE).getString("favorites", "[]") ?: "[]"
        val arr = JSONArray(raw)
        favorites = (0 until arr.length()).map { Song.fromJson(arr.getJSONObject(it)) }.toMutableList()
    }
    private fun saveFavorites() {
        val arr = JSONArray()
        favorites.forEach { arr.put(it.toJson()) }
        getSharedPreferences("wave", MODE_PRIVATE).edit().putString("favorites", arr.toString()).apply()
    }
    private fun toggleFav(s: Song) {
        if (isFav(s)) favorites.removeAll { favKey(it) == favKey(s) } else favorites.add(0, s)
        saveFavorites()
        applyFilter(currentQuery)
        refreshPlayerUi()
    }

    // ---------- ui helpers ----------
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun rounded(color: Int, radius: Int = 24) =
        GradientDrawable().apply { setColor(color); cornerRadius = dp(radius).toFloat() }
    private fun gradient(c1: String, c2: String, radius: Int) =
        GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(Color.parseColor(c1), Color.parseColor(c2)))
            .apply { cornerRadius = dp(radius).toFloat() }
    private fun text(s: String, size: Float, color: Int = Color.WHITE, bold: Boolean = false) = TextView(this).apply {
        text = s; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }
    private fun roundBtn(label: String, size: Int = 56, bgColor: Int = card) = Button(this).apply {
        text = label; textSize = 20f; setTextColor(Color.WHITE)
        background = rounded(bgColor, size / 2)
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size)).apply { setMargins(dp(5), 0, dp(5), 0) }
    }

    private var currentQuery = ""

    private fun buildUi() {
        val frame = FrameLayout(this).apply { setBackgroundColor(bg) }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(18), dp(18), dp(12))
        }

        root.addView(text("🎵  Wave Player", 28f, Color.WHITE, true))
        countView = text("در حال گرفتن آهنگ‌ها از 1music.cc…", 13f, muted)
        root.addView(countView)

        val search = EditText(this).apply {
            hint = "جست‌وجوی آهنگ یا خواننده…"
            setHintTextColor(muted); setTextColor(Color.WHITE); textSize = 15f
            background = rounded(card, 18)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(12); bottomMargin = dp(10) }
            addTextChangedListener(object : TextWatcher {
                override fun afterTextChanged(s: Editable?) { currentQuery = s?.toString() ?: ""; applyFilter(currentQuery) }
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            })
        }
        root.addView(search)

        val tabs = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { bottomMargin = dp(10) }
        }
        tabAll = Button(this).apply {
            text = "همه‌ی آهنگ‌ها"; setTextColor(Color.WHITE); textSize = 14f
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener { tab = 0; applyFilter(currentQuery) }
        }
        tabFav = Button(this).apply {
            text = "❤️ علاقه‌مندی‌ها"; setTextColor(Color.WHITE); textSize = 14f
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                .apply { marginStart = dp(8) }
            setOnClickListener { tab = 1; applyFilter(currentQuery) }
        }
        val refresh = Button(this).apply {
            text = "🔄"; setTextColor(Color.WHITE); textSize = 16f; background = rounded(card, 18)
            layoutParams = LinearLayout.LayoutParams(dp(56), ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { marginStart = dp(8) }
            setOnClickListener { loadSongs() }
        }
        tabs.addView(tabAll); tabs.addView(tabFav); tabs.addView(refresh)
        root.addView(tabs)

        listView = ListView(this).apply {
            divider = null; dividerHeight = dp(8)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            setOnItemClickListener { _, _, pos, _ -> service?.playQueue(filtered, pos) }
        }
        root.addView(listView)

        // mini player
        miniCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = gradient("#241047", "#14142A", 24)
            setPadding(dp(14), dp(10), dp(14), dp(10))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(10) }
            visibility = View.GONE
            setOnClickListener { nowOverlay.visibility = View.VISIBLE; refreshPlayerUi() }
        }
        val miniRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        miniArt = ImageView(this).apply {
            background = rounded(accent, 14); scaleType = ImageView.ScaleType.CENTER_CROP
            layoutParams = LinearLayout.LayoutParams(dp(52), dp(52))
        }
        miniRow.addView(miniArt)
        val miniInfo = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        miniTitle = text("", 15f, Color.WHITE, true).apply { maxLines = 1 }
        miniArtist = text("", 12f, muted).apply { maxLines = 1 }
        miniInfo.addView(miniTitle); miniInfo.addView(miniArtist)
        miniRow.addView(miniInfo)
        val miniPrev = roundBtn("⏮", 44).apply { setOnClickListener { service?.step(-1) } }
        miniPlay = Button(this).apply {
            text = "▶"; textSize = 20f; setTextColor(Color.WHITE)
            background = gradient("#8B3DFF", "#5B2EE5", 28)
            layoutParams = LinearLayout.LayoutParams(dp(56), dp(56)).apply { setMargins(dp(4), 0, dp(4), 0) }
            setOnClickListener { service?.toggle() }
        }
        val miniNext = roundBtn("⏭", 44).apply { setOnClickListener { service?.step(1) } }
        miniRow.addView(miniPrev); miniRow.addView(miniPlay); miniRow.addView(miniNext)
        miniCard.addView(miniRow)
        miniProgress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 1000
            progressDrawable?.setTint(accent2)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(4))
                .apply { topMargin = dp(8) }
        }
        miniCard.addView(miniProgress)
        root.addView(miniCard)

        frame.addView(root)
        frame.addView(buildNowPlaying())
        setContentView(frame)
    }

    private fun buildNowPlaying(): LinearLayout {
        nowOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = gradient("#1B0B3D", "#0B0B18", 0)
            setPadding(dp(24), dp(20), dp(24), dp(24))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            visibility = View.GONE
        }
        val close = Button(this).apply {
            text = "⌄"; textSize = 26f; setTextColor(Color.WHITE); background = rounded(card, 24)
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            setOnClickListener { nowOverlay.visibility = View.GONE }
        }
        nowOverlay.addView(close)
        nowArt = ImageView(this).apply {
            background = rounded(accent, 28); scaleType = ImageView.ScaleType.CENTER_CROP
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(320))
                .apply { topMargin = dp(18); bottomMargin = dp(22) }
        }
        nowOverlay.addView(nowArt)
        nowTitle = text("", 22f, Color.WHITE, true).apply { gravity = Gravity.CENTER; maxLines = 2 }
        nowArtist = text("", 15f, muted).apply { gravity = Gravity.CENTER; maxLines = 1 }
        nowOverlay.addView(nowTitle); nowOverlay.addView(nowArtist)

        nowSeek = SeekBar(this).apply {
            max = 1000; progressDrawable?.setTint(accent2); thumb?.setTint(accent2)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(20) }
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(sb: SeekBar?, p: Int, fromUser: Boolean) {
                    if (fromUser) service?.let { it.seekTo(it.duration * p / 1000) }
                }
                override fun onStartTrackingTouch(sb: SeekBar?) {}
                override fun onStopTrackingTouch(sb: SeekBar?) {}
            })
        }
        nowOverlay.addView(nowSeek)
        nowTime = text("0:00 / 0:00", 12f, muted).apply { gravity = Gravity.CENTER }
        nowOverlay.addView(nowTime)

        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(16) }
        }
        shuffleBtn = roundBtn("🔀", 50).apply {
            setOnClickListener { service?.let { it.shuffle = !it.shuffle }; refreshPlayerUi() }
        }
        val prev = roundBtn("⏮", 60).apply { setOnClickListener { service?.step(-1) } }
        nowPlay = Button(this).apply {
            text = "▶"; textSize = 30f; setTextColor(Color.WHITE)
            background = gradient("#8B3DFF", "#5B2EE5", 40)
            layoutParams = LinearLayout.LayoutParams(dp(80), dp(80)).apply { setMargins(dp(6), 0, dp(6), 0) }
            setOnClickListener { service?.toggle() }
        }
        val next = roundBtn("⏭", 60).apply { setOnClickListener { service?.step(1) } }
        repeatBtn = roundBtn("🔁", 50).apply {
            setOnClickListener { service?.let { it.repeatMode = (it.repeatMode + 1) % 3 }; refreshPlayerUi() }
        }
        controls.addView(shuffleBtn); controls.addView(prev); controls.addView(nowPlay)
        controls.addView(next); controls.addView(repeatBtn)
        nowOverlay.addView(controls)

        favBtn = Button(this).apply {
            text = "🤍 افزودن به علاقه‌مندی‌ها"; setTextColor(Color.WHITE); textSize = 14f
            background = rounded(card, 20)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = dp(20) }
            setOnClickListener { service?.currentSong?.let { toggleFav(it) } }
        }
        nowOverlay.addView(favBtn)
        return nowOverlay
    }

    // ---------- data ----------
    private fun loadSongs() {
        countView.text = "در حال گرفتن آهنگ‌ها از 1music.cc…"
        thread {
            try {
                val list = Api.fetchSongs()
                runOnUiThread {
                    songs = list
                    countView.text = "${list.size} آهنگ از 1music.cc"
                    applyFilter(currentQuery)
                }
            } catch (e: Exception) {
                runOnUiThread { countView.text = "خطا در گرفتن آهنگ‌ها؛ اینترنت را چک کن و 🔄 را بزن" }
            }
        }
    }

    private fun applyFilter(query: String) {
        tabAll.background = rounded(if (tab == 0) accent else card, 18)
        tabFav.background = rounded(if (tab == 1) accent else card, 18)
        val base = if (tab == 0) songs else favorites
        val q = query.trim().lowercase(Locale.ROOT)
        filtered = if (q.isEmpty()) base else base.filter {
            it.title.lowercase(Locale.ROOT).contains(q) || it.artist.lowercase(Locale.ROOT).contains(q)
        }
        listView.adapter = SongAdapter()
        if (tab == 1 && filtered.isEmpty()) countView.text = "هنوز آهنگی به علاقه‌مندی‌ها اضافه نکردی"
        else if (tab == 0) countView.text = "${songs.size} آهنگ از 1music.cc"
    }

    inner class SongAdapter : BaseAdapter() {
        override fun getCount() = filtered.size
        override fun getItem(pos: Int) = filtered[pos]
        override fun getItemId(pos: Int) = pos.toLong()
        override fun getView(pos: Int, convertView: View?, parent: ViewGroup?): View {
            val song = filtered[pos]
            val isCurrent = service?.currentSong?.let { favKey(it) == favKey(song) } == true
            val row = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                background = rounded(if (isCurrent) Color.parseColor("#241047") else card, 20)
                setPadding(dp(12), dp(10), dp(12), dp(10))
            }
            val art = ImageView(this@MainActivity).apply {
                background = rounded(accent, 14); scaleType = ImageView.ScaleType.CENTER_CROP
                layoutParams = LinearLayout.LayoutParams(dp(52), dp(52))
            }
            loadArtInto(song.thumbnail, art)
            row.addView(art)
            val info = LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            info.addView(text((if (isCurrent) "🎵 " else "") + song.title, 15f, Color.WHITE, true).apply { maxLines = 1 })
            info.addView(text(song.artist, 12f, muted).apply { maxLines = 1 })
            row.addView(info)
            val heart = Button(this@MainActivity).apply {
                text = if (isFav(song)) "❤️" else "🤍"; textSize = 16f
                background = rounded(Color.TRANSPARENT, 20)
                layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
                setOnClickListener { toggleFav(song) }
            }
            row.addView(heart)
            return row
        }
    }

    private fun loadArtInto(url: String, view: ImageView) {
        if (url.isEmpty()) return
        artCache[url]?.let { view.setImageBitmap(it); return }
        view.tag = url
        thread {
            try {
                val conn = URL(url).openConnection() as HttpURLConnection
                conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14) WavePlayer")
                val bmp = BitmapFactory.decodeStream(conn.inputStream)
                if (bmp != null) {
                    artCache[url] = bmp
                    runOnUiThread { if (view.tag == url) view.setImageBitmap(bmp) }
                }
            } catch (_: Exception) { }
        }
    }

    // ---------- player ui ----------
    private fun fmt(ms: Long): String {
        val s = max(0, ms / 1000)
        return String.format(Locale.ROOT, "%d:%02d", s / 60, s % 60)
    }

    private fun refreshPlayerUi() {
        val svc = service ?: return
        val song = svc.currentSong
        miniCard.visibility = if (song == null) View.GONE else View.VISIBLE
        if (song != null) {
            miniTitle.text = song.title
            miniArtist.text = svc.lastError ?: song.artist
            loadArtInto(song.thumbnail, miniArt)
            nowTitle.text = song.title
            nowArtist.text = svc.lastError ?: "${song.artist} · ${song.album}"
            loadArtInto(song.thumbnail, nowArt)
            favBtn.text = if (isFav(song)) "❤️ در علاقه‌مندی‌ها" else "🤍 افزودن به علاقه‌مندی‌ها"
        }
        val label = when { svc.loading -> "⏳"; svc.isPlaying -> "⏸"; else -> "▶" }
        miniPlay.text = label; nowPlay.text = label
        shuffleBtn.background = rounded(if (svc.shuffle) accent else card, 25)
        repeatBtn.background = rounded(if (svc.repeatMode > 0) accent else card, 25)
        repeatBtn.text = if (svc.repeatMode == 2) "🔂" else "🔁"
        listView.adapter?.let { (it as? BaseAdapter)?.notifyDataSetChanged() }
    }

    private fun tick() {
        handler.post(object : Runnable {
            override fun run() {
                service?.let { svc ->
                    if (svc.duration > 0) {
                        val p = (svc.position * 1000 / svc.duration).toInt()
                        miniProgress.progress = p
                        if (!nowSeek.isPressed) nowSeek.progress = p
                        nowTime.text = "${fmt(svc.position)} / ${fmt(svc.duration)}"
                    }
                }
                handler.postDelayed(this, 500)
            }
        })
    }
}
