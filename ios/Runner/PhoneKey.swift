import Foundation
import Security

/// The phone couldn't. Why isn't told, as the reason may hold a path: only where in the code, and the keychain's own number
/// for it.
struct PhoneError: Error, CustomNSError {
  static let errorDomain = "PhoneError"
  let errorCode: Int
  let file: String
  let line: Int

  init(_ status: OSStatus = 0, file: String = #fileID, line: Int = #line) {
    errorCode = Int(status)
    self.file = file
    self.line = line
  }
}

/// The key to the records, as text, in the iPhone's keychain: only on this phone, and only while it's unlocked. It
/// stays there when the app is removed. Never on the main thread, and one call at a time.
enum PhoneKey {
  private static let account = "data-key"
  /// Where a new text is tried first. Never read as the key: a stop can leave one here, and the next `keep` clears it.
  private static let trial = "data-key-new"

  /// The text, or nil when the phone holds none; throws when it can't tell. `unlocked`: whether the phone opens what it
  /// protects just now. While it doesn't, its "none" isn't believed.
  static func read(unlocked: Bool) throws -> String? {
    let found = try text(in: account)
    guard found != nil || unlocked else { throw PhoneError() }
    return found
  }

  /// Keeps the text in place of the one there. The new one is read back from a place of its own first, so the last step
  /// is a single write, done whole or not at all, and nothing ever needs putting back.
  static func keep(_ new: String, unlocked: Bool) throws {
    let old = try read(unlocked: unlocked)  // one that can't be read now may be fine later: it isn't written over
    SecItemDelete(item(trial) as CFDictionary)
    defer { SecItemDelete(item(trial) as CFDictionary) }
    let tried = add(new, to: trial)
    guard tried == errSecSuccess, try text(in: trial) == new else { throw PhoneError(tried) }
    let status =
      old == nil ? add(new, to: account) : SecItemUpdate(item(account) as CFDictionary, kept(new) as CFDictionary)
    if status == errSecSuccess { return }
    // The keychain is another process: its answer can be lost after the write was done
    guard (try? text(in: account)) == new else { throw PhoneError(status) }
  }

  private static func text(in account: String) throws -> String? {
    var asked = item(account), found: CFTypeRef?
    asked[kSecReturnData] = true
    asked[kSecMatchLimit] = kSecMatchLimitOne
    switch SecItemCopyMatching(asked as CFDictionary, &found) {
    case errSecSuccess:
      guard let data = found as? Data, let text = String(data: data, encoding: .utf8) else { throw PhoneError() }
      return text
    case errSecItemNotFound:
      return nil
    case let status:
      throw PhoneError(status)
    }
  }

  /// Fails if there's one already.
  private static func add(_ text: String, to account: String) -> OSStatus {
    SecItemAdd(item(account).merging(kept(text)) { $1 } as CFDictionary, nil)
  }

  private static func item(_ account: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: "com.sanguity.app",
      kSecAttrAccount: account,
      kSecAttrSynchronizable: false,
    ]
  }

  private static func kept(_ text: String) -> [CFString: Any] {
    [kSecValueData: Data(text.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
  }
}
