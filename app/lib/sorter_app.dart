import 'package:flutter/material.dart';

import 'features/notif/data/notif_repository.dart';
import 'features/notif/data/notif_source.dart';
import 'features/notif/processing/derived_db.dart';
import 'features/notif/ui/notif_check_screen.dart';
import 'features/notif/ui/notif_home_screen.dart';
import 'shell/backup.dart';
import 'shell/launch_targets.dart';
import 'shell/module_app.dart';

/// The notifications dependencies; tests pass fakes.
typedef NotifDeps = ({NotifRepository repository});

/// Made on first use.
final NotifRepository _deviceNotifRepository = NotifRepository(
  PigeonNotifSource(),
  DerivedDb.onDevice(),
);

NotifDeps deviceNotifDeps() => (repository: _deviceNotifRepository);

/// Sift Notif, the notification sorter: opens on what it kept quiet. Its
/// permanent notification brings that back to the front; the evening check
/// notification opens the check on top of it.
class SorterApp extends StatefulWidget {
  const SorterApp({super.key, this.notifDeps = deviceNotifDeps, this.launch});

  final NotifDeps Function() notifDeps;

  /// Targets from Android; null means the Android channel.
  final LaunchTargets? launch;

  @override
  State<SorterApp> createState() => _SorterAppState();
}

class _SorterAppState extends State<SorterApp> {
  /// Counts opens from the permanent notification; each tells home to show what
  /// was kept quiet.
  final _showQuiet = ValueNotifier<int>(0);

  @override
  void dispose() {
    _showQuiet.dispose();
    super.dispose();
  }

  void _open(NavigatorState nav, String target) {
    if (target != LaunchTargets.notif && target != LaunchTargets.check) return;
    nav.popUntil((r) => r.isFirst || BackupCard.isBusy(r));
    _showQuiet.value++;
    if (target == LaunchTargets.check) {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              NotifCheckScreen(source: widget.notifDeps().repository.source),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModuleApp(
      title: 'Sift Notif',
      launch: widget.launch,
      home: (_) => NotifHomeScreen(
        repository: widget.notifDeps().repository,
        showQuiet: _showQuiet,
      ),
      onTarget: _open,
    );
  }
}
