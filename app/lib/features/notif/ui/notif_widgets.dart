import 'dart:io';

import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_types.dart';

/// Kept quiet, rang: Sift Notif's two signs, never colour alone.
const quietIcon = Icons.notifications_off_outlined;
const rangIcon = Icons.notifications_outlined;

/// An app's icon as the phone shows it, or its letter where Sift Notif has
/// none.
class AppTile extends StatelessWidget {
  const AppTile({
    super.key,
    required this.label,
    this.iconPath,
    this.size = 40,
  });

  final String label;
  final String? iconPath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = LetterTile(label, size: size);
    final path = iconPath;
    if (path == null || path.isEmpty) return letter;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.3),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => letter,
        ),
      ),
    );
  }
}

/// A tile with a sign instead of a letter: shops together, a kind.
class SignTile extends StatelessWidget {
  const SignTile(this.icon, {super.key, this.size = 40});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = Look.of(context).tiles.last;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: Icon(icon, size: size * 0.5, color: ink),
      ),
    );
  }
}

/// How something came, on the right of its row: kept quiet (the crossed bell),
/// rang (the bell, bold) or neither (it came without a sound).
class CameMark extends StatelessWidget {
  const CameMark(
    this.text, {
    super.key,
    required this.quiet,
    this.silent = false,
    this.spoken,
  });

  final String text;
  final bool quiet;
  final bool silent;

  /// What TalkBack says; without it, the state and [text].
  final String? spoken;

  static const _icon = 18.0;
  static const _gap = 4.0;

  static TextStyle? _style(BuildContext context, {required bool strong}) =>
      Theme.of(context).textTheme.labelMedium?.copyWith(
        fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
      );

  double width(BuildContext context) =>
      textWidth(context, text, _style(context, strong: !quiet && !silent)) +
      (quiet || !silent ? _icon + _gap : 0) +
      1;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final rang = !quiet && !silent;
    return Text.rich(
      TextSpan(
        children: [
          if (quiet || rang)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: _gap),
                child: Icon(
                  quiet ? quietIcon : rangIcon,
                  size: _icon,
                  color: rang ? look.act : look.ink2,
                ),
              ),
            ),
          TextSpan(text: text),
        ],
      ),
      semanticsLabel:
          spoken ??
          '${quiet
              ? 'Kept quiet'
              : rang
              ? 'Rang'
              : 'Came silently'}, $text',
      style: _style(
        context,
        strong: rang,
      )?.copyWith(color: rang ? look.ink : look.ink2),
    );
  }
}

/// One line of a list of notifications: whose, how it came, its words. The
/// mark goes under the name when both don't fit on one line.
class NotifRow extends StatelessWidget {
  const NotifRow({
    super.key,
    required this.tile,
    required this.name,
    required this.mark,
    required this.text,
    this.lines = 2,
    this.note,
    this.below,
    this.onTap,
  });

  final Widget tile;
  final String name;
  final CameMark mark;
  final String text;

  /// How many lines [text] may take.
  final int lines;

  /// Sift Notif's own words, under [text].
  final String? note;

  /// Under it all, from the row's left edge.
  final Widget? below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final style = Theme.of(context).textTheme.titleMedium;
    final words = LayoutBuilder(
      builder: (context, box) {
        final markWidth = mark.width(context);
        final fits =
            textWidth(context, name, style) + 12 + markWidth <= box.maxWidth;
        // A long name on its own line, up to two; a very long one never
        // pushes the mark out when the text is small enough to share.
        final share =
            fits ||
            (!largeText(context) && markWidth < box.maxWidth * 0.45 && _long);
        final title = Text(
          name,
          maxLines: share
              ? 1
              : largeText(context)
              ? 3
              : 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (share)
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  mark,
                ],
              )
            else ...[
              title,
              mark,
            ],
            if (text.isNotEmpty)
              Text(
                text,
                maxLines: lines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: look.ink2),
              ),
            if (note case final note?)
              Text(note, style: TextStyle(color: look.ink2)),
          ],
        );
      },
    );
    final below = this.below;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile,
        const SizedBox(width: 16),
        Expanded(child: words),
      ],
    );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, below == null ? 12 : 4),
          child: below == null
              ? row
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [row, below],
                ),
        ),
      ),
    );
  }

  /// One long name (a mail's subject), not several shops: cut, not wrapped.
  bool get _long => !name.contains(', ');
}

