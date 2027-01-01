import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let keyQueue = DispatchQueue(label: "com.sanguity.app.key", qos: .userInitiated)
  private let reminders = PhoneReminders()
  private let hospital = PhoneHospital()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    openOnlyThese()  // first, as it's for every picture the app opens
    reminders.begin()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(name: "sanguity/phone", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self, files = PhoneFiles(), adding = PhoneAdding(), camera = PageCamera()] call, answer in
      self?.phone(call, files, adding, camera, answer)
    }
    SentFiles.shared.heard = { channel.invokeMethod("sent", arguments: nil) }
    reminders.listen(on: FlutterMethodChannel(name: "sanguity/reminders", binaryMessenger: messenger))
    hospital.listen(on: FlutterMethodChannel(name: "sanguity/hospital", binaryMessenger: messenger))
  }

  /// The phone's side of lib/phone/phone.dart. The files are the engine's own: a sheet that went with an older engine's
  /// screen, never answered, mustn't keep this one's from opening.
  private func phone(
    _ call: FlutterMethodCall, _ files: PhoneFiles, _ adding: PhoneAdding, _ camera: PageCamera, _ answer: @escaping FlutterResult
  ) {
    let about = call.arguments as? [String: String] ?? [:]
    let unlocked = UIApplication.shared.isProtectedDataAvailable
    switch call.method {
    case "readKey":
      aside(keyQueue, { try PhoneKey.read(unlocked: unlocked) }) { read in
        // Looked at again: the phone may have locked just before it said "none"
        if case .success(let text) = read, text != nil || UIApplication.shared.isProtectedDataAvailable {
          answer(text)
        } else {
          answer(failed)
        }
      }
    case "keepKey":
      guard let text = about["text"] else { return answer(failed) }
      aside(keyQueue, { try PhoneKey.keep(text, unlocked: unlocked) }) { kept in
        if case .success = kept { answer(nil) } else { answer(failed) }
      }
    case "saveFile":
      guard let path = about["path"], let name = about["name"] else { return answer(failed) }
      files.save(path, as: name, answer: answer)
    case "pickFile":
      guard let to = about["to"] else { return answer(failed) }
      files.pick(to, answer: answer)
    case "openPage":  // in the phone's browser. testPages in lib/phone/phone.dart says why it's by the letters
      guard let page = about["page"], page.hasPrefix("https://medlineplus.gov/"), let address = URL(string: page) else {
        return answer(failed)
      }
      UIApplication.shared.open(address) { opened in answer(opened ? nil : failed) }
    case "pickToAdd", "takeSent":
      guard let most = (call.arguments as? [String: NSNumber])?["most"]?.int64Value else { return answer(failed) }
      call.method == "pickToAdd" ? adding.pick(most, answer: answer) : adding.takeSent(most, answer: answer)
    case "stopCopying":
      answer(nil)  // the iPhone copies them itself, before it hands them over
    case "scanPages":
      guard let asked = call.arguments as? [String: Any], let folder = asked["folder"] as? String,
        let side = asked["side"] as? Int, let quality = asked["quality"] as? Int
      else { return answer(failed) }
      camera.scan(to: folder, side: side, quality: quality, answer: answer)
    case "hideScan":
      camera.hide(call.arguments as? Bool ?? true)
      answer(nil)
    case "openSettings":  // the iPhone's page about this app: its leave for the camera is there
      UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) { opened in answer(opened ? nil : failed) }
    case "timeZone":
      answer(phoneZone())
    case "sinceStart":
      // Not CLOCK_MONOTONIC, which the iPhone works out from the time of day
      answer(Int(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000))
    case "about":
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
      answer(["version": version, "phone": phoneKind()])
    case "openIssues":  // in the phone's browser: this one page, and Dart can't name another
      UIApplication.shared.open(URL(string: "https://github.com/sanguity/sanguity-app/issues")!) { opened in
        answer(opened ? nil : failed)
      }
    case "keepOutOfBackups":
      aside(keyQueue, { try keepOutOfBackups() }) { done in
        if case .success = done { answer(nil) } else { answer(failed) }
      }
    default:
      answer(FlutterMethodNotImplemented)
    }
  }
}

/// The phone's time zone, by the link iOS keeps to its file. Not TimeZone.current, which is TZ's where that's set: the
/// engine keeps the last zone it got there, so another one would never be seen. It's only for where the link can't be read.
private func phoneZone() -> String {
  for link in ["/var/db/timezone/localtime", "/etc/localtime"] {  // an iPhone's, and a simulated one's: the Mac's
    if let file = try? FileManager.default.destinationOfSymbolicLink(atPath: link),
      let folder = file.range(of: "zoneinfo/", options: .backwards)
    {
      return String(file[folder.upperBound...])
    }
  }
  return TimeZone.current.identifier
}

/// "iPhone17,1, iOS 26.2": Apple's name for the kind of phone, never the one a person gave theirs.
private func phoneKind() -> String {
  var system = utsname()
  uname(&system)
  let kind = withUnsafeBytes(of: &system.machine) { name in
    String(decoding: name.prefix(while: { $0 != 0 }), as: UTF8.self)
  }
  let ios = ProcessInfo.processInfo.operatingSystemVersion
  return "\(kind), iOS \(ios.majorVersion).\(ios.minorVersion)"
}
