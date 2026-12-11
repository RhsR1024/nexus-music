package com.nexusmusic.nexusnative

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.URI
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min

/**
 * 1:1 Android parity implementation of iOS NativePlaybackEngine.swift.
 * Single main-thread authority owning ExoPlayer, C++20 JNI AudioDSP (10-band EQ + 32-band FFT),
 * AudioCache, PlaybackSleepTimer, 20ms fade in/out, listening telemetry, and MediaSession metadata.
 */
@UnstableApi
internal class NativePlaybackEngine private constructor(private val appContext: Context) {
  companion object {
    @Volatile private var instance: NativePlaybackEngine? = null

    fun getInstance(context: Context): NativePlaybackEngine {
      return instance ?: synchronized(this) {
        instance ?: NativePlaybackEngine(context.applicationContext).also { instance = it }
      }
    }
  }

  private val mainHandler = Handler(Looper.getMainLooper())
  private val bgExecutor = Executors.newCachedThreadPool()
  private val httpClient = OkHttpClient.Builder()
    .connectTimeout(20, TimeUnit.SECONDS)
    .readTimeout(30, TimeUnit.SECONDS)
    .followRedirects(true)
    .build()

  val audioCache = AudioCache(File(appContext.cacheDir, "NexusAudio"))
  private val dsp = NexusAudioDSP()
  private val dspProcessor = NexusDspAudioProcessor(dsp)

  @Volatile private var emitCallback: ((String, Map<String, Any>) -> Unit)? = null
  private var exoPlayer: ExoPlayer? = null

  @Volatile private var generation = 0
  private var entryId = ""
  private var systemItemId = ""
  private var systemFavorite = false
  private var wantsPlay = false
  private var playbackRate = 1.0f
  private var targetVolume = 1.0f
  private var mixWithOthers = false
  private var fadeEnabled = false
  private var fadeDurationMs = 500
  private var fadeGeneration = 0
  private var fadeRunnable: Runnable? = null
  private var isFadingOutStop = false
  private var fadingOutCacheKey: String? = null
  private var mediaInstalled = false

  private var systemLyricLine: String? = null
  private var systemLyricPosition = "artist"
  private var systemArtworkBytes: ByteArray? = null
  private var artworkRevision = 0

  private var metadataTitle = "音枢"
  private var metadataArtist = ""
  private var metadataAlbum = ""

  private var cacheKey: String? = null
  private var cachedPlayback = false
  private var originalPayloadJson: String? = null
  private var originalPayloadObj: JSONObject? = null
  private var knownDuration = 0.0
  private var initialPosition = 0.0
  private var initialSeekPending = false
  private var reportedReady = false
  private var eqEnabled = false
  private var eqGains = List(10) { 0.0 }
  private var eqPreampDB = 0.0
  private var spectrumEnabled = true
  private var backgroundProgressEnabled = false
  private var appForeground = true
  private var progressRunning = false
  private var spectrumRunning = false
  private var listeningRunning = false
  private var prefetchRunnable: Runnable? = null
  @Volatile private var activePrefetchCall: okhttp3.Call? = null
  private val inflightPrefetchKeys = java.util.Collections.synchronizedSet(mutableSetOf<String>())

  private var listeningSession = UUID.randomUUID().toString()
  private var listenedSeconds = 0.0
  private var listeningClockSec = SystemClock.elapsedRealtime() / 1000.0
  private var wasActuallyPlaying = false

  private val sleepTimer = PlaybackSleepTimer(
    changed = { body -> emit("sleep", body) },
    expired = { remotePause() }
  )

  private fun desiredProgressIntervalMs(): Long {
    val p = exoPlayer
    val active = p != null && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop && (p.isPlaying || wantsPlay)
    if (!active) return 0L
    if (appForeground) return 250L
    if (backgroundProgressEnabled) return 500L
    return 0L
  }

