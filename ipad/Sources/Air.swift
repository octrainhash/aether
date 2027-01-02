import AVFoundation
import AVKit
import UIKit

/// Shows a film on a TV over AirPlay. That only works with Apple's own player, so this one stands beside the usual one and is used for nothing else.
final class Air: NSObject {
  private let player = AVPlayer(), picker = AVRoutePickerView(frame: CGRect(x: -60, y: -60, width: 44, height: 44)); private var tell: (String, Double, Double, String) -> Void
  private var watch: [NSKeyValueObservation] = [], clock: Any?, start = 0.0, ready = false
  init(_ host: UIView, _ tell: @escaping (String, Double, Double, String) -> Void) {
    self.tell = tell; super.init(); player.allowsExternalPlayback = true; player.usesExternalPlaybackWhileExternalScreenIsActive = true; picker.prioritizesVideoDevices = true; host.addSubview(picker)
    clock = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in guard let s = self, s.ready else { return }; s.tell("time", t.seconds.isFinite ? t.seconds * 1000 : 0, s.player.timeControlStatus == .paused ? 1 : 0, s.player.isExternalPlaybackActive ? "tv" : "") }
    watch.append(player.observe(\.isExternalPlaybackActive) { [weak self] p, _ in DispatchQueue.main.async { self?.tell("route", p.isExternalPlaybackActive ? 1 : 0, 0, "") } })
    NotificationCenter.default.addObserver(self, selector: #selector(ended), name: .AVPlayerItemDidPlayToEndTime, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(failed), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
  }
  @objc private func ended(_ n: Notification) { if n.object as? AVPlayerItem === player.currentItem { tell("end", 0, 0, "") } }
  @objc private func failed(_ n: Notification) { if n.object as? AVPlayerItem === player.currentItem { tell("error", 0, 0, (n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "") } }
  /// Opens Apple's own list of TVs.
  func pick() { func button(_ v: UIView) -> UIButton? { (v as? UIButton) ?? v.subviews.lazy.compactMap(button).first }; button(picker)?.sendActions(for: .touchUpInside) }
  func load(_ url: String, _ at: Double) {
    guard let u = URL(string: url) else { return tell("error", 0, 0, "address") }; ready = false; start = at; try? AVAudioSession.sharedInstance().setActive(true); let item = AVPlayerItem(url: u); while watch.count > 1 { watch.removeLast() }
    watch.append(item.observe(\.status) { [weak self] i, _ in DispatchQueue.main.async { guard let s = self, s.player.currentItem === i else { return }
      if i.status == .failed { s.tell("error", 0, 0, i.error?.localizedDescription ?? "") }
      if i.status == .readyToPlay, !s.ready { s.ready = true; s.words(i); if s.start > 0.5 { i.seek(to: CMTime(seconds: s.start, preferredTimescale: 600), completionHandler: nil) }; s.player.play(); s.tell("ready", i.duration.seconds.isFinite ? i.duration.seconds * 1000 : 0, 0, "") } } })
    player.replaceCurrentItem(with: item)
  }
  /// The words that were sent along are switched on, whatever the iPad's own caption setting says.
  private func words(_ i: AVPlayerItem) { i.asset.loadMediaSelectionGroup(for: .legible) { g, _ in DispatchQueue.main.async { if let g = g, let o = g.options.first { i.select(o, in: g) } } } }
  func act(_ w: String, _ v: Double) {
    switch w {
    case "pick": pick()
    case "play": player.play()
    case "pause": player.pause()
    case "seek": player.seek(to: CMTime(seconds: v, preferredTimescale: 600))
    case "close": ready = false; player.pause(); player.replaceCurrentItem(with: nil)
    default: break }
  }
}
