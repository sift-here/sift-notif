import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shell/backup.dart';
import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_repository.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_backup.dart';
import 'notif_shops_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// Hands the exported record to Android's share sheet. Nothing leaves the phone unless you pick an app there.
Future<void> shareRecord(String path) async {
  await SharePlus.instance.share(
    ShareParams(files: [XFile(path, mimeType: 'application/json')]),
  );
}

/// Settings: what is kept quiet, the night, and what is saved:
/// the permanent notification, Clear, Export.
class NotifSettingsScreen extends StatefulWidget {
  const NotifSettingsScreen({
    super.key,
    required this.repository,
    this.share = shareRecord,
    this.files = const PhoneBackupFiles(),
  });

  final NotifRepository repository;

  /// Android's file screens (tests pass their own).
  final BackupFiles files;

  /// What Share in the export dialog does with the file (tests pass their own).
  final Future<void> Function(String path) share;

  @override
  State<NotifSettingsScreen> createState() => _NotifSettingsScreenState();
}

class _NotifSettingsScreenState extends State<NotifSettingsScreen> {
  NotifStatus? _status;
  bool _failed = false;
  bool _busy = false;
  NotifQuietHours? _quiet;

  NotifRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await _repo.source.status();
      NotifQuietHours? q;
      try {
        q = await _repo.source.quietHours();
      } catch (_) {
        q = null; // the rest of the screen still works
      }
      if (!mounted) return;
      setState(() {
        _status = s;
        holdOffersNow.value = s.holdOffers;
        _quiet = q;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _say(String text) => showLine(context, text);

  Future<void> _setKeeper(bool on) async {
    try {
      await _repo.source.setKeeperEnabled(on);
    } catch (_) {
      if (mounted) _say('Could not save. Try again');
    }
    await _load();
  }

  /// The one switch that lets everything ring.
  Future<void> _setHoldOffers(bool on) async {
    try {
      await _repo.source.setHoldOffers(on);
    } catch (_) {
      if (mounted) _say('Could not save. Try again');
    }
    await _load();
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _load();
  }

  /// Counts first, then asks with the count, then clears. [title]
  /// ends in "?"; [which] follows the count: "from Example Shop", "older than 90 days".
  Future<void> _clear({
    required String title,
    required String which,
    String? pkg,
    int? beforeTime,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final n = await _repo.source.countToClear(pkg, beforeTime);
      if (!mounted) return;
      if (n == 0) {
        _say('No notifications $which');
        return;
      }
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(
            '${countOf(n, 'notification')} $which will be removed. '
            'This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Clear ${formatCount(n)}'),
            ),
          ],
        ),
      );
      if (sure != true) return;
      final removed = await _repo.clear(pkg: pkg, beforeTime: beforeTime);
      if (mounted) _say('Cleared ${countOf(removed, 'notification')}');
    } catch (_) {
      if (mounted) _say('Could not clear. Try again');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _clearApp() async {
    final List<NotifAppRow> apps;
    try {
      apps = [
        for (final a in await _repo.source.apps())
          if (a.total > 0) a,
      ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    } catch (_) {
      if (mounted) _say('Could not load the apps. Try again');
      return;
    }
    if (!mounted) return;
    if (apps.isEmpty) return _say('No notifications are saved');
    final app = await showDialog<NotifAppRow>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Clear which app?'),
        children: [
          for (final a in apps)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              onPressed: () => Navigator.of(ctx).pop(a),
              child: Row(
                children: [
                  AppTile(label: a.label, iconPath: a.iconPath, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      a.label,
                      style: Theme.of(ctx).textTheme.bodyLarge,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (app == null || !mounted) return;
    await _clear(
      title: 'Clear ${app.label}?',
      which: 'from ${app.label}',
      pkg: app.pkg,
    );
  }

  Future<void> _clearOlder() async {
    final days = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Clear older than'),
        children: [
          for (final d in const [30, 90, 365])
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.of(ctx).pop(d),
              child: Text('$d days', style: Theme.of(ctx).textTheme.bodyLarge),
            ),
        ],
      ),
    );
    if (days == null || !mounted) return;
    await _clear(
      title: 'Clear older than $days days?',
      which: 'older than $days days',
      beforeTime: DateTime.now()
          .subtract(Duration(days: days))
          .millisecondsSinceEpoch,
    );
  }

  Future<void> _clearAll() =>
      _clear(title: 'Clear everything?', which: 'in $siftNotif');

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await _repo.export();
      if (!mounted) return;
      // Share closes the dialog, then opens the share sheet.
      final share = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Record exported'),
          content: SelectableText(
            '${countOf(r.lines, 'notification')}, codes and bank messages '
            'too, saved to\n${r.path}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Share'),
            ),
          ],
        ),
      );
      if (share == true && mounted) {
        try {
          await widget.share(r.path);
        } catch (_) {
          if (mounted) _say('Could not open sharing');
        }
      }
    } catch (_) {
      if (mounted) _say('Could not export the record');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: s == null
          ? _failed
                ? CannotLoad(title: 'Cannot load settings', onRetry: _load)
                : const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: _rows(context, s),
            ),
    );
  }

  List<Widget> _rows(BuildContext context, NotifStatus s) {
    final look = Look.of(context);
    final quiet = _quiet;
    return [
      WhiteCard(
        children: [
          SetRow(
            key: const ValueKey('hold-offers-switch'),
            title: 'Hold offers',
            line: s.holdOffers
                ? 'Offers are kept quiet, and posts from apps that can wait'
                : 'Off: everything rings',
            trailing: Switch(value: s.holdOffers, onChanged: _setHoldOffers),
            onTap: () => _setHoldOffers(!s.holdOffers),
          ),
          SetRow(
            title: 'Payments and OTP',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 18, color: look.act),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Always ring',
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: look.act),
                  ),
                ),
              ],
            ),
          ),
          SetRow(
            key: const ValueKey('shops-row'),
            title: 'Offers, shop by shop',
            onTap: () => _open(NotifShopsScreen(source: _repo.source)),
          ),
        ],
      ),
      if (quiet != null) ...[
        const GroupLabel('At night'),
        CardRow(
          child: SetRow(
            key: const ValueKey('quiet-row'),
            title: 'Quiet hours',
            line: '${quietHoursText(quiet)}\nNothing rings differently yet',
            trailing: const RowValue('Change'),
            onTap: () => _open(QuietHoursScreen(source: _repo.source)),
          ),
        ),
      ],
      const GroupLabel('Saved notifications'),
      WhiteCard(
        children: [
          SetRow(
            key: const ValueKey('keeper-switch'),
            title: 'Permanent notification',
            line: 'How many were kept quiet today, and from which apps',
            trailing: Switch(value: s.keeperEnabled, onChanged: _setKeeper),
            onTap: () => _setKeeper(!s.keeperEnabled),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Clear', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '${formatBytes(s.recordBytes)} saved on this phone',
                  style: TextStyle(color: look.ink2),
                ),
                Transform.translate(
                  offset: const Offset(-12, 0),
                  child: Wrap(
                    children: [
                      for (final (label, tap) in [
                        ('One app', _clearApp),
                        ('Older than…', _clearOlder),
                        ('Everything', _clearAll),
                      ])
                        TextButton(
                          onPressed: _busy ? null : tap,
                          child: Text(label),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SetRow(
            key: const ValueKey('export-row'),
            title: 'Export record',
            line:
                'Saves every notification as a file, codes and bank messages '
                'too',
            onTap: _busy ? null : _export,
          ),
        ],
      ),
      const GroupLabel('Backup'),
      BackupCard(
        work: NotifBackupWork(_repo.source),
        files: widget.files,
        onRestored: _load,
      ),
    ];
  }
}

/// "11:00 PM to 7:00 AM", or "Off".
String quietHoursText(NotifQuietHours q) => q.fromMin == q.toMin
    ? 'Off'
    : '${clockOfMinutes(q.fromMin)} to ${clockOfMinutes(q.toMin)}';

/// Settings → Quiet hours: on or off, from and to.
class QuietHoursScreen extends StatefulWidget {
  const QuietHoursScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<QuietHoursScreen> createState() => _QuietHoursScreenState();
}

class _QuietHoursScreenState extends State<QuietHoursScreen> {
  NotifQuietHours? _quiet;
  bool _failed = false;

  static const _defaultFrom = 23 * 60;
  static const _defaultTo = 7 * 60;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final q = await widget.source.quietHours();
      if (mounted) {
        setState(() {
          _quiet = q;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// From == To means off.
  Future<void> _save(int from, int to) async {
    try {
      await widget.source.setQuietHours(
        NotifQuietHours(fromMin: from, toMin: to),
      );
    } catch (_) {
      if (mounted) showLine(context, 'Could not save. Try again');
    }
    await _load();
  }

  Future<void> _pick({required bool from}) async {
    final q = _quiet;
    if (q == null) return;
    final now = from ? q.fromMin : q.toMin;
    final t = await showTimePicker(
      context: context,
      helpText: from ? 'Quiet hours from' : 'Quiet hours to',
      initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60),
    );
    if (t == null || !mounted) return;
    final picked = t.hour * 60 + t.minute;
    // Said, instead of switching off silently.
    if (picked == (from ? q.toMin : q.fromMin)) {
      return showLine(context, 'From and To cannot be the same time');
    }
    await _save(from ? picked : q.fromMin, from ? q.toMin : picked);
  }

  @override
  Widget build(BuildContext context) {
    final q = _quiet;
    final on = q != null && q.fromMin != q.toMin;
    void set(bool v) => v ? _save(_defaultFrom, _defaultTo) : _save(0, 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Quiet hours')),
      body: q == null
          ? _failed
                ? CannotLoad(title: 'Cannot load quiet hours', onRetry: _load)
                : const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: [
                WhiteCard(
                  children: [
                    SetRow(
                      key: const ValueKey('quiet-switch'),
                      title: 'Quiet hours',
                      trailing: Switch(value: on, onChanged: set),
                      onTap: () => set(!on),
                    ),
                    if (on) ...[
                      SetRow(
                        key: const ValueKey('quiet-from'),
                        title: 'From',
                        trailing: RowValue(clockOfMinutes(q.fromMin)),
                        onTap: () => _pick(from: true),
                      ),
                      SetRow(
                        key: const ValueKey('quiet-to'),
                        title: 'To',
                        trailing: RowValue(clockOfMinutes(q.toMin)),
                        onTap: () => _pick(from: false),
                      ),
                    ],
                  ],
                ),
                const PaperLine(
                  'Nothing rings differently yet. $siftNotif only learns what it '
                  'would keep for the morning.',
                ),
              ],
            ),
    );
  }
}