/// Its app, title and words on one line of text: "Adobe: your invoice is
/// ready". The title is left out where the row already says it.
String rowText(String name, String rawTitle, String rawText) {
  // A row has two lines for it: a list's line breaks would leave one word.
  final title = _oneLine(rawTitle);
  final text = _oneLine(rawText);
  if (title.isEmpty || title == name.trim()) return text;
  if (text.isEmpty || text == title) return title;
  if (text.startsWith(title)) return text;
  return '$title: $text';
}

String _oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// One saved notification as a row of a mixed list (each with its app), or of
/// one app's own ([ownApp]: the app isn't named again).
class NotifItemRow extends StatelessWidget {
  const NotifItemRow({
    super.key,
    required this.item,
    this.iconPath,
    this.ownApp = false,
    this.lines = 2,
    this.note,
    this.below,
    this.mark,
    this.onTap,
  });

  final NotifItem item;
  final String? iconPath;
  final bool ownApp;
  final int lines;
  final String? note;
  final Widget? below;
  final CameMark? mark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chat = item.kind == 'chat' && item.title.isNotEmpty;
    final name = chat || (ownApp && item.title.isNotEmpty)
        ? item.title
        : item.label;
    final quiet = wasQuiet(item.decision);
    return NotifRow(
      tile: chat
          ? LetterTile(item.title, person: true)
          : AppTile(label: item.label, iconPath: iconPath),
      name: name,
      mark:
          mark ?? CameMark(when(item.time), quiet: quiet, silent: item.silent),
      text: rowText(name, item.title, item.text),
      lines: lines,
      note: note,
      below: below,
      onTap: onTap,
    );
  }
}

/// "23 kept quiet" · "All": which of a list's two faces shows. The picked one
/// is tonal with a teal edge.
class PickChip extends StatelessWidget {
  const PickChip({
    super.key,
    required this.label,
    required this.picked,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Semantics(
      button: true,
      selected: picked,
      child: Material(
        color: picked ? look.tonal : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: picked ? look.act : look.edge,
            width: picked ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: EdgeInsets.fromLTRB(icon == null ? 16 : 12, 6, 16, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon case final icon?) ...[
                    Icon(icon, size: 18, color: look.ink),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: look.ink,
                        fontWeight: picked ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The two chips over a list.
class QuietOrAll extends StatelessWidget {
  const QuietOrAll({
    super.key,
    required this.quietLabel,
    required this.quietOnly,
    required this.onPick,
  });

  final String quietLabel;
  final bool quietOnly;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(pageSide, 0, pageSide, 16),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        PickChip(
          key: const ValueKey('chip-quiet'),
          icon: quietIcon,
          label: quietLabel,
          picked: quietOnly,
          onTap: () => onPick(true),
        ),
        PickChip(
          key: const ValueKey('chip-all'),
          label: 'All',
          picked: !quietOnly,
          onTap: () => onPick(false),
        ),
      ],
    ),
  );
}

/// A quiet line on the paper, under or over a card.
class PaperLine extends StatelessWidget {
  const PaperLine(this.text, {super.key, this.top = 12, this.bottom = 0});

  final String text;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(pageSide + 4, top, pageSide + 4, bottom),
    child: Text(text, style: TextStyle(color: Look.of(context).ink2)),
  );
}

/// "Could not load", with the button that tries again.
class CannotLoad extends StatelessWidget {
  const CannotLoad({
    super.key,
    required this.title,
    this.line,
    required this.onRetry,
  });

  final String title;
  final String? line;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => EmptyPage(
    EmptyCard(
      icon: Icons.error_outline,
      title: title,
      line: line,
      action: FilledButton(onPressed: onRetry, child: const Text('Try again')),
    ),
  );
}

/// One line at the bottom of the screen, over the last one.
void showLine(BuildContext context, String text, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(text),
      action: action,
      // With an action a SnackBar stays up by default.
      persist: false,
    ),
  );
}

