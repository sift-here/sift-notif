import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_repository.dart';
import '../data/notif_source.dart';
import 'notif_app_screen.dart';
import 'notif_priority_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// Every app that has posted, by name, with a search box; a row opens that
/// app's notifications. Sift Notif decides what it
/// keeps quiet, so there is no list of apps to keep.
class NotifAppsScreen extends StatefulWidget {
  const NotifAppsScreen({super.key, required this.repository});

  final NotifRepository repository;

  @override
  State<NotifAppsScreen> createState() => _NotifAppsScreenState();
}

class _NotifAppsScreenState extends State<NotifAppsScreen> {
  List<NotifAppRow>? _apps;
  bool _failed = false;
  final _search = TextEditingController();

  NotifRepository get _repo => widget.repository;

  /// Counts and flags change while the screen is open.
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _changes = _repo.changes.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _changes?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final apps = [
        for (final a in await _repo.source.apps())
          if (a.total > 0) a,
      ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    return Scaffold(
      appBar: AppBar(title: const Text('Apps')),
      body: apps == null
          ? _failed
                ? CannotLoad(title: 'Cannot load apps', onRetry: _load)
                : const Center(child: CircularProgressIndicator())
          // Search stays above the list, and keeps its text.
          : Column(
              children: [
                PillField(
                  controller: _search,
                  icon: Icons.search,
                  fieldKey: const ValueKey('apps-search'),
                  hint: 'Search apps',
                  onChanged: (_) => setState(() {}),
                  onClear: () => setState(_search.clear),
                ),
                Expanded(child: _list(apps)),
              ],
            ),
    );
  }

  Widget _list(List<NotifAppRow> apps) {
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final a in apps)
        if (a.label.toLowerCase().contains(query)) a,
    ];
    final top = query.isNotEmpty
        ? const <Widget>[]
        : [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: CardRow(
                child: SetRow(
                  key: const ValueKey('app-priority-row'),
                  title: 'App priority',
                  line: 'Which apps may keep posts quiet',
                  onTap: () => _open(NotifPriorityScreen(repository: _repo)),
                ),
              ),
            ),
          ];
    return ListView.builder(
      padding: const EdgeInsets.only(top: 16, bottom: 24),
      itemCount: top.length + (shown.isEmpty ? 1 : shown.length),
      itemBuilder: (_, n) {
        if (n < top.length) return top[n];
        if (shown.isEmpty) {
          return EmptyCard(
            icon: Icons.apps_outlined,
            title: query.isEmpty ? 'No apps yet' : 'No app matches',
            line: query.isEmpty
                ? 'An app shows here after its first notification.'
                : 'Nothing here is called “${_search.text.trim()}”.',
          );
        }
        final i = n - top.length;
        return CardRow(
          first: i == 0,
          last: i == shown.length - 1,
          child: _AppRow(
            app: shown[i],
            onTap: () => _open(
              NotifAppScreen(
                repository: _repo,
                pkg: shown[i].pkg,
                label: shown[i].label,
                quietOnly: false,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({required this.app, required this.onTap});

  final NotifAppRow app;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final ink2 = TextStyle(color: look.ink2);
    final priority = app.priority;
    final value = priority == null
        ? null
        : Text(priorityLabel(priority), style: ink2);
    final under = largeText(context);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTile(label: app.label, iconPath: app.iconPath),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              app.label,
                              maxLines: under ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium,
                            ),
                          ),
                          if (value != null && !under) ...[
                            const SizedBox(width: 12),
                            value,
                          ],
                        ],
                      ),
                      if (value != null && under) value,
                      for (final line in [
                        if (app.priorityBy == 'you')
                          'You chose'
                        else if ((app.priorityWhy ?? '').isNotEmpty)
                          app.priorityWhy!,
                        // Sift Notif's own words, and true.
                        if (app.cantHold)
                          'Some come back when kept quiet, and those ring',
                        if (app.flooding) 'Sent 500+ in a day',
                      ])
                        Text(line, style: ink2),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
