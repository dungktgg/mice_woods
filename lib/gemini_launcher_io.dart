import 'dart:io';

/// Opens [url] in the system browser on desktop platforms without invoking a shell.
Future<bool> openExternalUrl(String url) async {
  try {
    if (Platform.isLinux) {
      final result = await Process.run('xdg-open', <String>[url]);
      return result.exitCode == 0;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('open', <String>[url]);
      return result.exitCode == 0;
    }
    if (Platform.isWindows) {
      final result = await Process.run(
        'rundll32',
        <String>['url.dll,FileProtocolHandler', url],
      );
      return result.exitCode == 0;
    }
  } catch (_) {
    return false;
  }
  return false;
}