/// "1.2 MB", "340 KB", "12 B".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.round()} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  return '${(mb / 1024).toStringAsFixed(1)} GB';
}

/// What an app sent, counted: "22 offers", "9 posts", "2 offers, 9 posts";
/// "3 notifications" when some of them are neither.
String quietCount({
  required int count,
  required int offers,
  required int posts,
}) => offers + posts < count
    ? countOf(count, 'notification')
    : [
        if (offers > 0) countOf(offers, 'offer'),
        if (posts > 0) countOf(posts, 'post'),
      ].join(', ');

/// "Shop A, Shop B, Shop C"; more than four: three and "2 more".
String shopNames(List<String> shops) => shops.length <= 4
    ? shops.join(', ')
    : '${shops.take(3).join(', ')} and ${shops.length - 3} more';

/// How a notification left, in plain words.
String removedByText(String removedBy) => switch (removedBy) {
  // Android says the same for a swipe, "Clear all" and a tap that opened it.
  'you' => 'You cleared it',
  'app' => 'The app removed it',
  // The safety brake on an app that keeps re-posting (StormGuard
  // snoozes it for an hour), not "for later".
  'sift' => 'Kept quiet',
  'snoozed' => 'Kept quiet for an hour',
  'unknown' => 'Gone while $siftNotif was not listening',
  // You tapped it in Sift Notif and it clears itself on a tap. Not
  // "opened": every visit to its screen in Sift Notif is an open.
  'opened_in_sift' => 'You tapped it in $siftNotif',
  '' => 'Still showing',
  _ => 'Gone',
};

/// One line of a notification's History.
class HistoryLine {
  const HistoryLine({
    required this.time,
    required this.label,
    this.endTime,
    this.detail = '',
  });

  /// Millis; for a merged run, the first.
  final int time;

  /// Millis of the last of a merged run, when it differs from [time].
  final int? endTime;
  final String label;

  /// Shown muted under the label (the text a change brought).
  final String detail;
}

/// How it came, in words, for History. "Rang" only where its channel makes a
/// sound; a phone on silent or Do Not Disturb Sift Notif can't see.
String arrivedText(String decision, {bool silent = false}) =>
    switch (decision) {
      'held' => 'Arrived, kept quiet',
      'snoozed' => 'Arrived, kept quiet for an hour',
      'allowed' || 'cant_hold' when silent => 'Arrived silently',
      'allowed' => 'Arrived, rang',
      'cant_hold' => 'Arrived, rang: it comes back when kept quiet',
      'live' => 'Arrived silently',
      _ => 'Arrived',
    };

/// Events (oldest first) as History lines: consecutive repeats merge into one
/// "Came again ×N" line spanning first to last time. [chat]: its messages show
/// what changed, so only how it came and went is listed.
List<HistoryLine> historyLines(
  List<NotifEventRow> events, {
  bool chat = false,
}) {
  final out = <HistoryLine>[];
  var i = 0;
  while (i < events.length) {
    final e = events[i];
    switch (e.kind) {
      case 'repeat':
        var j = i;
        while (j + 1 < events.length && events[j + 1].kind == 'repeat') {
          j++;
        }
        final n = j - i + 1;
        final last = events[j].time;
        if (!chat) {
          out.add(
            HistoryLine(
              time: e.time,
              endTime: last == e.time ? null : last,
              label: n > 1 ? 'Came again ×$n' : 'Came again',
            ),
          );
        }
        i = j + 1;
        continue;
      case 'posted':
        out.add(
          HistoryLine(
            time: e.time,
            label: arrivedText(e.decision, silent: e.silent),
          ),
        );
      case 'updated':
        if (!chat) {
          out.add(
            HistoryLine(
              time: e.time,
              label: e.text.isEmpty ? 'Changed' : 'Changed to',
              detail: e.text,
            ),
          );
        }
      case 'removed':
        // Keeping quiet is taking it down: said once, on the line it came.
        final said =
            out.isNotEmpty && out.last.label.startsWith('Arrived, kept quiet');
        final bySift = e.removedBy == 'sift' || e.removedBy == 'snoozed';
        if (!(bySift && said)) {
          out.add(HistoryLine(time: e.time, label: removedByText(e.removedBy)));
        }
      case 'action':
        // One of the app's buttons tapped in Sift Notif (its name only).
        out.add(
          HistoryLine(
            time: e.time,
            label: 'You tapped ${e.decision} in $siftNotif',
          ),
        );
      case 'reply':
        // A reply sent from Sift Notif (never its text).
        out.add(
          HistoryLine(time: e.time, label: 'You replied from $siftNotif'),
        );
      default:
        out.add(HistoryLine(time: e.time, label: e.kind));
    }
    i++;
  }
  return out;
}

