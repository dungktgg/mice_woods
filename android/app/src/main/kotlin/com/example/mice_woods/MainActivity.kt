package com.example.mice_woods

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.mice_woods/native_actions"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openGemini" -> {
                        val prompt = call.argument<String>("prompt") ?: ""
                        val preferBrowser = call.argument<Boolean>("preferBrowser") ?: false
                        result.success(openGemini(prompt, preferBrowser))
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val title = call.argument<String>("title") ?: "Share Vocabulary"
                        result.success(sharePlainText(text, title))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun openGemini(prompt: String, preferBrowser: Boolean): String {
        val webUrl = "https://gemini.google.com/app?q=${Uri.encode(prompt)}"

        if (!preferBrowser) {
            val geminiSendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, prompt)
                setPackage("com.google.android.apps.bard")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (geminiSendIntent.resolveActivity(packageManager) != null) {
                try {
                    startActivity(geminiSendIntent)
                    return "gemini_app"
                } catch (_: ActivityNotFoundException) {
                    // Fall through to web fallback.
                }
            }
        }

        val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse(webUrl)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(webIntent)
            "browser"
        } catch (_: ActivityNotFoundException) {
            "clipboard_only"
        }
    }

    private fun sharePlainText(text: String, title: String): Boolean {
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        val chooser = Intent.createChooser(sendIntent, title).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(chooser)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
