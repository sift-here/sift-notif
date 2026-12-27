import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_widgets.dart';

const _from = 'Note from $siftNotif';

/// Why Sift Notif sees nothing, as far as Android tells it. Android never
/// says since when.
enum StopCause {
  /// Notification access is off.
  accessOff,

  /// Access is on, nothing arrives, and the phone may stop Sift Notif's work.
  asleep,

  /// Access is on, no battery limit, nothing arrives.
  stuck;

  /// [batteryTried]: you were on the battery page, and still nothing arrives.
  static StopCause of(NotifStatus s, {bool batteryTried = false}) =>
      !s.accessGranted
      ? accessOff
      : s.batteryUnrestricted || batteryTried
      ? stuck
      : asleep;
}

/// A picture of the phone's list of apps with notification access.
class AccessPicture extends StatelessWidget {
  const AccessPicture({super.key, this.on = false, this.stop = false});

  final bool on;
  final bool stop;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ExamplePicture(
      label:
          'Example: the phone’s Notification access page, $siftNotif’s switch '
          '${on ? 'on' : 'off'}',
      head: 'Notification access',
      rows: [
        Row(
          children: [
            const Expanded(child: Text(siftNotif)),
            Icon(
              on ? Icons.toggle_on : Icons.toggle_off_outlined,
              size: 36,
              color: on ? look.phoneAct : look.phoneInk2,
            ),
            const SizedBox(width: 8),
            StepRing(2, stop: stop),
          ],
        ),
      ],
    );
  }
}

/// Red: Sift Notif can't do its job, so everything rings, with the
/// way to fix it. At large text or on a short screen the button comes before
/// the picture, so nobody has to scroll to find it.
class StoppedNote extends StatelessWidget {
  const StoppedNote({
    super.key,
    required this.status,
    required this.onAccess,
    required this.onBattery,
    this.batteryTried = false,
  });

  final NotifStatus status;
  final bool batteryTried;

  /// Opens the phone's Notification access page.
  final VoidCallback onAccess;

  /// Opens the phone's battery page, or Android's own question.
  final VoidCallback onBattery;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final cause = StopCause.of(status, batteryTried: batteryTried);
    final xiaomi = status.isXiaomi;
    Widget option(String name, {bool on = false, int? step}) => Row(
      children: [
        Icon(
          on ? Icons.radio_button_checked : Icons.radio_button_off,
          size: 20,
          color: on ? look.phoneAct : look.phoneInk2,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(name)),
        if (step != null) StepRing(step, stop: true),
      ],
    );
    final (why, picture, steps, label) = switch (cause) {
      StopCause.accessOff => (
        'Notification access is off.',
        const AccessPicture(stop: true) as Widget,
        const [
          'Find $siftNotif',
          'Switch it on, tap Allow',
          'Press the Back arrow to return to $siftNotif',
        ],
        'Open phone settings',
      ),
      StopCause.stuck => (
        '$siftNotif’s access is on, but notifications do not reach it.',
        const AccessPicture(on: true, stop: true),
        const [
          'Find $siftNotif',
          'Switch it off, then on, tap Allow',
          'Press the Back arrow to return to $siftNotif',
        ],
        'Open phone settings',
      ),
      StopCause.asleep when xiaomi => (
        'Your phone may have put it to sleep.',
        ExamplePicture(
          label: 'Example: the phone’s battery page for $siftNotif',
          head: 'Battery saver',
          rows: [
            option('No restrictions', step: 1),
            option('Battery saver', on: true),
          ],
        ),
        const [
          'Choose No restrictions',
          'Press the Back arrow to return to $siftNotif',
        ],
        'Open battery settings',
      ),
      StopCause.asleep => (
        'Your phone may have put it to sleep.',
        ExamplePicture(
          label: 'Example: Android’s question, with Allow marked 1',
          head: 'Let $siftNotif always run in the background?',
          rows: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Deny', style: TextStyle(color: look.phoneAct)),
                const SizedBox(width: 24),
                Text('Allow', style: TextStyle(color: look.phoneAct)),
                const SizedBox(width: 8),
                const StepRing(1, stop: true),
              ],
            ),
          ],
        ),
        const ['Tap Allow in Android’s question'],
        'Remove battery limits',
      ),
    };
    final fix = FilledButton.icon(
      key: const ValueKey('stopped-fix'),
      onPressed: cause == StopCause.asleep ? onBattery : onAccess,
      icon: const Icon(Icons.open_in_new),
      label: Text(label, textAlign: TextAlign.center),
    );
    final first = largeText(context) || MediaQuery.sizeOf(context).height < 740;
    return Note(
      key: const ValueKey('stopped-note'),
      from: _from,
      stop: true,
      children: [
        const StopTitle('$siftNotif stopped'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(width: 40),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.notifications_active_outlined,
                size: 20,
                color: look.stopInk,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Everything rings',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        Text(why),
        if (first) fix,
        picture,
        Steps(steps, stop: true),
        if (!first) fix,
      ],
    );
  }
}

/// A phone where Sift Notif never saw a notification: nothing broke, it isn't
/// set up.
class NotOnYetNote extends StatelessWidget {
  const NotOnYetNote({super.key, required this.onSetUp});

