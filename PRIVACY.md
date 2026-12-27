# Privacy

**Sift Notif reads every notification on your phone: chats, one-time codes and bank messages too.** That is what it is
for, so be sure you want that before you switch it on.

**It has no internet permission, so it cannot connect to a server itself.** It has no account, no ads, no analytics and
no crash reports.

## What it reads and keeps

Nothing until you switch on Notification access in Android's settings. From then on:

- **Your notifications.** Title, text, chat lines, sender names, buttons and the other details Android gives with
  them, as they came, but not the pictures. That can include a sender's phone number or a link to their contact.
  Calls, music, timers, progress bars and permanent ones are looked at but not saved, except those Android 16 shows as
  live updates, such as a ride or a delivery.
- **What it finds in them:** links, e-mail addresses, phone numbers, amounts and one-time codes, in a list of their own.
- **What happened to each one:** kept quiet or not, opened, swiped away, a button you pressed, that you replied, and
  when. Your reply's words are saved only if the chat app shows them in its notification, as most do.
- **The apps that notify you:** their names, icons, and the priority you or Sift Notif gave them.
- **Your choices:** settings, and your answers in the evening check.

It is all in the app's private storage, and it is **not encrypted by the app**: Android's own lock protects it. It
stays until you clear it, for there is no time limit: Settings has Clear, for one app, for older ones, or for
everything. Clear removes notifications and what was found in them. The list of apps, their icons, your settings and
your priorities stay until you uninstall the app, which deletes all of it. None of it is in Android's cloud backup or
its transfer to a new phone: a backup you make yourself, below, is how to take it along.

Newer Android versions may hide one-time codes from apps like this one; then it saves only what Android shows it.

## What it does to your notifications

- It **takes away** the ones it keeps quiet: offers, and posts from apps you or it marked as "Can wait". You find them
  in the app. One that can't be saved, say on a full phone, is left where it is. When the phone is very busy, one may
  be taken away a moment before it is saved. If saving then fails, the app tries again, and can lose it only if it is
  stopped first or saving keeps failing. Hold offers, in Settings, turns all this off.
- One that keeps coming back within a minute is snoozed for an hour. If it comes back even so, it is let through.
- It opens a notification, presses its button or sends a reply only when you tap that in Sift Notif.

## What leaves the app

- **The export, if you make one.** It is a plain text file with everything saved about every notification: codes and
  bank messages, chat lines, the phone numbers and amounts found, what you did with each, your answers, and the apps'
  priorities. It is saved in the app's folder on the phone's shared storage, and goes where you share it. On Android
  10 and older, other apps you gave storage access can read that folder. When you share it, Android gets a copy that
  stays in the app's cache until the next share. Clear deletes neither; uninstalling the app deletes both.
- **A backup, if you make one.** Settings, Back up, saves one file where you say in Android's own file screen. It holds
  everything Sift Notif saved about your notifications, codes and bank messages too, with your apps, priorities,
  answers and settings. What you cleared is not in it. **The file is not locked:** anyone who has it can read it, and if
  you put it in a cloud folder, that cloud has it. Clear and uninstalling don't delete it, so delete it yourself when
  you no longer need it. Restore reads such a file and adds it to what is on the phone.
- **A word model goes into the backup too,** if this copy has one. The README says what that is; it can hold pieces of
  the messages it was learned from. The app itself comes without one and never makes one: it can only come in with a
  backup, and then stays until you uninstall the app.
- A reply you write, given to the app the message came from, which sends it.
- Its own notifications: how many were kept quiet and from which apps, the evening check, and the test. An app you gave
  notification access, a paired watch or a car can read them.
- Text you copy goes to Android's clipboard.

## Permissions

Reading notifications is not in this table, because Android treats it apart: you switch it on yourself under
Notification access, and can switch it off there at any time.

| Permission | Why |
|---|---|
| `POST_NOTIFICATIONS` | its own notifications: the permanent one, the evening check, the test |
| `FOREGROUND_SERVICE` | the permanent notification, which also keeps Android from stopping the app |
| `FOREGROUND_SERVICE_SPECIAL_USE` | the kind of service that is, which Android 14 and newer want named |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | ask you to lift battery limits, so it isn't stopped in the background |

Android's build tools add one more, `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. It is private to the app and lets it do
nothing. A build made for development also has the internet permission, which Flutter's tools need; the builds in
Releases don't.
