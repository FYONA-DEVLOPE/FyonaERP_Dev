import 'package:webview_windows/webview_windows.dart';

/// WebView2 on the computer starts a video only after a click inside the
/// page itself; the tutorials' player is driven by the app's own buttons,
/// so the environment is told to allow it. It can be set once, before the
/// first web view of the session — every web view of the app calls this
/// first (owner 22-12c).
Future<void>? _env;

Future<void> ensureDeskWebviewEnv() => _env ??= () async {
      try {
        await WebviewController.initializeEnvironment(additionalArguments: '--autoplay-policy=no-user-gesture-required');
      } catch (_) {
        // Already initialized, or no WebView2 runtime: the caller finds out.
      }
    }();
