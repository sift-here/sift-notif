import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_notes.dart';
import 'notif_widgets.dart';

/// Permissions: what Android must allow for Sift Notif to work, a line
/// each with its state. What is missing says why, and the button at the bottom
/// opens the page that fixes the first of them. Re-checked on coming back.
class NotifSetupScreen extends StatefulWidget {
  const NotifSetupScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<NotifSetupScreen> createState() => _NotifSetupScreenState();
}

class _NotifSetupScreenState extends State<NotifSetupScreen> {
  NotifStatus? _status;
  bool _failed = false;
  bool _testing = false;

  /// The last test: received, and when; null before the first.
  ({bool received, int at})? _test;
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: _load,
    onHide: _stopLooking,
  );

  NotifSource get _source => widget.source;

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
    _load();
  }

  /// Android connects Sift Notif a moment after access is given or Sift Notif
  /// starts: it looks again each second, and says "off" only once the gap has
  /// lasted ([NotifHomeScreen.stoppedAfter]'s 5 seconds). After that, every 5
  /// seconds, so the page turns right by itself.
  static const _patience = 5;
  int _looks = 0;
  Timer? _again;

  void _stopLooking() {
    _again?.cancel();
    _again = null;
  }

  void _lookAgain() {
    final s = _status;
    // Counted anew when access comes back on, not on every return to the page.
    if (s == null || !s.accessGranted || s.listenerConnected) {
      _stopLooking();
      _looks = 0;
      return;
    }
    if (_again != null || !siftInSight) return;
    _again = Timer(Duration(seconds: _looks < _patience ? 1 : 5), () {
      _again = null;
      _looks++;
      _load();
    });
  }

  @override
  void dispose() {
    _stopLooking();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Sift Notif's own notifications (Android 13+ asks; the evening check and
  /// Test need them). null: couldn't be read — then nothing is said about it.
  bool? _ownAllowed;

  Future<void> _load() async {
    try {
      final s = await _source.status();
      bool? own;
      try {
        own = (await _source.checkStatus()).notifAllowed;
      } catch (_) {
        own = null;
      }
      if (!mounted) return;
      setState(() {
        _status = s;
        _ownAllowed = own;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
    _lookAgain();
  }

  Future<void> _call(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) showLine(context, 'Could not open that setting');
      return;
    }
    await _load();
  }

  /// Posts Sift Notif's test notification and waits up to 5 s for the listener
  /// to report seeing it.
  Future<void> _runTest() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _test = null;
    });
    final tapped = DateTime.now().millisecondsSinceEpoch;
    var received = false;
    try {
      await _source.postTest();
      for (var i = 0; i < 10 && !received; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final s = await _source.status();
        if (!mounted) return;
        _status = s;
        final seen = s.testSeenAt;
        received = seen != null && seen > tapped;
      }
    } catch (_) {
      received = false;
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _test = (received: received, at: DateTime.now().millisecondsSinceEpoch);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Permissions')),
        body: _failed
            ? CannotLoad(title: 'Cannot load the permissions', onRetry: _load)
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final fix = _fix(s);
    return Scaffold(
      appBar: AppBar(title: const Text('Permissions')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: _rows(context, s),
            ),
          ),
          if (fix != null)
            Foot(
              children: [
                FilledButton.icon(
                  key: const ValueKey('perm-fix'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 56),
                  ),
                  onPressed: () => _call(fix.act),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(fix.label, textAlign: TextAlign.center),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// The first thing that is missing, and what opens it.
  ({String label, Future<void> Function() act})? _fix(NotifStatus s) {
    if (!s.accessGranted) {
      return (
        label: 'Open phone settings',
        act: _source.openNotificationAccess,
      );
    }
    if (!s.batteryUnrestricted) {
      return (
        label: 'Remove battery limits',
        act: _source.requestBatteryUnrestricted,
      );
    }
    return null;
  }

  List<Widget> _rows(BuildContext context, NotifStatus s) {
    final look = Look.of(context);
    final works = s.accessGranted && s.listenerConnected;
    final waiting = s.accessGranted && !works && _looks < _patience;
    final last = s.lastEventAt;
    final lastLine = last == null
        ? 'No notification seen yet'
        : 'Last notification: ${stamp(last)}';
    final own = _ownAllowed;
    final test = _test;
    final testLine = switch (test) {
      _ when _testing => 'Waiting for the test notification…',
      (received: true, :final at) => 'Received ${clock(at)}',
      // Shown even when they are off: a blocked evening-check channel alone
      // doesn't stop the test.
      (received: false, at: _) when own == false =>
        'Not received. $siftNotif’s own notifications are off',
      (received: false, at: _) =>
        'Not received. Look at the lines above, then test again',
      null when !s.accessGranted => 'Switch notification access on first',
      null when waiting => null,
      null when !s.listenerConnected =>
        'Nothing reaches $siftNotif yet. Test, or switch its access off, then on',
      null => null,
    };
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageSide),
        child: Semantics(
          header: true,
          child: Text(
            works && s.batteryUnrestricted
                ? 'All set'
                : works
                ? '$siftNotif is on'
                : waiting
                ? 'One moment'
                : '$siftNotif is off',
            key: const ValueKey('setup-head'),
            style: serif(28, 36).copyWith(color: look.ink),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(pageSide, 0, pageSide, 16),
        child: Text(
          works
              ? lastLine
              : waiting
              ? 'Android is connecting $siftNotif'
              : 'It cannot see notifications: everything rings',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: look.ink2),
        ),
      ),
      WhiteCard(
        children: [
          SetRow(
            key: const ValueKey('perm-access'),
            title: 'Notification access',
            line: s.accessGranted
                ? null
                : 'So $siftNotif can keep offers quiet and save what came. Nothing '
                      'leaves this phone.',
            trailing: StateMark(on: s.accessGranted),
            onTap: () => _call(_source.openNotificationAccess),
          ),
          if (!s.accessGranted)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AccessPicture(),
                  SizedBox(height: 16),
                  Steps([
                    'Find $siftNotif',
                    'Switch it on, tap Allow',
                    'Press the Back arrow to return to $siftNotif',
                  ]),
                ],
              ),
            ),
          if (s.restrictedSettingsLikely && !s.accessGranted)
            SetRow(
              key: const ValueKey('perm-grey'),
              title: 'Is the switch grey?',
              line:
                  'Tap it once. Then open App info, tap the three dots at the '
                  'top, and tap Allow restricted settings.',
              trailing: const RowValue('App info'),
              onTap: () => _call(_source.openAppInfo),
            ),
          if (s.isXiaomi)
            SetRow(
              key: const ValueKey('perm-autostart'),
              title: 'Autostart',
              line:
                  'Without it your phone can stop $siftNotif, which cannot '
                  'see this switch.',
              trailing: const RowValue('Open'),
              onTap: () => _call(_source.openAutostart),
            ),
          SetRow(
            key: const ValueKey('perm-battery'),
            title: 'Battery',
            line: s.batteryUnrestricted
                ? null
                : 'With limits your phone may stop $siftNotif, and then everything '
                      'rings.',
            trailing: StateMark(
              on: s.batteryUnrestricted,
              words: s.batteryUnrestricted ? 'No limits' : null,
            ),
            onTap: s.isXiaomi
                ? () => _call(_source.openBatterySaver)
                : s.batteryUnrestricted
                ? null
                : () => _call(_source.requestBatteryUnrestricted),
          ),
          // Without it Android drops Sift Notif's own notifications,
          // so Test said "not received" while all worked.
          if (own != null)
            SetRow(
              key: const ValueKey('perm-own'),
              title: '$siftNotif’s own notifications',
              line: own
                  ? null
                  : 'Optional: the evening check, and the test below',
              trailing: own
                  ? const StateMark(on: true)
                  : const RowValue('Turn on'),
              onTap: own ? null : () => _call(_source.allowOwnNotifications),
            ),
          SetRow(
            key: const ValueKey('perm-test'),
            title: 'Check it works',
            line: testLine,
            trailing: s.accessGranted && !_testing
                ? const RowValue('Test')
                : null,
            onTap: s.accessGranted && !_testing ? _runTest : null,
          ),
        ],
      ),
    ];
  }
}
