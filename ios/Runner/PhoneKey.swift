import Foundation
import Security

/// The phone couldn't. Why isn't told: the reason may hold a path.
struct PhoneError: Error {}

/// The key to the records, as text, in the iPhone's keychain: only on this phone, and only while it's unlocked. It
/// stays there when the app is removed. Never on the main thread, and one call at a time.
enum PhoneKey {
  private static let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "com.sanguity.app",
    kSecAttrAccount: "data-key",
    kSecAttrSynchronizable: false,
  ]

  /// The text, or nil when the phone holds none; throws when it can't tell. `unlocked`: whether the phone opens what it
  /// protects just now. While it doesn't, its "none" isn't believed.
  static func read(unlocked: Bool) throws -> String? {
    var asked = item, found: CFTypeRef?
    asked[kSecReturnData] = true
    asked[kSecMatchLimit] = kSecMatchLimitOne
    switch SecItemCopyMatching(asked as CFDictionary, &found) {
    case errSecSuccess:
      guard let data = found as? Data, let text = String(data: data, encoding: .utf8) else { throw PhoneError() }
      return text
    case errSecItemNotFound where unlocked:
      return nil
    default:
      throw PhoneError()
    }
  }

  /// Keeps the text in place of the one there. Throws if it can't, with the old one put back.
  static func keep(_ text: String, unlocked: Bool) throws {
    let old = try read(unlocked: unlocked)  // one that can't be read now may be fine later: it isn't written over
    try put(text, over: old != nil)
    if let kept = try? read(unlocked: unlocked), kept == text { return }
    if let old {
      try? put(old, over: true)
    } else {
      SecItemDelete(item as CFDictionary)
    }
    throw PhoneError()
  }

  private static func put(_ text: String, over: Bool) throws {
    let kept: [CFString: Any] = [
      kSecValueData: Data(text.utf8),
      kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let status =
      over
      ? SecItemUpdate(item as CFDictionary, kept as CFDictionary)
      : SecItemAdd(item.merging(kept) { $1 } as CFDictionary, nil)
    guard status == errSecSuccess else { throw PhoneError() }
  }
}
