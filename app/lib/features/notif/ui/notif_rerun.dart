import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_source.dart';
import 'notif_notes.dart';
import 'notif_widgets.dart';

/// "Re-sort all": today's classifier on every saved notification, one
/// call per 1 500, so the phone's other screens keep working. How far, and
/// Stop, while it runs; stops when you press Stop or leave the screen.
/// Shared by Insights (a row) and home (a note).
class RerunTile extends StatefulWidget {
  const RerunTile({
    super.key,
    required this.source,
    required this.stale,
    this.total = 0,
    this.onFinished,
    this.onHome = false,
    this.quiet = false,
  });

  final NotifSource source;

  /// Saved versions an older classifier judged.
  final int stale;

  /// Saved notifications in all; 0: not known.
  final int total;

  /// After a run (finished, stopped or failed): reload what the screen shows.
  final Future<void> Function()? onFinished;

  /// Home: a note, and nothing at all when everything is current (Insights
  /// keeps its row).
  final bool onHome;

  /// Another note is up, and home shows one at a time. A run that is going
  /// still shows.
  final bool quiet;

  @override
  State<RerunTile> createState() => _RerunTileState();
}

class _RerunTileState extends State<RerunTile>
    with AutomaticKeepAliveClientMixin {
  /// One run at a time across screens: Insights opened over a running home
  /// mustn't start a second one.
  static bool _runningAnywhere = false;

  bool _running = false;
  bool _stop = false;
  int _done = 0;
  int _total = 0;
  int _notifications = 0;
  int _changed = 0;

  /// A ListView drops rows scrolled far away; a running one must stay, or the
  /// run stops half done (Insights scrolls).
  @override
  bool get wantKeepAlive => _running;

  void _setRunning(bool v) {
    _running = v;
    _runningAnywhere = v;
    updateKeepAlive();
  }

  @override
  void dispose() {
    if (_running) _runningAnywhere = false;
    super.dispose();
  }

  Future<void> _rerun() async {
    if (_running) return;
    if (_runningAnywhere) {
      showLine(context, 'Already re-sorting');
      return;
    }
    setState(() {
      _setRunning(true);
      _stop = false;
      _done = 0;
      _total = 0;
      _notifications = 0;
      _changed = 0;
    });
    var after = 0;
    var finished = false;
    var failed = false;
    try {
      while (true) {
        final p = await widget.source.reclassify(after);
        if (!mounted) return;
        after = p.lastId;
        setState(() {
          _done += p.done;
          _notifications += p.notifications;
          _changed += p.changed;
          if (_total == 0) _total = p.done + p.remaining;
        });
        if (p.remaining == 0) finished = true;
        if (finished || p.done == 0 || _stop) break;
      }
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    final sorted = countOf(_notifications, 'notification');
    final changed = '${formatCount(_changed)} changed';
    setState(() => _setRunning(false));
    showLine(
      context,
      failed
          ? 'Could not re-sort. Try again'
          : finished
          ? 'Re-sorted $sorted: $changed'
          : 'Stopped. Re-sorted $sorted: $changed',
    );
    await widget.onFinished?.call();
  }

  double? get _part => _total == 0 ? null : (_done / _total).clamp(0.0, 1.0);

  VoidCallback? get _onStop =>
      _stop ? null : () => setState(() => _stop = true);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.onHome) {
      if (!_running && (widget.quiet || widget.stale == 0)) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _running
            ? ResortingNote(part: _part, onStop: _onStop)
            : ResortNote(total: widget.total, onResort: _rerun),
      );
    }
    return CardRow(
      child: _running
          ? SetRow(
              title: 'Re-sorting',
              line: _part == null ? null : '${(_part! * 100).floor()}%',
              trailing: TextButton(
                key: const ValueKey('re-run-stop'),
                onPressed: _onStop,
                child: const Text('Stop'),
              ),
            )
          : SetRow(
              key: const ValueKey('re-run-all'),
              title: 'Re-sort all',
              line: widget.stale > 0
                  ? '${formatCount(widget.stale)} sorted by older rules'
                  : 'Gives every saved notification today’s rules',
              onTap: _rerun,
            ),
    );
  }
}
