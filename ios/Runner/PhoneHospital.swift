import AuthenticationServices
import Flutter
import Security
import UIKit

/// The phone's side of lib/hospital/phone_side.dart. What it asks of the keychain is on a queue of its own, as making a key
/// can take long and the records' key mustn't wait for it; the rest is on the main thread.
final class PhoneHospital: NSObject, ASWebAuthenticationPresentationContextProviding {
  private let queue = DispatchQueue(label: "com.sanguity.app.hospital", qos: .userInitiated)
  private var page: ASWebAuthenticationSession?  // while it's open
  private var waits: FlutterResult?  // until the page is answered
  private var turn = 0  // which page it is: what an older one says later isn't heard

  func listen(on channel: FlutterMethodChannel) {
    // At once, and again before anything else is asked, if it can't be now
    if UIApplication.shared.isProtectedDataAvailable { queue.async { try? HospitalKeychain.begin() } }
    channel.setMethodCallHandler { [weak self] call, answer in self?.asked(call, answer) }
  }

  private func asked(_ call: FlutterMethodCall, _ answer: @escaping FlutterResult) {
    let about = call.arguments as? [String: Any] ?? [:]
    if call.method == "keys" { return keychain(answer) { try HospitalKeychain.keys() } }
    if call.method == "kept" { return keychain(answer) { try HospitalKeychain.kept() } }
    if call.method == "signIn" { return signIn(about["page"] as? String, answer) }
    guard let id = about["id"] as? String else { return answer(failed) }
    switch call.method {
    case "makeKey":
      keychain(answer) {
        let (modulus, exponent) = try HospitalKeychain.makeKey(id)
        return [
          "modulus": FlutterStandardTypedData(bytes: modulus), "exponent": FlutterStandardTypedData(bytes: exponent),
        ] as [String: Any]
      }
    case "sign":
      guard let what = (about["what"] as? FlutterStandardTypedData)?.data else { return answer(failed) }
      keychain(answer) { try FlutterStandardTypedData(bytes: HospitalKeychain.sign(id, what)) }
    case "dropKey":
      keychain(answer) {
        try HospitalKeychain.dropKey(id)
        return nil
      }
    case "keep":
      guard let text = about["text"] as? String else { return answer(failed) }
      keychain(answer, sure: true) {  // read back
        try HospitalKeychain.keep(id, text)
        return nil
      }
    case "dropKept":
      keychain(answer) {
        try HospitalKeychain.dropKept(id)
        return nil
      }
    default:
      answer(FlutterMethodNotImplemented)
    }
  }

  /// While the phone is locked the keychain opens nothing of this, and its "none" isn't believed: neither then, nor if the
  /// phone may have locked just before it was said, as an answer or as the end of a drop. `sure`: what came needs no such look.
  private func keychain(_ answer: @escaping FlutterResult, sure: Bool = false, _ work: @escaping @Sendable () throws -> Any?) {
    guard UIApplication.shared.isProtectedDataAvailable else { return answer(failed) }
    let whole: @Sendable () throws -> Any? = {
      try HospitalKeychain.begin()
      return try work()
    }
    aside(queue, whole) { done in
      let unlocked = UIApplication.shared.isProtectedDataAvailable
      switch done {
      case .success(let came):
        answer(sure || unlocked ? came : failed)
      case .failure(let error):
        answer(error is NoSuchKey && unlocked ? FlutterError(code: "gone", message: nil, details: nil) : failed)
      }
    }
  }

