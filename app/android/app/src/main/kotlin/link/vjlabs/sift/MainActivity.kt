package link.vjlabs.sift

import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import link.vjlabs.sift.notif.NotifChangeApi
import link.vjlabs.sift.notif.NotifHost
import link.vjlabs.sift.notif.NotifHostApi
import link.vjlabs.sift.notif.NotifKeeper

/**
 * Sift Notif, the notification sorter. The notifications module on the engine; its targets
 * are the permanent notification's ([TARGET_NOTIF], the Held list) and the evening check's
 * ([TARGET_CHECK]).
 */
class MainActivity : SiftActivity() {
  private var notifHost: NotifHost? = null

  override fun configureModule(flutterEngine: FlutterEngine) {
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    notifHost = NotifHost(this, NotifChangeApi(messenger)).also { NotifHostApi.setUp(messenger, it) }
    // Sift Notif on screen may always start its permanent notification.
    NotifKeeper.startIfEnabled(this)
  }

  override fun cleanUpModule(flutterEngine: FlutterEngine) {
    NotifHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
    notifHost?.dispose()
    notifHost = null
  }

  override fun targetOf(intent: Intent): String? = when (intent.getStringExtra(EXTRA_TARGET)) {
    // Sift Notif's permanent notification → the Held list.
    TARGET_NOTIF -> TARGET_NOTIF
    // The evening check notification → the check screen.
    TARGET_CHECK -> TARGET_CHECK
    else -> null
  }

  companion object {
    const val EXTRA_TARGET = SiftActivity.EXTRA_TARGET
    const val TARGET_NOTIF = "notif"
    const val TARGET_CHECK = "notif_check"
  }
}
