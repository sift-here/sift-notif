import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_repository.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_app_screen.dart';
import 'notif_apps_screen.dart';
import 'notif_check_screen.dart';
import 'notif_detail_screen.dart';
import 'notif_insights_screen.dart';
import 'notif_list_screen.dart';
import 'notif_notes.dart';
import 'notif_rerun.dart';
import 'notif_settings_screen.dart';
import 'notif_setup_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

enum _Menu { permissions, settings, insights, apps }

/// Home: what Sift Notif kept quiet today, or all that came, and at most
/// one note from Sift Notif over it.
class NotifHomeScreen extends StatefulWidget {
  const NotifHomeScreen({
    super.key,
    required this.repository,
    this.quietOnly = true,
    this.showQuiet,
  });

  final NotifRepository repository;

  /// Which chip is picked when the screen opens.
  final bool quietOnly;

  /// Fires when Sift Notif is opened onto what it kept quiet (its permanent
  /// notification) while this is already the bottom screen: that
  /// chip comes back.
  final Listenable? showQuiet;

  /// Android connects Sift Notif a moment after it starts: only a gap longer
  /// than this means that Sift Notif stopped.
  static const stoppedAfter = Duration(seconds: 5);

  @override
  State<NotifHomeScreen> createState() => _NotifHomeScreenState();
}

class _NotifHomeScreenState extends State<NotifHomeScreen> {
  late bool _quietOnly = widget.quietOnly;
  NotifStatus? _status;
  NotifHome? _home;

  /// The chip's count stays while the other list loads.
  int? _quietToday;
  bool _failed = false;
  StreamSubscription<void>? _sub;
  int _loadId = 0;

  /// The daily check and the saved ones' rules; null until read.
  NotifCheckStatus? _check;

  /// The app Sift Notif moved by itself, and the one you just took back.
  NotifMove? _move;
  ({NotifMove move, int at})? _undone;

  /// Access is on but Android has not connected Sift Notif for [stoppedAfter].
  bool _deaf = false;
  Timer? _deafTimer;

  /// You were on the battery page already and it didn't help: a phone's own
  /// battery setting isn't always one Android tells Sift Notif about.
  bool _batteryTried = false;
  final _scroll = ScrollController();

  NotifRepository get _repo => widget.repository;
  NotifSource get _source => widget.repository.source;

  /// This is the bottom screen and lives across opens, so it reloads when Sift
  /// Notif comes back to the front (the listener's state, access and the
  /// evening check change without a new record).
  late final AppLifecycleListener _life = AppLifecycleListener(
    onResume: () {
      _undone = null;
      _load();
    },
    onHide: () {
      _deafTimer?.cancel();
      _deafTimer = null;
    },
  );

  @override
  void initState() {
    super.initState();
    _life; // starts listening
    widget.showQuiet?.addListener(_onShowQuiet);
    _sub = _repo.changes.listen((_) => _load());
    _repo.open();
    _load();
  }

  @override
  void didUpdateWidget(NotifHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showQuiet != widget.showQuiet) {
      oldWidget.showQuiet?.removeListener(_onShowQuiet);
      widget.showQuiet?.addListener(_onShowQuiet);
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _deafTimer?.cancel();
    _scroll.dispose();
    widget.showQuiet?.removeListener(_onShowQuiet);
    _sub?.cancel();
    super.dispose();
  }

