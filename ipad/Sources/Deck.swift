import AVFoundation
import Libmpv
import UIKit

/// The layer films are drawn on. The drawing library sometimes asks for a size of one dot while the screen turns, and the picture would stay that way.
final class FilmLayer: CAMetalLayer {
  override var drawableSize: CGSize { get { super.drawableSize } set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } } }
  override var wantsExtendedDynamicRangeContent: Bool { get { super.wantsExtendedDynamicRangeContent } set { if Thread.isMainThread { super.wantsExtendedDynamicRangeContent = newValue } else { DispatchQueue.main.sync { super.wantsExtendedDynamicRangeContent = newValue } } } }
}

/// Plays films behind the interface. The page speaks to it in a few words, and hears back in a few words.
final class Deck: UIView {
  private let film = FilmLayer(), line = DispatchQueue(label: "aether.deck", qos: .userInitiated); private var mpv: OpaquePointer?; private var tell: (String, Double, Double, String) -> Void
  private var clock: Timer?, first = true, pos = 0.0, paused = false, ending = false, open = false, words = -1, last = ""; var broken = ""
  init(_ tell: @escaping (String, Double, Double, String) -> Void) {
    self.tell = tell; super.init(frame: .zero); backgroundColor = .black; film.frame = bounds; film.contentsScale = UIScreen.main.nativeScale; film.framebufferOnly = true; film.backgroundColor = UIColor.black.cgColor; layer.addSublayer(film); isHidden = true
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() { super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true); film.frame = bounds; film.drawableSize = CGSize(width: bounds.width * film.contentsScale, height: bounds.height * film.contentsScale); CATransaction.commit() }

