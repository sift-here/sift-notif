import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_list_screen.dart';
import 'notif_self_check.dart';
import 'notif_shops_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// How long Sift Notif only watches, and how many evening checks you do
/// before it starts learning with you.
const watchDays = 7;
const minCheckDays = 3;

/// The three steps Sift Notif goes through with you.
enum CheckPhase { watching, learning, ready }

/// Which step Sift Notif is on. [ready] is the Insights readiness line; the
/// last 3 checks must also have found nothing that mattered.
CheckPhase checkPhase({
  required int? firstRecordedAt,
  required int now,
  required int checkDays,
  required bool ready,
  required int recentMattered,
}) {
  final daysWatching = firstRecordedAt == null
      ? 0
      : (now - firstRecordedAt) ~/ 86400000;
  if (daysWatching < watchDays || checkDays < minCheckDays) {
    return CheckPhase.watching;
  }
  if (ready && recentMattered == 0) return CheckPhase.ready;
  return CheckPhase.learning;
}

/// The same readiness the Insights self-check shows: 14 days of evening
/// checks, with fast taps on would-holds as a floor.
Future<bool> checkReadiness(NotifSource source, NotifCheckStatus status) async {
  final now = DateTime.now();
  final since = DateTime(
    now.year,
    now.month,
    now.day,
  ).subtract(const Duration(days: 13)).millisecondsSinceEpoch;
  final cells = await source.selfCheck(since);
  return readinessOf(cells, status).ready;
}

/// Which step Sift Notif is on, and the figures it rests on.
typedef CheckPhaseInfo = ({CheckPhase phase, NotifCheckStatus status, int now});