  private val progressTicker = object : Runnable {
    override fun run() {
      val interval = desiredProgressIntervalMs()
      if (interval <= 0L) {
        progressRunning = false
        return
      }
      val p = exoPlayer
      if (p != null && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop && p.isPlaying) {
        report("progress")
      }
      mainHandler.postDelayed(this, interval)
    }
  }

  private val listeningTicker = object : Runnable {
    override fun run() {
      val p = exoPlayer
      if (p != null && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop && p.isPlaying) {
        report("listening")
        mainHandler.postDelayed(this, 20_000L)
      } else {
        listeningRunning = false
      }
    }
  }

  private val spectrumTicker = object : Runnable {
    override fun run() {
      val p = exoPlayer
      if (p != null && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop && p.isPlaying && spectrumEnabled && appForeground) {
        val snap = dsp.snapshot().toMutableMap()
        snap["entryId"] = entryId
        snap["generation"] = generation
        emit("spectrum", snap)
        mainHandler.postDelayed(this, 100L)
      } else {
        spectrumRunning = false
      }
    }
  }

  private fun syncTickers() {
    val p = exoPlayer
    val playing = p != null && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop && p.isPlaying

    val progMs = desiredProgressIntervalMs()
    if (progMs > 0L) {
      if (!progressRunning) {
        progressRunning = true
        mainHandler.postDelayed(progressTicker, progMs)
      }
    } else if (progressRunning) {
      progressRunning = false
      mainHandler.removeCallbacks(progressTicker)
    }

    val wantSpec = playing && spectrumEnabled && appForeground
    dsp.setSpectrumActive(spectrumEnabled && appForeground)
    if (wantSpec) {
      if (!spectrumRunning) {
        spectrumRunning = true
        mainHandler.postDelayed(spectrumTicker, 100L)
      }
    } else if (spectrumRunning) {
      spectrumRunning = false
      mainHandler.removeCallbacks(spectrumTicker)
    }

    if (playing) {
      if (!listeningRunning) {
        listeningRunning = true
        mainHandler.postDelayed(listeningTicker, 20_000L)
      }
    } else if (listeningRunning) {
      listeningRunning = false
      mainHandler.removeCallbacks(listeningTicker)
    }
  }

  fun attachEmitter(callback: ((String, Map<String, Any>) -> Unit)?) {
    emitCallback = callback
  }

  fun hasActiveEntry(): Boolean = entryId.isNotEmpty() && systemItemId.isNotEmpty()

  fun getOrCreatePlayer(): ExoPlayer {
    exoPlayer?.let { return it }
    val renderersFactory = object : DefaultRenderersFactory(appContext) {
      override fun buildAudioSink(
        context: Context,
        enableFloatOutput: Boolean,
        enableAudioTrackPlaybackParams: Boolean
      ): AudioSink {
        return DefaultAudioSink.Builder(context)
          .setEnableFloatOutput(enableFloatOutput)
          .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
          .setAudioProcessors(arrayOf(dspProcessor))
          .build()
      }
    }
    val attrs = AudioAttributes.Builder()
      .setUsage(C.USAGE_MEDIA)
      .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
      .build()

    val player = ExoPlayer.Builder(appContext, renderersFactory)
      .setAudioAttributes(attrs, !mixWithOthers)
      .setHandleAudioBecomingNoisy(true)
      .build()

    player.addListener(object : Player.Listener {
      override fun onPlaybackStateChanged(playbackState: Int) {
        if (entryId.isEmpty() || !mediaInstalled || isFadingOutStop) return
        when (playbackState) {
          Player.STATE_READY -> {
            val durMs = player.duration
            if (durMs != C.TIME_UNSET && durMs > 0L) {
              knownDuration = durMs / 1000.0
            }
            if (!reportedReady) {
              reportedReady = true
              report("ready", mapOf("cached" to cachedPlayback))
              if (initialSeekPending && initialPosition > 0.0) {
                initialSeekPending = false
                val targetMs = if (knownDuration > 0.0) {
                  (min(initialPosition, knownDuration) * 1000.0).toLong()
                } else {
                  (initialPosition * 1000.0).toLong()
                }
                player.seekTo(targetMs)
              } else {
                initialSeekPending = false
              }
              if (wantsPlay) startPlaybackWithFade()
            } else {
              report("status")
            }
          }
          Player.STATE_BUFFERING -> report("status")
          Player.STATE_ENDED -> {
            if (!sleepTimer.ended(entryId)) {
              report("ended")
            }
          }
          Player.STATE_IDLE -> Unit
        }
      }

      override fun onIsPlayingChanged(isPlaying: Boolean) {
        syncTickers()
        if (entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop) {
          report("status")
        }
      }

      override fun onPlayerError(error: PlaybackException) {
        if (entryId.isEmpty() || !mediaInstalled) return
        if (retryCorruptCache()) return
        wantsPlay = false
        player.pause()
        invalidateCachedPlayback()
        report("error")
      }
    })

    player.volume = targetVolume
    player.playbackParameters = PlaybackParameters(playbackRate)
    exoPlayer = player
    return player
  }

