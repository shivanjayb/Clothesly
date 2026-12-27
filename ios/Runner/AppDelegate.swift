import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Set before launch ends, or a tap that opens the app is lost.
    UNUserNotificationCenter.current().delegate = Reminder.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    PhotoAnalysis.register(with: engineBridge.applicationRegistrar.messenger())
    Reminder.shared.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

/// The morning reminder for `lib/services/reminder.dart`. iOS keeps the time and
/// repeats it every day by itself, also after a restart.
final class Reminder: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Reminder()
  private static let id = "morning"

  private var channel: FlutterMethodChannel?
  private var tapped = false
  private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "clothesly/reminder", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    self.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      center.getPendingNotificationRequests { requests in
        let time = requests.first { $0.identifier == Reminder.id }
          .flatMap { $0.trigger as? UNCalendarNotificationTrigger }?.dateComponents
        self.center.getNotificationSettings { settings in
          var status: [String: Any] = ["allowed": settings.authorizationStatus != .denied]
          if let hour = time?.hour, let minute = time?.minute { status["minutes"] = hour * 60 + minute }
          DispatchQueue.main.async { result(status) }
        }
      }
    case "turnOn":
      let minutes = call.arguments as? Int ?? 0
      center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
        guard allowed else { return DispatchQueue.main.async { result(false) } }
        let content = UNMutableNotificationContent()
        content.title = "Today’s outfit is ready"
        content.body = "Tap to see what to wear."
        content.sound = .default
        let time = DateComponents(hour: minutes / 60, minute: minutes % 60)
        let request = UNNotificationRequest(
          identifier: Reminder.id, content: content,
          trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true))
        self.center.add(request) { error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "reminder", message: error.localizedDescription, details: nil))
            } else {
              result(true)
            }
          }
        }
      }
    case "turnOff":
      center.removePendingNotificationRequests(withIdentifiers: [Reminder.id])
      center.removeDeliveredNotifications(withIdentifiers: [Reminder.id])
      result(nil)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    case "wasTapped":
      result(tapped)
      tapped = false
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    DispatchQueue.main.async {
      self.tapped = true // for an app that is still starting, which asks "wasTapped"
      self.channel?.invokeMethod("tapped", arguments: nil)
      done()
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    done([.banner, .sound])
  }
}
