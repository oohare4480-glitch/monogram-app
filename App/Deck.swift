import UIKit
import WebKit

/// YouTube・インスタ・X を横に並べる。画面の上の段(ロゴのところ)を横に払うと、札をめくるように切り替わる
final class Deck: UIViewController, UIGestureRecognizerDelegate {
    private let home = Browser(), strip = Strip(), tick = UISelectionFeedbackGenerator()
    private var sites: [Int: Site] = [:], at = 1, tight = false, start: CGFloat = 1, pos: CGFloat = 1, moving = false
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; add(home)
        strip.layer.zPosition = 3000; strip.isHidden = true; view.addSubview(strip); home.strip.onPick = { [weak self] in self?.go($0) }; pan.delegate = self; pan.maximumNumberOfTouches = 1; view.addGestureRecognizer(pan)
        home.onReady = { [weak self] in
            if !UserDefaults.standard.bool(forKey: "stripHint") { UserDefaults.standard.set(true, forKey: "stripHint"); self?.home.strip.nudge() }   // 前回使った画面は、裏で先に開いておく
            Task { try? await Task.sleep(for: .seconds(9)); guard let self, !self.moving, !self.tight, UIApplication.shared.applicationState == .active, let k = UserDefaults.standard.object(forKey: "deckLast") as? Int else { return }; self.prepare(k); if self.at != k { self.sites[k]?.pause(true) } }
        }
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-site"), let n = Int(a[i + 1]) { Task { while !home.canHost { try? await Task.sleep(for: .milliseconds(100)) }; prepare(n); settle(n)
            if a.contains("-reeltest"), let t = sites[n] { await t.reelTest(); return }   // ショートを自動で送り、次が始まるまでの時間を測る
            guard let k = a.firstIndex(of: "-sitejs"), let w = sites[n]?.debugWeb, let u = URL(string: a[k + 1]) else { return }   // -sitejs URL 秒 JSファイル : その画面で測る
            w.load(URLRequest(url: u)); try? await Task.sleep(for: .seconds(Double(a[k + 2])!))
            let f = a[k + 3].hasPrefix("/") ? a[k + 3] : URL.documentsDirectory.appending(path: a[k + 3]).path   // 実機では書類フォルダに置いたものを使う
            var r = "失敗"; do { r = try await w.callAsyncJavaScript(String(contentsOfFile: f, encoding: .utf8), contentWorld: .page) as? String ?? "失敗" } catch { r = "失敗 \(error)" }; r = "ロックダウン=\(home.conf.defaultWebpagePreferences.isLockdownModeEnabled) 発熱=\(ProcessInfo.processInfo.thermalState.rawValue) 省電力=\(ProcessInfo.processInfo.isLowPowerModeEnabled)\n" + r; try? r.write(to: URL.documentsDirectory.appending(path: "site.txt"), atomically: true, encoding: .utf8) } }   // -site 0(YouTube)か2(X)
        #endif
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); strip.frame = CGRect(x: 0, y: view.safeAreaInsets.top, width: view.bounds.width, height: Strip.height) }
    override var childForStatusBarStyle: UIViewController? { page(at) }
    private func page(_ i: Int) -> UIViewController? { i == 1 ? home : sites[i] }
    private func add(_ c: UIViewController) {
        addChild(c); c.view.frame = view.bounds; c.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; c.view.clipsToBounds = true; c.view.layer.cornerCurve = .continuous
        if strip.superview == nil { view.addSubview(c.view) } else { view.insertSubview(c.view, belowSubview: strip) }; c.didMove(toParent: self)
    }
    private func prepare(_ i: Int) {
        guard i != 1, (0...2).contains(i), sites[i] == nil, home.canHost else { return }
        let s = Site(i == 0 ? .youtube : .x, home); sites[i] = s; add(s); s.view.isHidden = true; s.strip.onPick = { [weak self] in self?.go($0) }; s.strip.alpha = strip.isHidden ? 1 : 0
    }
    /// 動かしているあいだは、画面ごとのロゴを隠し、手前の1本だけを流す(同じ位置なので、入れ替わりは見えない)
    private func float(_ on: Bool) {
        guard strip.isHidden == on else { return }
        if on { strip.place(CGFloat(at)); strip.alpha = shows ? 1 : 0; strip.isHidden = false; if strip.alpha == 0 { UIView.animate(withDuration: 0.15) { self.strip.alpha = 1 } } } else { strip.isHidden = true }
        home.strip.alpha = on ? 0 : 1; for s in sites.values { s.strip.alpha = on ? 0 : 1 }
    }
    private var shows: Bool { let s = at == 1 ? home.strip : sites[at]?.strip; return s?.isHidden == false }
    /// 薄く見えている隣の印を押したとき
    private func go(_ i: Int) { guard !moving, at != 1 || home.canSwitch else { return }; prepare(i); guard page(i) != nil else { return }; moving = true; float(true); page(i)?.view.isHidden = false; place(pos); settle(i, v: 1) }
    /// p は今どこを見ているか(0=YouTube 1=インスタ 2=X)。途中の値なら、2枚が奥行きを付けて並ぶ
    private func place(_ p: CGFloat) {
        pos = p; strip.place(p)
        for i in 0...2 {
            guard let v = page(i)?.view else { continue }
            let d = CGFloat(i) - p, f = min(1, abs(d)), still = UIAccessibility.isReduceMotionEnabled
            guard f > 0.0001 else { v.layer.transform = CATransform3DIdentity; v.layer.cornerRadius = 0; v.alpha = 1; continue }
            var t = CATransform3DIdentity; t.m34 = -1 / 1100; t = CATransform3DTranslate(t, d * (view.bounds.width + 14) * (still ? 1 : 0.9), 0, 0)
            if !still { t = CATransform3DRotate(t, -d * 0.42, 0, 1, 0); let k = 1 - 0.13 * sin(f * .pi / 2); t = CATransform3DScale(t, k, k, 1) }
            v.layer.transform = t; v.layer.cornerRadius = min(1, f * 6) * 44; v.alpha = 1 - 0.35 * f
        }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let w = view.bounds.width, x = g.translation(in: view).x
        switch g.state {
        case .began:
            moving = true; start = CGFloat(at); tick.prepare(); prepare(at + (g.velocity(in: view).x < 0 ? 1 : -1))
            float(true)
        case .changed:
            var p = start - x / w * 1.15; if p < 0 { p *= 0.25 } else if p > 2 { p = 2 + (p - 2) * 0.25 }
            p = min(start + 1, max(start - 1, p)); prepare(p > start ? at + 1 : at - 1)
            let to = p > start ? at + 1 : at - 1; for i in 0...2 { page(i)?.view.isHidden = i != at && i != to }
            if (0...2).contains(to), page(to) == nil { p = start + (p - start) * 0.2 }   // まだ用意できないとき
            if Int(p.rounded()) != Int(pos.rounded()) { tick.selectionChanged() }
            place(p)
        case .ended, .cancelled, .failed:
            let v = -g.velocity(in: view).x / w, aim = g.state == .ended ? pos + v * 0.22 : start
            let to = min(2, max(0, min(at + 1, max(at - 1, Int(aim.rounded()))))); settle(page(to) == nil ? at : to, v: abs(v))
        default: break
        }
    }
    private func settle(_ i: Int, v: CGFloat = 0) {
        let from = pos; page(i)?.view.isHidden = false; let new = i != at; at = i; if new, abs(from - CGFloat(i)) >= 0.5 { tick.selectionChanged() }
        moving = true
        if new { Task { await TextReader.shared.only(i) }; home.pause(i != 1); for (k, s) in sites { s.pause(k != i) }; home.front = sites[i]?.page; if i != 1 { UserDefaults.standard.set(i, forKey: "deckLast") } }
        UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: min(6, v / max(0.1, abs(from - CGFloat(i)))), options: [.allowUserInteraction, .beginFromCurrentState]) { self.place(CGFloat(i)); self.setNeedsStatusBarAppearanceUpdate() } completion: { [weak self] done in
            guard let self, done, self.at == i, self.pan.state != .changed, self.pan.state != .began else { return }
            self.moving = false; self.float(false); for k in 0...2 { self.page(k)?.view.isHidden = k != i }
        }
    }
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning(); tight = true; guard !moving else { return }
        for (k, s) in sites where k != at { s.close(); s.willMove(toParent: nil); s.view.removeFromSuperview(); s.removeFromParent(); sites[k] = nil }
    }
    // 上の段から横向きに払い始めたときだけ動く。その間は、画面側のスクロールや戻る動きより先に見る
    private func top(_ g: UIGestureRecognizer) -> Bool { g.location(in: view).y < view.safeAreaInsets.top + 50 }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool { t.location(in: view).y < view.safeAreaInsets.top + 50 && presentedViewController == nil && (at != 1 || home.canSwitch) && sites[at]?.watching != true }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { let v = pan.velocity(in: view); return abs(v.x) > abs(v.y) * 1.2 }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool { o is UIPanGestureRecognizer && top(g) }
}

