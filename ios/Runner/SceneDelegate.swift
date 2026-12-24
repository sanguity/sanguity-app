import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// Over the window while the app isn't in front, so the app switcher's picture shows no records.
  private var cover: UIView?
  private var drawn: NSKeyValueObservation?

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    SentFiles.shared.begin(with: connectionOptions.urlContexts.map { $0.url })
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  /// A file from another app. Flutter isn't told: it would take the address, with the file's name, for a page of the app.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    SentFiles.shared.came(URLContexts.map { $0.url })
  }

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
