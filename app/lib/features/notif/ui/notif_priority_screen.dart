import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_repository.dart';
import '../data/notif_source.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

const _levels = ['now', 'normal', 'later'];

/// The sheet that asks how much [title] matters: one app ([now] is its
/// priority) or several. [offersRing]: you let this shop's offers ring.
Future<String?> askPriority(
  BuildContext context, {
  required String title,
  String? line,
  String? now,
  bool offersRing = false,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  // As tall as its three choices need, so Can wait isn't cut off on
  // a small phone with large text (it still scrolls if it must).
  isScrollControlled: true,
  useSafeArea: true,
  builder: (ctx) {
    final look = Look.of(ctx);
    final text = Theme.of(ctx).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(pageSide, 0, pageSide, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w500),
              ),
            ),
            if (line != null) Text(line, style: TextStyle(color: look.ink2)),
            const SizedBox(height: 12),
            for (final level in _levels)
              _Choice(
                key: ValueKey('pick-$level'),
                title: priorityLabel(level),
                line: priorityMeaning(level, offersRing: offersRing),
                picked: level == now,
                onTap: () => Navigator.of(ctx).pop(level),
              ),
          ],
        ),
      ),
    );
  },
);

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.title,
    required this.line,
    required this.picked,
    required this.onTap,
  });

  final String title;
  final String line;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Semantics(
      button: true,
      selected: picked,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: picked ? look.tonal : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: picked
                ? BorderSide(color: look.act, width: 1.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(line, style: TextStyle(color: look.ink2)),
                        ],
                      ),
                    ),
                    if (picked) ...[
                      const SizedBox(width: 12),
                      Icon(Icons.check, color: look.ink),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for [row]'s priority and saves it, with Undo. True when it changed.
Future<bool> pickPriority(
  BuildContext context,
  NotifSource source,
  NotifPriorityRow row, {
  Future<void> Function()? onUndone,
  bool offersRing = false,
}) async {
  final choice = await askPriority(
    context,
    title: row.label,
    offersRing: offersRing,
    line: priorityChosen(row.priorityBy, row.priorityWhy),
    now: row.priority,
  );
  if (choice == null || !context.mounted) return false;
  return movePriority(context, source, [row], choice, onUndone: onUndone);
}

/// Moves [rows] to [priority] and says so, with Undo: it puts back each
/// app's priority and who had set it, so Sift Notif's guess stays Sift Notif's
/// guess.
Future<bool> movePriority(
  BuildContext context,
  NotifSource source,
  List<NotifPriorityRow> rows,
  String priority, {
  Future<void> Function()? onUndone,
}) async {
  try {
    await source.setPriority([for (final r in rows) r.pkg], priority);
  } catch (_) {
    if (context.mounted) showLine(context, 'Could not save. Try again');
    return false;
  }
  if (!context.mounted) return true;
  final messenger = ScaffoldMessenger.of(context);
  final what = rows.length == 1
      ? rows.single.label
      : countOf(rows.length, 'app');
  showLine(
    context,
    'Moved $what to ${priorityLabel(priority)}',
    action: SnackBarAction(
      label: 'Undo',
      onPressed: () async {
        try {
          await source.restorePriorities(rows);
          await onUndone?.call();
        } catch (_) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Could not undo. Try again')),
          );
        }
      },
    ),
  );
  return true;
}

/// Every app under what it may do (Right away · Normal · Can
/// wait), and a way to change it: one app by tap, several by long press.
class NotifPriorityScreen extends StatefulWidget {
  const NotifPriorityScreen({super.key, required this.repository});

  final NotifRepository repository;

  @override
  State<NotifPriorityScreen> createState() => _NotifPriorityScreenState();
}

class _NotifPriorityScreenState extends State<NotifPriorityScreen> {
  List<NotifPriorityRow>? _rows;
  bool _failed = false;
  final _search = TextEditingController();
  bool _selecting = false;
  final _selected = <String>{};

  /// Shops whose offers you let ring.
  Set<String> _ringing = const {};

  NotifSource get _source => widget.repository.source;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await _source.priorities();
      final shops = await _source.shopsAsked();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _ringing = {
          for (final s in shops)
            if (s.ring) s.pkg,
        };
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  Future<void> _pick(NotifPriorityRow row) async {
    if (await pickPriority(
      context,
      _source,
      row,
      onUndone: _afterUndo,
      offersRing: _ringing.contains(row.pkg),
    )) {
      await _load();
    }
  }

  Future<void> _afterUndo() async {
    if (mounted) await _load();
  }

