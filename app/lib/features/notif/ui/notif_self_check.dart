import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_detail_screen.dart';
import 'notif_insights_screen.dart';
import 'notif_list_screen.dart';
import 'notif_widgets.dart';

/// How many notifications had [would] (through · later · hold) and
/// ended with [outcome]; either null counts them all.
int selfCheckCount(
  List<NotifSelfCheckCell> cells, {
  String? would,
  String? outcome,
}) => cells
    .where(
      (c) =>
          (would == null || c.would == would) &&
          (outcome == null || c.outcome == outcome),
    )
    .fold<int>(0, (s, c) => s + c.count);

/// Would-holds you actually saw and that have an outcome: the ones Sift Notif
/// held never showed, and ones still in the shade say nothing yet.
int wouldHoldsShown(List<NotifSelfCheckCell> cells) => cells
    .where(
      (c) => c.would == 'hold' && c.outcome != 'held' && c.outcome != 'open',
    )
    .fold<int>(0, (s, c) => s + c.count);

/// Would-holds you tapped within 10 minutes. Only taps, never "gone
/// fast" or swipes — what you do with a notification isn't a guide; a tap only
/// ever blocks readiness.
int wouldHoldsTappedFast(List<NotifSelfCheckCell> cells) =>
    selfCheckCount(cells, would: 'hold', outcome: 'opened_fast');

const minCheckDaysReady = 5;
const minCheckAnswersReady = 30;

/// When holding more is safe: decided by your evening-check answers over 14
/// days — at least 5 days and 30 answers, under 5 % "mattered" — with fast
/// taps on would-holds as a safety floor (under 3 %).
({bool ready, String message}) selfCheckReadiness({
  required int checkDays,
  required int answered,
  required int mattered,
  required int shown,
  required int tappedFast,
}) {
  if (checkDays < minCheckDaysReady) {
    return (
      ready: false,
      message: 'Needs $minCheckDaysReady days of daily checks, has $checkDays',
    );
  }
  if (answered < minCheckAnswersReady) {
    return (
      ready: false,
      message:
          'Needs $minCheckAnswersReady answers in the daily checks, '
          'has $answered',
    );
  }
  if (mattered * 100 >= answered * 5) {
    final pct = (mattered * 100 / answered).round();
    return (
      ready: false,
      message: '$pct % of what you checked mattered; aim under 5 %',
    );
  }
  if (shown > 0 && tappedFast * 100 >= shown * 3) {
    final pct = (tappedFast * 100 / shown).round();
    return (
      ready: false,
      message:
          'You opened $pct % of what $siftNotif would keep quiet within 10 minutes; '
          'aim under 3 %',
    );
  }
  return (
    ready: true,
    message:
        'Ready: what $siftNotif would keep quiet almost never mattered to you',
  );
}

/// The readiness line from the 14-day self-check cells and the check status.
({bool ready, String message}) readinessOf(
  List<NotifSelfCheckCell> fortnight,
  NotifCheckStatus status,
) => selfCheckReadiness(
  checkDays: status.fortnightDays,
  answered: status.fortnightAnswered,
  mattered: status.fortnightMattered,
  shown: wouldHoldsShown(fortnight),
  tappedFast: wouldHoldsTappedFast(fortnight),
);

/// Self-check: what Sift Notif would do by today's rules, beside what
/// you did, over 7 days; and whether it may keep more quiet (14 days of your
/// evening checks: taps and swipes don't say what mattered).
class SelfCheckScreen extends StatefulWidget {
  const SelfCheckScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<SelfCheckScreen> createState() => _SelfCheckScreenState();
}

class _SelfCheckScreenState extends State<SelfCheckScreen> {
  List<NotifSelfCheckCell>? _week;
  List<NotifSelfCheckCell> _fortnight = const [];
  List<NotifItem> _mattered = const [];
  int _matteredAll = 0;
  NotifCheckStatus? _status;
  Map<String, String?> _icons = const {};
  bool _failed = false;

