import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// Over the window while the app isn't in front, so the app switcher's picture shows no records.
  private var cover: UIView?

  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    guard cover == nil, let window else { return }
    let plain = UIView(frame: window.bounds)
    plain.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    plain.backgroundColor = .systemBackground
    window.addSubview(plain)
    cover = plain
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    cover?.removeFromSuperview()
    cover = nil
  }
}
