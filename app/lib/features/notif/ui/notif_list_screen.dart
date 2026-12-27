import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'notif_detail_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// The most a list shows; its count then says "500+".
const listLimit = 500;

/// Each app's saved icon, by package; empty when they can't be read (then the
/// tiles are letters).
Future<Map<String, String?>> appIcons(NotifSource source) async {
  try {
    return {for (final a in await source.apps()) a.pkg: a.iconPath};
  } catch (_) {
    return const {};
  }
}

/// Midnight [daysAgo] days back, on the phone's clock.
int dayStart(int daysAgo) {
  final now = DateTime.now();
  return DateTime(
    now.year,
    now.month,
    now.day - daysAgo,
  ).millisecondsSinceEpoch;
}

/// The notifications behind a number: how many, then
/// each with its app and text. Tap one to see how Sift Notif sorted it.
class NotifListScreen extends StatefulWidget {
  const NotifListScreen({
    super.key,
    required this.source,
    required this.title,
    required this.period,
    required this.loader,
    this.adsApart = false,
  });

  /// The list behind one of Insights' counts ([what] as in
  /// [NotifSource.itemsOf]), today or over the last 7 days.
  NotifListScreen.of({
    super.key,
    required this.source,
    required String what,
    required bool today,
  }) : title = switch (what) {
         'quiet_offers' => 'Offers kept quiet',
         'quiet_posts' => 'Posts kept quiet',
         'quiet_others' => 'Others kept quiet',
         'quiet' => 'Kept quiet',
         'rang' => 'Rang',
         'silent' => 'Came silently',
         'quiet_mattered' => 'Kept quiet, but mattered',
         _ => 'Notifications',
       },
       period = today ? 'today' : 'in the last 7 days',
       adsApart = what == 'quiet_offers',
       loader = (() =>
           source.itemsOf(what, dayStart(today ? 0 : 6), listLimit));

  /// What a row of joined shops on home counted ([pkgs] its apps), so the list
  /// is as long as the row said.
  NotifListScreen.shops({
    super.key,
    required this.source,
    required List<String> pkgs,
    required bool today,
  }) : title = 'Offers kept quiet',
       period = today ? 'today' : 'before today',
       adsApart = false,
       loader = (() => source.shopItems(pkgs, today, listLimit));

  final NotifSource source;
  final String title;

  /// After the count: "today", "in the last 7 days".
  final String period;

  /// Loads the notifications, newest first.
  final Future<List<NotifItem>> Function() loader;

  /// Offers sent as a chat get their own group: a person's name is on them.
  final bool adsApart;

  @override
  State<NotifListScreen> createState() => _NotifListScreenState();
}

class _NotifListScreenState extends State<NotifListScreen> {
  List<NotifItem>? _items;
  Map<String, String?> _icons = const {};
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final items = await widget.loader();
      final icons = await appIcons(widget.source);
      if (!mounted) return;
      setState(() {
        _items = items;
        _icons = icons;
      });
      // They are on screen now: the permanent notification lets them go.
      for (final pkg in {
        for (final i in items)
          if (wasQuiet(i.decision) && !i.seen) i.pkg,
      }) {
        await widget.source.markSeen(pkg);
      }
    } catch (_) {
      if (mounted && _items == null) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: _body(context),
  );

  Widget _body(BuildContext context) {
    final items = _items;
    if (_failed) {
      return CannotLoad(title: 'Cannot load them', onRetry: _load);
    }
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      return EmptyPage(
        EmptyCard(
          icon: Icons.inbox_outlined,
          title: 'None',
          line: 'Nothing ${widget.period}.',
        ),
      );
    }
    final List<(String, List<NotifItem>)> groups;
    if (widget.adsApart) {
      final offers = [
        for (final i in items)
          if (i.kind != 'chat') i,
      ];
      final ads = [
        for (final i in items)
          if (i.kind == 'chat') i,
      ];
      groups = [
        if (offers.isNotEmpty)
          ('Offers · ${formatCount(offers.length)}', offers),
        if (ads.isNotEmpty)
          ('Ads sent as a chat · ${formatCount(ads.length)}', ads),
      ];
    } else {
      groups = byDay(items);
    }
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageSide),
        child: SerifCount(
          items.length >= listLimit ? '$listLimit+' : formatCount(items.length),
          widget.period,
        ),
      ),
      for (final (label, group) in groups) ...[
        GroupLabel(label),
        ..._group(group),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i],
    );
  }

  Iterable<Widget> _group(List<NotifItem> items) => [
    for (final (i, item) in items.indexed)
      CardRow(
        first: i == 0,
        last: i == items.length - 1,
        child: NotifItemRow(
          item: item,
          iconPath: _icons[item.pkg],
          mark: CameMark(
            // Under a day's name the clock is enough.
            widget.adsApart ? when(item.time) : clock(item.time),
            quiet: wasQuiet(item.decision),
            silent: item.silent,
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  NotifDetailScreen(source: widget.source, id: item.id),
            ),
          ),
        ),
      ),
  ];
}

/// [items] (newest first) under their days: "Today", "Yesterday", "Sat 21 Nov".
List<(String, List<NotifItem>)> byDay(List<NotifItem> items, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final out = <(String, List<NotifItem>)>[];
  for (final item in items) {
    final label = day(item.time, now: n);
    if (out.isEmpty || out.last.$1 != label) out.add((label, []));
    out.last.$2.add(item);
  }
  return out;
}