  /// The most it lists before "See all".
  static const _shown = 5;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final source = widget.source;
      final insights = await source.insights();
      final week = await source.selfCheck(dayStart(6));
      final fortnight = await source.selfCheck(dayStart(13));
      final mattered = await source.itemsOf(
        'quiet_mattered',
        dayStart(6),
        _shown,
      );
      final icons = await appIcons(source);
      // Readiness comes from the evening checks.
      NotifCheckStatus? status;
      try {
        status = await source.checkStatus();
      } catch (_) {
        status = null;
      }
      if (!mounted) return;
      setState(() {
        _week = week;
        _fortnight = fortnight;
        _mattered = mattered;
        _matteredAll = insights.weekCounts.quietMattered;
        _status = status;
        _icons = icons;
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
    final week = _week;
    return Scaffold(
      appBar: AppBar(title: const Text('Self-check')),
      body: _failed
          ? CannotLoad(title: 'Cannot load the self-check', onRetry: _load)
          : week == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              children: _rows(week),
            ),
    );
  }

  Widget _matteredRow(NotifItem item) => NotifItemRow(
    item: item,
    iconPath: _icons[item.pkg],
    onTap: () => _open(NotifDetailScreen(source: widget.source, id: item.id)),
  );

  List<Widget> _rows(List<NotifSelfCheckCell> week) {
    final fast = selfCheckCount(week, would: 'hold', outcome: 'opened_fast');
    int rang(String outcome) =>
        selfCheckCount(week, would: 'through', outcome: outcome);
    final s = _status;
    final readiness = s == null
        ? (ready: false, message: 'Cannot read your daily checks right now')
        : readinessOf(_fortnight, s);
    return [
      const PaperLine('Last 7 days, by today’s rules', top: 0, bottom: 16),
      CardRow(
        last: _mattered.length < 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SerifCount(
                formatCount(_matteredAll),
                'kept quiet, but mattered',
              ),
            ),
            if (_mattered.isNotEmpty) _matteredRow(_mattered.first),
          ],
        ),
      ),
      for (final (i, item) in _mattered.indexed)
        if (i > 0)
          CardRow(
            first: false,
            last: i == _mattered.length - 1,
            child: _matteredRow(item),
          ),
      if (_matteredAll > _mattered.length && _mattered.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _open(
                NotifListScreen.of(
                  source: widget.source,
                  what: 'quiet_mattered',
                  today: false,
                ),
              ),
              child: Text('See all ${formatCount(_matteredAll)}'),
            ),
          ),
        ),
      const GroupLabel('$siftNotif would keep quiet'),
      WhiteCard(
        children: [
          if (s != null)
            SetRow(
              title: 'You marked Fine',
              trailing: CountValue(s.weekAnswered - s.weekMattered),
            ),
          SetRow(
            key: const ValueKey('self-check-regrets'),
            title: 'You opened it within 10 minutes',
            trailing: CountValue(fast),
            onTap: fast == 0
                ? null
                : () => _open(
                    NotifListScreen(
                      source: widget.source,
                      title: 'Opened within 10 minutes',
                      period: 'in the last 7 days',
                      loader: () =>
                          widget.source.wouldRegrets(dayStart(6), listLimit),
                    ),
                  ),
          ),
        ],
      ),
      const GroupLabel('$siftNotif would ring'),
      WhiteCard(
        children: [
          SetRow(
            title: 'You opened it',
            trailing: CountValue(rang('opened_fast') + rang('opened_later')),
          ),
          SetRow(
            title: 'You swiped it away',
            trailing: CountValue(rang('swiped')),
          ),
        ],
      ),
      const GroupLabel('Can $siftNotif keep more quiet?'),
      CardRow(
        child: Padding(
          key: const ValueKey('self-check-readiness'),
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                readiness.ready ? Icons.check_circle : Icons.hourglass_empty,
                color: readiness.ready
                    ? Look.of(context).act
                    : Look.of(context).ink2,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      readiness.message,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    Text(
                      'From your daily checks, last 14 days',
                      style: TextStyle(color: Look.of(context).ink2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }
}
