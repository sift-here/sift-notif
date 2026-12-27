import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_list_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// A chat thread's title: the conversation's own title (a group's
/// name), else the notification title ("Ravi"), else the app.
String chatTitle(NotifDetail d) {
  // Some WhatsApp versions append a count: "Family (3 messages)" (not
  // verified).
  final conv = (d.conversationTitle ?? '')
      .replaceFirst(RegExp(r'\s*\(\d+ (new )?messages?\)$'), '')
      .trim();
  if (conv.isNotEmpty) return conv;
  return d.item.title.isEmpty ? d.item.label : d.item.title;
}

/// One notification in full: who, how it came, its words, how Sift
/// Notif sorted it and its History; a chat as its messages, with a reply box
/// while the notification is there. While it is, anything else shows
/// as the shade shows it (a card with the app's own buttons; a tap opens what
/// the shade's tap opens), and the screen follows changes.
class NotifDetailScreen extends StatefulWidget {
  const NotifDetailScreen({super.key, required this.source, required this.id});

  final NotifSource source;
  final int id;

  @override
  State<NotifDetailScreen> createState() => _NotifDetailScreenState();
}

class _NotifDetailScreenState extends State<NotifDetailScreen>
    with WidgetsBindingObserver {
  NotifDetail? _detail;
  bool _loading = true;

  /// What it offers while it is still in your notifications.
  NotifLive? _live;

  /// A button or the tap is on its way: nothing else fires meanwhile.
  bool _busy = false;

  /// Buttons just sent ("position:title"): off for [_sentHold], so a second
  /// tap doesn't send one again before the app's change arrives (about 1 s);
  /// then on again, for buttons meant to be pressed again (Next, +1 min).
  final _sent = <String, Timer>{};
  static const _sentHold = Duration(seconds: 3);
  StreamSubscription<void>? _changes;

  /// One load at a time; changes meanwhile load once more after it.
  bool _loadRunning = false;
  bool _loadAgain = false;

  /// A change came while Sift Notif was in the background: load on return.
  bool _missed = false;

  /// The reply being typed. Kept for the whole visit, even if the
  /// notification changes or leaves meanwhile: a draft is never lost.
  final _draft = TextEditingController();

  /// The text-taking button the draft is for (kept after the notification
  /// leaves, so Send can still try and say it couldn't).
  NotifLiveButton? _replyTo;

  /// In the card: the text-taking button whose field is open
  /// ("position:title").
  String? _replyOpen;

  /// The reply field's focus: while you type in a chat, all but the messages
  /// steps aside, so the box sits on the keyboard.
  final _replyFocus = FocusNode();

  /// The draft couldn't be sent: said under the field, with Copy, until
  /// the words change or go.
  bool _notSent = false;

  /// Replies sent from here, shown until the app's own copy of
  /// them arrives in the chat.
  /// [seen]: how often its words stood in the chat already ("ok" to an "ok"):
  /// one more and the copy is there.
  final _replies = <({String text, int at, int seen})>[];

  static int _times(NotifDetail? d, String text) {
    final lines = d?.lines ?? const [];
    final own = _ownLine(lines);
    return lines.where((l) => own(l) && l.text.trim() == text).length;
  }

  /// Your own replies come with no sender name. In an app that names
  /// nobody, that says nothing.
  static bool Function(NotifChatLine) _ownLine(List<NotifChatLine> lines) =>
      lines.any((l) => l.sender.isNotEmpty)
      ? (l) => l.sender.isEmpty
      : (_) => true;

  /// A reply went from here on this visit.
  bool _replied = false;

  /// History in full; it opens on its last lines.
  bool _allHistory = false;

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addObserver(this);
    _reload();
    // The app may update or clear its notification while you look.
    _changes = widget.source.changes.listen((_) => _onChange());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes?.cancel();
    for (final t in _sent.values) {
      t.cancel();
    }
    _draft.dispose();
    _scroll.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _missed) {
      _missed = false;
      _reload();
    }
  }

  void _onChange() {
    // The record changes with every notification on the phone: while Sift Notif
    // is in the background (after a tap opened the app), wait for the return.
    final s = WidgetsBinding.instance.lifecycleState;
    if (s != null && s != AppLifecycleState.resumed) {
      _missed = true;
      return;
    }
    _reload();
  }

  Future<void> _reload() async {
    if (_loadRunning) {
      _loadAgain = true;
      return;
    }
    _loadRunning = true;
    try {
      do {
        _loadAgain = false;
        await _load();
      } while (_loadAgain && mounted);
    } finally {
      _loadRunning = false;
    }
  }

  Future<void> _load() async {
    NotifDetail? d;
    try {
      d = await widget.source.detail(widget.id);
    } catch (_) {
      // A reload that fails keeps what is on screen.
      if (!_loading) return;
      d = null;
    }
    NotifLive? l;
    if (d != null) {
      try {
        l = await widget.source.live(widget.id);
      } catch (_) {
        // A reload keeps the card it had.
        l = _loading ? null : _live;
      }
    }
    if (!mounted) return;
    setState(() {
      if (d != null) {
        _replies.removeWhere((r) => _times(d, r.text) > r.seen);
      }
      _detail = d;
      _live = l;
      _loading = false;
      final now = {
        for (final b in l?.buttons ?? const <NotifLiveButton>[]) _key(b),
      };
      _sent.removeWhere((k, t) {
        if (now.contains(k)) return false;
        t.cancel();
        return true;
      });
      // A chat replies through its live Reply; once it leaves, the last one
      // is kept for a draft (Send then says it couldn't, and offers Copy).
      if (d != null && _isChat(d)) _replyTo = _replyButton(l) ?? _replyTo;
      // A card's open field follows its button: moved, it follows the title;
      // gone, the field closes (no keyboard if the app posts it again).
      final open = _replyTo;
      if (d != null && !_isChat(d) && open != null) {
        // Its old place if it is still there, else the first of that name.
        NotifLiveButton? same;
        for (final b in l?.buttons ?? const <NotifLiveButton>[]) {
          if (!b.reply || b.title != open.title) continue;
          if (b.position == open.position) {
            same = b;
            break;
          }
          same ??= b;
        }
        if (same != null) {
          if (_replyOpen == _key(open)) _replyOpen = _key(same);
          _replyTo = same;
        } else {
          _replyOpen = null;
        }
      }
    });
  }

  String _key(NotifLiveButton b) => '${b.position}:${b.title}';

  Future<void> _openApp(NotifDetail d) async {
    bool ok;
    try {
      ok = await widget.source.openApp(d.item.pkg);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) showLine(context, 'Cannot open ${d.item.label}');
  }

  /// The send didn't go (the app took the button or the notification back, or
  /// Android refused): say so, and offer the app itself.
  void _couldNot(NotifDetail d, String what) => showLine(
    context,
    what,
    action: SnackBarAction(
      label: 'Open ${d.item.label}',
      onPressed: () => _openApp(d),
    ),
  );

  /// Runs one send at a time, then reloads (the app may have changed its
  /// notification).
  Future<void> _send(
    Future<String> Function() call,
    void Function(String) done,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    String r;
    try {
      r = await call();
    } catch (_) {
      r = 'failed';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    done(r);
    unawaited(_reload());
  }

  /// One of the app's own buttons, as tapping it in the shade.
  void _fire(NotifDetail d, NotifLiveButton b) => _send(
    () => widget.source.fireAction(widget.id, b.position, b.title),
    (r) {
      if (r == 'sent') {
        final k = _key(b);
        _sent[k]?.cancel();
        setState(() {
          _sent[k] = Timer(_sentHold, () {
            if (mounted) setState(() => _sent.remove(k));
          });
        });
        showLine(context, '${b.title}: sent to ${d.item.label}');
      } else {
        _couldNot(d, 'Could not send to ${d.item.label}');
      }
    },
  );

  /// Sends the draft through [b], the app's own text-taking
  /// button, as replying in the shade does. Sent: the draft clears. Not sent
  /// (the app took it back, the notification left): the draft stays and Copy
  /// is offered, so the words are never lost.
  void _sendReply(NotifDetail d, NotifLiveButton b) {
    final text = _draft.text.trim();
    if (text.isEmpty) return;
    setState(() => _notSent = false);
    final seen =
        _times(_detail, text) + _replies.where((r) => r.text == text).length;
    _send(
      () =>
          widget.source.fireAction(widget.id, b.position, b.title, reply: text),
      (r) {
        if (r != 'sent') {
          setState(() => _notSent = true);
          return;
        }
        // Words typed while it was on its way stay, with the keyboard.
        if (_draft.text.trim() == text) {
          _draft.clear();
          _replyFocus.unfocus();
        }
        setState(() {
          _replyOpen = null;
          _replied = true;
          if (_isChat(d)) {
            _replies.add((
              text: text,
              at: DateTime.now().millisecondsSinceEpoch,
              seen: seen,
            ));
          }
        });
        if (!_isChat(d)) {
          showLine(context, '${b.title}: sent to ${d.item.label}');
        }
      },
    );
  }

  /// The first of the app's buttons that takes text (a chat's Reply).
  NotifLiveButton? _replyButton(NotifLive? live) {
    for (final b in live?.buttons ?? const <NotifLiveButton>[]) {
      if (b.reply) return b;
    }
    return null;
  }

  /// A reply box: [hint] in the field, Send beside it, and under them that it
  /// wasn't sent, if so. [autofocus]: opened by tapping the app's Reply, the
  /// cursor goes in at once, as in the shade.
  Widget _replyBox(
    NotifDetail d,
    NotifLiveButton b,
    String hint, {
    bool autofocus = false,
  }) {
    final look = Look.of(context);
    final send = _busy || _draft.text.trim().isEmpty
        ? null
        : () => _sendReply(d, b);
    // At large text the word would leave no room to type.
    final button = largeText(context)
        ? IconButton.filled(
            key: const ValueKey('reply-send'),
            tooltip: 'Send',
            icon: const Icon(Icons.send),
            onPressed: send,
          )
        : FilledButton.icon(
            key: const ValueKey('reply-send'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: send,
            icon: const Icon(Icons.send),
            label: const Text('Send'),
          );
    OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: color, width: width),
    );
    return TextFieldTapRegion(
      // Send counts as part of the field: tapping it doesn't close the
      // keyboard first and move the box under the finger.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('reply-field'),
                  controller: _draft,
                  focusNode: _replyFocus,
                  autofocus: autofocus,
                  onTapOutside: (_) => _replyFocus.unfocus(),
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(color: look.ink),
                  onChanged: (_) => setState(() => _notSent = false),
                  decoration: InputDecoration(
                    hintText: hint,
                    isDense: true,
                    filled: true,
                    fillColor: look.card,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    enabledBorder: edge(look.edge, 1),
                    focusedBorder: edge(look.act, 2),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              button,
            ],
          ),
          if (_notSent) _notSentLine(d),
        ],
      ),
    );
  }

  Widget _notSentLine(NotifDetail d) {
    final look = Look.of(context);
    return Semantics(
      liveRegion: true,
      child: Wrap(
        key: const ValueKey('not-sent'),
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 6),
            child: Icon(Icons.error_outline, size: 18, color: look.stopAct),
          ),
          Text(
            'Not sent to ${d.item.label}',
            style: TextStyle(color: look.stopAct, fontWeight: FontWeight.w700),
          ),
          TextButton(
            onPressed: () => _copyText(_draft.text.trim()),
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  /// The notification's own tap (that chat, that mail).
  void _tap(NotifDetail d) =>
      _send(() => widget.source.openNotification(widget.id), (r) {
        if (r != 'sent') {
          _couldNot(d, 'Could not open this in ${d.item.label}');
        }
      });

  bool _isChat(NotifDetail d) => d.item.kind == 'chat' && d.lines.isNotEmpty;

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showLine(context, 'Copied');
  }

  String _copyOf(NotifDetail d) {
    if (_isChat(d)) {
      return [
        for (final l in d.lines)
          l.sender.isEmpty ? l.text : '${l.sender}: ${l.text}',
      ].join('\n');
    }
    return [d.item.title, _words(d)].where((s) => s.isNotEmpty).join('\n');
  }

  String _words(NotifDetail d) =>
      d.bigText.length > d.item.text.length ? d.bigText : d.item.text;

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    final chat = d != null && _isChat(d);
    final kind = d?.item.type ?? (chat ? 'person' : null);
    return Scaffold(
      appBar: AppBar(
        title: Text(kind == null ? 'Notification' : typeLabel(kind)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : d == null
          ? const EmptyPage(
              EmptyCard(
                icon: Icons.notifications_off_outlined,
                title: 'Not found',
                line: 'This notification was cleared.',
              ),
            )
          : chat
          ? _chat(d)
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [_head(d), ..._content(d), ..._about(d)],
            ),
    );
  }

  /// Who, and how it came: "Kept quiet: an offer", "WhatsApp · Rang".
  Widget _head(NotifDetail d) {
    final item = d.item;
    final chat = _isChat(d);
    final quiet = wasQuiet(item.decision);
    final ink2 = TextStyle(color: Look.of(context).ink2);
    final came = quiet
        ? CameMark(
            'Kept quiet: ${quietReason(item.type)}',
            quiet: true,
            spoken: 'Kept quiet: ${quietReason(item.type)}',
          )
        : item.silent
        ? const CameMark(
            'Came silently',
            quiet: false,
            silent: true,
            spoken: 'Came silently',
          )
        : const CameMark('Rang', quiet: false, spoken: 'Rang');
    return PageHead(
      tile: chat
          ? LetterTile(chatTitle(d), person: true, size: PageHead.tileSize)
          : _AppHeadTile(source: widget.source, item: item),
      name: chat ? chatTitle(d) : item.label,
      under: [
        if (chat) Text('${item.label} ·', style: ink2),
        came,
        // An old record has no History to say when.
        if (d.events.isEmpty) Text('· ${stamp(item.time)}', style: ink2),
      ],
    );
  }

  /// Under its words: the app itself, how Sift Notif sorted it, its History.
  List<Widget> _about(NotifDetail d) {
    final item = d.item;
    final chat = _isChat(d);
    final all = historyLines(d.events, chat: chat);
    // Its last lines: a chat's go back days, a download changes every second.
    final last = chat ? 2 : 6;
    final short = !_allHistory && all.length > last + 1;
    // Not live, a chat's foot has the button that opens the app.
    final opens = !chat || _live != null || _replyTo != null || _replied;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(pageSide, 12, pageSide, 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (opens)
              OutlinedButton.icon(
                key: const ValueKey('open-app'),
                onPressed: () => _openApp(d),
                icon: const Icon(Icons.open_in_new),
                label: Text('Open ${item.label}'),
              ),
            if (opens)
              TextButton.icon(
                onPressed: () => _copyText(_copyOf(d)),
                icon: const Icon(Icons.copy),
                label: const Text('Copy'),
              )
            else
              OutlinedButton.icon(
                onPressed: () => _copyText(_copyOf(d)),
                icon: const Icon(Icons.copy),
                label: const Text('Copy'),
              ),
          ],
        ),
      ),
      if (item.type case final type?)
        CardRow(
          child: SetRow(
            key: const ValueKey('sift-thinks'),
            title: 'How $siftNotif sorted it',
            line: sortedLine(
              type: type,
              decidedBy: item.decidedBy ?? '',
              confidence: item.confidence,
              would: d.would ?? item.would,
              wouldWhy: d.wouldWhy ?? item.wouldWhy,
              quiet: wasQuiet(item.decision),
            ),
          ),
        ),
      if (all.isNotEmpty) ...[
        HistoryCard(lines: short ? all.sublist(all.length - last) : all),
        if (short)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allHistory = true),
                child: Text('Show all ${all.length}'),
              ),
            ),
          ),
      ],
    ];
  }

  /// A chat: its messages, oldest to newest, opened at the newest;
  /// while it is still in your notifications, tapping a message opens it.
  Widget _chat(NotifDetail d) {
    // One reply box while the chat is live (no other chips), and while
    // a draft is left after it went (a draft is never lost).
    final replyTo =
        _replyButton(_live) ??
        (_draft.text.trim().isNotEmpty ? _replyTo : null);
    // Only while the keyboard is up: closing it keeps focus in the field, and
    // the rest must come back then.
    final typing =
        replyTo != null &&
        _replyFocus.hasFocus &&
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final messages = _messages(d);
    final newestFirst = [
      if (!typing)
        Column(
          key: _aboutKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _about(d),
        ),
      if (messages.isNotEmpty)
        KeyedSubtree(key: _newestKey, child: messages.removeLast()),
      ...messages.reversed,
    ];
    _keepNewest((
      typing: typing,
      notSent: _notSent,
      messages: newestFirst.length,
    ));
    return Column(
      children: [
        // At large text the keyboard leaves room for the messages only.
        if (!typing || !largeText(context)) _head(d),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ListView.builder(
              controller: _scroll,
              reverse: true,
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: newestFirst.length,
              itemBuilder: (_, i) => newestFirst[i],
            ),
          ),
        ),
        if (replyTo != null)
          Foot(
            children: [
              if (!typing)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    'Reply from $siftNotif',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              _replyBox(d, replyTo, 'Type your reply'),
            ],
          )
        else if (_live == null && !_replied)
          Foot(
            children: [
              const Text(
                '$siftNotif can reply only while the notification is showing.',
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey('reply-in-app'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
                onPressed: () => _openApp(d),
                icon: const Icon(Icons.open_in_new),
                label: Text(
                  'Reply in ${d.item.label}',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
      ],
    );
  }

  final _scroll = ScrollController();
  final _aboutKey = GlobalKey();
  final _newestKey = GlobalKey();

  /// What the list last opened on, and where that was.
  ({bool typing, bool notSent, int messages})? _opened;
  double _openedAt = 0;

  /// Opens the list with the newest message on screen, even where what is
  /// under it fills the page (large text, a small phone); again when a message
  /// comes or the keyboard changes the page, unless you scrolled up.
  void _keepNewest(({bool typing, bool notSent, int messages}) now) {
    final before = _opened;
    if (before == now) return;
    _opened = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final at = _scroll.position;
      final moved = before != null && (at.pixels - _openedAt).abs() > 24;
      if (moved && before.typing == now.typing) return;
      final about = _aboutKey.currentContext?.size?.height ?? 0;
      final newest = _newestKey.currentContext?.size?.height ?? 96;
      final past = about + newest + 16 - at.viewportDimension;
      _openedAt = past.clamp(0, about).toDouble();
      if (at.pixels != _openedAt) _scroll.jumpTo(_openedAt);
    });
  }

  /// The chat's bubbles, oldest first, then what you just sent.
  List<Widget> _messages(NotifDetail d) {
    final lines = d.lines;
    final now = DateTime.now();
    final liveTap = _live?.hasTap == true;
    final open = liveTap && !_busy ? () => _tap(d) : null;
    final named = lines.any((l) => l.sender.isNotEmpty);
    bool mine(NotifChatLine l) => named && l.sender.isEmpty;
    // A group where only one person has written still needs that
    // person's name on the bubbles. A 1:1 chat titled with the contact (Google
    // Messages) stays without names.
    final titled = (d.conversationTitle ?? '').trim().isNotEmpty;
    final conv = chatTitle(d);
    final senders = {
      for (final l in lines)
        if (l.sender.isNotEmpty) l.sender,
    };
    final names =
        senders.length > 1 || (titled && senders.any((s) => s != conv));
    final days = lines.isNotEmpty && day(lines.first.time, now: now) != 'Today';
    // One message: its History line says when.
    final times = lines.length > 1 || d.events.isEmpty;
    return [
      for (final (i, l) in lines.indexed) ...[
        if (days &&
            (i == 0 ||
                day(l.time, now: now) != day(lines[i - 1].time, now: now)))
          GroupLabel(
            day(l.time, now: now),
            key: ValueKey('day $i'),
            top: i == 0,
          ),
        ChatBubble(
          key: ValueKey('line $i'),
          text: l.text,
          mine: mine(l),
          under: times && _lastOfRun(lines, i, now)
              ? Text(clock(l.time))
              : null,
          sender:
              names && !mine(l) && (i == 0 || lines[i - 1].sender != l.sender)
              ? l.sender
              : null,
          onTap: open,
          // Keyed on being live, not on a send in flight, so the bubbles
          // never re-wrap during one.
          selectable: !liveTap,
        ),
      ],
      for (final (i, r) in _replies.indexed)
        ChatBubble(
          key: ValueKey('sent $i'),
          text: r.text,
          mine: true,
          under: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check, size: 18, color: Look.of(context).act),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Sent ${clock(r.at)}',
                  style: TextStyle(
                    color: Look.of(context).ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  /// The next message is someone else's, or came more than 5 minutes later:
  /// this one shows its time.
  bool _lastOfRun(List<NotifChatLine> lines, int i, DateTime now) {
    if (i == lines.length - 1) return true;
    final (a, b) = (lines[i], lines[i + 1]);
    return a.sender != b.sender || b.time - a.time > 5 * 60000;
  }

  /// Anything but a chat: its words, and what its app offers while it is there.
  List<Widget> _content(NotifDetail d) {
    final live = _live;
    // The card only when it offers something (a tap or a button).
    if (live != null && (live.hasTap || live.buttons.isNotEmpty)) {
      return [_liveCard(d, live)];
    }
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageSide),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Material(
            color: Look.of(context).card,
            borderRadius: _bubble,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _text(d),
              ),
            ),
          ),
        ),
      ),
      // The notification left while a reply was being typed: the draft
      // stays, and Send says it couldn't and offers Copy.
      if (_replyTo case final b? when _draft.text.trim().isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(pageSide, 12, pageSide, 0),
          child: _replyBox(d, b, '${b.title} on ${d.item.label}'),
        ),
    ];
  }

  static const _bubble = BorderRadius.only(
    topLeft: Radius.circular(4),
    topRight: Radius.circular(20),
    bottomLeft: Radius.circular(20),
    bottomRight: Radius.circular(20),
  );

  /// The notification's own words: title, text, sub text and its channel,
  /// selectable as before. [selectable] false: inside a live card that opens on
  /// a tap, plain text as in the shade; a selecting gesture and an opening tap
  /// on the same words can't be told apart reliably. Copy still copies it all.
  List<Widget> _text(NotifDetail d, {bool selectable = true}) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final ink = text.bodyLarge?.copyWith(color: look.ink);
    final ink2 = TextStyle(color: look.ink2);
    final title = d.item.title;
    final body = _words(d);
    final channel = d.channelName;
    Widget words(String s, TextStyle? style) =>
        selectable ? SelectableText(s, style: style) : Text(s, style: style);
    return [
      if (title.isNotEmpty)
        words(
          title,
          body.isEmpty ? ink : ink?.copyWith(fontWeight: FontWeight.w700),
        ),
      if (body.isNotEmpty) words(body, ink),
      if (title.isEmpty && body.isEmpty) Text('It has no words.', style: ink2),
      if (d.subText.isNotEmpty || (channel.isNotEmpty && channel != title)) ...[
        const SizedBox(height: 8),
        if (d.subText.isNotEmpty) Text(d.subText, style: ink2),
        if (channel.isNotEmpty && channel != title)
          Text('via $channel', style: ink2),
      ],
    ];
  }

  /// The notification as the shade shows it while it is still there: a card
  /// whose words take the tap that opens what the shade's tap opens (no icon:
  /// the shade has none, and "Open Gmail"'s icon means the app's start screen),
  /// with the app's own buttons under them, in its order and words. The buttons
  /// sit outside the tap, so a greyed one never falls through to it.
  Widget _liveCard(NotifDetail d, NotifLive live) {
    final buttons = live.buttons;
    final open = live.hasTap && !_busy ? () => _tap(d) : null;
    // The text-taking button whose field is open, as in the shade.
    NotifLiveButton? typing;
    for (final b in buttons) {
      if (b.reply && _key(b) == _replyOpen) typing = b;
    }
    final opened = typing != null;
    // The app changed its buttons mid-reply: the draft stays on screen.
    if (typing == null && _draft.text.trim().isNotEmpty) typing = _replyTo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: pageSide),
      child: Material(
        key: const ValueKey('live-card'),
        color: Look.of(context).card,
        borderRadius: _bubble,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: open,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  buttons.isEmpty ? 12 : 4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _text(d, selectable: !live.hasTap),
                ),
              ),
            ),
            if (buttons.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Wrap(
                  children: [
                    for (final b in buttons)
                      TextButton(
                        key: ValueKey('app-button ${b.position}'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _busy || _sent.containsKey(_key(b))
                            ? null
                            // A button that takes text opens its field.
                            : b.reply
                            ? () => setState(() {
                                _replyOpen = _replyOpen == _key(b)
                                    ? null
                                    : _key(b);
                                _replyTo = b;
                              })
                            : () => _fire(d, b),
                        child: Text(b.title),
                      ),
                  ],
                ),
              ),
            if (typing != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                // The hint says where it goes ("Reply on Gmail").
                child: _replyBox(
                  d,
                  typing,
                  '${typing.title} on ${d.item.label}',
                  autofocus: opened,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The app's icon at the head of the page; its letter until it is read.
class _AppHeadTile extends StatefulWidget {
  const _AppHeadTile({required this.source, required this.item});

  final NotifSource source;
  final NotifItem item;

  @override
  State<_AppHeadTile> createState() => _AppHeadTileState();
}

class _AppHeadTileState extends State<_AppHeadTile> {
  String? _path;

  @override
  void initState() {
    super.initState();
    appIcons(widget.source).then((icons) {
      if (mounted) setState(() => _path = icons[widget.item.pkg]);
    });
  }

  @override
  Widget build(BuildContext context) => AppTile(
    label: widget.item.label,
    iconPath: _path,
    size: PageHead.tileSize,
  );
}