Future<CheckPhaseInfo> loadCheckPhase(NotifSource source) async {
  final status = await source.checkStatus();
  var ready = false;
  try {
    ready = await checkReadiness(source, status);
  } catch (_) {
    // no readiness: the phase stays below "ready"
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  return (
    phase: checkPhase(
      firstRecordedAt: status.firstRecordedAt,
      now: now,
      checkDays: status.checkDays,
      ready: ready,
      recentMattered: status.recentMattered,
    ),
    status: status,
    now: now,
  );
}

/// Which step Sift Notif is on with you, in one line under the check's
/// title.
String phaseLine(CheckPhaseInfo info) {
  final first = info.status.firstRecordedAt;
  final days = first == null ? 0 : (info.now - first) ~/ 86400000;
  return switch (info.phase) {
    // "Day 1" on the first day.
    CheckPhase.watching =>
      'Step 1 of 3, watching: day ${math.min(days + 1, watchDays)} of '
          '$watchDays, ${math.min(info.status.checkDays, minCheckDays)} of '
          '$minCheckDays checks',
    CheckPhase.learning => 'Step 2 of 3: your answers teach $siftNotif',
    CheckPhase.ready =>
      'Step 3 of 3: $siftNotif is ready to keep more quiet, in a coming update',
  };
}

/// The chips are the answer, one tap a row. Stored as an answer and a tag.
const checkTags = [
  ('work', 'Work'),
  ('personal', 'Personal'),
  ('money', 'Money'),
  ('interest', 'Interest'),
  ('noise', 'Noise'),
];

/// Work, personal and money mattered (should ring). Interest can wait and
/// noise is a clear hold: both are "fine" for holding, so an interesting
/// post doesn't count against readiness.
String checkAnswerFor(String tag) =>
    const {'work', 'personal', 'money'}.contains(tag) ? 'mattered' : 'fine';

/// The evening check: what Sift Notif kept quiet today, or would have.
/// Did any of them matter to you?
class NotifCheckScreen extends StatefulWidget {
  const NotifCheckScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<NotifCheckScreen> createState() => _NotifCheckScreenState();
}

class _NotifCheckScreenState extends State<NotifCheckScreen> {
  List<NotifCheckItem>? _items;
  CheckPhaseInfo? _info;
  Map<String, String?> _icons = const {};
  bool _failed = false;

  NotifSource get _source => widget.source;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _failed = false;
      _items = null;
    });
    try {
      final items = await _source.checkItems();
      // Read with the items, so the day it counts is the one on
      // screen; a failure just means no sheet.
      var shops = const <ShopOfferQuestion>[];
      try {
        shops = await _source.shopOfferQuestions();
      } catch (_) {
        // no questions this time
      }
      CheckPhaseInfo? info;
      try {
        // Opened straight from the evening notification, Home may
        // not have read the switch yet; the phase card's words follow it.
        holdOffersNow.value = (await _source.status()).holdOffers;
      } catch (_) {
        // keep the last known value
      }
      try {
        info = await loadCheckPhase(_source);
      } catch (_) {
        // the list still works without the card
      }
      final icons = await appIcons(_source);
      if (!mounted) return;
      setState(() {
        _items = items;
        _icons = icons;
        _info = info;
        _shopQuestions = shops;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _set(NotifCheckItem c, String? answer, String? tag) async {
    final oldAnswer = c.answer;
    final oldTag = c.tag;
    setState(() {
      c.answer = answer;
      c.tag = answer == null ? null : tag;
    });
    try {
      await _source.answerCheck(c.item.id, c.answer, c.tag);
    } catch (_) {
      // Never let the screen show an answer that wasn't saved: Done would
      // then store it as "fine". Only if nothing newer was
      // set meanwhile (a later tap may have saved).
      // The tag too: Work then Personal are both "mattered".
      if (!mounted || c.answer != answer || c.tag != tag) return;
      setState(() {
        c.answer = oldAnswer;
        c.tag = oldTag;
      });
      showLine(context, 'Could not save. Try again');
    }
  }

  Future<void> _pickTime() async {
    var minute = _info?.status.checkMinute ?? 21 * 60;
    try {
      minute = (await _source.checkStatus()).checkMinute;
    } catch (_) {
      // keep the default
    }
    if (!mounted) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (picked == null) return;
    try {
      await _source.setCheckMinute(picked.hour * 60 + picked.minute);
    } catch (_) {
      if (mounted) showLine(context, 'Could not change the time');
      return;
    }
    if (!mounted) return;
    showLine(
      context,
      'Daily check at ${clockOfMinutes(picked.hour * 60 + picked.minute)}',
    );
  }

  Future<void> _allowReminder() async {
    try {
      await _source.allowOwnNotifications();
    } catch (_) {
      if (mounted) showLine(context, 'Could not open that setting');
      return;
    }
    // Only the line under the title may change: the answers stay.
    try {
      final info = await loadCheckPhase(_source);
      if (mounted) setState(() => _info = info);
    } catch (_) {
      // the line stays as it was
    }
  }

  /// True while Done is saving: a second tap must not pop twice.
  bool _finishing = false;

  /// The shops to ask about after Done (up to 3).
  List<ShopOfferQuestion> _shopQuestions = const [];

  Future<void> _done(List<NotifCheckItem> items) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    // A tap on Sift Notif's notification meanwhile may already have taken
    // Sift Notif back home; closing then would close home, the bottom screen.
    final route = ModalRoute.of(context);
    try {
      await _source.finishCheck([for (final c in items) c.item.id]);
    } catch (_) {
      if (mounted) setState(() => _finishing = false);
      messenger.showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not save. Try again'),
        ),
      );
      return;
    }
    if (!mounted) return;
    // The answers are saved; a short sheet asks once about the shops
    // whose offers Sift Notif kept quiet. Back and "All fine" never get here.
    ShopOffersResult? shops;
    if (_shopQuestions.isNotEmpty) {
      shops = await showShopOffersSheet(
        context,
        _source,
        _shopQuestions,
        icons: _icons,
      );
      if (!mounted) return;
    }
    if (route?.isCurrent ?? false) nav.pop();
    // The check's answers are saved either way; if the shops' save failed they
    // simply come up another evening (nothing was marked asked), and the screen
    // is gone, so there's nothing to try again here.
    final ringed = shops == null || !shops.saved
        ? null
        : ringedLine(shops.ringLabels);
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: ringed == null
            ? const Text('Thanks. $siftNotif learns from this')
            : Text('Thanks. $siftNotif learns from this\n$ringed'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    // Back while Done saves would pop the screen, then Done would pop the
    // one under it.
    return PopScope(canPop: !_finishing, child: _scaffold(items));
  }

  Widget _scaffold(List<NotifCheckItem>? items) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily check'),
        actions: [
          IconButton(
            tooltip: 'Check time',
            icon: const Icon(Icons.schedule),
            onPressed: _pickTime,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _body(items)),
          if (items != null && items.isNotEmpty)
            Foot(
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 56),
                  ),
                  onPressed: _finishing ? null : () => _done(items),
                  child: const Text('The rest were fine'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// Which step Sift Notif is on, and that its reminder can't come, if so.
  List<Widget> _step() {
    final info = _info;
    return [
      if (info != null)
        Padding(
          key: const ValueKey('phase-line'),
          padding: const EdgeInsets.symmetric(horizontal: pageSide),
          child: Text(
            phaseLine(info),
            style: TextStyle(color: Look.of(context).ink2),
          ),
        ),
      if (info != null && !info.status.notifAllowed)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CardRow(
            child: SetRow(
              key: const ValueKey('phase-notif-off'),
              title: '$siftNotif cannot remind you in the evening',
              line: '$siftNotif’s own notifications are off',
              trailing: const RowValue('Turn on'),
              onTap: _allowReminder,
            ),
          ),
        ),
      if (info != null) const SizedBox(height: 16),
    ];
  }

  Widget _body(List<NotifCheckItem>? items) {
    if (_failed) {
      return CannotLoad(title: 'Cannot load today’s check', onRetry: _load);
    }
    if (items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        if (items.isEmpty) ...[
          ..._step(),
          const EmptyCard(
            icon: Icons.check,
            title: 'Nothing to check today',
            line:
                '$siftNotif would have kept nothing quiet, or you already opened it.',
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(pageSide, 0, pageSide, 8),
            child: Semantics(
              header: true,
              child: Text('Did any of these matter?', style: serif(28, 36)),
            ),
          ),
          ..._step(),
          for (final (i, c) in items.indexed)
            CardRow(
              first: i == 0,
              last: i == items.length - 1,
              child: _CheckRow(
                item: c,
                iconPath: _icons[c.item.pkg],
                onChanged: _set,
              ),
            ),
        ],
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.item,
    required this.iconPath,
    required this.onChanged,
  });

  final NotifCheckItem item;
  final String? iconPath;
  final void Function(NotifCheckItem c, String? answer, String? tag) onChanged;

  /// The chip shown chosen, and the one a tap clears. "passed" (Done without
  /// a look) shows as not answered (one test for both).
  bool _isChosen(String tag) =>
      item.tag == tag && (item.answer == 'mattered' || item.answer == 'fine');

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final n = item.item;
    return NotifItemRow(
      item: n,
      iconPath: iconPath,
      // All there is to judge it by.
      lines: 3,
      // These rang; Sift Notif only would have kept them quiet.
      note: wasQuiet(n.decision)
          ? null
          : n.would == 'later'
          ? '$siftNotif would keep it for later'
          : '$siftNotif would keep it quiet',
      below: Padding(
        padding: const EdgeInsets.only(top: 4),
        child:
            // One tap says what it was. Tap the chosen chip again to clear it. Untapped rows
            // become "fine" on Done, as before.
            Wrap(
              spacing: 4,
              children: [
                for (final (value, label) in checkTags)
                  Semantics(
                    button: true,
                    selected: _isChosen(value),
                    child: TextButton(
                      key: ValueKey('tag-${n.id}-$value'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        backgroundColor: _isChosen(value) ? look.tonal : null,
                        foregroundColor: _isChosen(value) ? look.ink : look.act,
                        side: _isChosen(value)
                            ? BorderSide(color: look.act, width: 1.5)
                            : null,
                        textStyle: text.labelMedium,
                      ),
                      onPressed: () => _isChosen(value)
                          ? onChanged(item, null, null)
                          : onChanged(item, checkAnswerFor(value), value),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isChosen(value)) ...[
                            const Icon(Icons.check, size: 18),
                            const SizedBox(width: 4),
                          ],
                          Text(label),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
      ),
    );
  }
}
