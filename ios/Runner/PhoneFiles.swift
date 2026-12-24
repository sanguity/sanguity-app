import Flutter
import UIKit
import UniformTypeIdentifiers

/// The iPhone's save sheet and its file picker, one at a time. If the iPhone ends the app while one is in front, the
/// sheet goes with it.
final class PhoneFiles: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private struct Asked {
    let file: URL
    let saves: Bool
    let answer: FlutterResult
  }

  private var asked: Asked?  // until it's answered, so the copying is part of it
  private var given: URL?  // the save sheet's copy, until it's answered
  private var sheet: UIDocumentPickerViewController?  // until it's closed: what an older one says later isn't heard

  override init() {
    super.init()
    files.async { try? FileManager.default.removeItem(at: saving) }  // the last run's
  }

  func save(_ path: String, as name: String, answer: @escaping FlutterResult) {
    let file = URL(fileURLWithPath: path)
    guard begin(Asked(file: file, saves: true, answer: answer)) else { return }
    aside(files, { try named(file, name) }) { copy in
      guard let copy = try? copy.get() else { return self.finish(nil) }
      self.given = copy
      self.show(UIDocumentPickerViewController(forExporting: [copy], asCopy: true))
    }
  }

  func pick(_ to: String, answer: @escaping FlutterResult) {
    guard begin(Asked(file: URL(fileURLWithPath: to), saves: false, answer: answer)) else { return }
    show(UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true))
  }

  private func begin(_ new: Asked) -> Bool {
    guard asked == nil else {
      new.answer(failed)
      return false
    }
    asked = new
    return true
  }

  private func show(_ picker: UIDocumentPickerViewController) {
    picker.delegate = self
    picker.presentationController?.delegate = self
    sheet = picker
    if !present(picker) { finish(nil) }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === sheet, let asked else { return }
    sheet = nil
    guard let url = urls.first else { return finish(nil) }
    let file = asked.file, saves = asked.saves
    aside(files, { try saves ? check(url, against: file) : take(url, to: file) }) { done in
      if case .success = done { self.finish(true) } else { self.finish(nil) }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === sheet { finish(false) }
  }

  /// Swiped away: not every iOS calls that cancelled.
  func presentationControllerDidDismiss(_ controller: UIPresentationController) {
    if controller.presentedViewController === sheet { finish(false) }
  }

  /// nil: it failed.
  private func finish(_ done: Bool?) {
    sheet = nil
    if let given {
      self.given = nil
      // Apple doesn't say that the sheet is done copying when it answers. The folder is this save's own
      let folder = given.deletingLastPathComponent(), seconds: Double = done == false ? 0 : 120
      files.asyncAfter(deadline: .now() + seconds) {
        try? FileManager.default.removeItem(at: folder)
      }
    }
    guard let asked else { return }
    self.asked = nil
    if let done { asked.answer(done) } else { asked.answer(failed) }
  }
}

/// Shows the sheet over whatever is in front. False if it won't be shown, so that nothing would ever answer.
func present(_ sheet: UIViewController) -> Bool {
  let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
  var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
  while let above = top?.presentedViewController, !above.isBeingDismissed { top = above }
  top?.present(sheet, animated: true)
  return sheet.presentingViewController != nil
}

/// All a failure ever says: an error's own words may hold a path.
let failed = FlutterError(code: "failed", message: nil, details: nil)

/// Runs the work on the queue, then hands what came of it to `then` on the main thread. An error is logged by its kind, its
/// number and the line that asked, as lib/log.dart does it.
func aside<T>(
  _ queue: DispatchQueue, _ work: @escaping @Sendable () throws -> T, file: String = #fileID, line: Int = #line,
  then: @escaping (Result<T, Error>) -> Void
) {
  queue.async {
    let done = Result { try work() }
    if case .failure(let error) = done {
      let kind = error as NSError
      let at = (error as? PhoneError).map { "\($0.file):\($0.line) < " } ?? ""
      NSLog("%@", "sanguity: the iPhone's side: \(kind.domain) \(kind.code), at \(at)\(file):\(line)")
    }
    DispatchQueue.main.async { then(done) }
  }
}

/// Makes the records' folder if there's none, and has the iPhone leave it out of its backups.
func keepOutOfBackups() throws {
  let support = try FileManager.default.url(
    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
  var folder = support.appendingPathComponent("sanguity", isDirectory: true)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  var kept = URLResourceValues()
  kept.isExcludedFromBackup = true
  try folder.setResourceValues(kept)
}

private let files = DispatchQueue(label: "com.sanguity.app.files", qos: .userInitiated)
private let saving = FileManager.default.temporaryDirectory.appendingPathComponent("saving", isDirectory: true)

/// The file under another name, for the save sheet: a second link to it where that works, to need no room. It holds the
/// records and their key, so it goes at once if the sheet is cancelled, and else two minutes after its answer; at the
/// latest with the next save, or the app's next start. Each is in a folder of its own, so that an old one's end never
/// takes a new one.
private func named(_ file: URL, _ name: String) throws -> URL {
  try? FileManager.default.removeItem(at: saving)
  let folder = saving.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let copy = folder.appendingPathComponent(name)
  do {
    try FileManager.default.linkItem(at: file, to: copy)
  } catch {
    try FileManager.default.copyItem(at: file, to: copy)
  }
  return copy
}

/// Throws if the saved file isn't as long as ours. Where the place doesn't tell, the sheet's word counts.
private func check(_ saved: URL, against file: URL) throws {
  let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
  let ours = saved.startAccessingSecurityScopedResource()
  defer { if ours { saved.stopAccessingSecurityScopedResource() } }
  if let there = try? saved.resourceValues(forKeys: [.fileSizeKey]).fileSize, there != size { throw PhoneError() }
}

/// Moves the picker's copy, which is in the app's own temporary folder, in place of what's at `to`.
private func take(_ picked: URL, to: URL) throws {
  defer { try? FileManager.default.removeItem(at: picked) }
  // A folder can look like a file here
  guard try picked.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw PhoneError() }
  guard rename(picked.path, to.path) == 0 else { throw PhoneError() }
}
