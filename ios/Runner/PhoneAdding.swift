import Flutter
import UIKit
import ImageIO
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
    guard let lot = SentFiles.shared.next() else { return answer(nil) }
    guard begin(most, answer) else { return }
    place(lot)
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
    guard controller === sheet else {
      return adding.async { urls.forEach { try? FileManager.default.removeItem(at: $0) } }  // nobody waits for them
    }
    sheet = nil
    place(Lot(files: urls, names: urls.map { $0.lastPathComponent }, folder: nil))
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === sheet { finish(nil) }
  }

  /// Swiped away: not every iOS calls that cancelled.
  func presentationControllerDidDismiss(_ controller: UIPresentationController) {
    if controller.presentedViewController === sheet { finish(nil) }
  }

  private func place(_ lot: Lot) {
    guard let most = asked?.most else { return }
    aside(adding, { try moved(lot, most: most) }) { done in
      switch done {
      case .success(let told): self.finish(told)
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
/// they're moved at once to where the records are, which they don't. There they wait with their names beside them, also when
/// the app is ended meanwhile. All of it on the main thread, but for the files.
final class SentFiles {
  static let shared = SentFiles()

  private var waiting: [Lot] = []  // the oldest first
  private var begun = false

  /// Tells the Dart side that there's something to ask for.
  var heard: () -> Void = {}

  /// As the app starts, with what it was opened with.
  func begin(with urls: [URL]) {
    let first = !begun
    begun = true
    if first {
      aside(adding, { left() }) { lots in
        guard case .success(let lots) = lots else { return }
        self.waiting = lots + self.waiting
        self.tell()
      }
    }
    if !urls.isEmpty { came(urls) }
    if first { adding.async { clearInboxes() } }  // after what it was opened with is out of there
  }

  func came(_ urls: [URL]) {
    aside(adding, { try setAside(urls) }) { lot in
      guard case .success(let lot) = lot else { return }
      self.waiting.append(lot)
      self.tell()
    }
  }

  func next() -> Lot? { waiting.isEmpty ? nil : waiting.removeFirst() }

  func tell() {
    if !waiting.isEmpty { heard() }
  }
}

/// Files that belong together: copies of the app's own, and the names other apps gave them, which may be anything.
struct Lot {
  let files: [URL]
  let names: [String]
  /// Where they wait, with their names; nil for what was picked.
  let folder: URL?
}

/// Why files weren't added, as phone.dart knows it.
private enum NotAdded: String, Error {
  case big, many, none, failed
}

private func said(_ why: String) -> FlutterError { FlutterError(code: why, message: nil, details: nil) }

private let mostFiles = 500
private let adding = DispatchQueue(label: "com.sanguity.app.adding", qos: .userInitiated)

/// The engine's temporary folder.
private func engineTmp() throws -> URL {
  try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    .appendingPathComponent("sanguity/tmp", isDirectory: true)
}

private func sending() throws -> URL { try engineTmp().appendingPathComponent("sent", isDirectory: true) }

/// In a lot's folder, once all its files are there.
private let namesFile = "names.json"

/// Moves them where they wait. One that can't be is missing there, and the lot fails when it's asked for.
private func setAside(_ urls: [URL]) throws -> Lot {
  let sorted = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
  // Named by the time, so that they're in their order at the next start
  let time = String(format: "%015.0f", Date().timeIntervalSince1970 * 1000)
  let folder = try sending().appendingPathComponent(time + "-" + UUID().uuidString, isDirectory: true)
  try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let files = sorted.indices.map { folder.appendingPathComponent("\($0)") }
  for (url, to) in zip(sorted, files) where isGiven(url) { try? FileManager.default.moveItem(at: url, to: to) }
  let lot = Lot(files: files, names: sorted.map { $0.lastPathComponent }, folder: folder)
  // Without it, as on a full phone, they're only there until the app ends
  try? JSONEncoder().encode(lot.names).write(to: folder.appendingPathComponent(namesFile), options: .atomic)
  return lot
}

/// What earlier runs of the app left waiting. A folder without names was never whole, or was asked for already.
private func left() -> [Lot] {
  guard let folder = try? sending(),
    let lots = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
  else { return [] }
  return lots.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { lot in
    guard let told = try? Data(contentsOf: lot.appendingPathComponent(namesFile)),
      let names = try? JSONDecoder().decode([String].self, from: told)
    else {
      try? FileManager.default.removeItem(at: lot)
      return nil
    }
    return Lot(files: names.indices.map { lot.appendingPathComponent("\($0)") }, names: names, folder: lot)
  }
}

/// The folders where the iPhone puts its copies for the app: from other apps, and from the picker.
private func clearInboxes() {
  let disk = FileManager.default
  let documents = disk.urls(for: .documentDirectory, in: .userDomainMask)[0]
  for place in [documents, disk.temporaryDirectory] {
    for it in (try? disk.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? []
    where it.lastPathComponent.hasSuffix("Inbox") {
      try? disk.removeItem(at: it)  // the iPhone makes it anew
    }
  }
}

/// Whether it's in one of those, and so none of the app's own files.
private func isGiven(_ url: URL) -> Bool {
  guard url.isFileURL else { return false }
  let folder = url.deletingLastPathComponent().resolvingSymlinksInPath()
  let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).resolvingSymlinksInPath().path + "/"
  return folder.path.hasPrefix(home) && folder.lastPathComponent.hasSuffix("Inbox")
}

/// Moves the files to 0, 1, … in a new folder in the engine's temporary one: all of them, or none. They have at most `most`
/// bytes together. What phone.dart is told of them. Until all are there the folder has another name, and lib/adding.dart
/// deletes it if the app ends meanwhile.
private func moved(_ lot: Lot, most: Int64) throws -> [String: Any] {
  let disk = FileManager.default
  if let folder = lot.folder {
    // First, so that they're never offered twice
    try? disk.removeItem(at: folder.appendingPathComponent(namesFile))
  }
  defer {
    lot.files.forEach { try? disk.removeItem(at: $0) }
    if let folder = lot.folder { try? disk.removeItem(at: folder) }
  }
  guard !lot.files.isEmpty else { throw NotAdded.none }
  guard lot.files.count <= mostFiles else { throw NotAdded.many }
  func size(_ file: URL) throws -> Int64 {
    var about = stat()  // of a link itself, and not of what it leads to. A folder can look like a file to the picker
    guard lstat(file.path, &about) == 0, about.st_mode & S_IFMT == S_IFREG else { throw NotAdded.failed }
    return about.st_size
  }
  var left = most, names = lot.names
  for (index, file) in lot.files.enumerated() {
    var its = try size(file)
    if its <= left, let name = try madeJpeg(file, names[index]) {
      names[index] = name
      its = try size(file)
    }
    guard its <= left else { throw NotAdded.big }
    left -= its
  }
  let name = "adding-" + UUID().uuidString
  let tmp = try engineTmp(), part = tmp.appendingPathComponent(name + ".part", isDirectory: true)
  try disk.createDirectory(at: part, withIntermediateDirectories: true)
  defer { try? disk.removeItem(at: part) }
  for (index, file) in lot.files.enumerated() {
    try disk.moveItem(at: file, to: part.appendingPathComponent("\(index)"))
  }
  guard rename(part.path, tmp.appendingPathComponent(name).path) == 0 else { throw NotAdded.failed }
  return ["folder": name, "names": names, "picked": lot.folder == nil]
}

private let longestSide = 4096  // of a photo made a JPEG: a page is well read with less

/// Makes a photo in Apple's own format, which the engine doesn't read, a JPEG in the same place, upright and with nothing of what
/// a camera writes beside it, as where it was taken. Its new name; nil for any other file, also one that only has a photo's name, or
/// one that can't be made one: it goes on as it came, and the engine says then that it can't read it.
private func madeJpeg(_ file: URL, _ name: String) throws -> String? {
  let old = name as NSString
  guard ["heic", "heif"].contains(old.pathExtension.lowercased()) else { return nil }
  return try autoreleasepool {
    let how: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    guard let source = applesPhoto(in: file),
      let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary)
    else { return nil }
    let made = file.appendingPathExtension("jpg")
    defer { try? FileManager.default.removeItem(at: made) }
    guard let to = CGImageDestinationCreateWithURL(made as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
      throw NotAdded.failed
    }
    CGImageDestinationAddImage(to, photo, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(to), rename(made.path, file.path) == 0 else { throw NotAdded.failed }
    return (old.deletingPathExtension as NSString).appendingPathExtension("jpg")
  }
}
