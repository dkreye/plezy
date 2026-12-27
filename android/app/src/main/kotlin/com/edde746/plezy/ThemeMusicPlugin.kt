package com.edde746.plezy

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Plezy+: plays a title's theme music quietly on its detail page.
 *
 * A plain [MediaPlayer], separate from the mpv cores of video and music
 * playback, so it never contends with them. One theme at a time; `stop`
 * fades it out.
 */
class ThemeMusicPlugin :
  FlutterPlugin,
  MethodChannel.MethodCallHandler {
  private var channel: MethodChannel? = null
  private var player: MediaPlayer? = null
  private var volume = 0.3f
  private val handler = Handler(Looper.getMainLooper())

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel?.setMethodCallHandler(null)
    channel = null
    release(player)
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "play" -> {
        val url = call.argument<String>("url")
        if (url.isNullOrEmpty()) {
          result.error("ARG", "url missing", null)
          return
        }
        play(url, (call.argument<Double>("volume") ?: 0.3).toFloat().coerceIn(0f, 1f))
        result.success(null)
      }
      "stop" -> {
        stop(call.argument<Int>("fadeMs") ?: 0)
        result.success(null)
      }
      else -> result.notImplemented()
    }
  }

  private fun play(url: String, volume: Float) {
    release(player)
    this.volume = volume
    val mp = MediaPlayer()
    player = mp
    try {
      mp.setAudioAttributes(
        AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_MEDIA)
          .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
          .build()
      )
      mp.setDataSource(url)
      mp.setVolume(volume, volume)
      mp.setOnPreparedListener { if (player === it) it.start() }
      mp.setOnCompletionListener { release(it) }
      mp.setOnErrorListener { p, what, extra ->
        Log.w(TAG, "theme music error $what/$extra")
        release(p)
        true
      }
      mp.prepareAsync()
    } catch (e: Exception) {
      Log.w(TAG, "theme music not playable", e)
      release(mp)
    }
  }

  private fun stop(fadeMs: Int) {
    val mp = player ?: return
    val playing = try {
      mp.isPlaying
    } catch (_: IllegalStateException) {
      false
    }
    if (fadeMs <= 0 || !playing) {
      release(mp)
      return
    }
    val steps = 10
    val stepMs = (fadeMs / steps).toLong().coerceAtLeast(10)
    var step = 0
    val fade = object : Runnable {
      override fun run() {
        if (player !== mp) return
        step++
        val v = volume * (1f - step.toFloat() / steps)
        try {
          mp.setVolume(v, v)
        } catch (_: IllegalStateException) {
          release(mp)
          return
        }
        if (step < steps) handler.postDelayed(this, stepMs) else release(mp)
      }
    }
    handler.post(fade)
  }

  private fun release(mp: MediaPlayer?) {
    if (mp == null) return
    if (player === mp) player = null
    try {
      mp.release()
    } catch (_: Exception) {
    }
  }

  private companion object {
    const val CHANNEL = "plezy_plus/theme_music"
    const val TAG = "PlezyThemeMusic"
  }
}
