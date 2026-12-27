# Sift Notif

An Android app that keeps offers quiet and lets the rest ring. It does everything on the phone and has no permission to
use the internet.

<p>
<img src="docs/quiet.png" width="24%" alt="The home screen: how many were kept quiet today, and from which apps">
<img src="docs/why.png" width="24%" alt="One notification: who sent it, what it says, and why it was kept quiet">
<img src="docs/apps.png" width="24%" alt="The apps that notify you, each with its priority">
<img src="docs/dark.png" width="24%" alt="The home screen in dark mode">
</p>

Every notification and name in these pictures is made up.

## What it does

- **Keeps clear offers quiet**, from any app. They leave the notification shade and wait in Sift Notif. A private chat
  that pitches a price counts as one too, when it comes from WhatsApp or Sift SMS and shows no saved contact.
- **Gives each app a priority:** Right away, Normal or Can wait. It guesses from what the app sends, and you can change
  it. Posts from a Can wait app are kept quiet too.
- **Lets the rest ring.** Messages from people ring, and so do the codes and payments it recognises, whichever app
  they come from, with an offer behind them too. What it doesn't recognise rings too. So does what your order, ride,
  account or bill is doing, when it recognises that, unless a Can wait app sends it as a post. The price of this: now
  and then an offer that talks like a payment rings.
- **Says why:** every notification it saves shows what it was taken for, and what happened to it. You can still reply to
  a message or press a notification's buttons from there, while the notification exists.
- **Asks you in the evening** about a few of the day's, so you can see whether it gets them right. You can let a shop's
  offers ring again.
- **Backs up to one file** and restores it, on this phone or another. Restoring adds to what is there, and nothing comes
  twice.
- **Works in light and dark**, with large text, and with a screen reader.

It needs Android 8 or newer. Its rules know English and some Hindi and Marathi words, and prices in rupees: they were
written for the notifications that arrive in India.

**Not there yet:** quiet hours can be set, but nothing rings differently in them. Sounds can't be taken back either: a
notification is kept quiet a moment after it arrives, and on some phones you may hear or feel it start.

**No word model here.** The code can also load a small model that sorts what the rules leave open. The author's was
learned from their own notifications, so it holds pieces of private messages and is not in this project. Without one,
what the rules leave open rings. A backup from a copy that has a model brings it along; it stays on the phone.

## Install

Download the APK from [Releases](../../releases). Most phones need the `arm64-v8a` one. Open it, then open Sift Notif:
it shows how to switch on Notification access, and has a test to see that it works.

- **Is the switch grey?** Android blocks it for apps that don't come from a store. Tap the switch once, then open App
  info, tap the three dots at the top, and tap Allow restricted settings. The app shows this too.
- **Google Play Protect may warn you or block it**, because an app that reads notifications can read codes. That is
  about the access, not a finding about this app. You can build the app yourself and install it from a computer, as
  below.
- **Xiaomi, Redmi and Poco phones** also need Autostart on, or the phone stops the app.

Only install it from this page. Each release lists the SHA-256 of its files, so you can check what you downloaded. A
copy you built yourself has a different signature: to change between the two you uninstall first, which deletes the
saved notifications. Back up first, in Settings, and restore after.

## Privacy

Sift Notif sees every notification and saves most of them, private ones too. It can't connect to the internet to send
them anywhere. **Read [PRIVACY.md](PRIVACY.md) before you switch it on.** It says what is kept, for how long, and why
the app asks for each permission. A test fails if anyone adds the internet permission to the app's manifest.

## Build it

You need [Flutter](https://docs.flutter.dev/get-started/install) (made with 3.41.6), the Android SDK and Java 17. The
first build downloads the packages it uses, SQLite among them. From the top folder:

```
cd app
flutter pub get
flutter test
flutter build apk --release
flutter install --release
```

The tests of the Android side, where the sorting is, from the top folder:

```
cd app/android && ./gradlew :app:testDebugUnitTest
```

`gradlew` (`gradlew.bat` on Windows) appears after the first `flutter build`.

After changing `app/pigeons/notif_api.dart` run `dart run pigeon --input pigeons/notif_api.dart` in `app/`; after
changing the tables in `derived_db.dart`, `dart run build_runner build`.

## Where things are

| Folder | What |
|---|---|
| `app/android/app/src/main/kotlin/link/vjlabs/sift/classify` | the rules: what a notification is |
| `app/android/app/src/main/kotlin/link/vjlabs/sift/policy` | app priorities, the evening check |
| `app/android/app/src/main/kotlin/link/vjlabs/sift/notif` | seeing, saving and keeping quiet; it works with the screens closed |
| `app/lib/features/notif` | the screens, and the export |
| `packages/sms_classifier` | the code finder, shared with Sift SMS, in plain Dart |

## Help

A notification that was sorted wrongly is the most useful thing to report. **Never paste a real one** into an issue, and
never attach an export or a backup: change the names, numbers, amounts and codes first, and keep the wording.

Found a security problem? Use **Report a vulnerability** under the Security tab, not an issue.

## Licence

[GPL-3.0](LICENSE), version 3 only. You may use, change and share it. If you share the app, changed or not, share its
source too, under the same licence. The icons inside the app are Google's Material Icons (Apache License 2.0).
