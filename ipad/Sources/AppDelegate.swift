import AVFoundation
import UIKit

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); let w = UIWindow(frame: UIScreen.main.bounds); w.backgroundColor = .black; w.rootViewController = Main(); w.makeKeyAndVisible(); window = w; return true
  }
  func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool { (window?.rootViewController as? Main)?.opened(url); return true }
}