  /// The hospital's page, in the iPhone's own sheet for signing in. It comes back here alone: the app takes no such address
  /// from anywhere else, so Info.plist has none. It asks the browser for a session of its own: nobody is signed in there from
  /// before, and nobody stays signed in on the hospital's site afterwards.
  private func signIn(_ address: String?, _ answer: @escaping FlutterResult) {
    page?.cancel()
    finish(nil)
    guard let address, let url = URL(string: address), url.scheme == "https" else { return answer(failed) }
    let mine = turn
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "com.sanguity.app") { [weak self] came, error in
      DispatchQueue.main.async {
        guard let self, self.turn == mine else { return }
        if let came {
          self.finish(came.absoluteString)
        } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
          self.finish(nil)
        } else {
          self.finish(failed)
        }
      }
    }
    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = true
    page = session
    waits = answer
    if !session.start() { finish(failed) }
  }

  private func finish(_ came: Any?) {
    turn += 1
    page = nil
    let answer = waits
    waits = nil
    answer?(came)
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    return windows.first { $0.isKeyWindow } ?? windows.first ?? ASPresentationAnchor()
  }
}

/// There's no key by that name.
struct NoSuchKey: Error {}

/// For the connections to hospitals, in the iPhone's keychain: the keys that sign for them, and what the app needs to fetch
/// again, as texts. Only on this phone, and only while it's unlocked; neither is ever synced, nor in a backup for another
/// phone. Never on the main thread, and one call at a time.
enum HospitalKeychain {
  private static let service = "com.sanguity.app.hospital"  // of the texts; a key's tag is this, a point and its id
  private static let mark = "hospital-here"
  private static var hasBegun = false  // since the app started

  /// What's in the keychain stays there when the app is removed, unlike the records and a small file of the app's. So
  /// without that file this is a first start, and nothing there is this app's any more: it goes before anything is read.
  /// The file is left out of backups, as the records are: a phone brought back from one has neither.
  static func begin() throws {
    if hasBegun { return }
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    if try !FileManager.default.contentsOfDirectory(atPath: support.path).contains(mark) {
      try dropped(SecItemDelete(texts() as CFDictionary))
      for id in try keys() { try dropKey(id) }
      // Had the phone locked meanwhile, "none" may not be so. (The main thread never waits for this queue)
      guard DispatchQueue.main.sync(execute: { UIApplication.shared.isProtectedDataAvailable }) else { throw PhoneError() }
      var file = support.appendingPathComponent(mark)
      try Data().write(to: file)
      var kept = URLResourceValues()
      kept.isExcludedFromBackup = true
      try file.setResourceValues(kept)
    }
    hasBegun = true
  }

  /// A new key. The two numbers of its public half. Fails if that id has one, and leaves it.
  static func makeKey(_ id: String) throws -> (modulus: Data, exponent: Data) {
    let there = SecItemCopyMatching(key(id) as CFDictionary, nil)
    guard there == errSecItemNotFound else { throw PhoneError(there) }
    let about: [CFString: Any] = [
      kSecAttrKeyType: kSecAttrKeyTypeRSA,
      kSecAttrKeySizeInBits: 2048,
      kSecPrivateKeyAttrs: [
        kSecAttrIsPermanent: true,
        kSecAttrApplicationTag: tag(id),
        kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      ] as [CFString: Any],
    ]
    var fault: Unmanaged<CFError>?
    guard let made = SecKeyCreateRandomKey(about as CFDictionary, &fault) else { throw told(fault) }
    guard let half = SecKeyCopyPublicKey(made) else { throw PhoneError() }
    guard let bytes = SecKeyCopyExternalRepresentation(half, &fault) as Data? else { throw told(fault) }
    // PKCS#1: two numbers in a row. With 2048 bits and the exponent every iPhone takes, all around the first is always the same
    let before = Data([0x30, 0x82, 0x01, 0x0a, 0x02, 0x82, 0x01, 0x01, 0x00]), exponent = Data([0x01, 0x00, 0x01])
    let after = Data([0x02, 0x03]) + exponent
    guard bytes.count == before.count + 256 + after.count, bytes.prefix(before.count) == before,
      bytes.suffix(after.count) == after
    else { throw PhoneError() }
    return (Data(bytes.dropFirst(before.count).prefix(256)), exponent)
  }

