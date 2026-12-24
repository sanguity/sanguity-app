import Flutter
import UIKit
import UniformTypeIdentifiers

/// Files to add to the records: the ones picked, and the ones other apps send (SentFiles), when lib/phone/phone.dart asks
/// for them. The iPhone has copied both to a folder of the app's own by then, so here they're only counted and moved.
final class PhoneAdding: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private struct Asked {
    let most: Int64
    let answer: FlutterResult
  }

  private var asked: Asked?  // until it's answered
  private var sheet: UIDocumentPickerViewController?  // until it's closed: what an older one says later isn't heard

  func pick(_ most: Int64, answer: @escaping FlutterResult) {
    guard begin(most, answer) else { return }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
    picker.allowsMultipleSelection = true
    picker.delegate = self
    picker.presentationController?.delegate = self
    sheet = picker
    if !present(picker) { finish(failed) }
  }

  /// The ones that wait longest. Whatever comes of it, they're not sent another time.
  func takeSent(_ most: Int64, answer: @escaping FlutterResult) {
    guard asked == nil else { return answer(said("busy")) }
    guard let files = SentFiles.shared.next() else { return answer(nil) }
    guard begin(most, answer) else { return }
    place(files)
  }

  private func begin(_ most: Int64, _ answer: @escaping FlutterResult) -> Bool {
    guard asked == nil else {
      answer(said("busy"))
      return false
    }
    asked = Asked(most: most, answer: answer)
    return true
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === sheet else { return }
    sheet = nil
    place(urls.map { Given(at: $0, name: $0.lastPathComponent) })
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === sheet { finish(nil) }
  }

  /// Swiped away: not every iOS calls that cancelled.
  func presentationControllerDidDismiss(_ controller: UIPresentationController) {
    if controller.presentedViewController === sheet { finish(nil) }
  }

  private func place(_ files: [Given]) {
    guard let most = asked?.most else { return }
    aside(adding, { try moved(files, most: most) }) { done in
      switch done {
      case .success(let names): self.finish(names)
      case .failure(let error): self.finish(said((error as? NotAdded)?.rawValue ?? "failed"))
      }
    }
  }

  private func finish(_ came: Any?) {
    sheet = nil
    let answer = asked?.answer
    asked = nil
    answer?(came)
    SentFiles.shared.tell()  // something may have been told that this one was busy
  }
}

/// What other apps sent and nobody asked for yet. The iPhone leaves its copies in Documents, which its backups hold, so
/// they're moved to the temporary folder at once. All of it on the main thread, but for that.
final class SentFiles {
  static let shared = SentFiles()

  private var waiting: [[Given]] = []  // one for what an app sent at once
  private var begun = false

  /// Tells the Dart side that there's something to ask for.
  var heard: () -> Void = {}

  /// As the app starts, with what it was opened with. What an earlier run left goes.
  func begin(with urls: [URL]) {
    let first = !begun
    begun = true
    if first { adding.async { try? FileManager.default.removeItem(at: sending) } }
    if !urls.isEmpty { came(urls) }
    if first { adding.async { try? FileManager.default.removeItem(at: inbox) } }  // the iPhone makes it anew
  }

  func came(_ urls: [URL]) {
    aside(adding, { setAside(urls) }) { files in
      guard case .success(let files) = files else { return }
      self.waiting.append(files)
      self.tell()
    }
  }

  func next() -> [Given]? { waiting.isEmpty ? nil : waiting.removeFirst() }

  func tell() {
    if !waiting.isEmpty { heard() }
  }
}

/// A copy of the app's own, and the name the other app gave it, which may be anything.
struct Given {
  let at: URL
  let name: String
}

/// Why files weren't added, as phone.dart knows it.
private enum NotAdded: String, Error {
  case big, many, none, failed
}

private func said(_ why: String) -> FlutterError { FlutterError(code: why, message: nil, details: nil) }

private let mostFiles = 500
private let adding = DispatchQueue(label: "com.sanguity.app.adding", qos: .userInitiated)
private let sending = FileManager.default.temporaryDirectory.appendingPathComponent("sent", isDirectory: true)
private let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
  .appendingPathComponent("Inbox", isDirectory: true)

/// Moves them where they wait. One that can't be is given as it is, and fails when it's asked for.
private func setAside(_ urls: [URL]) -> [Given] {
  let folder = sending.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.enumerated().map { index, url in
    let to = folder.appendingPathComponent("\(index)")
    if isGiven(url) { try? FileManager.default.moveItem(at: url, to: to) }
    return Given(at: to, name: url.lastPathComponent)
  }
}

/// Whether it's in one of the folders where the iPhone puts its copies for the app, and so none of the app's own files.
private func isGiven(_ url: URL) -> Bool {
  guard url.isFileURL else { return false }
  let folder = url.deletingLastPathComponent().resolvingSymlinksInPath()
  let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).resolvingSymlinksInPath().path + "/"
  return folder.path.hasPrefix(home) && folder.lastPathComponent.hasSuffix("Inbox")
}

/// Moves the files to adding/0, 1, … in the engine's temporary folder, in place of what's there: all of them, or none. They
/// have at most `most` bytes together. Their names. Until then they're in a folder beside it, which lib/adding.dart deletes
/// too if the app ends meanwhile.
private func moved(_ files: [Given], most: Int64) throws -> [String] {
  let disk = FileManager.default
  defer { files.forEach { try? disk.removeItem(at: $0.at) } }
  guard !files.isEmpty else { throw NotAdded.none }
  guard files.count <= mostFiles else { throw NotAdded.many }
  var left = most
  for file in files {
    var about = stat()  // of a link itself, and not of what it leads to. A folder can look like a file to the picker
    guard lstat(file.at.path, &about) == 0, about.st_mode & S_IFMT == S_IFREG else { throw NotAdded.failed }
    guard about.st_size <= left else { throw NotAdded.big }
    left -= about.st_size
  }
  let tmp = try disk.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    .appendingPathComponent("sanguity/tmp", isDirectory: true)
  let part = tmp.appendingPathComponent("adding-" + UUID().uuidString, isDirectory: true)
  let place = tmp.appendingPathComponent("adding", isDirectory: true)
  try disk.createDirectory(at: part, withIntermediateDirectories: true)
  defer { try? disk.removeItem(at: part) }
  for (index, file) in files.enumerated() {
    try disk.moveItem(at: file.at, to: part.appendingPathComponent("\(index)"))
  }
  try? disk.removeItem(at: place)
  guard rename(part.path, place.path) == 0 else { throw NotAdded.failed }
  return files.map { $0.name }
}
