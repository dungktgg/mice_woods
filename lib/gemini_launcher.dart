import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'gemini_launcher_stub.dart'
    if (dart.library.io) 'gemini_launcher_io.dart' as platform_launcher;

/// Result of launching Gemini with a prebuilt prompt.
enum GeminiLaunchStatus {
  geminiApp,
  browser,
  clipboardOnly,
}

/// Launches Gemini with a prompt and shares plain text across platforms.
class GeminiLauncher {
  static const MethodChannel _channel =
      MethodChannel('com.example.mice_woods/native_actions');

  /// Copies [prompt] to the clipboard and opens Gemini when possible.
  static Future<GeminiLaunchStatus> openGeminiWithPrompt(
    String prompt, {
    bool preferBrowser = false,
  }) async {
    await Clipboard.setData(ClipboardData(text: prompt));

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final String? outcome = await _channel.invokeMethod<String>(
          'openGemini',
          <String, dynamic>{
            'prompt': prompt,
            'preferBrowser': preferBrowser,
          },
        );
        switch (outcome) {
          case 'gemini_app':
            return GeminiLaunchStatus.geminiApp;
          case 'browser':
            return GeminiLaunchStatus.browser;
          default:
            return GeminiLaunchStatus.clipboardOnly;
        }
      } catch (_) {
        return GeminiLaunchStatus.clipboardOnly;
      }
    }

    final url = Uri.https('gemini.google.com', '/app', <String, String>{
      'q': prompt,
    }).toString();

    final opened = await platform_launcher.openExternalUrl(url);
    return opened
        ? GeminiLaunchStatus.browser
        : GeminiLaunchStatus.clipboardOnly;
  }

  /// Opens the native share sheet on Android, or copies text on other platforms.
  static Future<bool> shareText(
    String text, {
    String title = 'Share Vocabulary',
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final bool? ok = await _channel.invokeMethod<bool>(
          'shareText',
          <String, dynamic>{
            'text': text,
            'title': title,
          },
        );
        if (ok == true) return true;
      } catch (_) {
        // Fallback to clipboard below.
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }
}