  private fun ensureMediaServiceStarted() {
    try {
      val intent = Intent(appContext, NexusMediaPlaybackService::class.java)
      appContext.startService(intent)
    } catch (_: Throwable) {
      // MediaSessionService promotes itself to foreground via Media3 notification provider
      // whenever active playback runs; if background-start restrictions block startService
      // while app is backgrounded, ExoPlayer still continues in-process.
    }
  }

  fun handleSystemCommand(action: String, seconds: Double? = null, favorite: Boolean? = null) {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      mainHandler.post { handleSystemCommand(action, seconds, favorite) }
      return
    }
    if (!hasActiveEntry()) return
    if (action == "pause" || (action == "toggle" && wantsPlay)) {
      remotePause()
      return
    }
    if (action == "play" || action == "toggle") {
      play(entryId, generation)
    }
    if (action == "seek") {
      if (seconds == null || !seconds.isFinite() || seconds < 0.0) return
      seek(seconds, entryId, generation)
    }
    val body = mutableMapOf<String, Any>(
      "action" to (if (action == "toggle") "play" else action),
      "entryId" to entryId,
      "itemID" to systemItemId,
      "generation" to generation
    )
    if (action == "seek" && seconds != null) body["seconds"] = seconds
    if (action == "favorite" && favorite != null) body["favorite"] = favorite
    emit("remote", body)
  }

  fun load(json: String, id: String, newGeneration: Int) {
    if (newGeneration < generation) return
    sleepTimer.trackChanged(id)
    stop(newGeneration, preservingSleep = true)
    entryId = id
    mediaInstalled = false
    listeningSession = UUID.randomUUID().toString()
    listenedSeconds = 0.0
    listeningClockSec = SystemClock.elapsedRealtime() / 1000.0
    wasActuallyPlaying = false

    val obj = try {
      JSONObject(json)
    } catch (_: Throwable) {
      report("error")
      return
    }
    val rawUrl = obj.optString("url", "")
    val parsedUri = try {
      URI(rawUrl)
    } catch (_: Throwable) {
      null
    }
    val scheme = parsedUri?.scheme?.lowercase() ?: ""
    if (rawUrl.isEmpty() || scheme !in setOf("http", "https", "file", "content")) {
      report("error")
      return
    }

    originalPayloadJson = json
    originalPayloadObj = obj
    systemItemId = obj.optString("systemItemID", "$newGeneration:$id")
    systemFavorite = obj.optBoolean("systemFavorite", false)

    val meta = obj.optJSONObject("metadata")
    metadataTitle = meta?.optString("title", "音枢")?.ifBlank { "音枢" } ?: "音枢"
    metadataArtist = meta?.optString("artist", "") ?: ""
    metadataAlbum = meta?.optString("album", "") ?: ""

    val startPos = obj.optDouble("startPosition", 0.0)
    initialPosition = if (startPos.isFinite() && startPos >= 0.0) startPos else 0.0
    initialSeekPending = true
    reportedReady = false
    knownDuration = 0.0

    val reqCacheKey = obj.optString("cacheKey", "").ifBlank { null }
    cacheKey = reqCacheKey
    if (reqCacheKey != null) audioCache.retain(reqCacheKey)

    val skipCache = obj.optBoolean("skipCache", false)
    val cachedFile = if (skipCache || reqCacheKey == null) null else audioCache.hit(reqCacheKey)
    if (obj.optBoolean("cacheOnly", false) && cachedFile == null) {
      report("error")
      return
    }
    cachedPlayback = cachedFile != null

    val headers = mutableMapOf<String, String>()
    val hdrObj = obj.optJSONObject("headers")
    if (hdrObj != null) {
      val keys = hdrObj.keys()
      while (keys.hasNext()) {
        val k = keys.next()
        hdrObj.optString(k)?.let { headers[k] = it }
      }
    }

    val player = getOrCreatePlayer()
    dsp.configure(eqEnabled, eqGains, eqPreampDB)

    val mediaUri = if (cachedFile != null) Uri.fromFile(cachedFile) else Uri.parse(rawUrl)
    val mediaItem = MediaItem.Builder()
      .setUri(mediaUri)
      .setMediaId(systemItemId)
      .setMediaMetadata(buildMediaMetadata())
      .build()

    val okFactory = OkHttpDataSource.Factory(httpClient).apply {
      if (headers.isNotEmpty()) setDefaultRequestProperties(headers)
    }
    val dataSourceFactory = DefaultDataSource.Factory(appContext, okFactory)
    val mediaSource = DefaultMediaSourceFactory(dataSourceFactory).createMediaSource(mediaItem)

    val installSource = {
      if (generation == newGeneration && entryId == id) {
        cancelFade()
        releaseFadingOutResources()
        mediaInstalled = true
        player.volume = if (fadeEnabled && fadeDurationMs >= 100 && targetVolume > 0f) 0f else targetVolume
        player.setMediaSource(mediaSource)
        player.prepare()
        if (fadeEnabled && fadeDurationMs >= 100 && targetVolume > 0f) {
          player.playWhenReady = false
        } else {
          player.playWhenReady = wantsPlay
        }
      }
    }
    if (isFadingOutStop && player.isPlaying && player.volume > 0.03f) {
      val startVol = player.volume
      fadeRunnable?.let { mainHandler.removeCallbacks(it) }
      fadeRunnable = null
      fadeGeneration += 1
      val token = fadeGeneration
      val steps = 7
      var step = 0
      val tail = object : Runnable {
        override fun run() {
          if (fadeGeneration != token || generation != newGeneration || entryId != id) return
          step++
          val rem = max(0f, 1f - step.toFloat() / steps.toFloat())
          player.volume = startVol * rem * rem
          if (step >= steps) {
            fadeRunnable = null
            isFadingOutStop = false
            player.pause()
            installSource()
          } else {
            mainHandler.postDelayed(this, 20L)
          }
        }
      }
      fadeRunnable = tail
      mainHandler.postDelayed(tail, 20L)
    } else {
      installSource()
    }

    // Opportunistically cache remote non-HLS tracks into AudioCache in background after playback settles
    // (cancelling superseded track prefetches so rapid skipping never stacks parallel downloads).
    cancelPendingPrefetch()
    if (cachedFile == null && reqCacheKey != null && (scheme == "http" || scheme == "https") && !rawUrl.contains(".m3u8", true)) {
      val prefetchGen = newGeneration
      val runnable = Runnable {
        prefetchRunnable = null
        if (generation == prefetchGen && entryId == id && wantsPlay) {
          prefetchToAudioCache(reqCacheKey, rawUrl, headers, prefetchGen)
        }
      }
      prefetchRunnable = runnable
      mainHandler.postDelayed(runnable, 3500L)
    }
  }

  private fun cancelPendingPrefetch() {
    prefetchRunnable?.let { mainHandler.removeCallbacks(it) }
    prefetchRunnable = null
    activePrefetchCall?.cancel()
    activePrefetchCall = null
  }

  private fun prefetchToAudioCache(key: String, url: String, headers: Map<String, String>, prefetchGen: Int) {
    if (!inflightPrefetchKeys.add(key)) return
    bgExecutor.execute {
      try {
        if (generation != prefetchGen || audioCache.hit(key) != null) return@execute
        val (tmp, epoch) = audioCache.beginTempFile()
        try {
          val reqBuilder = Request.Builder().url(url)
          headers.forEach { (k, v) -> reqBuilder.header(k, v) }
          val call = httpClient.newCall(reqBuilder.build())
          activePrefetchCall = call
          call.execute().use { resp ->
            if (!resp.isSuccessful) {
              tmp.delete()
              return@execute
            }
            val body = resp.body ?: run { tmp.delete(); return@execute }
            val mime = resp.header("Content-Type")
            val len = body.contentLength()
            val maxLimit = (audioCache.statistics()["limitBytes"] as? Long) ?: (256L * 1024L * 1024L)
            if (len > maxLimit) {
              tmp.delete()
              return@execute
            }
            var written = 0L
            FileOutputStream(tmp).use { out ->
              val buf = ByteArray(16_384)
              body.byteStream().use { input ->
                while (true) {
                  if (generation != prefetchGen) {
                    tmp.delete()
                    return@execute
                  }
                  val n = input.read(buf)
                  if (n <= 0) break
                  written += n
                  if (written > maxLimit) {
                    tmp.delete()
                    return@execute
                  }
                  out.write(buf, 0, n)
                }
              }
            }
            audioCache.commitTempFile(key, tmp, epoch, mime)
          }
        } catch (_: Throwable) {
          tmp.delete()
        }
      } finally {
        inflightPrefetchKeys.remove(key)
      }
    }
  }

  fun play(id: String, newGeneration: Int) {
    if (newGeneration != generation || entryId != id) return
    wantsPlay = true
    ensureMediaServiceStarted()
    val player = getOrCreatePlayer()
    if (mediaInstalled && !isFadingOutStop) {
      if (player.playbackState == Player.STATE_READY && !initialSeekPending) {
        startPlaybackWithFade()
      } else if (!(fadeEnabled && fadeDurationMs >= 100 && targetVolume > 0f)) {
        player.playWhenReady = true
      }
    }
    syncTickers()
    report("status")
  }

  fun pause(newGeneration: Int, immediate: Boolean = false) {
    if (newGeneration < generation) return
    generation = newGeneration
    wantsPlay = false
    cancelFade()
    val player = exoPlayer
    if (player != null && !immediate && fadeEnabled && fadeDurationMs >= 100 && player.isPlaying) {
      val startVol = player.volume
      val steps = max(1, fadeDurationMs / 20)
      var currentStep = 0
      val token = fadeGeneration
      val runnable = object : Runnable {
        override fun run() {
          if (fadeGeneration != token || wantsPlay) return
          currentStep++
          val ratio = max(0f, 1f - currentStep.toFloat() / steps.toFloat())
          player.volume = startVol * ratio * ratio
          if (currentStep >= steps) {
            fadeRunnable = null
            player.pause()
            player.volume = targetVolume
            syncTickers()
            report("paused")
          } else {
            mainHandler.postDelayed(this, 20L)
          }
        }
      }
      fadeRunnable = runnable
      mainHandler.postDelayed(runnable, 20L)
      return
    }
    player?.pause()
    player?.volume = targetVolume
    syncTickers()
    report("paused")
  }

  private fun remotePause() {
    val id = entryId
    val itemID = systemItemId
    pause(generation + 1, immediate = true)
    emit("remote", mapOf("action" to "pause", "generation" to generation, "entryId" to id, "itemID" to itemID))
  }

  private fun releaseFadingOutResources() {
    isFadingOutStop = false
    fadingOutCacheKey?.let { audioCache.release(it) }
    fadingOutCacheKey = null
  }

  fun stop(newGeneration: Int, preservingSleep: Boolean = false) {
    if (newGeneration < generation) return
    if (entryId.isNotEmpty()) report("stopped")
    if (!preservingSleep) sleepTimer.trackChanged("")
    cancelPendingPrefetch()
    generation = newGeneration
    wantsPlay = false
    val player = exoPlayer
    val shouldSmoothFadeOut = !preservingSleep && fadeEnabled && fadeDurationMs >= 100 && player != null && player.isPlaying && player.volume > 0.01f
    if (shouldSmoothFadeOut) {
      fadeRunnable?.let { mainHandler.removeCallbacks(it) }
      fadeRunnable = null
      fadeGeneration += 1
      releaseFadingOutResources()
      fadingOutCacheKey = cacheKey
      cacheKey = null
      isFadingOutStop = true
      val startVol = player!!.volume
      val outMs = min(fadeDurationMs, 600)
      val steps = max(1, outMs / 20)
      var currentStep = 0
      val token = fadeGeneration
      val runnable = object : Runnable {
        override fun run() {
          if (fadeGeneration != token) return
          currentStep++
          val rem = max(0f, 1f - currentStep.toFloat() / steps.toFloat())
          player.volume = startVol * rem * rem
          if (currentStep >= steps) {
            fadeRunnable = null
            player.stop()
            player.clearMediaItems()
            releaseFadingOutResources()
            player.volume = targetVolume
          } else {
            mainHandler.postDelayed(this, 20L)
          }
        }
      }
      fadeRunnable = runnable
      mainHandler.postDelayed(runnable, 20L)
    } else if (preservingSleep && isFadingOutStop) {
      cacheKey?.let { audioCache.release(it) }
      cacheKey = null
    } else {
      cancelFade(restoreVolume = true)
      exoPlayer?.stop()
      exoPlayer?.clearMediaItems()
      cacheKey?.let { audioCache.release(it) }
      cacheKey = null
    }
    cachedPlayback = false
    originalPayloadJson = null
    originalPayloadObj = null
    entryId = ""
    systemItemId = ""
    systemFavorite = false
    systemArtworkBytes = null
    systemLyricLine = null
    artworkRevision += 1
    knownDuration = 0.0
    initialPosition = 0.0
    initialSeekPending = false
    reportedReady = false
    mediaInstalled = false
    syncTickers()
  }

  fun seek(seconds: Double, id: String, newGeneration: Int) {
    if (!seconds.isFinite() || seconds < 0.0 || id != entryId || newGeneration != generation) return
    val player = exoPlayer ?: return
    val durSec = if (player.duration != C.TIME_UNSET && player.duration > 0L) player.duration / 1000.0 else knownDuration
    val clamped = if (durSec > 0.0) min(seconds, durSec) else seconds
    player.seekTo((clamped * 1000.0).toLong())
    report("seek")
  }

  fun configureVolume(value: Double) {
    if (!value.isFinite()) return
    targetVolume = value.coerceIn(0.0, 1.0).toFloat()
    if (fadeRunnable == null) exoPlayer?.volume = targetVolume
  }

  fun configureRate(value: Double) {
    if (!value.isFinite()) return
    playbackRate = value.coerceIn(0.5, 3.0).toFloat()
    exoPlayer?.playbackParameters = PlaybackParameters(playbackRate)
  }

  fun configureMixWithOthers(enabled: Boolean) {
    mixWithOthers = enabled
    val attrs = AudioAttributes.Builder()
      .setUsage(C.USAGE_MEDIA)
      .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
      .build()
    exoPlayer?.setAudioAttributes(attrs, !enabled)
  }

  fun configureFade(enabled: Boolean, durationMs: Int) {
    fadeEnabled = enabled
    fadeDurationMs = durationMs.coerceIn(100, 3000)
  }

  fun configureSleep(seconds: Double, finishCurrent: Boolean): Map<String, Any> {
    if (finishCurrent && entryId.isEmpty()) return sleepTimer.snapshot()
    sleepTimer.set(if (finishCurrent) 0.0 else seconds, if (finishCurrent) entryId else null)
    return sleepTimer.snapshot()
  }

  fun sleepSnapshot(): Map<String, Any> = sleepTimer.snapshot()

  fun configureEQ(enabled: Boolean, gains: List<Double>, preampDB: Double) {
    if (!preampDB.isFinite() || gains.size != 10 || gains.any { !it.isFinite() }) return
    eqEnabled = enabled
    eqPreampDB = preampDB.coerceIn(-12.0, 12.0)
    eqGains = gains.map { it.coerceIn(-12.0, 12.0) }
    dsp.configure(eqEnabled, eqGains, eqPreampDB)
  }

  fun setSpectrumEnabled(enabled: Boolean) {
    if (spectrumEnabled == enabled) return
    spectrumEnabled = enabled
    syncTickers()
  }

  fun setBackgroundProgressEnabled(enabled: Boolean) {
    if (backgroundProgressEnabled == enabled) return
    backgroundProgressEnabled = enabled
    syncTickers()
  }

  fun setAppForeground(foreground: Boolean) {
    if (appForeground == foreground) return
    val returning = foreground && !appForeground
    appForeground = foreground
    syncTickers()
    if (returning && entryId.isNotEmpty() && mediaInstalled && !isFadingOutStop) {
      report("progress")
    }
  }

  fun setSystemFavorite(favorite: Boolean, itemId: String) {
    if (itemId.isEmpty() || itemId != systemItemId) return
    systemFavorite = favorite
  }

  fun setSystemLyricLine(line: String?, position: String, itemId: String) {
    if (itemId.isEmpty() || itemId != systemItemId) return
    val trimmed = line?.trim().orEmpty()
    systemLyricLine = trimmed.ifEmpty { null }
    systemLyricPosition = if (position == "title") "title" else "artist"
    refreshMediaItemMetadata()
  }

  fun setSystemArtwork(raw: String, itemId: String) {
    if (itemId.isEmpty() || itemId != systemItemId) return
    artworkRevision += 1
    val rev = artworkRevision
    systemArtworkBytes = null
    refreshMediaItemMetadata()
    val parsed = Uri.parse(raw)
    if (parsed.scheme != "file") return
    val file = File(parsed.path ?: return)
    bgExecutor.execute {
      if (!file.isFile || file.length() <= 0L || file.length() > 8L * 1024L * 1024L) return@execute
      val bytes = try {
        file.readBytes()
      } catch (_: Throwable) {
        return@execute
      }
      mainHandler.post {
        if (systemItemId == itemId && artworkRevision == rev) {
          systemArtworkBytes = bytes
          refreshMediaItemMetadata()
        }
      }
    }
  }

  private fun buildMediaMetadata(): MediaMetadata {
    var title = metadataTitle
    var artist = metadataArtist
    val p = exoPlayer
    if (wantsPlay && p?.isPlaying == true && !systemLyricLine.isNullOrEmpty()) {
      if (systemLyricPosition == "title") title = systemLyricLine!! else artist = systemLyricLine!!
    }
    val builder = MediaMetadata.Builder()
      .setTitle(title)
      .setDisplayTitle(title)
      .setSubtitle(artist)
      .setArtist(artist)
      .setAlbumTitle(metadataAlbum)
    systemArtworkBytes?.let { bytes ->
      builder.setArtworkData(bytes, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
    }
    return builder.build()
  }

  private fun refreshMediaItemMetadata() {
    val player = exoPlayer ?: return
    if (player.mediaItemCount == 0 || entryId.isEmpty()) return
    val current = player.currentMediaItem ?: return
    val updated = current.buildUpon().setMediaMetadata(buildMediaMetadata()).build()
    player.replaceMediaItem(player.currentMediaItemIndex, updated)
  }

  private fun cancelFade(restoreVolume: Boolean = false) {
    fadeRunnable?.let { mainHandler.removeCallbacks(it) }
    fadeRunnable = null
    fadeGeneration += 1
    if (isFadingOutStop) {
      isFadingOutStop = false
      exoPlayer?.pause()
      releaseFadingOutResources()
    }
    if (restoreVolume) exoPlayer?.volume = targetVolume
  }

  private fun startPlaybackWithFade() {
    cancelFade()
    val player = exoPlayer ?: return
    player.playbackParameters = PlaybackParameters(playbackRate)
    if (fadeEnabled && fadeDurationMs >= 100 && targetVolume > 0f) {
      val steps = max(1, fadeDurationMs / 20)
      var currentStep = 0
      val token = fadeGeneration
      player.volume = 0f
      player.play()
      val runnable = object : Runnable {
        override fun run() {
          if (fadeGeneration != token || !wantsPlay) return
          currentStep++
          val ratio = min(1f, currentStep.toFloat() / steps.toFloat())
          player.volume = targetVolume * ratio * ratio
          if (currentStep >= steps) {
            fadeRunnable = null
            player.volume = targetVolume
          } else {
            mainHandler.postDelayed(this, 20L)
          }
        }
      }
      fadeRunnable = runnable
      mainHandler.postDelayed(runnable, 20L)
    } else {
      player.volume = targetVolume
      player.play()
    }
    syncTickers()
    report("progress")
  }

  private fun retryCorruptCache(): Boolean {
    val payloadObj = originalPayloadObj ?: return false
    if (!cachedPlayback) return false
    invalidateCachedPlayback()
    payloadObj.put("skipCache", true)
    val resume = wantsPlay
    val id = entryId
    val gen = generation
    load(payloadObj.toString(), id, gen)
    if (resume) play(id, gen)
    return true
  }

  private fun invalidateCachedPlayback() {
    if (cachedPlayback) {
      cacheKey?.let { audioCache.invalidate(it) }
    }
    cachedPlayback = false
  }

  private fun report(kind: String, extra: Map<String, Any> = emptyMap()) {
    val nowSec = SystemClock.elapsedRealtime() / 1000.0
    if (wasActuallyPlaying) {
      listenedSeconds += max(0.0, nowSec - listeningClockSec)
    }
    listeningClockSec = nowSec
    val p = exoPlayer
    val validCurrent = p != null && mediaInstalled && !isFadingOutStop
    val isPlaying = validCurrent && p?.isPlaying == true
    val isBuffering = validCurrent && p?.playbackState == Player.STATE_BUFFERING
    wasActuallyPlaying = isPlaying && wantsPlay && kind !in setOf("ended", "stopped", "error")

    val posSec = if (validCurrent) {
      p?.currentPosition?.takeIf { it >= 0L }?.let { it / 1000.0 } ?: initialPosition
    } else {
      initialPosition
    }
    val itemDurSec = if (validCurrent) {
      p?.duration?.takeIf { it != C.TIME_UNSET && it > 0L }?.let { it / 1000.0 } ?: 0.0
    } else {
      0.0
    }
    val duration = if (itemDurSec > 0.0) itemDurSec else knownDuration

    val payload = mutableMapOf<String, Any>(
      "kind" to kind,
      "entryId" to entryId,
      "generation" to generation,
      "position" to posSec,
      "duration" to duration,
      "playing" to isPlaying,
      "buffering" to isBuffering,
      "listeningSession" to listeningSession,
      "listenedMs" to (listenedSeconds * 1000.0)
    )
    payload.putAll(extra)
    emit("playback", payload)
  }

  private fun emit(event: String, body: Map<String, Any>) {
    emitCallback?.invoke(event, body)
  }
}
