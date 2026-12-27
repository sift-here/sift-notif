import 'package:sms_classifier/sms_classifier.dart';

import '../../../shell/linkify.dart';
import '../data/notif_source.dart';
import 'processor.dart';

/// Links, e-mails, phone numbers, amounts and stated OTPs found in the text
/// of a notification.
///
/// Values per revision: `url`, `email`, `phone`, `amount` (digits and dot,
/// `1299.50`), `amount_currency` (`INR 1299.50`, only when a currency is
/// stated) and `otp`. Amounts are only taken next to a stated currency.
class BasicExtractProcessor implements NotifProcessor {
  const BasicExtractProcessor();

  @override
  String get name => 'basic_extract';

  @override
  int get version => 1;

  static final _amount = RegExp(
    r'(?:(?<![A-Za-z])(Rs\.?|INR|USD)|(₹|\$))\s?(\d[\d,]*(?:\.\d+)?)'
    r'|(\d[\d,]*(?:\.\d+)?)\s?(INR|USD)(?![A-Za-z])',
    caseSensitive: false,
  );

  @override
  List<DerivedValue> process(RawRevision r) {
    final texts = <String>[
      r.title,
      r.text,
      if (r.bigText.isNotEmpty && r.bigText != r.text) r.bigText,
      for (final l in r.lines) l.text,
    ].where((t) => t.trim().isNotEmpty).toList();

    final out = <DerivedValue>[];
    final seen = <String>{};
    void add(String key, String value) {
      if (seen.add('$key\u0000$value')) out.add(DerivedValue(key, value));
    }

    for (final t in texts) {
      for (final part in linkify(t)) {
        switch (part.kind) {
          case LinkKind.url:
            add('url', part.text);
          case LinkKind.email:
            add('email', part.text);
          case LinkKind.phone:
            add('phone', part.text);
          case LinkKind.text:
            break;
        }
      }
      for (final m in _amount.allMatches(t)) {
        final cur = _currency(m.group(1) ?? m.group(2) ?? m.group(5) ?? '');
        final num = _digits(m.group(3) ?? m.group(4) ?? '');
        if (num.isEmpty) continue;
        add('amount', num);
        if (cur.isNotEmpty) add('amount_currency', '$cur $num');
      }
      final otp = extractOtp(t);
      if (otp != null && isStatedOtp(t, otp.code)) add('otp', otp.code);
    }
    return out;
  }

  static String _currency(String s) {
    final u = s.toUpperCase();
    if (u == '₹' || u.startsWith('RS') || u == 'INR') return 'INR';
    if (u == r'$' || u == 'USD') return 'USD';
    return '';
  }

  static String _digits(String s) =>
      s.replaceAll(',', '').replaceFirst(RegExp(r'\.$'), '');
}
