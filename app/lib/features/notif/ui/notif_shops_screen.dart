import 'package:flutter/material.dart';

import '../../../shell/format.dart';
import '../../../shell/look/look.dart';
import '../../../shell/look/parts.dart';
import '../data/notif_source.dart';
import 'app_name.dart';
import 'notif_list_screen.dart';
import 'notif_types.dart';
import 'notif_widgets.dart';

/// What the sheet after Done saved. [saved] false: nothing was saved
/// (the bridge failed), so the shops come back another evening. [ringLabels]
/// are the shops turned on, in the order shown.
typedef ShopOffersResult = ({bool saved, List<String> ringLabels});

/// "Offers from Example Shop ring from now on" (two or more: "Offers from 2 shops
/// ring from now on"); null when none was turned on.
String? ringedLine(List<String> labels) {
  if (labels.isEmpty) return null;
  if (labels.length == 1) {
    return 'Offers from ${labels.first} ring from now on';
  }
  return 'Offers from ${labels.length} shops ring from now on';
}

/// One shop and its switch: on, its offers ring.
class _ShopRow extends StatelessWidget {
  const _ShopRow({
    super.key,
    required this.label,
    required this.iconPath,
    required this.line,
    required this.ring,
    required this.onChanged,
    this.sides = 16,
  });

  final String label;
  final String? iconPath;
  final CameMark line;
  final bool ring;
  final ValueChanged<bool>? onChanged;
  final double sides;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!ring),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: sides, vertical: 8),
          child: Row(
            children: [
              AppTile(label: label, iconPath: iconPath, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.titleMedium),
                    line,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch(value: ring, onChanged: onChanged),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The sheet after the Daily check: up to 3 shops whose offers Sift Notif kept
/// quiet, each off by default. Done, swipe-down and Back all close it the same
/// way, so the answers are saved here once, after it closed: every shop shown
/// is marked asked, the ones switched on let their offers ring.
Future<ShopOffersResult> showShopOffersSheet(
  BuildContext context,
  NotifSource source,
  List<ShopOfferQuestion> shops, {
  Map<String, String?> icons = const {},
}) async {
  final ring = <String>{};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ShopOffersSheet(shops: shops, ring: ring, icons: icons),
  );
  final labels = [
    for (final s in shops)
      if (ring.contains(s.pkg)) s.label,
  ];
  try {
    await source.setShopOffers(
      [for (final s in shops) s.pkg],
      [
        for (final s in shops)
          if (ring.contains(s.pkg)) s.pkg,
      ],
      sheetDay: shops.first.day,
    );
  } catch (_) {
    return (saved: false, ringLabels: const <String>[]);
  }
  return (saved: true, ringLabels: labels);
}

/// The sheet's body. [ring] is filled in as the switches change; the caller
/// reads it after the sheet closed.
class ShopOffersSheet extends StatefulWidget {
  const ShopOffersSheet({
    super.key,
    required this.shops,
    required this.ring,
    this.icons = const {},
  });

  final List<ShopOfferQuestion> shops;
  final Set<String> ring;
  final Map<String, String?> icons;

  @override
  State<ShopOffersSheet> createState() => _ShopOffersSheetState();
}

class _ShopOffersSheetState extends State<ShopOffersSheet> {
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(pageSide, 0, pageSide, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              widget.shops.length == 1
                  ? 'Should this shop’s offers ring?'
                  : 'Should any shop’s offers ring?',
              style: serif(22, 30),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            // Where to change it later.
            'Off: they stay quiet. You can change this in Settings.',
            style: TextStyle(color: Look.of(context).ink2),
          ),
          const SizedBox(height: 8),
          for (final (i, s) in widget.shops.indexed) ...[
            if (i > 0) const Divider(),
            _ShopRow(
              key: ValueKey('shop-offers-${s.pkg}'),
              label: s.label,
              iconPath: widget.icons[s.pkg],
              sides: 0,
              line: CameMark(countOf(s.held, 'offer'), quiet: true),
              ring: widget.ring.contains(s.pkg),
              onChanged: (on) => setState(() {
                on ? widget.ring.add(s.pkg) : widget.ring.remove(s.pkg);
              }),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('shop-offers-done'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}

/// Settings → "Offers, shop by shop": every shop the check asked
/// about, each with a switch. A change is saved at once.
class NotifShopsScreen extends StatefulWidget {
  const NotifShopsScreen({super.key, required this.source});

  final NotifSource source;

  @override
  State<NotifShopsScreen> createState() => _NotifShopsScreenState();
}

class _NotifShopsScreenState extends State<NotifShopsScreen> {
  List<ShopOfferAnswer>? _shops;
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
      final shops = await widget.source.shopsAsked();
      final icons = await appIcons(widget.source);
      if (!mounted) return;
      setState(() {
        _shops = shops;
        _icons = icons;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _set(ShopOfferAnswer s, bool on) async {
    setState(() => s.ring = on);
    try {
      await widget.source.setShopOffers([s.pkg], on ? [s.pkg] : const []);
    } catch (_) {
      if (!mounted) return;
      setState(() => s.ring = !on);
      showLine(context, 'Could not save. Try again');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Offers, shop by shop')),
    body: _body(),
  );

  Widget _body() {
    final shops = _shops;
    if (_failed) {
      return CannotLoad(title: 'Cannot load the shops', onRetry: _load);
    }
    if (shops == null) return const Center(child: CircularProgressIndicator());
    final hold = holdOffersNow.value;
    if (shops.isEmpty) {
      return EmptyPage(
        EmptyCard(
          icon: Icons.storefront_outlined,
          title: 'No shops yet',
          line: hold
              ? 'After a daily check, $siftNotif asks whether a shop’s offers should '
                    'ring. Those shops show here.'
              : 'Hold offers is off, so every shop’s offers ring.',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      children: [
        for (final (i, s) in shops.indexed)
          CardRow(
            first: i == 0,
            last: i == shops.length - 1,
            indent: 0,
            child: _ShopRow(
              key: ValueKey('shop-asked-${s.pkg}'),
              label: s.label,
              iconPath: _icons[s.pkg],
              line: s.ring || !hold
                  ? const CameMark(
                      'Offers ring',
                      quiet: false,
                      spoken: 'Offers ring',
                    )
                  : const CameMark(
                      'Offers kept quiet',
                      quiet: true,
                      spoken: 'Offers kept quiet',
                    ),
              ring: s.ring,
              onChanged: (on) => _set(s, on),
            ),
          ),
        PaperLine(
          hold
              ? 'Offers from other shops are kept quiet.'
              : 'Hold offers is off, so every shop’s offers ring for now.',
        ),
      ],
    );
  }
}
