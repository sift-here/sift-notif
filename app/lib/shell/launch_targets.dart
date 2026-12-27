import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Which screen a notification or a link asked the app for. Android side:
/// `MainActivity.targetOf`, handed over by `SiftActivity` on the `sift/launch` channel.
class LaunchTargets {
  LaunchTargets([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('sift/launch');

  /// Sift Notif's permanent notification was tapped: open Notifications on
  /// Held.
  static const notif = 'notif';

  /// The evening check notification was tapped: open the daily check.
  static const check = 'notif_check';

  final MethodChannel _channel;

  /// The listener installed per channel name — shared by every instance, so a
  /// late [stop] from an older owner can't remove a newer one's handler.
  static final _installed = <String, void Function(String target)>{};

  /// The target Sift Notif was started with, once; null for a plain launch.
  Future<String?> take() async {
    try {
      return await _channel.invokeMethod<String>('takeTarget');
    } on MissingPluginException {
      return null; // tests and platforms without the Android side
    }
  }

  /// Leave Sift Notif the way Back on an app's first screen does: out of sight,
  /// still running. Without the Android side, the plain
  /// system pop.
  Future<void> leave() async {
    try {
      if (await _channel.invokeMethod<bool>('moveToBack') == true) return;
    } on MissingPluginException {
      // tests and platforms without the Android side
    } on PlatformException {
      // Android failed: the plain pop still leaves Sift Notif
    }
    await SystemNavigator.pop();
  }

  /// Targets that arrive while Sift Notif is already running.
  void listen(void Function(String target) onOpen) {
    _installed[_channel.name] = onOpen;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) {
        onOpen(call.arguments as String);
      }
    });
  }

  /// Forget every installed listener and handler (a test that failed before
  /// its `stop` must not leak into the next one).
  @visibleForTesting
  static void resetForTest([MethodChannel? channel]) {
    _installed.clear();
    (channel ?? const MethodChannel('sift/launch')).setMethodCallHandler(null);
  }

  /// Removes [onOpen]'s handler — only if it is still the installed one.
  void stop(void Function(String target) onOpen) {
    // `==`, not identical: two tear-offs of one State's method are equal.
    if (_installed[_channel.name] != onOpen) return;
    _installed.remove(_channel.name);
    _channel.setMethodCallHandler(null);
  }
}
