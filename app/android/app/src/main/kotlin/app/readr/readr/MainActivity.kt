package app.readr.readr

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Passes text shared to readr from other apps (a web page from the
 * browser's share sheet) to Flutter, which saves it as an article.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "readr/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "initial") result.success(takeShared(intent)) else result.notImplemented()
            }
        }
    }

    // launchMode singleTask: a share while readr runs arrives here instead
    // of starting a second copy of the app.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val text = takeShared(intent) ?: return
        channel?.invokeMethod("shared", text)
    }

    /** The shared text, handed out once so it is not saved twice. */
    private fun takeShared(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        intent.removeExtra(Intent.EXTRA_TEXT)
        return text
    }
}
