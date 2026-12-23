import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// Over the window while the app isn't in front, so the app switcher's picture shows no records.
  private var cover: UIView?
  private var drawn: NSKeyValueObservation?

  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    drawn = nil // a frame that comes now doesn't take the cover off
    guard cover == nil, let window else { return }
    let plain = UIView(frame: window.bounds)
    plain.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    plain.backgroundColor = .systemBackground
    window.addSubview(plain)
    cover = plain
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    // Back from behind, Flutter's view still has the last picture from before, with the records, until its first new
    // frame: only then is the cover taken off. At once if the app was only inactive, as there's a frame then, and if a
    // sheet has taken the view's place, as no frame would come
    guard let flutter = window?.rootViewController as? FlutterViewController, flutter.viewIfLoaded?.window != nil else {
      return uncover()
    }
    drawn = flutter.observe(\.isDisplayingFlutterUI, options: .initial) { [weak self] flutter, _ in
      if flutter.isDisplayingFlutterUI { self?.uncover() }
    }
  }

  private func uncover() {
    cover?.removeFromSuperview()
    cover = nil
  }
}
