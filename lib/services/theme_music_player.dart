import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../utils/app_logger.dart';

/// Plezy+: the theme music of the detail page in front (Android only, via a
/// plain MediaPlayer on the native side).
///
/// A page that is covered or closed asks to [stop]; the stop waits a moment,
/// so a page opened on top with the same theme (show → season) keeps it
/// playing instead of starting it over.
class ThemeMusicPlayer {
  ThemeMusicPlayer._();

  static const _channel = MethodChannel('plezy_plus/theme_music');
  static const _handOver = Duration(milliseconds: 1200);

  static bool get supported => Platform.isAndroid;

  static String? _currentUrl;
  static Timer? _pendingStop;
  static AppLifecycleListener? _lifecycle;

  /// Plays [url] at [volume] (0–1), or keeps it playing when it already is.
  static Future<void> play(String url, {required double volume}) async {
    if (!supported) return;
    _pendingStop?.cancel();
    _pendingStop = null;
    if (_currentUrl == url) return;
    _currentUrl = url;
    _lifecycle ??= AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed && state != AppLifecycleState.inactive) _stopNow();
      },
    );
    try {
      await _channel.invokeMethod<void>('play', {'url': url, 'volume': volume});
    } catch (error, stackTrace) {
      appLogger.w('Theme music not started', error: error, stackTrace: stackTrace);
      _currentUrl = null;
    }
  }

  /// Fades the theme out after a short hand-over delay.
  static void stop() {
    if (!supported || _currentUrl == null) return;
    _pendingStop?.cancel();
    _pendingStop = Timer(_handOver, () => _stopNow(fade: const Duration(milliseconds: 800)));
  }

  static void _stopNow({Duration fade = Duration.zero}) {
    _pendingStop?.cancel();
    _pendingStop = null;
    _currentUrl = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    unawaited(_channel.invokeMethod<void>('stop', {'fadeMs': fade.inMilliseconds}).catchError((Object _) {}));
  }
}
