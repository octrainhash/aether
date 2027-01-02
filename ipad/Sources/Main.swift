import AVFoundation
import UIKit
import WebKit

/// One screen: the film underneath, and Aether's interface on top of it.
final class Main: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, UIScrollViewDelegate {
  private var web: WKWebView!, deck: Deck!, port = 0, key = "", note = UILabel(), docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], tries = 0
  override var prefersStatusBarHidden: Bool { deck.map { !$0.isHidden } ?? false }; override var prefersHomeIndicatorAutoHidden: Bool { prefersStatusBarHidden }; override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
  private var air: Air?
  override func viewDidLoad() {
    super.viewDidLoad(); let dark = UIColor(red: 11 / 255, green: 13 / 255, blue: 18 / 255, alpha: 1); view.backgroundColor = dark
    deck = Deck { [weak self] w, a, b, t in self?.js("window.__deck&&window.__deck(\(Self.quote(w)),\(Int(a)),\(Int(b)),\(Self.quote(t)))") }; view.addSubview(deck)
    let c = WKWebViewConfiguration(); c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []; c.userContentController.add(Weak(self), name: "aether")
    c.userContentController.addUserScript(WKUserScript(source: shell(), injectionTime: .atDocumentStart, forMainFrameOnly: true)); web = WKWebView(frame: .zero, configuration: c); web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear; web.scrollView.contentInsetAdjustmentBehavior = .never; web.scrollView.bounces = false; web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false; web.scrollView.isScrollEnabled = false; web.scrollView.delegate = self
    if #available(iOS 16.4, *) { web.isInspectable = true }; view.addSubview(web); note.text = "Starting Aether"; note.textColor = .lightGray; note.numberOfLines = 0; note.textAlignment = .center; view.addSubview(note)
    let back = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped)); back.edges = .left; web.addGestureRecognizer(back)
    NotificationCenter.default.addObserver(self, selector: #selector(woke), name: UIApplication.willEnterForegroundNotification, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(keys), name: UIResponder.keyboardWillChangeFrameNotification, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(keys), name: UIResponder.keyboardWillHideNotification, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(slept), name: UIApplication.didEnterBackgroundNotification, object: nil); begin()
  }
  override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); deck.frame = view.bounds; var b = view.bounds; b.size.height -= keyboard; web.frame = b; note.frame = view.bounds.insetBy(dx: 40, dy: 40) }
  /* ---- the keyboard ----
     The page scrolls inside itself. When a box is typed in, WebKit also slid the whole page up to make room for the keyboard, and the page then tried to make room as well, so half of it went off the screen.
     So the page itself never slides: it's made shorter above the keyboard instead, upright and sideways, and it scrolls the box into view on its own. A keyboard that floats or is split covers nothing, so nothing changes for it. */
  private var keyboard: CGFloat = 0
  @objc private func keys(_ n: Notification) {
    let end = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero, f = view.convert(end, from: nil), docked = n.name != UIResponder.keyboardWillHideNotification && f.width >= view.bounds.width * 0.9 && f.minY < view.bounds.maxY
    let k = docked ? max(0, view.bounds.maxY - f.minY) : 0; guard k != keyboard else { return }; keyboard = k; let t = (n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
    UIView.animate(withDuration: t) { self.view.setNeedsLayout(); self.view.layoutIfNeeded() }; web.scrollView.contentOffset = .zero
  }
  func scrollViewDidScroll(_ s: UIScrollView) { if s.contentOffset != .zero { s.contentOffset = .zero } }
  static func quote(_ s: String) -> String { String(data: try! JSONEncoder().encode([s]), encoding: .utf8)!.dropFirst().dropLast().description.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029") }
  private func js(_ s: String) { web.evaluateJavaScript(s, completionHandler: nil) }

  /* ---- the engine ---- */
  private func begin() {
    let m = FileManager.default, lib = m.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Aether"), tmp = m.temporaryDirectory.appendingPathComponent("aether"), ready = lib.appendingPathComponent("ready.json"); for d in [lib.appendingPathComponent("data"), tmp] { try? m.createDirectory(at: d, withIntermediateDirectories: true) }; try? m.removeItem(at: ready)
    guard let at = Bundle.main.url(forResource: "engine", withExtension: nil) else { note.text = "A part of Aether is missing. Install it again."; return }
    var env = ["AETHER_PHONE": "1", "AETHER_DATA": lib.appendingPathComponent("data").path, "AETHER_LIBS": lib.path, "AETHER_RES": at.appendingPathComponent("res").path, "AETHER_READY": ready.path, "AETHER_VERSION": "1.0.0", "TMPDIR": tmp.path, "HOME": lib.path, "AETHER_SHARED": docs.path, "AETHER_DOWN": docs.appendingPathComponent("Downloads").path, "AETHER_CACHE": m.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Aether").path, "AETHER_LANG": "\(Locale.current.language.languageCode?.identifier ?? "en")-\(Locale.current.region?.identifier ?? "US")", "AETHER_TZ": TimeZone.current.identifier, "NODE_ENV": "production"]; for (k, v) in ProcessInfo.processInfo.environment where k.hasPrefix("AETHER_") { env[k] = v }
    AetherEngineStart(at.appendingPathComponent("main.cjs").path, env) { [weak self] code in self?.note.text = "Aether stopped (\(code)). Close it and open it again."; self?.note.isHidden = false; self?.web.isHidden = true }
    func look(_ n: Int) { if let d = try? Data(contentsOf: ready), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { if let p = o["port"] as? Int, let k = o["key"] as? String { port = p; key = k; go() } else { note.text = (o["error"] as? String) ?? "Aether couldn't start." }; return }; if n > 600 { note.text = "Aether is taking too long to start. Close it and open it again."; return }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { look(n + 1) } }; look(0)
  }
  private func go() { let c = HTTPCookie(properties: [.domain: "127.0.0.1", .path: "/", .name: "aether", .value: key, .expires: Date().addingTimeInterval(4e7)])!; web.configuration.websiteDataStore.httpCookieStore.setCookie(c) { self.web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(self.port)/app/")!)) } }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) { note.isHidden = true; tries = 0; if let u = ProcessInfo.processInfo.environment["AETHER_TRY"] { js(u) } }
  func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { tries += 1; if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.go() } } else { note.text = "Aether didn't answer. Close it and open it again."; note.isHidden = false } }
  /// The system can clear the page away to save memory while another app is in front.
  func webViewWebContentProcessDidTerminate(_ w: WKWebView) { deck.act("close", 0); go() }
  func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { if let u = a.request.url, u.host != "127.0.0.1", ["http", "https"].contains(u.scheme ?? ""), a.targetFrame?.isMainFrame ?? true { UIApplication.shared.open(u); return decisionHandler(.cancel) }; decisionHandler(.allow) }
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { if let u = a.request.url, ["http", "https"].contains(u.scheme ?? "") { UIApplication.shared.open(u) }; return nil }
  @available(iOS 15.0, *) func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(o.host == "127.0.0.1" && type == .microphone ? .grant : .deny) }
  @objc private func swiped(_ g: UIGestureRecognizer) { if g.state == .recognized || g.state == .ended { js("window.aetherBack&&window.aetherBack()") } }
  /* ---- out of sight ----
     An app that isn't on the screen is frozen after a few seconds, and a download would stop with it. One that plays sound isn't, so while something downloads it plays silence. */
  private var busy = false, hush: AVAudioPlayer?, spare = UIBackgroundTaskIdentifier.invalid
  private func quiet(_ on: Bool) {
    let a = AVAudioSession.sharedInstance()
    if on { guard hush == nil else { return }; var w = Data("RIFF".utf8); func put(_ n: UInt32) { withUnsafeBytes(of: n.littleEndian) { w.append(contentsOf: $0) } }; func half(_ n: UInt16) { withUnsafeBytes(of: n.littleEndian) { w.append(contentsOf: $0) } }
      put(36 + 16000); w.append(Data("WAVEfmt ".utf8)); put(16); half(1); half(1); put(8000); put(16000); half(2); half(16); w.append(Data("data".utf8)); put(16000); w.append(Data(count: 16000)); try? a.setCategory(.playback, options: .mixWithOthers); try? a.setActive(true); hush = try? AVAudioPlayer(data: w); hush?.numberOfLoops = -1; hush?.volume = 0; hush?.play()
    } else if hush != nil { hush?.stop(); hush = nil; try? a.setCategory(.playback, mode: .moviePlayback) }
  }
  @objc private func slept() {
    if deck.playing { deck.act("pause", 0) }; deck.away(true); if busy { quiet(true) }; if spare == .invalid { spare = UIApplication.shared.beginBackgroundTask { [weak self] in self?.rest() } }
  }
  private func rest() { if spare != .invalid { UIApplication.shared.endBackgroundTask(spare); spare = .invalid } }
  @objc private func woke() { deck.away(false); rest(); quiet(false); js("window.dispatchEvent(new Event('online'))") }
  func opened(_ u: URL) { js("window.bridge&&window.bridge.call('openPath',[\(Self.quote(u.isFileURL ? u.path : u.absoluteString))])") }

  /* ---- what the page can ask for ---- */
  private func shell() -> String {
    """
    (()=>{const say=(w,...a)=>webkit.messageHandlers.aether.postMessage([w,...a]),s={vol:1,light:\(UIScreen.main.brightness)};window.__ios=s;window.AetherShell={deck:true,ownWords:true,tv:()=>false,able:()=>\(Self.quote(Deck.able())),hz:()=>\(UIScreen.main.maximumFramesPerSecond),rate(){},deckOpen(u,h,m,t){say('load',u,h,m,t)},deckDo(w,v){say('do',w,v)},airLoad(u,at){say('air','load',u,at)},airDo(w,v){say('air',w,v||0)},awake(v){say('awake',!!v)},open(u){say('open',String(u))},copy(t){say('copy',String(t))},busy(v){say('busy',!!v)},volume(v){if(v>=0){s.vol=v;say('do','volume',v)}return s.vol},light(v){if(v>=0){s.light=v;say('light',v)}return s.light}}})()
    """
  }
  func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
    guard m.frameInfo.request.url?.host == "127.0.0.1", let a = m.body as? [Any], let w = a.first as? String else { return }; func num(_ i: Int) -> Double { a.count > i ? (a[i] as? NSNumber)?.doubleValue ?? 0 : 0 }; func text(_ i: Int) -> String { a.count > i ? a[i] as? String ?? "" : "" }
    switch w {
    case "load": let h = (try? JSONSerialization.jsonObject(with: Data(text(2).utf8)) as? [String: Any]) ?? [:]; deck.load(text(1), h.mapValues { "\($0)" }, num(3), Int(num(4))); bars()
    case "do": deck.act(text(1), num(2)); bars()
    case "air": if air == nil { air = Air(view) { [weak self] w, a, b, t in self?.js("window.__air&&window.__air(\(Self.quote(w)),\(Int(a)),\(Int(b)),\(Self.quote(t)))") } }; if text(1) == "load" { air?.load(text(2), num(3)) } else { air?.act(text(1), num(2)) }
    case "busy": busy = num(1) != 0; if !busy { quiet(false) }
    case "awake": UIApplication.shared.isIdleTimerDisabled = num(1) != 0
    case "open": if let u = URL(string: text(1)), ["http", "https", "mailto"].contains(u.scheme ?? "") { UIApplication.shared.open(u) }
    case "copy": UIPasteboard.general.string = text(1)
    case "light": UIScreen.main.brightness = num(1)
    default: break }
  }
  private func bars() { setNeedsStatusBarAppearanceUpdate(); setNeedsUpdateOfHomeIndicatorAutoHidden() }
}
/// The page holds on to whoever listens to it, which would keep this screen in memory for ever.
final class Weak: NSObject, WKScriptMessageHandler { weak var to: WKScriptMessageHandler?; init(_ t: WKScriptMessageHandler) { to = t }; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) } }
