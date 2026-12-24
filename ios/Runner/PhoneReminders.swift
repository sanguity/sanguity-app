import Flutter
import UIKit
import UserNotifications

/// The iPhone's side of lib/reminders.dart. The iPhone keeps the reminders itself, through a restart and an update, and
/// brings each at its moment. Whether a locked iPhone shows their words is its owner's choice, in its settings.
/// Everything here is on the main thread but what the notification center answers.
final class PhoneReminders: NSObject, UNUserNotificationCenterDelegate {
  private static let most = 64  // an iPhone keeps no more
  /// So long a notification stays whatever the engine says, for its moment is over the second it comes.
  private static let fresh: TimeInterval = 15 * 60

  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  private var tapped: [String: Any]?  // until the app asks for it

  /// Before the app has started, or the tap that opened it isn't heard of.
  func begin() {
    center.delegate = self
    for changed in [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
      NotificationCenter.default.addObserver(forName: changed, object: nil, queue: .main) { [weak self] _ in
        self?.channel?.invokeMethod("clock", arguments: nil)
      }
    }
  }

  func listen(on channel: FlutterMethodChannel) {
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, answer in self?.asked(call, answer) }
  }

  private func asked(_ call: FlutterMethodCall, _ answer: @escaping FlutterResult) {
    let about = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "set":
      guard let all = about["reminders"] as? [[String: Any]], let everyones = about["everyones"] as? Bool,
        let of = about["of"] as? [Int]
      else { return answer(failed) }
      put(
        all.prefix(Self.most).compactMap { request($0) },
        changed: { profile in
          if everyones { return true }
          guard let profile else { return false }
          return of.contains(profile)
        }
      ) { answer(nil) }
    case "allowed":
      allowed(answer)
    case "ask":
      // Quietly: without the iPhone's question, which no test can answer
      let quietly = about["quietly"] as? Bool == true
      center.requestAuthorization(options: quietly ? [.alert, .sound, .provisional] : [.alert, .sound]) { _, _ in
        self.allowed(answer)
      }
    case "settings":
      var page = UIApplication.openSettingsURLString
      if #available(iOS 16.0, *) { page = UIApplication.openNotificationSettingsURLString }
      guard let url = URL(string: page) else { return answer(false) }
      UIApplication.shared.open(url) { answer($0) }
    case "takeTap":
      answer(tapped)
      tapped = nil
    case "counts":
      center.getPendingNotificationRequests { waiting in
        self.center.getDeliveredNotifications { shown in
          let counts = ["waiting": waiting.count, "shown": shown.count]
          DispatchQueue.main.async { answer(counts) }
        }
      }
    default:
      answer(FlutterMethodNotImplemented)
    }
  }

  /// nil for one that can't be read, or whose moment is over.
  private func request(_ one: [String: Any]) -> UNNotificationRequest? {
    guard let id = one["id"] as? String, let at = one["at"] as? Int, let said = one["said"] as? String else { return nil }
    let content = UNMutableNotificationContent()
    content.body = said
    content.sound = .default
    if let profile = one["profile"] as? Int { content.userInfo = ["profile": profile] }
    // The moment itself, wherever the iPhone is by then
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    var moment = calendar.dateComponents(
      [.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Double(at) / 1000))
    moment.calendar = calendar
    moment.timeZone = calendar.timeZone
    let trigger = UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
    guard trigger.nextTriggerDate() != nil else { return nil }
    return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
  }

  /// They take the place of all that wait. Of those that show, the ones go that came a while ago, or whose profile was
  /// `changed`: the engine never has one whose moment has passed, so it says nothing of whether the dose was logged.
  private func put(_ new: [UNNotificationRequest], changed: @escaping (Int?) -> Bool, then: @escaping () -> Void) {
    let center = self.center, ids = Set(new.map(\.identifier))
    center.getPendingNotificationRequests { waiting in
      center.removePendingNotificationRequests(
        withIdentifiers: waiting.map(\.identifier).filter { !ids.contains($0) })
      center.getDeliveredNotifications { shown in
        let over = shown.filter {
          !(0...Self.fresh).contains(Date().timeIntervalSince($0.date))
            || changed($0.request.content.userInfo["profile"] as? Int)
        }
        center.removeDeliveredNotifications(withIdentifiers: over.map(\.request.identifier))
        // One that has the id of another takes its place. Without leave to show any the iPhone may take none: the app sets
        // them again once it's given
        let added = DispatchGroup()
        for one in new {
          added.enter()
          center.add(one) { _ in added.leave() }
        }
        added.notify(queue: .main, execute: then)
      }
    }
  }

  private func allowed(_ answer: @escaping FlutterResult) {
    center.getNotificationSettings { settings in
      let said: String
      switch settings.authorizationStatus {
      case .notDetermined: said = "notAsked"
      case .denied: said = "no"
      default: said = "yes"
      }
      DispatchQueue.main.async { answer(said) }
    }
  }

  /// With the app in front they're shown too.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  /// Tapped. Nobody but the iPhone calls this, and only for the app's own.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    var tapped: [String: Any] = ["profile": NSNull()]
    if let profile = response.notification.request.content.userInfo["profile"] as? Int { tapped["profile"] = profile }
    DispatchQueue.main.async { [tapped] in
      self.tapped = tapped
      self.channel?.invokeMethod("tapped", arguments: nil)
      completionHandler()
    }
  }
}