/// "2:05 PM" today, "Yesterday, 11:05 PM", "Sat 21 Nov, 2:05 PM" before.
String stamp(int ms, {DateTime? now}) {
  final label = day(ms, now: now);
  return label == 'Today' ? clock(ms) : '$label, ${clock(ms)}';
}

/// A History line's time: "2:05 PM", a range "2:05 PM to 2:20 PM", with the
/// end's day too when it differs. Inside one minute: one time.
String stampRange(int start, int? end, {DateTime? now}) {
  final from = stamp(start, now: now);
  if (end == null) return from;
  if (day(start, now: now) != day(end, now: now)) {
    return '$from to ${stamp(end, now: now)}';
  }
  final to = clock(end);
  return to == clock(start) ? from : '$from to $to';
}

/// The History section: one white card, a line each.
class HistoryCard extends StatelessWidget {
  const HistoryCard({super.key, required this.lines});

  final List<HistoryLine> lines;

  @override
  Widget build(BuildContext context) {
    final ink2 = TextStyle(color: Look.of(context).ink2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GroupLabel('History'),
        WhiteCard(
          children: [
            for (final l in lines)
              SetRow(
                title: l.label,
                line: l.detail.isEmpty ? null : l.detail,
                trailing: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    stampRange(l.time, l.endTime),
                    textAlign: largeText(context) ? null : TextAlign.end,
                    style: ink2,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A chat's words: theirs white from the left, yours tonal from the right, with
/// the sender above when [sender] is given.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.text,
    this.mine = false,
    this.under,
    this.sender,
    this.onTap,
    this.selectable = true,
  });

  final String text;
  final bool mine;

  /// Its time, or that it was sent.
  final Widget? under;
  final String? sender;

  /// The text can be selected (false while the chat opens on a tap).
  final bool selectable;

  /// Set while the chat is still in your notifications; a tap opens
  /// that chat. The text is then plain, as in the shade (selectable again once
  /// the chat leaves your notifications; Copy copies the thread).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(color: look.ink);
    const round = Radius.circular(20);
    const corner = Radius.circular(4);
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageSide, 4, pageSide, 4),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.82,
          ),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sender case final sender? when sender.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                  child: Text(
                    sender,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: look.act,
                    ),
                  ),
                ),
              Material(
                color: mine ? look.tonal : look.card,
                borderRadius: BorderRadius.only(
                  topLeft: mine ? round : corner,
                  topRight: mine ? corner : round,
                  bottomLeft: round,
                  bottomRight: round,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    // While live the bubble is a tap target, as in the shade:
                    // a selecting gesture and an opening tap on the same words
                    // can't be told apart reliably.
                    child: selectable
                        ? SelectableText(text, style: style)
                        : Text(text, style: style),
                  ),
                ),
              ),
              if (under case final under?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: DefaultTextStyle.merge(
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: look.ink2,
                    ),
                    child: under,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page's own head: a large tile, who, and a line on how it came.
class PageHead extends StatelessWidget {
  const PageHead({
    super.key,
    required this.tile,
    required this.name,
    required this.under,
  });

  final Widget tile;
  final String name;
  final List<Widget> under;

  static const tileSize = 56.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(pageSide, 4, pageSide, 12),
    child: Row(
      children: [
        tile,
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: under,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Sift Notif is on screen, so looking again every few seconds is worth it.
bool get siftInSight => switch (WidgetsBinding.instance.lifecycleState) {
  null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
  _ => false,
};
