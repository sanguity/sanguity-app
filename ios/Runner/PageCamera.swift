import AVFoundation
import Flutter
import UIKit
import VisionKit

/// The iPhone's own page for scanning paper, one at a time: it finds the edges of a sheet itself. Its pages go to a folder of the
/// app's own as plain JPEGs, and nowhere else.
final class PageCamera: NSObject, VNDocumentCameraViewControllerDelegate {
  private struct Asked {
    let folder: URL
    let side: CGFloat
    let quality: CGFloat
    let answer: FlutterResult
  }

  private var asked: Asked?  // until it's answered, so writing the pages is part of it
  private var page: VNDocumentCameraViewController?  // until it's closed
  private var isHidden = false  // the app is locked, or not in front
  private var waits = false  // the page is to be shown once it isn't

  override init() {
    super.init()
    // It lies over the app's lock. Hidden before the iPhone takes its picture for the app switcher; only Dart shows it again,
    // once the app is unlocked
    NotificationCenter.default.addObserver(
      self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
  }

  func scan(to folder: String, side: Int, quality: Int, answer: @escaping FlutterResult) {
    guard asked == nil else { return answer(failed) }
    asked = Asked(
      folder: URL(fileURLWithPath: folder, isDirectory: true), side: CGFloat(side), quality: CGFloat(quality) / 100, answer: answer)
    guard VNDocumentCameraViewController.isSupported else { return finish(failed) }  // a simulated phone has no camera
    // Asked before the page is there: without leave it would only say so in its own words, with no way on
    AVCaptureDevice.requestAccess(for: .video) { may in
      DispatchQueue.main.async { may ? self.show() : self.finish(cameraOff) }
    }
  }

  private func show() {
    // They may have left while the iPhone asked for the camera: over the lock it would let anyone scan
    waits = isHidden
    guard !waits else { return }
    let page = VNDocumentCameraViewController()
    page.delegate = self
    page.modalPresentationStyle = .overFullScreen  // what's under it stays, and is there while this is hidden
    self.page = page
    if !present(page) { finish(failed) }
  }

  @objc private func left() { hide(true) }

  /// The app's lock is under it.
  func hide(_ hidden: Bool) {
    isHidden = hidden
    page?.presentationController?.containerView?.isHidden = hidden
    if waits, !hidden { show() }
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
    guard let asked, controller === page else { return }
    close()
    aside(pages, { try write(scan, to: asked.folder, side: asked.side, quality: asked.quality) }) { done in
      switch done {
      case .success(let many): self.finish(many)
      case .failure(let error): self.finish(isFull(error) ? noRoom : failed)
      }
    }
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    guard controller === page else { return }
    close()
    finish(nil)
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
    guard controller === page else { return }
    close()
    // Leave can be taken away in the settings while it's open
    finish(AVCaptureDevice.authorizationStatus(for: .video) == .authorized ? failed : cameraOff)
  }

  private func close() {
    page?.dismiss(animated: true)
    page = nil
  }

  private func finish(_ came: Any?) {
    page = nil
    waits = false
    let answer = asked?.answer
    asked = nil
    answer?(came)
  }
}

private let cameraOff = FlutterError(code: "camera", message: nil, details: nil)
private let noRoom = FlutterError(code: "room", message: nil, details: nil)
private let pages = DispatchQueue(label: "com.sanguity.app.pages", qos: .userInitiated)

private func isFull(_ error: Error) -> Bool {
  let error = error as NSError
  return error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError
}

/// The pages as 0, 1, … in a new folder, all or none; how many they are. One at a time, as each takes much memory.
private func write(_ scan: VNDocumentCameraScan, to folder: URL, side: CGFloat, quality: CGFloat) throws -> Int {
  let disk = FileManager.default
  try disk.createDirectory(at: folder, withIntermediateDirectories: true)
  do {
    for index in 0..<scan.pageCount {
      try autoreleasepool {
        guard let jpeg = smaller(scan.imageOfPage(at: index), side).jpegData(compressionQuality: quality) else {
          throw PhoneError()
        }
        try jpeg.write(to: folder.appendingPathComponent("\(index)"))
      }
    }
  } catch {
    try? disk.removeItem(at: folder)
    throw error
  }
  return scan.pageCount
}

/// Drawn anew upright, its longest side `side` pixels at most.
private func smaller(_ page: UIImage, _ side: CGFloat) -> UIImage {
  let size = CGSize(width: page.size.width * page.scale, height: page.size.height * page.scale)
  let by = min(1, side / max(size.width, size.height))
  let format = UIGraphicsImageRendererFormat()
  format.scale = 1
  format.opaque = true
  let new = CGSize(width: (size.width * by).rounded(), height: (size.height * by).rounded())
  return UIGraphicsImageRenderer(size: new, format: format).image { _ in page.draw(in: CGRect(origin: .zero, size: new)) }
}