/// YouTube か X の画面1枚。中のメニューはWeb版のものをそのまま使い、フィルターはインスタと同じものが効く
final class Site: UIViewController, UIGestureRecognizerDelegate, WKNavigationDelegate, WKUIDelegate {
    enum Kind { case youtube, x
        var url: URL { URL(string: self == .youtube ? "https://m.youtube.com/" : "https://x.com/home")! }
        // この画面の中で開くもの(本体とログインに要るもの)。ほかのリンクはSafariへ
        var inside: [String] { (self == .youtube ? ["youtube.com", "youtu.be"] : ["x.com", "twitter.com"]) + ["accounts.google.com", "accounts.google.co.jp", "appleid.apple.com"] }
    }
    private let kind: Kind, home: Browser, medal = Plate(), web: WKWebView
    let strip: Strip
    private let bar = UIView(), find = UIButton(type: .system), sift = UIButton(type: .system); private var top: NSLayoutConstraint!, state = ["mode": "bar"] as [String: Any]
    private let slide = Slide(), dock = Dock(), aback = UIButton(type: .system); private var low: NSLayoutConstraint!, stale: UIView?, turnNo = 0, fresh = false   // fresh: 読み込み直しを頼んで、まだ前のページのまま
    // 動画を見る画面(YouTubeだけ)。一覧とは別に開くので、閉じると元の場所のまま
    private var film: Tab?, cinema: Cinema?, warm = false
    private let reels = Reels(); private var awayFrom: String?, went = false, lit = 0   // ショートから別の画面へ行ったら、戻ったときに続きを出す
    var watching: Bool { cinema?.mode == .full }
    private(set) var page: Tab!
    private var look: [NSKeyValueObservation] = [], dead = false, shown = true
    init(_ k: Kind, _ h: Browser) { kind = k; home = h; strip = Strip(at: k == .youtube ? 0 : 2); web = WKWebView(frame: .zero, configuration: h.conf); super.init(nibName: nil, bundle: nil); page = Tab(web, k == .youtube ? "youtube" : "x", h) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = Browser.paper
        #if DEBUG
        web.isInspectable = true
        #endif
        web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false; web.isOpaque = false; web.backgroundColor = .clear
        let pull = UIRefreshControl(); pull.addAction(UIAction { [weak self] _ in self?.again() }, for: .valueChanged); web.scrollView.refreshControl = pull
        for (b, n, l) in [(sift, "line.3.horizontal.decrease", "フィルターの設定"), (find, "magnifyingglass", "検索")] { b.setImage(UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal); b.tintColor = .label; b.accessibilityLabel = l; b.isHidden = kind == .x }
        sift.addAction(UIAction { [weak self] _ in guard let self else { return }; self.home.settings(self.page) }, for: .touchUpInside)
        find.addAction(UIAction { [weak self] _ in self?.web.evaluateJavaScript("document.querySelector('.topbar-button-search-button')?.click();0"); self?.web.becomeFirstResponder() }, for: .touchUpInside)
        reels.translatesAutoresizingMaskIntoConstraints = false
        for v in [web, reels, bar, medal, strip, sift, find, aback, dock] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let g = view.safeAreaLayoutGuide; top = web.topAnchor.constraint(equalTo: g.topAnchor, constant: Strip.height); medal.backgroundColor = Browser.paper
        low = web.bottomAnchor.constraint(equalTo: kind == .youtube ? dock.topAnchor : view.bottomAnchor); dock.isHidden = kind == .x; dock.backgroundColor = Browser.paper; dock.onTap = { [weak self] in self?.tapped($0) }
        aback.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal); aback.tintColor = .label; aback.accessibilityLabel = "戻る"; aback.isHidden = true; aback.addAction(UIAction { [weak self] _ in guard let self else { return }; if self.reels.isOpen { self.hideReels() } else { self.back() } }, for: .touchUpInside)
        let e = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(turned)); e.edges = .left; e.delegate = self; web.addGestureRecognizer(e); web.scrollView.panGestureRecognizer.require(toFail: e)
        NSLayoutConstraint.activate([dock.leadingAnchor.constraint(equalTo: view.leadingAnchor), dock.trailingAnchor.constraint(equalTo: view.trailingAnchor), dock.bottomAnchor.constraint(equalTo: view.bottomAnchor), dock.topAnchor.constraint(equalTo: g.bottomAnchor, constant: -Dock.height),
            aback.centerXAnchor.constraint(equalTo: sift.centerXAnchor), aback.centerYAnchor.constraint(equalTo: sift.centerYAnchor), aback.widthAnchor.constraint(equalToConstant: 44), aback.heightAnchor.constraint(equalToConstant: 44)])
        NSLayoutConstraint.activate([top, low, web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            medal.topAnchor.constraint(equalTo: view.topAnchor), medal.bottomAnchor.constraint(equalTo: view.bottomAnchor), medal.leadingAnchor.constraint(equalTo: view.leadingAnchor), medal.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.bottomAnchor.constraint(equalTo: g.topAnchor, constant: Strip.height), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.topAnchor.constraint(equalTo: g.topAnchor), strip.heightAnchor.constraint(equalToConstant: Strip.height), strip.leadingAnchor.constraint(equalTo: view.leadingAnchor), strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sift.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: 28), find.centerXAnchor.constraint(equalTo: view.trailingAnchor, constant: -28), sift.widthAnchor.constraint(equalToConstant: 44), find.widthAnchor.constraint(equalToConstant: 44), sift.heightAnchor.constraint(equalToConstant: 44), find.heightAnchor.constraint(equalToConstant: 44), sift.centerYAnchor.constraint(equalTo: strip.centerYAnchor), find.centerYAnchor.constraint(equalTo: strip.centerYAnchor)])
        NSLayoutConstraint.activate([reels.topAnchor.constraint(equalTo: g.topAnchor), reels.bottomAnchor.constraint(equalTo: dock.topAnchor), reels.leadingAnchor.constraint(equalTo: view.leadingAnchor), reels.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        reels.make = { [weak self] f in
            let me = self!, w = WKWebView(frame: .zero, configuration: me.home.conf), t = Tab(w, "youtube", me.home)
            #if DEBUG
            w.isInspectable = true
            #endif
            w.navigationDelegate = me; w.uiDelegate = me; me.home.adopt(t, f); return t
        }
        reels.drop = { [weak self] in self?.home.release($0) }; reels.onTurn = { [weak self] t in if self?.shown == true { self?.home.front = t } }
        reels.onAway = { [weak self] u in guard let self else { return }; self.awayFrom = u == "/" ? nil : self.path; self.went = false; self.hideReels(); if u == "/" { if self.path != "/" { self.go("/") } } else { self.away(u) } }
        reels.onFind = { [weak self] in guard let self else { return }; self.awayFrom = self.path; self.went = false; self.hideReels(); self.find.sendActions(for: .touchUpInside) }
        // 時計の後ろの色を、ページの上の段に合わせる
        bar.backgroundColor = Browser.paper; look = [web.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.dress() } }, web.observe(\.themeColor) { [weak self] _, _ in MainActor.assumeIsolated { self?.tint() } }, web.observe(\.underPageBackgroundColor) { [weak self] _, _ in MainActor.assumeIsolated { self?.tint() } }]
        medal.startAnimating(); web.alpha = 0; home.adopt(page) { [weak self] in self?.heard($0) }; web.load(URLRequest(url: kind.url))
    }
    /// 画面から届く、上の段の様子(App/sites.js)。bar=こちらの帯でサイトの帯を隠す over=サイトの帯の上にロゴだけ重ねる none=出さない
    func heard(_ d: [String: Any]) {
        if d["done"] as? Bool == true { slide.show(); return }
        if let k = d["slide"] as? String { slid(k, d); return }
        if let o = d["open"] as? String { play(o, d); return }
        if let id = d["short"] as? String { showReels(id); return }
        if fresh { return }; if d["ready"] as? Bool == true { reveal() }; state = d; dress()
    }
    private var path: String { web.url?.path ?? "/" }
    // MARK: 開く・戻る
    private func slid(_ k: String, _ d: [String: Any]) {
        guard shown, stale == nil, web.alpha == 1 else { return }; let b = d["back"] as? Bool == true; web.endEditing(true)
        slide.run(web, in: view, below: bar, paper: view.backgroundColor ?? Browser.paper, back: b, kind: k) {}
        if b { if !page.past.isEmpty { page.past.removeLast() } } else if let s = slide.shot, let f = d["from"] as? String { page.past.append((f, s)); if page.past.count > 5 { page.past.removeFirst() } }
    }
    private func back() { web.evaluateJavaScript("dispatchEvent(new Event('nf-turn'));0") }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g is UIScreenEdgePanGestureRecognizer, stale == nil, let b = web.backForwardList.backItem?.url.path else { return false }
        while let l = page.past.last, l.path != b { page.past.removeLast() }
        return !page.past.isEmpty
    }
    @objc private func turned(_ p: UIScreenEdgePanGestureRecognizer) {
        guard let l = page.past.last else { return }; let x = max(0, p.translation(in: view).x), w = view.bounds.width
        switch p.state {
        case .began: l.shot.frame = web.frame; slide.lift(web, over: l.shot, in: view, paper: view.backgroundColor ?? Browser.paper)
        case .changed: slide.drag(web, l.shot, x, w)
        case .ended, .cancelled, .failed:
            let yes = p.state == .ended && (x > w * 0.4 || p.velocity(in: view).x > 500)
            slide.settle(web, over: l.shot, in: view, close: yes) { [weak self] in
                guard let self else { return }; guard yes else { l.shot.removeFromSuperview(); return }
                if !self.page.past.isEmpty { self.page.past.removeLast() }; self.slide.hold(l.shot, above: self.web, in: self.view); self.web.evaluateJavaScript("dispatchEvent(new Event('nf-back'));0")
            }
        default: break
        }
    }
    /// 読み込み直すあいだは、今の画面の写しを出しておく(サイトの起動ロゴを見せない)
    private func again() {
        if stale == nil, web.alpha == 1, let s = web.snapshotView(afterScreenUpdates: false) { s.frame = web.frame; view.insertSubview(s, aboveSubview: web); stale = s } else if web.alpha < 1 { medal.startAnimating() }
        page.past = []; fresh = true; web.reload()
    }
    // MARK: YouTubeの下のメニューと動画
    private static let roots = ["/", "/shorts/", "/feed/subscriptions", "/feed/you"]
    private func go(_ p: String) { Task { _ = try? await web.callAsyncJavaScript("dispatchEvent(new CustomEvent('nf-go', { detail: p }))", arguments: ["p": p], contentWorld: .page) } }
    private func tapped(_ i: Int) {
        if i == 1 { if !reels.isOpen { UISelectionFeedbackGenerator().selectionChanged(); showReels(nil) }; return }
        if reels.isOpen { awayFrom = nil; UISelectionFeedbackGenerator().selectionChanged(); hideReels(); if path != Self.roots[i], !(i == 3 && path == "/feed/library") { page.past = []; dock.selected = i; go(Self.roots[i]) }; return }
        if i == dock.selected {
            if path != Self.roots[i], !(i == 3 && path == "/feed/library") { page.past = []; go(Self.roots[i]); return }
            let s = web.scrollView, y = -s.adjustedContentInset.top; if s.contentOffset.y > y + 4 { s.setContentOffset(CGPoint(x: 0, y: y), animated: true) } else { again() }; return
        }
        UISelectionFeedbackGenerator().selectionChanged(); page.past = []; dock.selected = i; go(Self.roots[i])
    }
    private func showReels(_ id: String?) {
        guard kind == .youtube else { return }; web.endEditing(true); if cinema?.mode == .mini { cinema?.close() }; if cinema?.mode != .full { dropFilm() }   // 使っていない動画の画面は手放して、その分を先読みに回す
        awayFrom = nil; web.still(true); if !reels.isOpen { lit = dock.selected == 1 ? 0 : dock.selected }; reels.open(id, fromList: id != nil); medal.stopAnimating(); dress(); setNeedsStatusBarAppearanceUpdate()
    }
    private func hideReels() { guard reels.isOpen else { return }; reels.close(); dock.selected = lit; web.still(!shown); home.front = page; dress(); setNeedsStatusBarAppearanceUpdate() }
    private func prepareFilm() {
        guard kind == .youtube, film == nil else { return }
        let w = WKWebView(frame: view.bounds, configuration: home.conf), t = Tab(w, "youtube", home), c = Cinema(w); film = t; cinema = c
        #if DEBUG
        w.isInspectable = true
        #endif
        w.navigationDelegate = self; w.uiDelegate = self; t.free = false; w.allowsLinkPreview = false; w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.contentInsetAdjustmentBehavior = .never; w.scrollView.bounces = false
        view.addSubview(c); viewDidLayoutSubviews()
        c.onMode = { [weak self] m in guard let self else { return }
            self.web.still(m != .closed || !self.shown); w.still(m == .closed || !self.shown); if m == .closed { w.evaluateJavaScript("document.querySelector('video')?.pause();0") }
            self.home.front = m == .full ? t : self.page; UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
        }
        home.adopt(t) { [weak self, weak c] d in guard let self, let c else { return }
            if let u = d["away"] as? String { c.shrink(); self.away(u); return }
            self.warm = true; c.heard(d)
        }
        w.still(true)
    }
    /// 一覧で押された動画を開く
    private func play(_ href: String, _ d: [String: Any]) {
        guard let u = URL(string: href, relativeTo: URL(string: "https://m.youtube.com/")), fits(u), u.path == "/watch", let id = URLComponents(url: u, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "v" })?.value else { return }
        prepareFilm(); guard let c = cinema else { return }; var thumb: UIView?
        if let r = d["at"] as? [Double], r.count == 4, r[2] > 100, r[3] > 50 { thumb = web.resizableSnapshotView(from: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]), afterScreenUpdates: false, withCapInsets: .zero) }
        c.open(id, thumb: thumb); c.web.still(false)
        if warm { Task { _ = try? await c.web.callAsyncJavaScript("dispatchEvent(new CustomEvent('nf-go', { detail: p }))", arguments: ["p": href], contentWorld: .page) } }
        else if var q = URLComponents(url: u, resolvingAgainstBaseURL: true) { q.fragment = "nfplayer"; if let u = q.url { c.web.load(URLRequest(url: u)) } }
    }
    private func away(_ s: String) {
        guard let u = URL(string: s) else { return }
        if u.host?.hasSuffix("youtube.com") == true { if u.path == "/redirect" { if let q = URLComponents(url: u, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "q" })?.value, let x = URL(string: q) { _ = stay(x) } } else { go(u.path + (u.query.map { "?" + $0 } ?? "")) } }
        else if stay(u) { web.load(URLRequest(url: u)) }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); if let c = cinema { c.safe = view.safeAreaInsets.top; c.foot = view.safeAreaInsets.bottom + Dock.height; c.fit() } }
    private func dress() {
        if let a = awayFrom, !reels.isOpen { if path != a { went = true } else if went { awayFrom = nil; showReels(nil); return } }
        let host = web.url?.host ?? "", mine = kind.inside.prefix(2).contains { host == $0 || host.hasSuffix("." + $0) } || host.isEmpty
        let m = reels.isOpen ? "none" : mine ? state["mode"] as? String ?? "bar" : "none", n = CGFloat(truncating: state["n"] as? NSNumber ?? 0)
        strip.isHidden = m == "none"; bar.isHidden = m != "bar"; for b in [sift, find] { b.isHidden = kind == .x || m != "bar" }; find.alpha = state["find"] as? Bool == true ? 1 : 0
        page.free = !mine; if web.isOpaque == mine { web.isOpaque = !mine; web.backgroundColor = mine ? .clear : .white; web.scrollView.backgroundColor = web.backgroundColor; web.overrideUserInterfaceStyle = mine ? .unspecified : .light }   // AppleやGoogleのログイン画面は地の色を持たないことがあり、黒い地に黒い字になる
        if kind == .youtube {
            let p = path, deep = (m == "bar" || p == "/results") && mine && !Self.roots.contains(p) && p != "/feed/library" && !p.hasPrefix("/shorts") && web.canGoBack; aback.isHidden = !deep && !(reels.isOpen && reels.fromList); if deep { sift.isHidden = true }
            if reels.isOpen { dock.selected = 1 } else if let i = p == "/" ? 0 : p.hasPrefix("/shorts") ? 1 : p == Self.roots[2] ? 2 : ["/feed/you", "/feed/library", "/feed/history", "/account"].contains(p) ? 3 : nil { dock.selected = i }
            if p.hasPrefix("/shorts"), cinema?.mode == .mini { cinema?.close() }
            let dark = p.hasPrefix("/shorts") || reels.isOpen; dock.overrideUserInterfaceStyle = dark ? .dark : light ? .light : .dark; dock.backgroundColor = dark ? .black : bar.backgroundColor; view.backgroundColor = dark ? .black : bar.backgroundColor
        }
        let y = m == "bar" ? Strip.height - min(64, max(0, n)) : m == "over" ? min(12, max(-12, Strip.height / 2 - n)) : 0; if top.constant != y { top.constant = y }
    }
    private var light = false { didSet { if light != oldValue { setNeedsStatusBarAppearanceUpdate() } } }
    private func tint() {
        guard web.url != nil, stale == nil, let c = web.themeColor ?? web.underPageBackgroundColor else { return }
        view.backgroundColor = c; bar.backgroundColor = c; defer { dress() }; defer { for v in [strip, sift, find, aback] { v.overrideUserInterfaceStyle = light ? .light : .dark } }; var w: CGFloat = 0, a: CGFloat = 0; light = c.resolvedColor(with: traitCollection).getWhite(&w, alpha: &a) && w > 0.55
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { watching ? .lightContent : reels.isOpen ? .lightContent : web.alpha == 0 ? .default : light ? .darkContent : .lightContent }
    private func reveal() { medal.stopAnimating(); web.scrollView.refreshControl?.endRefreshing(); if let s = stale { stale = nil; Task { try? await Task.sleep(for: .milliseconds(500)); tint() }; UIView.animate(withDuration: 0.2, animations: { s.alpha = 0 }) { _ in s.removeFromSuperview() } }; warmUp(); guard web.alpha == 0 else { return }; UIView.animate(withDuration: 0.25) { self.web.alpha = 1; self.setNeedsStatusBarAppearanceUpdate() } }
    /// 一覧が出て落ち着いたら、動画の画面を裏で用意しておく(押してすぐ始まるように)
    private func warmUp() {
        guard kind == .youtube, film == nil else { return }
        Task {   // 重い読み込みなので、一覧を送っている最中には始めない(指が止まって4秒たってから)
            var still = 0, y = web.scrollView.contentOffset.y; while film == nil, shown, still < 4 { try? await Task.sleep(for: .seconds(1)); let n = web.scrollView.contentOffset.y; still = n == y && !path.hasPrefix("/shorts") && !reels.isOpen ? still + 1 : 0; y = n }
            guard film == nil, shown, UIApplication.shared.applicationState == .active else { return }; prepareFilm(); film?.web.load(URLRequest(url: URL(string: "https://m.youtube.com/#nfplayer")!))
            try? await Task.sleep(for: .seconds(5)); if shown, !reels.isOpen, cinema?.mode == .closed, UIApplication.shared.applicationState == .active { reels.warm() } }
    }
    override func didReceiveMemoryWarning() { super.didReceiveMemoryWarning(); page.past = []; if cinema?.mode == .closed { dropFilm() }; if reels.isOpen { reels.lean() } else { reels.clear() } }
    private func dropFilm() { if let f = film { home.release(f) }; cinema?.removeFromSuperview(); film = nil; cinema = nil; warm = false }
    func pause(_ yes: Bool) { shown = !yes; let m = cinema?.mode ?? .closed; web.still(yes || m != .closed || reels.isOpen); reels.pause(yes); film?.web.still(yes || m == .closed); if !yes, dead { dead = false; medal.startAnimating(); web.reload() } }
    func close() { look = []; dropFilm(); reels.clear(); home.release(page) }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url else { return .cancel }
        guard let f = a.targetFrame else { return .allow }
        if !f.isMainFrame || ["about", "blob", "data"].contains(u.scheme) { return .allow }
        if w === web, pushy(u) { return .cancel }
        return stay(u) ? .allow : .cancel
    }
    /// ログイン前のXは、投稿を押すとApp Storeへ飛ばそうとする。同じ投稿のふつうのページを、ここで開く
    private func pushy(_ u: URL) -> Bool {
        guard kind == .x else { return false }; if u.host == "apps.apple.com" || u.scheme == "itms-apps" || u.scheme == "twitter" { return true }
        guard fits(u), u.query?.contains("launch_app_store") == true else { return false }
        if u.path != path, u.path.count > 1, let to = URL(string: "https://x.com" + u.path) { slid("push", ["from": path]); web.load(URLRequest(url: to)) }; return true
    }
    private func fits(_ u: URL) -> Bool { u.scheme == "https" && u.host.map { h in kind.inside.contains { h == $0 || h.hasSuffix("." + $0) } } == true }
    private func stay(_ u: URL) -> Bool { if fits(u) { return true }; if u.scheme == "https" || u.scheme == "http" { UIApplication.shared.open(u) }; return false }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { if reels.has(w) { reels.finished(w); return }; if !shown || (w === film?.web && cinema?.mode == .closed) { w.still(true) } }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { if w === web { fresh = false; turnNo += 1; let k = turnNo; Task { try? await Task.sleep(for: .seconds(12)); if k == turnNo, !fresh { reveal() } } } }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { if w === web { reveal() } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let e = e as NSError; w.scrollView.refreshControl?.endRefreshing(); if e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" { return }
        if reels.has(w) { hideReels(); reels.clear() } else if w === film?.web { cinema?.close(); dropFilm() }; fresh = false; stale?.removeFromSuperview(); stale = nil; medal.stopAnimating(); guard shown, presentedViewController == nil else { return }
        let a = UIAlertController(title: "開けませんでした", message: e.localizedDescription, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "もう一度", style: .default) { [weak self] _ in guard let self else { return }; self.medal.startAnimating(); self.web.load(URLRequest(url: self.web.url ?? self.kind.url)) })
        a.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(a, animated: true)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { if reels.has(w) { reels.died(w); return }; if w === film?.web { cinema?.close(); dropFilm(); return }; if w !== web { return }; if shown { web.alpha = 0; page.past = []; medal.startAnimating(); w.reload() } else { dead = true } }
    // GoogleやAppleでのログインは、小さな窓を開いて結果を元の画面へ返す
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, u.scheme != "about", u.absoluteString != "" {
            if w === web, pushy(u) { return nil }
            if !fits(u) { _ = stay(u); return nil }
            // ログインの画面から開く窓は、行き先がXの中でも別の窓にする(そこからAppleへ進み、結果を元の画面へ返すため。同じ画面で開くと返す先がなくなる)
            let signing = ["/login", "/i/flow", "/i/jf", "/account"].contains { w.url?.path.hasPrefix($0) == true }
            if !signing, u.host?.contains("google") != true, u.host?.contains("apple") != true { w.load(a.request); return nil }
        }
        let p = WKWebView(frame: view.bounds, configuration: c), v = UIViewController(); p.navigationDelegate = self; p.uiDelegate = self; p.overrideUserInterfaceStyle = .light; p.backgroundColor = .white; v.view = p; v.modalPresentationStyle = .pageSheet; present(v, animated: true); return p
    }
    func webViewDidClose(_ w: WKWebView) { if w !== web { dismiss(animated: true) } }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async { _ = await ask(m, false) }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async -> Bool { await ask(m, true) }
    private func ask(_ m: String, _ cancel: Bool) async -> Bool {
        guard presentedViewController == nil else { return false }
        return await withCheckedContinuation { r in
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert); if cancel { a.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { _ in r.resume(returning: false) }) }
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in r.resume(returning: true) }); present(a, animated: true)
        }
    }
    #if DEBUG
    var debugWeb: WKWebView { web }
    var debugFilm: WKWebView? { film?.web }
    var debugReels: Reels { reels }
    func debugShorts() { tapped(1) }
    private final class Beat { var last = 0.0, gaps: [Double] = []; @objc func tick(_ l: CADisplayLink) { if last > 0 { gaps.append((l.timestamp - last) * 1000) }; last = l.timestamp } }
    func reelTest() async {
        func now() -> Double { CACurrentMediaTime() * 1000 }; var log = ["ロックダウン=\(home.conf.defaultWebpagePreferences.isLockdownModeEnabled) 発熱=\(ProcessInfo.processInfo.thermalState.rawValue)"]
        func running() async -> Bool { guard let w = reels.current?.web else { return false }; return (try? await w.callAsyncJavaScript("const v=document.querySelector('#movie_player video');return !!v&&!v.paused&&v.currentTime>0&&v.readyState>2&&location.pathname.includes(id)", arguments: ["id": reels.current?.id ?? "-"], contentWorld: .page)) as? Bool ?? false }
        func wait(_ most: Double) async -> Double { let t = now(); while now() - t < most { if await running() { return now() - t }; try? await Task.sleep(for: .milliseconds(12)) }; return -1 }
        while web.alpha == 0 { try? await Task.sleep(for: .milliseconds(200)) }; try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.arguments.contains("-warm") ? 22 : 2)); log.append("[\(Int(Date().timeIntervalSince1970 * 1000))] 開く"); debugShorts(); if ProcessInfo.processInfo.arguments.contains("-peek") { for _ in 0..<4 { try? await Task.sleep(for: .milliseconds(1700)); log.append(reels.debugState); for t in reels.tabs { log.append("--- " + ((try? await t.web.callAsyncJavaScript("const h=document.elementFromPoint(innerWidth/2,innerHeight*.35);let c=[],e=h;while(e&&c.length<6){c.push(e.localName+'.'+String(e.className).slice(0,50));e=e.parentElement}const m=document.querySelector('#movie_player'),v=m?.querySelector('video');const o=location.pathname+' hit '+c.join(' < ')+' st '+m?.getPlayerState?.()+' src '+!!v?.src+' rs '+v?.readyState+' '+innerHeight+'\\n'+(window.__L||[]).join('\\n');window.__L&&(__L.length=0);return o", contentWorld: .page)) as? String ?? "-")) } }; try? log.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "site.txt"), atomically: true, encoding: .utf8); return }; log.append("開いてから再生まで \(Int(await wait(12000)))ms  \(reels.debugState)"); try? await Task.sleep(for: .seconds(5))
        let steps: [Int] = ProcessInfo.processInfo.arguments.contains("-reeljs") ? [1] : [1, 1, 1, 1, -1, 1, 1, 1]; var lost = 0; for (k, n) in steps.enumerated() where lost < 2 {
            let b = Beat(), l = CADisplayLink(target: b, selector: #selector(Beat.tick)); l.add(to: .main, forMode: .common); let s = reels.debugState; let at = Int(Date().timeIntervalSince1970 * 1000); guard reels.debugTurn(n) else { l.invalidate(); log.append("進めない \(s)"); break }; let t = await wait(6000); try? await Task.sleep(for: .milliseconds(500)); l.invalidate(); let bad = b.gaps.filter { $0 > 34 }; lost = t < 0 ? lost + 1 : 0
            let why = t < 0 ? (try? await reels.current?.web.callAsyncJavaScript("const m=document.querySelector('#movie_player'),v=m?.querySelector('video');return [location.pathname,v?.paused,v?.currentTime,v?.readyState,v?.muted,m?.getPlayerState?.(),document.documentElement.dataset.nfPlay,document.hidden].join(' ')", contentWorld: .page)) as? String ?? "" : ""; log.append("[\(at)] \(k + 1) \(n > 0 ? "次へ" : "前へ") 再生まで\(Int(t))ms 画面の引っかかり\(bad.count)回/計\(Int(bad.reduce(0, +)))ms 最大\(Int(b.gaps.max() ?? 0)) \(why) 前:\(s)"); try? await Task.sleep(for: .seconds(3))
        }
        log.append("最後 \(reels.debugState)"); if let k = ProcessInfo.processInfo.arguments.firstIndex(of: "-reeljs"), let js = try? String(contentsOfFile: ProcessInfo.processInfo.arguments[k + 1], encoding: .utf8) { log.append((try? await reels.current?.web.callAsyncJavaScript(js, contentWorld: .page)) as? String ?? "失敗") }; for t in reels.tabs { log.append("--- " + ((try? await t.web.callAsyncJavaScript("return (window.__L||[]).join('\\n')", contentWorld: .page)) as? String ?? "-")) }; try? log.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "site.txt"), atomically: true, encoding: .utf8)
    }
    #endif
}
