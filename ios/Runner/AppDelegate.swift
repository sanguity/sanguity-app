import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let phoneFiles = PhoneFiles()
  private let keyQueue = DispatchQueue(label: "com.sanguity.app.key", qos: .userInitiated)

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(name: "sanguity/phone", binaryMessenger: engineBridge.applicationRegistrar.messenger())
      .setMethodCallHandler { [weak self] call, answer in self?.phone(call, answer) }
  }

  /// The phone's side of lib/phone/phone.dart.
  private func phone(_ call: FlutterMethodCall, _ answer: @escaping FlutterResult) {
    let about = call.arguments as? [String: String] ?? [:]
    let unlocked = UIApplication.shared.isProtectedDataAvailable
    switch call.method {
    case "readKey":
      aside(keyQueue, { try PhoneKey.read(unlocked: unlocked) }) { read in
        if case .success(let text) = read { answer(text) } else { answer(failed) }
      }
    case "keepKey":
      guard let text = about["text"] else { return answer(failed) }
      aside(keyQueue, { try PhoneKey.keep(text, unlocked: unlocked) }) { kept in
        if case .success = kept { answer(nil) } else { answer(failed) }
      }
    case "saveFile":
      guard let path = about["path"], let name = about["name"] else { return answer(failed) }
      phoneFiles.save(path, as: name, answer: answer)
    case "pickFile":
      guard let to = about["to"] else { return answer(failed) }
      phoneFiles.pick(to, answer: answer)
    case "sinceStart":
      answer(Int(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000))
    case "keepOutOfBackups":
      aside(keyQueue, { try keepOutOfBackups() }) { done in
        if case .success = done { answer(nil) } else { answer(failed) }
      }
    default:
      answer(FlutterMethodNotImplemented)
    }
  }
}
