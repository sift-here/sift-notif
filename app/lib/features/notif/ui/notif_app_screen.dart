import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_repository.dart';
import '../data/notif_source.dart';
import 'notif_detail_screen.dart';
import 'notif_list_screen.dart';
import 'notif_priority_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

const _pageSize = 50;

/// One app's notifications: how much it matters, then each by day, a page
/// at a time.
class NotifAppScreen extends StatefulWidget {
  const NotifAppScreen({
    super.key,
    required this.repository,
    required this.pkg,
    required this.label,
    required this.quietOnly,
  });

  final NotifRepository repository;
  final String pkg;
  final String label;

  /// Opened from what was kept quiet: that chip is picked.
  final bool quietOnly;

  @override
  State<NotifAppScreen> createState() => _NotifAppScreenState();
}

class _NotifAppScreenState extends State<NotifAppScreen> {
  late bool _quietOnly = widget.quietOnly;
  final _items = <NotifItem>[];
  NotifPriorityRow? _priority;

  /// You let this shop's offers ring.
  bool _offersRing = false;
  bool _loading = true;
  bool _more = false;
  bool _failed = false;
  int _loadId = 0;
  StreamSubscription<void>? _sub;

  NotifSource get _source => widget.repository.source;

  @override
  void initState() {
    super.initState();
    _sub = widget.repository.changes.listen((_) => _reload());
    _markSeen();
    _reload();
    _loadPriority();
    _dropMove();
  }

  /// Its page says what the note on home would.
  Future<void> _dropMove() async {
    try {
      await _source.dropMove(widget.pkg);
    } catch (_) {
      // it shows once more
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _markSeen() async {
    if (!_quietOnly) return;
    try {
      await _source.markSeen(widget.pkg);
    } catch (_) {
      // the list still shows
    }
  }

  Future<void> _loadPriority() async {
    // Undo can be tapped after you left the page.
    if (!mounted) return;
    try {
      final rows = await _source.priorities();
      final shops = await _source.shopsAsked();
      if (!mounted) return;
      setState(() {
        _priority = rows.where((r) => r.pkg == widget.pkg).firstOrNull;
        _offersRing = shops.any((s) => s.pkg == widget.pkg && s.ring);
      });
    } catch (_) {
      // no card
    }
  }

  /// A change while older pages are open reloads as many as were there, so the
  /// list doesn't jump back to its first page.
  Future<void> _reload() async {
    final id = ++_loadId;
    // The phone gives at most [listLimit] at a time.
    final want = _items.length.clamp(_pageSize, listLimit);
    try {
      final page = await _source.items(widget.pkg, _quietOnly, null, want);
      if (!mounted || id != _loadId) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page);
        _more = page.length >= want;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || id != _loadId) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_items.isEmpty) return;
    final id = _loadId;
    final List<NotifItem> page;
    try {
      page = await _source.items(
        widget.pkg,
        _quietOnly,
        _items.last.time,
        _pageSize,
      );
    } catch (_) {
      if (mounted) showLine(context, 'Could not load older ones. Try again');
      return;
    }
    // A reload meanwhile has the newer list.
    if (!mounted || id != _loadId) return;
    setState(() {
      _items.addAll(page);
      _more = page.length >= _pageSize;
    });
  }

  void _pick(bool quietOnly) {
    if (_quietOnly == quietOnly) return;
    setState(() {
      _quietOnly = quietOnly;
      _items.clear();
      _loading = true;
    });
    _markSeen();
    _reload();
  }

  Future<void> _change(NotifPriorityRow row) async {
    if (await pickPriority(
      context,
      _source,
      row,
      onUndone: _loadPriority,
      offersRing: _offersRing,
    )) {
      await _loadPriority();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.label)),
      body: ListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: rows.length,
        itemBuilder: (_, i) => rows[i],
      ),
    );
  }

  List<Widget> _rows(BuildContext context) => [
    if (_priority case final row?)
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: CardRow(
          child: SetRow(
            key: const ValueKey('app-priority'),
            title: priorityLabel(row.priority),
            line:
                '${priorityMeaning(row.priority, offersRing: _offersRing)}\n'
                '${priorityChosen(row.priorityBy, row.priorityWhy)}',
            trailing: const RowValue('Change'),
            onTap: () => _change(row),
          ),
        ),
      ),
    QuietOrAll(quietLabel: 'Kept quiet', quietOnly: _quietOnly, onPick: _pick),
    if (_loading)
      const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      )
    else if (_failed && _items.isEmpty)
      EmptyCard(
        icon: Icons.error_outline,
        title: 'Cannot load notifications',
        action: FilledButton(
          onPressed: _reload,
          child: const Text('Try again'),
        ),
      )
    else if (_items.isEmpty)
      EmptyCard(
        icon: _quietOnly ? quietIcon : rangIcon,
        title: _quietOnly ? 'Nothing kept quiet' : 'No notifications',
        line: _quietOnly
            ? 'Everything from this app rang or came silently.'
            : 'None from this app are saved.',
      )
    else
      for (final (d, (label, group)) in byDay(_items).indexed) ...[
        GroupLabel(label, top: d == 0),
        for (final (i, item) in group.indexed)
          CardRow(
            first: i == 0,
            last: i == group.length - 1,
            child: _itemRow(item),
          ),
      ],
    if (_more && !_loading)
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _loadMore,
            child: const Text('Show older'),
          ),
        ),
      ),
  ];

  Widget _itemRow(NotifItem item) {
    final quiet = wasQuiet(item.decision);
    final at = clock(item.time);
    return NotifItemRow(
      item: item,
      iconPath: _priority?.iconPath,
      ownApp: true,
      mark: CameMark(
        quiet
            ? 'Quiet $at'
            : item.silent
            ? at
            : 'Rang $at',
        quiet: quiet,
        silent: item.silent,
        spoken: quiet
            ? 'Kept quiet, $at'
            : item.silent
            ? 'Came silently, $at'
            : 'Rang, $at',
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NotifDetailScreen(source: _source, id: item.id),
        ),
      ),
    );
  }
}
