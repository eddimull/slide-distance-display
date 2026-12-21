package app.seventh

import android.content.Context
import android.media.AudioManager
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** The metronome's scheduled clicks (ClickEngine), while a drill has them. */
    private var clicks: ClickEngine? = null

    override fun onDestroy() {
        clicks?.close()
        clicks = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.seventh/clicks")
            .setMethodCallHandler { call, result ->
                fun pcm(name: String): ShortArray {
                    val b = call.argument<ByteArray>(name)!!
                    return ShortArray(b.size / 2) { i ->
                        ((b[2 * i].toInt() and 0xFF) or (b[2 * i + 1].toInt() shl 8)).toShort()
                    }
                }
                when (call.method) {
                    "rate" -> result.success(ClickEngine.nativeRate())
                    "start" -> {
                        clicks?.close()
                        clicks = ClickEngine(pcm("beat"), pcm("accent"), call.argument<Int>("rate")!!)
                        result.success(null)
                    }
                    "at" -> {
                        clicks?.at(call.argument<Number>("ms")!!.toLong(), call.argument<Boolean>("accent")!!)
                        result.success(null)
                    }
                    "cancelFrom" -> {
                        clicks?.cancelFrom(call.argument<Number>("ms")!!.toLong())
                        result.success(null)
                    }
                    "latency" -> result.success(clicks?.latencyMs())
                    "stop" -> {
                        clicks?.close()
                        clicks = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // The pod's button as the phone's media keys (lib/button_actions.dart):
        // they go to whichever app is playing, as a headset's would.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.seventh/media_keys")
            .setMethodCallHandler { call, result ->
                if (call.method != "send") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val code = when (call.arguments as? String) {
                    "playPause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
                    "nextTrack" -> KeyEvent.KEYCODE_MEDIA_NEXT
                    "previousTrack" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                    else -> null
                }
                if (code == null) {
                    result.error("bad_key", "Unknown media key", null)
                    return@setMethodCallHandler
                }
                val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
                audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
                result.success(null)
            }
    }
}
