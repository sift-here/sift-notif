import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_list_screen.dart';
import 'notif_rerun.dart';
import 'notif_self_check.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// A number at the end of a row, in ink: it is read, not tapped.
class CountValue extends StatelessWidget {
  const CountValue(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    formatCount(count),
    style: Theme.of(context).textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: Look.of(context).ink,
    ),
  );
}

/// Insights: how much came, how much was kept quiet, and how it
/// was sorted. Every number opens its list.
class NotifInsightsScreen extends StatefulWidget {
  const NotifInsightsScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<NotifInsightsScreen> createState() => _NotifInsightsScreenState();
}

class _NotifInsightsScreenState extends State<NotifInsightsScreen> {
  NotifInsights? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.source.insights();
      if (!mounted) return;
      setState(() {
        _data = d;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: d == null
          ? _failed
                ? CannotLoad(title: 'Cannot load insights', onRetry: _load)
                : const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: _rows(d),
            ),
    );
  }

  Widget _count(String title, String what, int n, {required bool today}) =>
      SetRow(
        key: ValueKey('count-$what-${today ? 'today' : 'week'}'),
        title: title,
        trailing: CountValue(n),
        onTap: n == 0
            ? null
            : () => _open(
                NotifListScreen.of(
                  source: widget.source,
                  what: what,
                  today: today,
                ),
              ),
      );

  List<Widget> _rows(NotifInsights d) {
    final today = d.todayCounts;
    final week = d.weekCounts;
    int quiet(NotifCounts c) => c.quietOffers + c.quietPosts + c.quietOthers;
    final all = quiet(today) + today.rang + today.silent;
    return [
      WhiteCard(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: SerifCount(
                  formatCount(all),
                  all == 1 ? 'notification today' : 'notifications today',
                ),
              ),
              _count(
                'Offers kept quiet',
                'quiet_offers',
                today.quietOffers,
                today: true,
              ),
            ],
          ),
          _count(
            'Posts kept quiet',
            'quiet_posts',
            today.quietPosts,
            today: true,
          ),
          // Kept quiet as an offer or a post, and sorted as something else
          // since.
          if (today.quietOthers > 0)
            _count(
              'Others kept quiet',
              'quiet_others',
              today.quietOthers,
              today: true,
            ),
          _count('Rang', 'rang', today.rang, today: true),
          if (today.silent > 0)
            _count('Came silently', 'silent', today.silent, today: true),
        ],
      ),
      const GroupLabel('Last 7 days'),
      WhiteCard(
        children: [
          _count('Kept quiet', 'quiet', quiet(week), today: false),
          _count('Rang', 'rang', week.rang, today: false),
          if (week.silent > 0)
            _count('Came silently', 'silent', week.silent, today: false),
          _count(
            'Kept quiet, but mattered',
            'quiet_mattered',
            week.quietMattered,
            today: false,
          ),
        ],
      ),
      const SizedBox(height: 16),
      CardRow(
        child: SetRow(
          key: const ValueKey('self-check-row'),
          title: 'Self-check',
          line: '$siftNotif beside what you did',
          onTap: () => _open(SelfCheckScreen(source: widget.source)),
        ),
      ),
      ..._kinds(d),
      const SizedBox(height: 16),
      // Stays mounted, so a run survives a reload.
      RerunTile(source: widget.source, stale: d.stale, onFinished: _load),
      PaperLine(
        d.modelLoaded
            ? '$siftNotif sorts by rules, and where they are not sure by '
                  '${countOf(d.ngrams, 'letter pattern')} learned from your '
                  'labels.'
            : 'This build sorts by rules only: it has no letter patterns.',
        key: const ValueKey('model-line'),
      ),
    ];
  }

  /// By kind over the last 7 days, each with what it means and who decided.
  List<Widget> _kinds(NotifInsights d) {
    final byType = <String, ({int rules, int model, int none})>{};
    for (final c in d.week) {
      final (:rules, :model, :none) =
          byType[c.type] ?? (rules: 0, model: 0, none: 0);
      byType[c.type] = switch (c.by) {
        'rule' => (rules: rules + c.count, model: model, none: none),
        't1' => (rules: rules, model: model + c.count, none: none),
        _ => (rules: rules, model: model, none: none + c.count),
      };
    }
    if (byType.isEmpty) return const [];
    return [
      const GroupLabel('By kind, last 7 days'),
      WhiteCard(
        children: [
          for (final t in notifTypes)
            if (byType[t] case (:final rules, :final model, :final none))
              SetRow(
                key: ValueKey('kind-$t'),
                title: typeLabel(t),
                line: [
                  typeMeaning(t),
                  [
                    if (rules > 0) '${formatCount(rules)} by rules',
                    if (model > 0) '${formatCount(model)} by the model',
                    if (none > 0)
                      d.modelLoaded
                          ? '${formatCount(none)} before the model'
                          : '${formatCount(none)} with no model',
                  ].join(' · '),
                ].join('\n'),
                trailing: CountValue(rules + model + none),
                onTap: () => _open(
                  NotifListScreen(
                    source: widget.source,
                    title: typeLabel(t),
                    period: 'in the last 7 days',
                    loader: () =>
                        widget.source.itemsOfType(t, dayStart(6), listLimit),
                  ),
                ),
              ),
        ],
      ),
      // A chat's new lines and a changed text each count once.
      const PaperLine('Counts each new message and each change of a text.'),
    ];
  }
}