  /// Already on it: reload, so the tap shows what is kept quiet now.
  void _onShowQuiet() => _quietOnly ? _load() : _pick(true);

  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final status = await _source.status();
      final home = await _source.home(_quietOnly);
      if (!mounted || id != _loadId) return;
      setState(() {
        _status = status;
        holdOffersNow.value = status.holdOffers;
        _home = home;
        _quietToday = home.quietToday;
        _failed = false;
        _watchConnection(status);
      });
    } catch (_) {
      if (!mounted || id != _loadId) return;
      setState(() => _failed = true);
    }
    await _loadNotes(id);
  }

  /// Shows "Sift Notif stopped" once the gap has lasted, and looks again while
  /// it does, so the note goes when Android connects Sift Notif.
  void _watchConnection(NotifStatus s) {
    if (!s.accessGranted || s.listenerConnected) {
      _deafTimer?.cancel();
      _deafTimer = null;
      _deaf = false;
      if (s.listenerConnected) _batteryTried = false;
      return;
    }
    // Out of sight it need not look every few seconds; coming back does.
    if (!siftInSight) return;
    _deafTimer ??= Timer.periodic(NotifHomeScreen.stoppedAfter, (_) async {
      NotifStatus? now;
      try {
        now = await _source.status();
      } catch (_) {
        return;
      }
      if (!mounted) return;
      setState(() {
        _status = now;
        _deaf = true;
        _watchConnection(now!);
      });
    });
  }

  /// The check and the note about a moved app: the list works without them.
  Future<void> _loadNotes(int id) async {
    NotifCheckStatus? check;
    NotifMove? move;
    try {
      check = await _source.checkStatus();
    } catch (_) {
      // no check row, no Re-sort note
    }
    try {
      move = await _source.lastMove();
    } catch (_) {
      // no note
    }
    if (!mounted || id != _loadId) return;
    setState(() {
      _check = check;
      _move = move;
    });
  }

  void _pick(bool quietOnly) {
    if (_quietOnly == quietOnly) return;
    setState(() {
      _quietOnly = quietOnly;
      _home = null;
    });
    _load();
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (!mounted) return;
    // It was about the tap; that page may have changed it since.
    setState(() => _undone = null);
    await _load();
  }

  Future<void> _call(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) showLine(context, 'Could not open that setting');
    }
  }

  /// To the note that answers a tap on a taller one: it would be out of sight.
  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _undoMove(NotifMove move) async {
    try {
      await _source.setPriority([move.pkg], 'normal');
    } catch (_) {
      if (mounted) showLine(context, 'Could not save. Try again');
      return;
    }
    if (!mounted) return;
    setState(() {
      _move = null;
      _undone = (move: move, at: DateTime.now().millisecondsSinceEpoch);
    });
    _toTop();
    await _load();
  }

  Future<void> _dropMove(String pkg) async {
    setState(() => _move = null);
    try {
      await _source.dropMove(pkg);
    } catch (_) {
      // it shows once more
    }
  }

  Future<void> _openRow(NotifHomeRow r, {required bool today}) async {
    if (r.shops.isNotEmpty) {
      return _open(
        NotifListScreen.shops(source: _source, pkgs: r.shopPkgs, today: today),
      );
    }
    if (r.chat || r.count == 1) {
      if (_move?.pkg == r.pkg) unawaited(_dropMove(r.pkg));
      // Reading a kept-quiet one counts as looking at that app's.
      if (r.quiet) await _markSeen(r.pkg);
      if (!mounted) return;
      return _open(NotifDetailScreen(source: _source, id: r.id));
    }
    return _open(
      NotifAppScreen(
        repository: _repo,
        pkg: r.pkg,
        label: r.label,
        quietOnly: r.quiet,
      ),
    );
  }

  Future<void> _markSeen(String pkg) async {
    try {
      await _source.markSeen(pkg);
    } catch (_) {
      // not fatal: its icon stays on the permanent notification
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifications'),
      actions: [
        PopupMenuButton<_Menu>(
          tooltip: 'More options',
          onSelected: (m) => _open(switch (m) {
            _Menu.permissions => NotifSetupScreen(source: _source),
            _Menu.settings => NotifSettingsScreen(repository: _repo),
            _Menu.insights => NotifInsightsScreen(source: _source),
            _Menu.apps => NotifAppsScreen(repository: _repo),
          }),
          itemBuilder: (_) => const [
            PopupMenuItem(value: _Menu.permissions, child: Text('Permissions')),
            PopupMenuItem(value: _Menu.settings, child: Text('Settings')),
            PopupMenuItem(value: _Menu.insights, child: Text('Insights')),
            PopupMenuItem(value: _Menu.apps, child: Text('Apps')),
          ],
        ),
      ],
    ),
    body: ListView(
      controller: _scroll,
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      children: _body(context),
    ),
  );

  /// The one note, if any: red first.
  Widget? _note() {
    final s = _status;
    if (s != null && s.lastEventAt == null && !s.accessGranted) {
      return NotOnYetNote(
        onSetUp: () => _open(NotifSetupScreen(source: _source)),
      );
    }
    if (s != null && (!s.accessGranted || _deaf)) {
      return StoppedNote(
        status: s,
        batteryTried: _batteryTried,
        onAccess: () => _call(_source.openNotificationAccess),
        onBattery: () => _call(() async {
          await (s.isXiaomi
              ? _source.openBatterySaver()
              : _source.requestBatteryUnrestricted());
          // Other phones tell Android, and Sift Notif sees it.
          if (mounted && s.isXiaomi) setState(() => _batteryTried = true);
        }),
      );
    }
    if (_undone case final u?) return UndoneNote(move: u.move, at: u.at);
    if (_move case final m?) {
      return MovedNote(
        move: m,
        onUndo: () => _undoMove(m),
        onOk: () => _dropMove(m.pkg),
      );
    }
    return null;
  }

  List<Widget> _body(BuildContext context) {
    final home = _home;
    final note = _note();
    final check = _check;
    final left = check == null ? 0 : check.pickedToday - check.answeredToday;
    // Always there, so a failed reload can't cut a run short.
    final rerun = RerunTile(
      key: const ValueKey('home-rerun'),
      source: _source,
      stale: check?.staleCount ?? 0,
      total: check?.savedTotal ?? 0,
      quiet: note != null,
      onFinished: _load,
      onHome: true,
    );
    if (_failed && home == null) {
      return [
        rerun,
        EmptyCard(
          icon: Icons.error_outline,
          title: 'Cannot load notifications',
          line: 'If it fails again, close $siftNotif and open it.',
          action: FilledButton(
            onPressed: _load,
            child: const Text('Try again'),
          ),
        ),
      ];
    }
    return [
      if (note != null)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: note),
      rerun,
      if (check != null && check.due && left > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: CardRow(
            child: SetRow(
              key: const ValueKey('check-due'),
              title: 'Daily check',
              trailing: RowValue('${formatCount(left)} to look at'),
              onTap: () => _open(NotifCheckScreen(source: _source)),
            ),
          ),
        ),
      QuietOrAll(
        // No number until it is read: "0 kept quiet" would be a claim.
        quietLabel: _quietToday == null
            ? 'Kept quiet'
            : '${formatCount(_quietToday!)} kept quiet',
        quietOnly: _quietOnly,
        onPick: _pick,
      ),
      if (home == null)
        const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        )
      else ...[
        if (home.today.isEmpty)
          _empty(nothingAtAll: home.earlier.isEmpty)
        else
          ..._rows(home.today, today: true),
        if (home.earlier.isNotEmpty) ...[
          const GroupLabel('Earlier'),
          ..._rows(home.earlier, today: false),
        ],
        if (home.today.isNotEmpty || home.earlier.isNotEmpty)
          const PaperLine('Older ones are under Apps.'),
      ],
    ];
  }

  Widget _empty({required bool nothingAtAll}) {
    if (!_quietOnly) {
      return EmptyCard(
        icon: rangIcon,
        title: nothingAtAll ? 'No notifications yet' : 'Nothing yet today',
        line: nothingAtAll ? 'They will show here as they come.' : null,
      );
    }
    if (!(_status?.holdOffers ?? true)) {
      return EmptyCard(
        icon: Icons.notifications_active_outlined,
        title: 'Everything rings',
        line: 'Hold offers is off. When it is on, offers are kept quiet.',
        action: OutlinedButton(
          onPressed: () => _open(NotifSettingsScreen(repository: _repo)),
          child: const Text('Open Settings'),
        ),
      );
    }
    return EmptyCard(
      icon: quietIcon,
      title: nothingAtAll
          ? 'Nothing kept quiet yet'
          : 'Nothing kept quiet today',
      line: nothingAtAll ? 'Offers will be kept quiet here.' : null,
    );
  }

  List<Widget> _rows(List<NotifHomeRow> rows, {required bool today}) => [
    for (final (i, r) in rows.indexed)
      CardRow(
        first: i == 0,
        last: i == rows.length - 1,
        child: HomeRow(
          row: r,
          onTap: () => _openRow(r, today: today),
        ),
      ),
  ];
}

/// One row of home: an app, a chat, or shops together.
class HomeRow extends StatelessWidget {
  const HomeRow({super.key, required this.row, required this.onTap});

  final NotifHomeRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final shops = r.shops.isNotEmpty;
    final chat = r.chat && r.title.isNotEmpty;
    final name = shops
        ? shopNames(r.shops)
        : chat
        ? r.title
        : r.label;
    return NotifRow(
      tile: shops
          ? const SignTile(Icons.grid_view_outlined)
          : chat
          ? LetterTile(r.title, person: true)
          : AppTile(label: r.label, iconPath: r.iconPath),
      name: name,
      mark: r.quiet
          ? CameMark(
              quietCount(count: r.count, offers: r.offers, posts: r.posts),
              quiet: true,
            )
          : CameMark(when(r.lastTime), quiet: false, silent: r.silent),
      text: rowText(shops ? '' : name, r.title, r.text),
      onTap: onTap,
    );
  }
}
