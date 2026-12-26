import Flutter
import UIKit
import UserNotifications

/// The iPhone's side of lib/reminders.dart. The iPhone keeps the reminders itself, through a restart and an update, and
/// brings each at its moment. Whether a locked iPhone shows their words is its owner's choice, in its settings.
/// Everything here is on the main thread but what the notification center answers.
///
/// It doesn't say which of them came and were swiped away since. So a small file has the time zone they were set for, and
/// whose they are and when, without a word of what they say.
final class PhoneReminders: NSObject, UNUserNotificationCenterDelegate {
  private static let most = 64  // an iPhone keeps no more
  /// Older than this it's another day's, and "due" is wrong.
  private static let latest: TimeInterval = 12 * 60 * 60
  /// What came is known for so long: `latest`, and what two time zones can be apart.
  private static let known: TimeInterval = 48 * 60 * 60

  /// One that was set, by whose dose it is and what the clock says at its moment. In another time zone the same dose has
  /// another moment and another id, so this is how it's known there.
  private struct Mark: Codable {
    var profile: Int?
    var clock: String
    var at: Date

    func isSame(_ other: Mark) -> Bool { profile == other.profile && clock == other.clock }
  }

  private final class Kept: Codable {
    var zone: String?
    var set: [Mark] = []  // the iPhone brings each at its moment
    var came: [Mark] = []

    init(zone: String? = nil) { self.zone = zone }
  }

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
      guard let all = about["reminders"] as? [[String: Any]], let due = about["due"] as? [[String: Any]],
        let unsure = about["unsure"] as? [Int]
      else { return answer(failed) }
      if all.isEmpty && due.isEmpty && unsure.isEmpty { keep(Kept()) }  // other records take the place of these
      let zone = about["zone"] as? String
      let next = all.prefix(Self.most), new = next.compactMap { request($0, zone) }, ahead = Set(new.map(\.identifier))
      // One whose moment came on the way here is due too
      let come = next.filter { !ahead.contains($0["id"] as? String ?? "") }
      put(new, due: due + come, unsure: Set(unsure), zone: zone) { answer(nil) }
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