  /// By RS384.
  static func sign(_ id: String, _ what: Data) throws -> Data {
    var asked = key(id), found: CFTypeRef?
    asked[kSecReturnRef] = true
    asked[kSecMatchLimit] = kSecMatchLimitOne
    let status = SecItemCopyMatching(asked as CFDictionary, &found)
    guard status != errSecItemNotFound else { throw NoSuchKey() }
    guard status == errSecSuccess, let found, CFGetTypeID(found) == SecKeyGetTypeID() else { throw PhoneError(status) }
    var fault: Unmanaged<CFError>?
    let made = SecKeyCreateSignature(found as! SecKey, .rsaSignatureMessagePKCS1v15SHA384, what as CFData, &fault)
    guard let signed = made as Data? else { throw told(fault) }
    return signed
  }

  static func dropKey(_ id: String) throws { try dropped(SecItemDelete(key(id) as CFDictionary)) }

  static func keys() throws -> [String] {
    let start = service + "."
    return try all(key()).compactMap { one in
      guard let tag = one[kSecAttrApplicationTag as String] as? Data, let name = String(data: tag, encoding: .utf8),
        name.hasPrefix(start)
      else { return nil }  // none of these
      return String(name.dropFirst(start.count))
    }
  }

  /// In place of the one there, by a single write: done whole or not at all.
  static func keep(_ id: String, _ text: String) throws {
    let new: [CFString: Any] = [
      kSecValueData: Data(text.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(texts(id) as CFDictionary, new as CFDictionary)
    if status == errSecItemNotFound { status = SecItemAdd(texts(id).merging(new) { $1 } as CFDictionary, nil) }
    guard status == errSecSuccess, try self.text(id) == text else { throw PhoneError(status) }
  }

  static func kept() throws -> [String: String] {
    var kept: [String: String] = [:]
    for one in try all(texts()) {
      guard let id = one[kSecAttrAccount as String] as? String else { throw PhoneError() }
      kept[id] = try text(id)
    }
    return kept
  }

  static func dropKept(_ id: String) throws { try dropped(SecItemDelete(texts(id) as CFDictionary)) }

  private static func text(_ id: String) throws -> String? {
    var asked = texts(id), found: CFTypeRef?
    asked[kSecReturnData] = true
    asked[kSecMatchLimit] = kSecMatchLimitOne
    let status = SecItemCopyMatching(asked as CFDictionary, &found)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = found as? Data, let text = String(data: data, encoding: .utf8) else {
      throw PhoneError(status)
    }
    return text
  }

  /// What the keychain says of each, but for what's in it.
  private static func all(_ what: [CFString: Any]) throws -> [[String: Any]] {
    var asked = what, found: CFTypeRef?
    asked[kSecReturnAttributes] = true
    asked[kSecMatchLimit] = kSecMatchLimitAll
    let status = SecItemCopyMatching(asked as CFDictionary, &found)
    if status == errSecItemNotFound { return [] }
    guard status == errSecSuccess, let all = found as? [[String: Any]] else { throw PhoneError(status) }
    return all
  }

  /// All the texts, or the one.
  private static func texts(_ id: String? = nil) -> [CFString: Any] {
    var asked: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrSynchronizable: false,
    ]
    if let id { asked[kSecAttrAccount] = id }
    return asked
  }

  /// All the app's keys that sign, or the one.
  private static func key(_ id: String? = nil) -> [CFString: Any] {
    var asked: [CFString: Any] = [kSecClass: kSecClassKey, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
    if let id { asked[kSecAttrApplicationTag] = tag(id) }
    return asked
  }

  private static func tag(_ id: String) -> Data { Data("\(service).\(id)".utf8) }

  private static func dropped(_ status: OSStatus) throws {
    guard status == errSecSuccess || status == errSecItemNotFound else { throw PhoneError(status) }
  }

  /// Its number only.
  private static func told(_ fault: Unmanaged<CFError>?) -> PhoneError {
    PhoneError(OSStatus(truncatingIfNeeded: fault.map { CFErrorGetCode($0.takeRetainedValue()) } ?? 0))
  }
}