  final VoidCallback onSetUp;

  @override
  Widget build(BuildContext context) => Note(
    key: const ValueKey('not-on-note'),
    from: _from,
    children: [
      const _Title('$siftNotif is not on yet'),
      const Text('It cannot see your notifications, so nothing is kept quiet.'),
      FilledButton(onPressed: onSetUp, child: const Text('Set up $siftNotif')),
    ],
  );
}

/// A mint note's title, with the app it is about.
class _Title extends StatelessWidget {
  const _Title(this.text, {this.tile});

  final String text;
  final Widget? tile;

  @override
  Widget build(BuildContext context) {
    final title = Semantics(
      header: true,
      child: Text(
        text,
        style: serif(22, 30).copyWith(color: Look.of(context).ink),
      ),
    );
    final tile = this.tile;
    if (tile == null) return title;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile,
        const SizedBox(width: 12),
        Expanded(child: title),
      ],
    );
  }
}

/// Sift Notif moved an app to Can wait by itself: said once, with what
/// changes, what it rests on, and Undo.
class MovedNote extends StatelessWidget {
  const MovedNote({
    super.key,
    required this.move,
    required this.onUndo,
    required this.onOk,
  });

  final NotifMove move;
  final VoidCallback onUndo;
  final VoidCallback onOk;

  /// What the move rests on, counted; only what is true.
  static String? because(NotifMove m) {
    final parts = [
      if (m.postsRang > 0) '${countOf(m.postsRang, 'post')} rang this week',
      if (m.peopleQuiet == 0) 'no message from a person kept quiet',
    ];
    if (parts.isEmpty) return null;
    final line = parts.join(' · ');
    return '${line[0].toUpperCase()}${line.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final name = move.label;
    Widget row(
      IconData kind,
      String what,
      IconData sign,
      String then,
    ) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: MergeSemantics(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SignTile(kind, size: 36),
                const SizedBox(width: 12),
                Text(what, style: const TextStyle(fontWeight: FontWeight.w400)),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_forward, size: 16, color: look.ink),
                const SizedBox(width: 6),
                Icon(sign, size: 20, color: look.ink),
                const SizedBox(width: 6),
                Text(then, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ],
        ),
      ),
    );
    return Note(
      key: const ValueKey('moved-note'),
      from: _from,
      time: when(move.movedAt),
      children: [
        _Title(
          '$siftNotif now keeps $name posts quiet',
          tile: AppTile(label: name, iconPath: move.iconPath, size: 48),
        ),
        Material(
          color: look.card,
          borderRadius: BorderRadius.circular(12),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: look.ink),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row(Icons.image_outlined, 'Posts', quietIcon, 'Kept quiet'),
                const Divider(),
                row(
                  Icons.chat_bubble_outline,
                  'Messages',
                  rangIcon,
                  'Still ring',
                ),
              ],
            ),
          ),
        ),
        if (because(move) case final line?)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(rangIcon, size: 20, color: look.noteInk),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(line)),
            ],
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onUndo,
              icon: const Icon(Icons.undo),
              label: Text('Undo for $name'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: look.noteInk),
              onPressed: onOk,
              child: const Text('OK'),
            ),
          ],
        ),
      ],
    );
  }
}

/// What Undo did.
class UndoneNote extends StatelessWidget {
  const UndoneNote({super.key, required this.move, required this.at});

  final NotifMove move;
  final int at;

  @override
  Widget build(BuildContext context) => Note(
    key: const ValueKey('undone-note'),
    from: _from,
    time: when(at),
    children: [
      _Title(
        '${move.label}’s posts ring again',
        tile: AppTile(label: move.label, iconPath: move.iconPath, size: 48),
      ),
      const Text('You chose Normal.'),
    ],
  );
}

/// A new version sorts better than the one that saved these.
class ResortNote extends StatelessWidget {
  const ResortNote({super.key, required this.total, required this.onResort});

  /// Saved notifications in all; 0: not known.
  final int total;
  final VoidCallback onResort;

  @override
  Widget build(BuildContext context) => Note(
    key: const ValueKey('resort-note'),
    from: _from,
    children: [
      const _Title('$siftNotif’s sorting got better'),
      Text(
        total == 0
            ? 'Give your saved notifications the new rules.'
            : 'Give ${countOf(total, 'saved notification')} the new rules.',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          key: const ValueKey('re-run-all'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: onResort,
          child: const Text('Re-sort all'),
        ),
      ),
    ],
  );
}

/// While it runs: how far, and Stop.
class ResortingNote extends StatelessWidget {
  const ResortingNote({super.key, required this.part, required this.onStop});

  /// 0 to 1; null before the first answer.
  final double? part;

  /// Null once pressed.
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) => Note(
    key: const ValueKey('resorting-note'),
    from: _from,
    children: [
      _Title(
        part == null ? 'Re-sorting' : 'Re-sorting: ${(part! * 100).floor()}%',
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(value: part, minHeight: 4),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey('re-run-stop'),
          style: TextButton.styleFrom(
            foregroundColor: Look.of(context).noteInk,
          ),
          onPressed: onStop,
          child: const Text('Stop'),
        ),
      ),
    ],
  );
}
