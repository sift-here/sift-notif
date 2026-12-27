import '../../../shell/backup.dart';
import '../../../shell/format.dart';
import '../../../shell/look/when.dart';
import '../data/notif_source.dart';
import 'app_name.dart';

/// The whole record, app choices, answers and settings, in one file.
class NotifBackupWork implements BackupWork {
  const NotifBackupWork(this.source, {this.now = DateTime.now});

  final NotifSource source;
  final DateTime Function() now;

  @override
  String get appName => siftNotif;

  @override
  String get backUpLine =>
      'Your notifications, app choices and settings in one file';

  @override
  String get restoreLine =>
      'Adds a backup to what is here, from this phone or another';

  @override
  Future<BackupMade> make() async {
    final made = await source.makeBackup();
    return (
      path: made.path,
      name: backupName('sift-notif', 'zip', now()),
      type: 'application/zip',
      said: (name) =>
          '${countOf(made.notifications, 'notification')}, your app choices '
          'and settings are in $name.\n\n'
          'The file is not locked: anyone who has it can read it, codes and '
          'bank messages too. Keep it safe.',
    );
  }

  @override
  Future<String> read(String path) async {
    final b = await source.readBackup(path);
    return 'Made ${madeOn(b.madeAt, now())}, with '
        '${countOf(b.notifications, 'notification')}.\n\n'
        'They are added to what is here, none twice. Your app choices and '
        'settings change to the ones in the backup.';
  }

  @override
  Future<String> restore() async {
    final r = await source.restoreBackup();
    final already = r.already == 0
        ? ''
        : ' ${formatCount(r.already)} ${r.already == 1 ? 'was' : 'were'} '
              'here already.';
    return '${r.added == 0 ? 'No new notifications.' : 'Added '
                  '${countOf(r.added, 'notification')}.'}$already\n\n'
        'Your app choices and settings are the ones from the backup.'
        '${r.words ? ' Its word model came along too, so offers are told '
                  'apart as they were there.' : ''}';
  }

  @override
  Future<void> drop() => source.dropBackup();
}
