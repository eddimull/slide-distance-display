package app.seventh

import android.content.Context
import android.media.AudioManager
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