  private func start() {
    guard mpv == nil, let m = mpv_create() else { return }; mpv = m; var id = Int64(Int(bitPattern: Unmanaged.passUnretained(film).toOpaque())); mpv_set_option(m, "wid", MPV_FORMAT_INT64, &id)
    #if targetEnvironment(simulator)
    let hw = "no"
    #else
    let hw = "videotoolbox,videotoolbox-copy" // the second way is for films the first one hands back
    #endif
    for (k, v) in [("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"), ("hwdec", hw), ("idle", "yes"), ("keep-open", "yes"), ("osc", "no"), ("osd-level", "0"), ("input-default-bindings", "no"), ("ytdl", "no"), ("load-scripts", "no"), ("config", "no"), ("sub-visibility", "no"), ("sid", "no"), ("target-colorspace-hint", UIScreen.main.potentialEDRHeadroom > 1.05 ? "yes" : "no"), ("tone-mapping", "auto"), ("hr-seek", "yes"), ("hdr-compute-peak", "no"), ("scale", "bilinear"), ("cscale", "bilinear"), ("dscale", "bilinear"), ("dither-depth", "no"), ("correct-downscaling", "no"), ("linear-downscaling", "no"), ("sigmoid-upscaling", "no"), ("deband", "no"), ("cache-pause-wait", "3"), ("demuxer-readahead-secs", "60"), ("vd-lavc-threads", "0"), ("stream-lavf-o", "reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_on_http_error=5xx,reconnect_delay_max=6"), ("cache", "yes"), ("demuxer-max-bytes", "256MiB"), ("demuxer-max-back-bytes", "50MiB"), ("network-timeout", "30"), ("audio-channels", "auto-safe"), ("volume-max", "100"), ("video-rotate", "no")] { mpv_set_option_string(m, k, v) }
    #if DEBUG
    mpv_request_log_messages(m, "v")
    #else
    mpv_request_log_messages(m, "warn")
    #endif
    let r = mpv_initialize(m); if r < 0 { broken = String(cString: mpv_error_string(r)); mpv_terminate_destroy(m); mpv = nil; return }
    for (k, f) in [("time-pos", MPV_FORMAT_DOUBLE), ("pause", MPV_FORMAT_FLAG), ("paused-for-cache", MPV_FORMAT_FLAG), ("eof-reached", MPV_FORMAT_FLAG), ("duration", MPV_FORMAT_DOUBLE), ("sub-text", MPV_FORMAT_STRING), ("video-params/gamma", MPV_FORMAT_STRING)] { mpv_observe_property(m, 0, k, f) }
    mpv_set_wakeup_callback(m, { p in let d = Unmanaged<Deck>.fromOpaque(p!).takeUnretainedValue(); d.line.async { d.listen() } }, Unmanaged.passUnretained(self).toOpaque())
  }
  private func say(_ w: String, _ a: Double = 0, _ b: Double = 0, _ t: String = "") { DispatchQueue.main.async { if self.open { self.tell(w, a, b, t) } } }
  private func listen() {
    while let m = mpv, let e = mpv_wait_event(m, 0), e.pointee.event_id != MPV_EVENT_NONE {
      switch e.pointee.event_id {
      case MPV_EVENT_LOG_MESSAGE: let l = e.pointee.data.assumingMemoryBound(to: mpv_event_log_message.self).pointee; let t = String(cString: l.prefix) + " " + String(cString: l.text).trimmingCharacters(in: .newlines); last = t; NSLog("[mpv] %@", t); if l.log_level.rawValue <= MPV_LOG_LEVEL_WARN.rawValue { say("note", 0, 0, t) }
      case MPV_EVENT_FILE_LOADED: first = true; var d = 0.0; mpv_get_property(m, "duration", MPV_FORMAT_DOUBLE, &d); say("ready", d * 1000, 0, inside(m))
      case MPV_EVENT_PLAYBACK_RESTART:
        // The place is asked for afresh: the last one heard of can still be from before the jump
        var now = pos; if mpv_get_property(m, "time-pos", MPV_FORMAT_DOUBLE, &now) >= 0 { pos = now }
        if first { first = false; say("picture"); let way = { (k: String) -> String in guard let p = mpv_get_property_string(m, k) else { return "" }; defer { mpv_free(p) }; return String(cString: p) }; say("note", 0, 0, "playing \(way("video-params/w"))x\(way("video-params/h")) \(way("video-codec-name")) decoded by \(way("hwdec-current"))") } else { say("sought", pos * 1000) }
      case MPV_EVENT_END_FILE: let x = e.pointee.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee; if x.reason == MPV_END_FILE_REASON_ERROR { let why = String(cString: mpv_error_string(x.error)); NSLog("[deck] %@ %@", why, last); say("error", Double(x.error), 0, why) }
      case MPV_EVENT_PROPERTY_CHANGE:
        let p = e.pointee.data.assumingMemoryBound(to: mpv_event_property.self).pointee, n = String(cString: p.name); func flag() -> Bool { p.format == MPV_FORMAT_FLAG && p.data.assumingMemoryBound(to: Int32.self).pointee != 0 }; func text() -> String { p.format == MPV_FORMAT_STRING ? p.data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee.map { String(cString: $0) } ?? "" : "" }
        switch n {
        case "time-pos": if p.format == MPV_FORMAT_DOUBLE { pos = p.data.assumingMemoryBound(to: Double.self).pointee }
        case "duration": if p.format == MPV_FORMAT_DOUBLE, !first { say("length", p.data.assumingMemoryBound(to: Double.self).pointee * 1000) }
        case "pause": paused = flag()
        case "paused-for-cache":
          // Carrying on after a moment only means stopping again a moment later, so each stop in a row loads more first
          if !first { let on = flag(); say(on ? "wait" : "go"); if on, !live { let now = Date(); stalls = stalls.filter { now.timeIntervalSince($0) < 240 } + [now]; mpv_set_property_string(m, "cache-pause-wait", ["3", "7", "14", "22"][min(3, stalls.count - 1)]) } }
        case "eof-reached": if flag() { say("end") }
        case "sub-text": let t = text(); if words >= 0 { say("words", 12000, 0, t) }
        case "video-params/gamma": let g = text(), hdr = g == "pq" || g == "hlg"; DispatchQueue.main.async { self.film.wantsExtendedDynamicRangeContent = hdr }
        default: break }
      default: break }
    }
  }
  /// The sound and the subtitles inside the film, by name.
  private func inside(_ m: OpaquePointer) -> String {
    var n: Int64 = 0; mpv_get_property(m, "track-list/count", MPV_FORMAT_INT64, &n); var a: [String] = [], s: [String] = []; func text(_ k: String) -> String { guard let p = mpv_get_property_string(m, k) else { return "" }; defer { mpv_free(p) }; return String(cString: p) }
    for i in 0..<min(n, 120) { let k = "track-list/\(i)/", kind = text(k + "type"); guard kind == "audio" || kind == "sub" else { continue }; let name = [text(k + "title"), text(k + "lang")].filter { !$0.isEmpty }.joined(separator: " · "), mine = kind == "audio" ? a.count : s.count; if kind == "audio" { a.append(name.isEmpty ? "Track \(mine + 1)" : name) } else { s.append(name.isEmpty ? "Track \(mine + 1)" : name) } }
    var c: [[String: Any]] = [], many: Int64 = 0; mpv_get_property(m, "chapter-list/count", MPV_FORMAT_INT64, &many); for i in 0..<min(many, 300) { var t = 0.0; mpv_get_property(m, "chapter-list/\(i)/time", MPV_FORMAT_DOUBLE, &t); c.append(["title": text("chapter-list/\(i)/title"), "time": t]) }
    return (try? JSONSerialization.data(withJSONObject: ["audio": a, "subs": s, "chapters": c])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
  }
  private var beat = 0, stalls: [Date] = [], live = false
  /// Nothing may draw while the app is out of sight. The picture is put away and comes back with the app, at the same place.
  func away(_ on: Bool) { guard open else { return }; put("vid", on ? "no" : "auto") }
  /// How much of the film has arrived, and how quickly.
  private func measure() { guard let m = mpv else { return }; var till = 0.0, speed = 0.0; let ok = mpv_get_property(m, "demuxer-cache-time", MPV_FORMAT_DOUBLE, &till) >= 0; mpv_get_property(m, "cache-speed", MPV_FORMAT_DOUBLE, &speed); say("held", ok ? till * 1000 : 0, speed) }
  private func put(_ k: String, _ v: String) { line.async { if let m = self.mpv { mpv_set_property_string(m, k, v) } } }
  private func run(_ a: [String]) { line.async { guard let m = self.mpv else { return }; var c: [UnsafePointer<CChar>?] = a.map { UnsafePointer(strdup($0)) } + [nil]; let r = mpv_command(m, &c); for p in c { free(UnsafeMutablePointer(mutating: p)) }; if r < 0 { NSLog("[deck] %@ -> %@", a.first ?? "", String(cString: mpv_error_string(r))) } } }

  func load(_ url: String, _ head: [String: String], _ ms: Double, _ track: Int) {
    start(); guard mpv != nil else { open = true; say("error", -1); return }; try? AVAudioSession.sharedInstance().setActive(true); isHidden = false; open = true; words = -1; pos = ms / 1000
    run(["change-list", "http-header-fields", "clr", ""]); for (k, v) in head { run(["change-list", "http-header-fields", "append", "\(k): \(v)"]) }; put("start", ms > 700 ? String(ms / 1000) : "none"); put("aid", track >= 0 ? String(track + 1) : "auto"); put("sid", "no"); put("pause", "no"); run(["loadfile", url, "replace"])
    clock?.invalidate(); clock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in guard let s = self, s.open else { return }; if !s.first { s.tell("time", s.pos * 1000, s.paused ? 0 : 1, "") }; s.beat += 1; if s.beat % 6 == 0 { s.line.async { s.measure() } } }
  }
  func act(_ w: String, _ v: Double) {
    switch w {
    case "play": put("pause", "no")
    case "pause": put("pause", "yes")
    case "seek": run(["seek", String(v / 1000), "absolute+exact"])
    case "fill": put("panscan", v > 0 ? "1" : "0")
    case "live":
      // A channel arrives only as quickly as it's broadcast, so it needs a little in hand before it starts, and newer parts further back from the edge
      start(); let on = v > 0; live = on; stalls = []; put("cache-pause-initial", on ? "yes" : "no"); put("cache-pause-wait", on ? "4" : "3"); put("network-timeout", on ? "12" : "30"); put("demuxer-lavf-o", on ? "live_start_index=-5,seg_max_retry=4,m3u8_hold_counters=1000" : ""); put("hr-seek", on ? "no" : "yes")
    case "volume": put("volume", String(Int(v * 100)))
    case "words": words = Int(v); put("sid", v >= 0 ? String(Int(v) + 1) : "no")
    case "close": open = false; clock?.invalidate(); clock = nil; run(["stop"]); isHidden = true; DispatchQueue.main.async { self.film.wantsExtendedDynamicRangeContent = false }
    default: break }
  }
  var playing: Bool { open && !paused }
  /// What this iPad can show. Every kind of film plays; these only decide which version is best.
  static func able() -> String {
    let s = UIScreen.main, b = s.nativeBounds, hdr = s.potentialEDRHeadroom > 1.05; return "{\"tall\":\(Int(min(b.width, b.height))),\"hz\":\(s.maximumFramesPerSecond),\"hdr\":\(hdr),\"dv\":\(hdr),\"hevc\":true,\"av1\":\(VTHas.av1),\"all\":true,\"sound\":\"*\"}"
  }
}