  void _toggle(String pkg) {
    setState(() {
      if (!_selected.remove(pkg)) _selected.add(pkg);
    });
  }

  void _startSelecting(String pkg) {
    setState(() {
      _selecting = true;
      _selected.add(pkg);
    });
  }

  void _stopSelecting() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Future<void> _moveSelected() async {
    final rows = [
      for (final r in _rows ?? const <NotifPriorityRow>[])
        if (_selected.contains(r.pkg)) r,
    ];
    if (rows.isEmpty) return;
    final choice = await askPriority(
      context,
      title: rows.length == 1
          ? 'Move ${rows.single.label} to'
          : 'Move ${rows.length} apps to',
      offersRing: rows.length == 1 && _ringing.contains(rows.single.pkg),
    );
    if (choice == null || !mounted) return;
    _stopSelecting();
    if (await movePriority(
      context,
      _source,
      rows,
      choice,
      onUndone: _afterUndo,
    )) {
      await _load();
    }
  }

  PreferredSizeWidget _appBar() {
    if (!_selecting) return AppBar(title: const Text('App priority'));
    return AppBar(
      leading: IconButton(
        tooltip: 'Close',
        icon: const Icon(Icons.close),
        onPressed: _stopSelecting,
      ),
      // At large text the words would be cut by "Move to…".
      title: Text(
        largeText(context)
            ? '${_selected.length}'
            : '${_selected.length} selected',
        semanticsLabel: '${_selected.length} selected',
      ),
      actions: [
        TextButton(
          key: const ValueKey('move-to'),
          onPressed: _selected.isEmpty ? null : _moveSelected,
          child: const Text('Move to…'),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopSelecting();
      },
      child: Scaffold(
        appBar: _appBar(),
        body: rows == null
            ? _failed
                  ? CannotLoad(title: 'Cannot load apps', onRetry: _load)
                  : const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  PillField(
                    controller: _search,
                    icon: Icons.search,
                    fieldKey: const ValueKey('priority-search'),
                    hint: 'Search apps',
                    onChanged: (_) => setState(() {}),
                    onClear: () => setState(_search.clear),
                  ),
                  Expanded(child: _list(rows)),
                ],
              ),
      ),
    );
  }

  Widget _list(List<NotifPriorityRow> rows) {
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final r in rows)
        if (r.label.toLowerCase().contains(query)) r,
    ];
    if (shown.isEmpty) {
      return EmptyPage(
        EmptyCard(
          icon: Icons.apps_outlined,
          title: query.isEmpty ? 'No apps yet' : 'No app matches',
          line: query.isEmpty
              ? 'An app shows here after its first notification.'
              : 'Nothing here is called “${_search.text.trim()}”.',
        ),
      );
    }
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final out = <Widget>[];
    for (final level in _levels) {
      final group = [
        for (final r in shown)
          if (r.priority == level) r,
      ];
      // An empty group still says what it is for, except in a search.
      if (group.isEmpty && query.isNotEmpty) continue;
      out.add(
        Padding(
          padding: EdgeInsets.fromLTRB(
            pageSide + 4,
            out.isEmpty ? 16 : 20,
            pageSide + 4,
            12,
          ),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    priorityLabel(level),
                    style: text.titleSmall?.copyWith(color: look.act),
                  ),
                ),
                Text(
                  priorityMeaning(level),
                  style: TextStyle(color: look.ink2),
                ),
              ],
            ),
          ),
        ),
      );
      if (group.isEmpty) {
        out.add(const CardRow(child: SetRow(title: 'No apps')));
      }
      for (final (i, r) in group.indexed) {
        final picked = _selected.contains(r.pkg);
        out.add(
          CardRow(
            first: i == 0,
            last: i == group.length - 1,
            indent: 0,
            selected: _selecting && picked,
            child: InkWell(
              onTap: _selecting ? () => _toggle(r.pkg) : () => _pick(r),
              onLongPress: _selecting ? null : () => _startSelecting(r.pkg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(_selecting ? 4 : 16, 8, 16, 8),
                  child: Row(
                    children: [
                      if (_selecting)
                        Checkbox(
                          value: picked,
                          onChanged: (_) => _toggle(r.pkg),
                        ),
                      AppTile(label: r.label, iconPath: r.iconPath, size: 36),
                      const SizedBox(width: 12),
                      Expanded(child: Text(r.label, style: text.titleMedium)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    if (!_selecting) {
      out.add(const PaperLine('Press and hold an app to move several.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: out.length,
      itemBuilder: (_, i) => out[i],
    );
  }
}
