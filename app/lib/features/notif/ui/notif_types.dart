import 'package:flutter/material.dart';

import 'app_name.dart';

/// What a notification is, in plain words: the classifier's types.
const notifTypes = [
  'person',
  'code',
  'money',
  'live',
  'needs_you',
  'update',
  'feed',
  'promo',
];

/// The "Hold offers" switch as last read from the phone (home and
/// Settings read it on every load); on until known otherwise, like the
/// switch's default.
final holdOffersNow = ValueNotifier<bool>(true);

/// Sift Notif kept it quiet (`held`, or `snoozed` for an hour when an app
/// kept re-posting). The record's own words stay.
bool wasQuiet(String decision) => decision == 'held' || decision == 'snoozed';

/// Why it was kept quiet. After Re-sort it can be sorted as
/// something else; the words then say what it was taken for when it came, so
/// they don't contradict the kind above them.
String quietReason(String? typeNow) => switch (typeNow) {
  null || 'promo' => 'an offer',
  'feed' => 'a post',
  _ => 'as an offer or a post, when it came',
};

/// One line on what a kind means, shown wherever the kind is.
String typeMeaning(String type) => switch (type) {
  'person' => 'Someone writing to you',
  'code' => 'A one-time code or login check',
  // True to the rules — bills due are "Needs you"; Live includes
  // reminders, meetings and missed calls (Classifier.kt LIVE, NEEDS_YOU).
  'money' => 'Money in or out: a payment or transfer',
  'live' => 'A ride, delivery, call or reminder',
  'needs_you' => 'Asks you to do something',
  'update' => 'News about something of yours',
  // A meaning adds to the label instead of repeating it.
  'feed' => 'Might interest you; not urgent',
  'promo' => 'Ads, sales and other noise',
  _ => '',
};

/// App priority in plain words (now · normal · later).
String priorityLabel(String priority) => switch (priority) {
  'now' => 'Right away',
  'normal' => 'Normal',
  'later' => 'Can wait',
  _ => priority,
};

/// What a priority does, in one line, as things are now
/// (NotifListener: clear offers from every app, and a Can-wait app's offers
/// and posts, under the Hold offers switch; nothing else is kept quiet).
/// [offersRing]: said of one app, a shop whose offers you let ring.
String priorityMeaning(String priority, {bool offersRing = false}) {
  if (!holdOffersNow.value) return 'Everything rings: Hold offers is off.';
  if (offersRing) {
    return priority == 'later'
        ? 'Posts are kept quiet. You let its offers ring.'
        : 'Everything rings: you let its offers ring.';
  }
  return switch (priority) {
    'now' => 'All but offers ring.',
    'normal' => 'Offers are kept quiet. The rest rings.',
    'later' => 'Offers and posts are kept quiet. The rest rings.',
    _ => '',
  };
}

/// Who set an app's priority and why: "You chose", "Sift Notif chose:
/// mostly offers and posts".
String priorityChosen(String? by, String? why) {
  if (by == 'you') return 'You chose this';
  if (why == null || why.isEmpty) return '$siftNotif chose this';
  // "Android: social" keeps its capital: a name.
  final reason = why.startsWith('Android')
      ? why
      : '${why[0].toLowerCase()}${why.substring(1)}';
  return '$siftNotif chose this: $reason';
}

String typeLabel(String type) => switch (type) {
  'person' => 'Message',
  'code' => 'Code',
  'money' => 'Money',
  'live' => 'Live',
  'needs_you' => 'Needs you',
  'update' => 'Update',
  'feed' => 'Post',
  'promo' => 'Offer',
  _ => type,
};

/// "a rule (offer words)" / "the letter-pattern model (sure)".
String decidedByLabel(String decidedBy, double? confidence) {
  if (decidedBy == 'rule:live_update') return 'a live update';
  if (decidedBy.startsWith('rule:')) {
    final words = switch (decidedBy.substring(5)) {
      'promo' => 'offer words',
      'code' => 'code / sign-in words',
      'money' => 'payment words',
      'live' => 'delivery / call / reminder words',
      'person' => 'a chat',
      'feed' => 'a post',
      'alert' => 'failed / due / warning words',
      'status' => 'receipt / statement / job-done words',
      'promo_chat' => 'a price pitch from someone not in your contacts',
      final other => other,
    };
    return 'a rule ($words)';
  }
  if (decidedBy == 't1') {
    final c = confidence ?? 0;
    final sure = c >= 1.0
        ? 'sure'
        : c >= 0.4
        ? 'fairly sure'
        : 'unsure';
    return 'the letter-pattern model ($sure)';
  }
  return 'rules only (the model was not loaded)';
}

/// How Sift Notif sorted a notification, for its page: the kind and why, then
/// what Sift Notif would do with it once it may keep more quiet than offers
/// (only where that differs from what happened).
String sortedLine({
  required String type,
  required String decidedBy,
  double? confidence,
  String? would,
  String? wouldWhy,
  required bool quiet,
}) {
  final why = wouldWhy == null || wouldWhy.isEmpty ? '' : ': $wouldWhy';
  return [
    '${typeLabel(type)}, because of ${decidedByLabel(decidedBy, confidence)}',
    if (!quiet && would == 'hold') '$siftNotif would keep it quiet$why',
    if (!quiet && would == 'later') '$siftNotif would keep it for later$why',
  ].join('\n');
}