  /// nil for one that can't be read, or whose moment is over; `now` is for one to be shown at once.
  private func request(_ one: [String: Any], _ zone: String?, now: Bool = false, quietly: Bool = false)
    -> UNNotificationRequest?
  {
    guard let id = one["id"] as? String, let at = one["at"] as? Int, let said = one["said"] as? String else { return nil }
    let content = UNMutableNotificationContent()
    content.body = said
    content.sound = quietly ? nil : .default
    if quietly { content.interruptionLevel = .passive }
    if let profile = one["profile"] as? Int { content.userInfo["profile"] = profile }
    content.userInfo["at"] = at
    if let its = mark(one, zone) { content.userInfo["clock"] = its.clock }
    if now { return UNNotificationRequest(identifier: id, content: content, trigger: nil) }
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

  /// nil where nobody knows what the clock says in the `zone`.
  private func mark(_ one: [String: Any], _ zone: String?) -> Mark? {
    guard let at = one["at"] as? Int, let zone = zone.flatMap({ TimeZone(identifier: $0) }) else { return nil }
    let clock = DateFormatter(), moment = Date(timeIntervalSince1970: Double(at) / 1000)
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.timeZone = zone
    clock.dateFormat = "yyyy-MM-dd'T'HH:mm"
    return Mark(profile: one["profile"] as? Int, clock: clock.string(from: moment), at: moment)
  }

  private func mark(of one: UNNotificationRequest) -> Mark? {
    let about = one.content.userInfo
    guard let clock = about["clock"] as? String, let at = about["at"] as? Int else { return nil }
    return Mark(profile: about["profile"] as? Int, clock: clock, at: Date(timeIntervalSince1970: Double(at) / 1000))
  }

  /// They take the place of all that are still ahead. One whose moment has come stays exactly while it's `due`: a dose of
  /// that moment isn't logged. Of the profiles in `unsure` the engine can't tell, so theirs stay. In another time zone what's
  /// due and never came is shown now: a flight east passes over the moment it was set for.
  private func put(
    _ new: [UNNotificationRequest], due all: [[String: Any]], unsure: Set<Int>, zone: String?, then: @escaping () -> Void
  ) {
    let center = self.center, ids = Set(new.map(\.identifier)), due = Set(all.compactMap { $0["id"] as? String })
    let before = kept(), now = Date(), isElsewhere = zone != nil && before.zone != nil && zone != before.zone
    let next = Kept(zone: zone ?? before.zone)
    next.came = (before.came + before.set).filter { $0.at <= now && now.timeIntervalSince($0.at) <= Self.known }
    func stands(_ one: UNNotificationRequest) -> Bool {
      if due.contains(one.identifier) { return true }
      guard let profile = one.content.userInfo["profile"] as? Int else { return false }
      return unsure.contains(profile)
    }
    center.getPendingNotificationRequests { waiting in
      let over = waiting.filter {
        let come = ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() == nil
        return !ids.contains($0.identifier) && !(come && stands($0))
      }
      center.removePendingNotificationRequests(withIdentifiers: over.map(\.identifier))
      center.getDeliveredNotifications { shown in
        let over = shown.filter { !stands($0.request) || Date().timeIntervalSince($0.date) > Self.latest }
        center.removeDeliveredNotifications(withIdentifiers: over.map(\.request.identifier))
        DispatchQueue.main.async {
          var here: [UNNotificationRequest] = []
          let there = ids.union(waiting.map(\.identifier)).union(shown.map(\.request.identifier))
          let perhaps = isElsewhere ? all.filter { !there.contains($0["id"] as? String ?? "") } : []
          for one in perhaps {
            let its = self.mark(one, zone)
            if let its = its, now.timeIntervalSince(its.at) > Self.latest { continue }
            // The one of the same dose that shows has just gone, so this takes its place. One that came at this very moment and
            // is gone since, swiped away or tapped, doesn't come back. Where one of the same clock time came at another moment,
            // a dose taken then may count for another time here, so the engine's word holds: it's shown, without a sound
            var quietly = false
            if let its = its {
              quietly = shown.contains { self.mark(of: $0.request)?.isSame(its) ?? false }
              if !quietly && next.came.contains(where: { $0.profile == its.profile && $0.at == its.at }) { continue }
              quietly = quietly || next.came.contains { $0.isSame(its) }
            }
            if let request = self.request(one, zone, now: true, quietly: quietly) { here.append(request) }
          }
          // One that has the id of another takes its place. Without leave to show any the iPhone may take none: the app sets
          // them again once it's given
          let added = DispatchGroup()
          for one in here + new {
            added.enter()
            center.add(one) { error in
              DispatchQueue.main.async {
                let isNow = one.trigger == nil
                if error != nil && isNow { next.zone = before.zone }  // so that it's tried again
                if error == nil, let its = self.mark(of: one) {
                  if isNow { next.came.append(its) } else { next.set.append(its) }
                }
                added.leave()
              }
            }
          }
          added.notify(queue: .main) {
            self.keep(next)
            then()
          }
        }
      }
    }
  }

  /// In the folder with the app's own, and as the records left out of the iPhone's backups.
  private func place() throws -> URL {
    try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("reminders.json")
  }

  /// Nothing where it can't be read: then nothing is shown for another time zone.
  private func kept() -> Kept {
    guard let file = try? place(), let text = try? Data(contentsOf: file) else { return Kept() }
    return (try? JSONDecoder().decode(Kept.self, from: text)) ?? Kept()
  }

  private func keep(_ kept: Kept) {
    guard var file = try? place(), let text = try? JSONEncoder().encode(kept) else { return }
    try? text.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    var out = URLResourceValues()
    out.isExcludedFromBackup = true  // each time, as a file that takes another's place hasn't it
    try? file.setResourceValues(out)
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
    let about = response.notification.request.content.userInfo
    if let profile = about["profile"] as? Int { tapped["profile"] = profile }
    if let at = about["at"] as? Int { tapped["at"] = at }
    DispatchQueue.main.async { [tapped] in
      self.tapped = tapped
      self.channel?.invokeMethod("tapped", arguments: nil)
      completionHandler()
    }
  }
}
