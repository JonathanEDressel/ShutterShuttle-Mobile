import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Automatic backup: the background isolate needs the app's plugins (photos, network discovery, storage)...
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // ...and iOS needs to know the task ids before launch finishes (they're also in Info.plist).
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "io.github.jonathanedressel.shuttershuttle.refresh", earliestBeginInSeconds: 1200)
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "io.github.jonathanedressel.shuttershuttle.backup")
    WorkmanagerPlugin.registerLaunchHandlers()
    // "Photos backed up" notifications: let them show while the app is open too.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
