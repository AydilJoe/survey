import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Share / Open in: a PDF or photo opened with Duitful arrives as a file URL,
  // at launch or while running (DuitfulSharedIn in AppDelegate.swift). Other
  // URLs (split links) carry on to the plugins as before.
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    DuitfulSharedIn.shared.keep(connectionOptions.urlContexts.map { $0.url })
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let files = URLContexts.filter { $0.url.isFileURL }
    if !files.isEmpty { DuitfulSharedIn.shared.keep(files.map { $0.url }) }
    let rest = URLContexts.subtracting(files)
    if !rest.isEmpty { super.scene(scene, openURLContexts: rest) }
  }
}
