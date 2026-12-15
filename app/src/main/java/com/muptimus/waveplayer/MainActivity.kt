package com.muptimus.waveplayer

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.viewinterop.AndroidView
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import coil.compose.AsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.util.Locale
import kotlin.math.max

private val Bg = Color(0xFF000000)
private val Card = Color(0xFF0D0D12)
private val Accent = Color(0xFF8B3DFF)
private val Accent2 = Color(0xFFFFD166)
private val Muted = Color(0xFFA7A7C3)

class MainActivity : ComponentActivity() {

    private var service by mutableStateOf<PlaybackService?>(null)
    private var tick by mutableIntStateOf(0)

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            service = (binder as PlaybackService.LocalBinder).service()
            service?.listener = { tick++ }
            tick++
        }
        override fun onServiceDisconnected(name: ComponentName?) { service = null }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 20)

        val intent = Intent(this, PlaybackService::class.java).setAction("local")
        startService(intent)
        bindService(intent, connection, Context.BIND_AUTO_CREATE)

        setContent {
            MaterialTheme(colorScheme = darkColorScheme(primary = Accent, background = Bg, surface = Card)) {
                WaveApp()
            }
        }
    }

    override fun onDestroy() {
        try { unbindService(connection) } catch (_: Exception) { }
        super.onDestroy()
    }

    // favorites storage
    private fun loadFavorites(): MutableList<Song> {
        val raw = getSharedPreferences("wave", MODE_PRIVATE).getString("favorites", "[]") ?: "[]"
        val arr = JSONArray(raw)
        return (0 until arr.length()).map { Song.fromJson(arr.getJSONObject(it)) }.toMutableList()
    }
    private fun saveFavorites(favs: List<Song>) {
        val arr = JSONArray(); favs.forEach { arr.put(it.toJson()) }
        getSharedPreferences("wave", MODE_PRIVATE).edit().putString("favorites", arr.toString()).apply()
    }

    @Composable
    private fun WaveApp() {
        val scope = rememberCoroutineScope()
        var songs by remember { mutableStateOf<List<Song>>(emptyList()) }
        var favorites by remember { mutableStateOf(loadFavorites()) }
        var tab by remember { mutableIntStateOf(0) }
        var query by remember { mutableStateOf("") }
        var status by remember { mutableStateOf("در حال گرفتن آهنگ‌ها از 1music.cc…") }
        var showNow by remember { mutableStateOf(false) }
        var searchResults by remember { mutableStateOf<List<Song>?>(null) }
        var searching by remember { mutableStateOf(false) }
        var showVerify by remember { mutableStateOf(false) }
        var pendingQuery by remember { mutableStateOf("") }
        val webViewRef = remember { arrayOfNulls<WebView>(1) }
        var position by remember { mutableLongStateOf(0) }
        var duration by remember { mutableLongStateOf(0) }

        fun favKey(s: Song) = s.title + "|" + s.artist
        fun isFav(s: Song) = favorites.any { favKey(it) == favKey(s) }
        fun toggleFav(s: Song) {
            favorites = if (isFav(s)) favorites.filter { favKey(it) != favKey(s) }.toMutableList()
                        else (listOf(s) + favorites).toMutableList()
            saveFavorites(favorites)
        }
        fun load() {
            status = "در حال گرفتن آهنگ‌ها از 1music.cc…"
            scope.launch {
                try {
                    val list = withContext(Dispatchers.IO) { Api.fetchSongs() }
                    songs = list; status = "${list.size} آهنگ از 1music.cc"
                } catch (e: Exception) {
                    status = "خطا در گرفتن آهنگ‌ها؛ اینترنت را چک کن"
                }
            }
        }
        fun runSearchJs(q: String) {
            val wv = webViewRef[0] ?: return
            val safe = q.replace("\\", "\\\\").replace("'", "\\'")
                .replace("\n", " ").replace("\r", " ")
            wv.evaluateJavascript(
                "(function(){var t=window.turnstile?turnstile.getResponse():'';" +
                "if(!t){WaveSearch.onNoToken();return;}" +
                "fetch('https://api.1music.cc/search?songs='+encodeURIComponent('$safe')+'&token='+encodeURIComponent(t),{credentials:'include'})" +
                ".then(function(r){return r.text()}).then(function(x){WaveSearch.onResult(x);try{turnstile.reset()}catch(e){}})" +
                ".catch(function(e){WaveSearch.onError(''+e)})})()",
                null
            )
        }
        fun doSearch() {
            val q = query.trim()
            if (q.isEmpty()) { searchResults = null; return }
            pendingQuery = q
            tab = 0 // results live on the all-songs tab, even if search started from favorites
            searching = true
            status = "در حال جست‌وجو در 1music.cc…"
            runSearchJs(q)
        }
        // Poll for the verification token while the verify sheet is open.
        LaunchedEffect(showVerify) {
            while (showVerify) {
                delay(1200)
                webViewRef[0]?.evaluateJavascript(
                    "(window.turnstile?turnstile.getResponse():'')||''"
                ) { value ->
                    if (!value.isNullOrBlank() && value != "\"\"") {
                        showVerify = false
                        if (pendingQuery.isNotEmpty()) runSearchJs(pendingQuery)
                    }
                }
            }
        }
        // Never leave the search spinner stuck if the site never answers.
        LaunchedEffect(searching) {
            if (searching) {
                delay(30000)
                if (searching && !showVerify) {
                    searching = false
                    status = "جست‌وجو طول کشید؛ دوباره تلاش کن"
                }
            }
        }
        LaunchedEffect(Unit) { load() }
        LaunchedEffect(Unit) {
            while (true) {
                position = service?.position ?: 0
                duration = service?.duration ?: 0
                delay(500)
            }
        }

        val base = if (tab == 1) favorites else (searchResults ?: songs)
        val filtered = if (tab == 1 && query.isNotBlank()) base.filter {
            it.title.contains(query, true) || it.artist.contains(query, true)
        } else base
        val svc = service
        val current = svc?.currentSong
        // recompose on service state changes
        @Suppress("UNUSED_EXPRESSION") tick

        Box(Modifier.fillMaxSize().background(Bg)) {
            Column(Modifier.fillMaxSize().statusBarsPadding().padding(horizontal = 18.dp)) {
                Spacer(Modifier.height(14.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        Modifier.size(46.dp).clip(RoundedCornerShape(14.dp))
                            .background(Brush.linearGradient(listOf(Accent, Color(0xFF5B2EE5)))),
                        contentAlignment = Alignment.Center
                    ) { Icon(Icons.Filled.MusicNote, null, tint = Color.White, modifier = Modifier.size(26.dp)) }
                    Spacer(Modifier.width(12.dp))
                    Column {
                        Text("Wave Player", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = Color.White)
                        Text(status, fontSize = 12.sp, color = Muted)
                    }
                    Spacer(Modifier.weight(1f))
                    IconButton(onClick = { load() }) {
                        Icon(Icons.Filled.Refresh, "تازه‌سازی", tint = Color.White)
                    }
                }
                Spacer(Modifier.height(16.dp))
                OutlinedTextField(
                    value = query, onValueChange = { query = it },
                    placeholder = { Text("جست‌وجو در 1music.cc و اینتر…", color = Muted) },
                    leadingIcon = { Icon(Icons.Filled.Search, null, tint = Muted) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { doSearch() }),
                    trailingIcon = {
                        if (searching) CircularProgressIndicator(Modifier.size(20.dp), color = Accent)
                        else if (query.isNotEmpty()) IconButton(onClick = {
                            query = ""; searchResults = null; status = "${songs.size} آهنگ از 1music.cc"
                        }) { Icon(Icons.Filled.Close, "پاک‌کردن", tint = Muted) }
                    },
                    shape = RoundedCornerShape(18.dp),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedContainerColor = Card, unfocusedContainerColor = Card,
                        focusedBorderColor = Accent, unfocusedBorderColor = Color.Transparent,
                        focusedTextColor = Color.White, unfocusedTextColor = Color.White
                    ),
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(14.dp))
                Row {
                    FilterChip(
                        selected = tab == 0, onClick = { tab = 0 },
                        label = { Text("همه‌ی آهنگ‌ها") },
                        leadingIcon = { Icon(Icons.Filled.LibraryMusic, null, Modifier.size(18.dp)) },
                        colors = FilterChipDefaults.filterChipColors(
                            selectedContainerColor = Accent, containerColor = Card,
                            labelColor = Muted, selectedLabelColor = Color.White
                        )
                    )
                    Spacer(Modifier.width(10.dp))
                    FilterChip(
                        selected = tab == 1, onClick = { tab = 1 },
                        label = { Text("علاقه‌مندی‌ها") },
                        leadingIcon = { Icon(Icons.Filled.Favorite, null, Modifier.size(18.dp)) },
                        colors = FilterChipDefaults.filterChipColors(
                            selectedContainerColor = Accent, containerColor = Card,
                            labelColor = Muted, selectedLabelColor = Color.White
                        )
                    )
                }
                Spacer(Modifier.height(12.dp))

                if (filtered.isEmpty()) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(Icons.Filled.MusicOff, null, tint = Muted, modifier = Modifier.size(56.dp))
                            Spacer(Modifier.height(10.dp))
                            Text(
                                if (tab == 1) "هنوز آهنگی به علاقه‌مندی‌ها اضافه نکردی" else "آهنگی پیدا نشد",
                                color = Muted, fontSize = 14.sp
                            )
                        }
                    }
                } else {
                    LazyColumn(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        contentPadding = PaddingValues(bottom = if (current != null) 110.dp else 20.dp),
                        modifier = Modifier.fillMaxSize()
                    ) {
                        itemsIndexed(filtered) { index, song ->
                            val isCurrent = current != null && favKey(current) == favKey(song)
                            SongRow(song, isCurrent, isFav(song), svc?.isPlaying == true && isCurrent,
                                onClick = { svc?.playQueue(filtered, index) },
                                onFav = { toggleFav(song) })
                        }
                    }
                }
            }

            // Hidden WebView that solves the site's invisible Turnstile and runs search.
            AndroidView(
                factory = { ctx ->
                    WebView(ctx).apply {
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        webViewClient = WebViewClient()
                        addJavascriptInterface(object {
                            @JavascriptInterface fun onNoToken() {
                                runOnUiThread { showVerify = true }
                            }
                            @JavascriptInterface fun onResult(json: String) {
                                runOnUiThread {
                                    searching = false
                                    try {
                                        val list = mutableListOf<Song>()
                                        val trimmed = json.trim()
                                        val arr = when {
                                            trimmed.startsWith("[") -> JSONArray(trimmed)
                                            else -> {
                                                val obj = org.json.JSONObject(trimmed)
                                                obj.optJSONArray("music_list") ?: obj.optJSONArray("results")
                                                    ?: obj.optJSONArray("data") ?: JSONArray()
                                            }
                                        }
                                        for (i in 0 until arr.length()) list.add(Song.fromJson(arr.getJSONObject(i)))
                                        searchResults = list
                                        status = if (list.isEmpty()) "نتیجه‌ای برای «$pendingQuery» پیدا نشد"
                                                 else "${list.size} نتیجه برای «$pendingQuery»"
                                    } catch (e: Exception) {
                                        status = "خطا در جست‌وجو؛ دوباره تلاش کن"
                                    }
                                }
                            }
                            @JavascriptInterface fun onError(msg: String) {
                                runOnUiThread { searching = false; status = "خطا در جست‌وجو؛ اینترنت را چک کن" }
                            }
                        }, "WaveSearch")
                        loadUrl("https://1music.cc/en")
                        webViewRef[0] = this
                    }
                },
                modifier = if (showVerify) Modifier.fillMaxSize().background(Color.Black).padding(top = 90.dp)
                           else Modifier.size(1.dp)
            )
            if (showVerify) {
                Column(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(18.dp)) {
                    Text("تأیید امنیتی سایت", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                    Text("یک لحظه صبر کن تا تأیید کامل شود؛ اگر کپچا آمد همان را حل کن تا جست‌وجو خودکار انجام شود.",
                        color = Muted, fontSize = 13.sp)
                    Spacer(Modifier.height(8.dp))
                    TextButton(onClick = { showVerify = false; searching = false }) {
                        Text("لغو", color = Accent2)
                    }
                }
            }

            // mini player
            AnimatedVisibility(
                visible = current != null && !showNow,
                enter = slideInVertically { it }, exit = slideOutVertically { it },
                modifier = Modifier.align(Alignment.BottomCenter)
            ) {
                if (current != null && svc != null) {
                    Column(
                        Modifier.padding(14.dp).navigationBarsPadding()
                            .clip(RoundedCornerShape(24.dp))
                            .background(Brush.horizontalGradient(listOf(Color(0xFF141414), Color(0xFF000000))))
                            .clickable { showNow = true }
                            .pointerInput(Unit) {
                                var dx = 0f; var dy = 0f
                                detectDragGestures(
                                    onDragStart = { dx = 0f; dy = 0f },
                                    onDrag = { change, drag -> change.consume(); dx += drag.x; dy += drag.y },
                                    onDragEnd = {
                                        when {
                                            dy < -70 -> showNow = true
                                            dx < -90 -> svc.step(1)
                                            dx > 90 -> svc.step(-1)
                                        }
                                    }
                                )
                            }
                            .padding(12.dp)
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            AsyncImage(
                                model = current.thumbnail, contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.size(54.dp).clip(RoundedCornerShape(14.dp)).background(Accent)
                            )
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(current.title, color = Color.White, fontWeight = FontWeight.Bold,
                                    fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(svc.lastError ?: current.artist, color = Muted, fontSize = 12.sp,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            IconButton(onClick = { svc.step(-1) }) {
                                Icon(Icons.Filled.SkipPrevious, "قبلی", tint = Color.White)
                            }
                            FilledIconButton(
                                onClick = { svc.toggle() },
                                colors = IconButtonDefaults.filledIconButtonColors(containerColor = Accent),
                                modifier = Modifier.size(52.dp)
                            ) {
                                Icon(
                                    when { svc.loading -> Icons.Filled.HourglassEmpty; svc.isPlaying -> Icons.Filled.Pause; else -> Icons.Filled.PlayArrow },
                                    "پخش", tint = Color.White, modifier = Modifier.size(28.dp)
                                )
                            }
                            IconButton(onClick = { svc.step(1) }) {
                                Icon(Icons.Filled.SkipNext, "بعدی", tint = Color.White)
                            }
                        }
                        Spacer(Modifier.height(8.dp))
                        LinearProgressIndicator(
                            progress = { if (duration > 0) position.toFloat() / duration else 0f },
                            color = Accent2, trackColor = Color.White.copy(alpha = 0.15f),
                            modifier = Modifier.fillMaxWidth().height(4.dp).clip(RoundedCornerShape(2.dp))
                        )
                    }
                }
            }

            // now playing
            AnimatedVisibility(
                visible = showNow && current != null,
                enter = slideInVertically { it }, exit = slideOutVertically { it }
            ) {
                if (current != null && svc != null) {
                    NowPlaying(
                        song = current, svc = svc, position = position, duration = duration,
                        isFav = isFav(current),
                        onClose = { showNow = false },
                        onFav = { toggleFav(current) }
                    )
                }
            }
        }
    }

    @Composable
    private fun SongRow(song: Song, isCurrent: Boolean, isFav: Boolean, isPlaying: Boolean,
                        onClick: () -> Unit, onFav: () -> Unit) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp))
                .background(if (isCurrent) Color(0xFF1C0B3D) else Card)
                .clickable { onClick() }.padding(12.dp)
        ) {
            Box {
                AsyncImage(
                    model = song.thumbnail, contentDescription = null, contentScale = ContentScale.Crop,
                    modifier = Modifier.size(56.dp).clip(RoundedCornerShape(16.dp)).background(Accent)
                )
                if (isCurrent) {
                    Box(
                        Modifier.size(56.dp).clip(RoundedCornerShape(16.dp))
                            .background(Color.Black.copy(alpha = 0.45f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(if (isPlaying) Icons.Filled.GraphicEq else Icons.Filled.Pause, null,
                            tint = Accent2, modifier = Modifier.size(28.dp))
                    }
                }
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(song.title, color = if (isCurrent) Accent2 else Color.White,
                    fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(song.artist, color = Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            IconButton(onClick = onFav) {
                Icon(if (isFav) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, "علاقه‌مندی",
                    tint = if (isFav) Color(0xFFFF4D6D) else Muted)
            }
        }
    }

    @Composable
    private fun NowPlaying(song: Song, svc: PlaybackService, position: Long, duration: Long,
                           isFav: Boolean, onClose: () -> Unit, onFav: () -> Unit) {
        var sliderPos by remember(song.title) { mutableStateOf<Float?>(null) }
        Column(
            Modifier.fillMaxSize()
                .pointerInput(Unit) {
                    var dx = 0f; var dy = 0f
                    detectDragGestures(
                        onDragStart = { dx = 0f; dy = 0f },
                        onDrag = { change, drag -> change.consume(); dx += drag.x; dy += drag.y },
                        onDragEnd = {
                            when {
                                dy > 110 -> onClose()
                                dx < -110 -> svc.step(1)
                                dx > 110 -> svc.step(-1)
                            }
                        }
                    )
                }
                .background(Bg)
                .statusBarsPadding().navigationBarsPadding()
                .padding(horizontal = 26.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onClose) {
                    Icon(Icons.Filled.KeyboardArrowDown, "بستن", tint = Color.White, modifier = Modifier.size(32.dp))
                }
                Spacer(Modifier.weight(1f))
                Text("در حال پخش", color = Muted, fontSize = 13.sp)
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onFav) {
                    Icon(if (isFav) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, "علاقه‌مندی",
                        tint = if (isFav) Color(0xFFFF4D6D) else Color.White)
                }
            }
            Spacer(Modifier.height(22.dp))
            AsyncImage(
                model = song.thumbnail, contentDescription = null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxWidth().aspectRatio(1f)
                    .clip(RoundedCornerShape(32.dp)).background(Accent)
                    .pointerInput(Unit) {
                        detectTapGestures(
                            onTap = { svc.toggle() },
                            onDoubleTap = { offset ->
                                if (offset.x < size.width / 2) svc.seekTo((svc.position - 10000).coerceAtLeast(0))
                                else svc.seekTo(svc.position + 10000)
                            }
                        )
                    }
            )
            Spacer(Modifier.height(28.dp))
            Text(song.title, color = Color.White, fontSize = 23.sp, fontWeight = FontWeight.Bold,
                maxLines = 2, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(4.dp))
            Text(svc.lastError ?: "${song.artist} · ${song.album}", color = Muted, fontSize = 15.sp,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(24.dp))
            Slider(
                value = sliderPos ?: if (duration > 0) position.toFloat() / duration else 0f,
                onValueChange = { sliderPos = it },
                onValueChangeFinished = {
                    sliderPos?.let { svc.seekTo((duration * it).toLong()) }
                    sliderPos = null
                },
                colors = SliderDefaults.colors(thumbColor = Accent2, activeTrackColor = Accent2,
                    inactiveTrackColor = Color.White.copy(alpha = 0.15f))
            )
            Row(Modifier.fillMaxWidth()) {
                Text(fmt(position), color = Muted, fontSize = 12.sp)
                Spacer(Modifier.weight(1f))
                Text(fmt(duration), color = Muted, fontSize = 12.sp)
            }
            Spacer(Modifier.height(18.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { svc.shuffle = !svc.shuffle; tick++ }) {
                    Icon(Icons.Filled.Shuffle, "شافل", tint = if (svc.shuffle) Accent2 else Muted,
                        modifier = Modifier.size(26.dp))
                }
                IconButton(onClick = { svc.step(-1) }, modifier = Modifier.size(60.dp)) {
                    Icon(Icons.Filled.SkipPrevious, "قبلی", tint = Color.White, modifier = Modifier.size(40.dp))
                }
                FilledIconButton(
                    onClick = { svc.toggle() },
                    colors = IconButtonDefaults.filledIconButtonColors(containerColor = Accent),
                    modifier = Modifier.size(80.dp)
                ) {
                    Icon(
                        when { svc.loading -> Icons.Filled.HourglassEmpty; svc.isPlaying -> Icons.Filled.Pause; else -> Icons.Filled.PlayArrow },
                        "پخش", tint = Color.White, modifier = Modifier.size(42.dp)
                    )
                }
                IconButton(onClick = { svc.step(1) }, modifier = Modifier.size(60.dp)) {
                    Icon(Icons.Filled.SkipNext, "بعدی", tint = Color.White, modifier = Modifier.size(40.dp))
                }
                IconButton(onClick = { svc.repeatMode = (svc.repeatMode + 1) % 3; tick++ }) {
                    Icon(if (svc.repeatMode == 2) Icons.Filled.RepeatOne else Icons.Filled.Repeat, "تکرار",
                        tint = if (svc.repeatMode > 0) Accent2 else Muted, modifier = Modifier.size(26.dp))
                }
            }
        }
    }

    private fun fmt(ms: Long): String {
        val s = max(0, ms / 1000)
        return String.format(Locale.ROOT, "%d:%02d", s / 60, s % 60)
    }
}
