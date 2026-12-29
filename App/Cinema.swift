import AVFAudio
import UIKit
import WebKit

/// YouTubeの動画を見る画面。下からせり上がり、下に払うと右下の小窓になって、見ていた一覧へ戻れる
@MainActor final class Cinema: UIView, UIGestureRecognizerDelegate {
    enum Mode { case closed, full, mini }
    private(set) var mode = Mode.closed, running = false
    let web: WKWebView
    var onMode: ((Mode) -> Void)?, foot: CGFloat = 0, safe: CGFloat = 0
    private let stage = UIView(), lid = UIView(), fog = UIView(), poster = UIView(), sheet = UIView(), down = UIButton(type: .system), touch = UIView(), play = UIButton(type: .system), shut = UIButton(type: .system), wait = Ring(size: 34)
    private var want = "", met = false, no = 0, p: CGFloat = 0, slip: CGFloat = 0   // met: 動画のページが来ているか
    /// サイトの上の段の高さ。この分だけ上へずらし、時計の後ろに隠す
    private let head: CGFloat = 48
    init(_ w: WKWebView) {
        web = w; super.init(frame: .zero); backgroundColor = .black; clipsToBounds = true; isHidden = true; layer.cornerCurve = .continuous
        stage.layer.anchorPoint = .zero; addSubview(stage)
        lid.backgroundColor = .black; poster.backgroundColor = .black; poster.clipsToBounds = true; sheet.backgroundColor = Browser.paper; fog.backgroundColor = .black; fog.alpha = 0; fog.isUserInteractionEnabled = false
        for v in [web, sheet, poster, wait, lid, fog, down] as [UIView] { stage.addSubview(v) }
        for (b, n, l, s) in [(down, "chevron.down", "小さくする", 19.0), (play, "pause.fill", "一時停止", 20), (shut, "xmark", "閉じる", 17)] {
            b.setImage(Symbols.get(n, s, .semibold), for: .normal); b.tintColor = .white; b.accessibilityLabel = l
            b.layer.shadowOpacity = 0.6; b.layer.shadowRadius = 3; b.layer.shadowOffset = .zero
        }
        down.addAction(UIAction { [weak self] _ in self?.shrink() }, for: .touchUpInside)
        play.addAction(UIAction { [weak self] _ in self?.web.evaluateJavaScript("dispatchEvent(new Event('nf-play'));0") }, for: .touchUpInside)
        shut.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        touch.backgroundColor = .black.withAlphaComponent(0.18); touch.isHidden = true; touch.addSubview(play); touch.addSubview(shut); addSubview(touch)
        touch.isAccessibilityElement = false; touch.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(grow)))
        let g = UIPanGestureRecognizer(target: self, action: #selector(panned)); g.delegate = self; g.maximumNumberOfTouches = 1; addGestureRecognizer(g)
        let d = Drag(); d.delegate = self; d.cancelsTouchesInView = false; d.delaysTouchesEnded = false; addGestureRecognizer(d)
        // 読み込んでいる最中でも、下へ払えば小窓になる(本物のYouTubeと同じ。小窓のまま再生が始まる)。下からせり上がっている途中だけは、つかませない
        d.may = { [weak self] q in guard let self else { return false }; let rising = self.layer.animationKeys()?.contains { $0.hasPrefix("transform") } == true; return self.mode == .full && !rising && q.y > self.safe && q.y < self.pane.maxY - 16 && q.x < self.pane.maxX }
        d.on = { [weak self] in self?.pulled($0, $1, $2) }
    }
    required init?(coder: NSCoder) { fatalError() }
    /// 大きいときの、下への払い。指の位置をそのまま映す
    private func pulled(_ s: Drag.Step, _ y: CGFloat, _ v: CGFloat) {
        guard mode == .full else { web.scrollView.panGestureRecognizer.isEnabled = true; return }
        switch s {
        case .began: endEditing(true); layer.removeAllAnimations(); web.scrollView.panGestureRecognizer.isEnabled = false; touch.isHidden = false; touch.alpha = 0
        case .moved: place(min(1, max(0, y / max(1, small.minY)))); touch.alpha = p
        case .ended, .stopped:
            web.scrollView.panGestureRecognizer.isEnabled = true
            if s == .ended, p > 0.35 && v > -200 || v > 700 { shrink() } else { spring({ self.place(0); self.touch.alpha = 0 }) { if self.mode == .full { self.touch.isHidden = true } } }
        }
    }
    private var room: CGRect { superview?.bounds ?? .zero }
    /// 動画の枠。iPhoneとiPadの縦向きでは、幅いっぱいの16:9。iPadの横向きでは、YouTubeが右に「次の動画」の列を置くので、その分だけ狭い。ページから届いた実際の場所を使い、届くまでは同じ決まりで見込んでおく
    private var spot: (at: CGRect, room: CGSize)?
    private var pane: CGRect {
        let a = room; if Pad.on, let s = spot, s.room == a.size { return s.at.offsetBy(dx: 0, dy: safe - head) }
        let w = Pad.on && a.width > a.height && a.width > 930 ? a.width - (a.width < 1280 ? 256 : 500) : a.width; return CGRect(x: 0, y: safe, width: w, height: w * 9 / 16)
    }
    private var small: CGRect { let w = min(Pad.on ? 320 : 260, room.width * 0.56), h = w * 9 / 16; return CGRect(x: room.width - w - 10, y: room.height - foot - h - 10, width: w, height: h) }
    /// 0=全体 1=小窓。指で引いているあいだは途中の値になる
    private func place(_ q: CGFloat) {
        p = q; let a = room, b = small, k = { (x: CGFloat, y: CGFloat) in x + (y - x) * q }
        frame = CGRect(x: k(a.minX, b.minX) + slip, y: k(a.minY, b.minY), width: k(a.width, b.width), height: k(a.height, b.height))
        let r = pane, s = r.width == 0 ? 1 : k(1, b.width / r.width)   // 小窓には、動画の枠だけが収まる
        stage.transform = .identity; stage.bounds = a; stage.transform = .init(scaleX: s, y: s); stage.layer.position = CGPoint(x: -r.minX * s * q, y: -r.minY * s * q)
        layer.cornerRadius = 12 * q; fog.alpha = min(1, q * 1.4); lid.alpha = 1; down.alpha = q > 0.02 ? 0 : downOn ? 1 : 0
        touch.frame = bounds; play.frame = CGRect(x: 4, y: bounds.height - 44, width: 44, height: 44); shut.frame = CGRect(x: bounds.width - 44, y: 0, width: 44, height: 44)
    }
    func fit() {
        let a = room; guard a.width > 0 else { return }; let r = pane, side = r.width < a.width - 1
        web.frame = CGRect(x: 0, y: safe - head, width: a.width, height: a.height - safe + head)
        lid.frame = CGRect(x: 0, y: 0, width: a.width, height: safe); poster.frame = r; let y = side ? safe : r.maxY; sheet.frame = CGRect(x: 0, y: y, width: a.width, height: max(0, a.height - y)); fog.frame = sheet.frame
        for v in [sheet, fog] {   // 右にも列があるときは、動画の枠だけをくりぬいて、まわりを覆う
            guard side else { v.layer.mask = nil; continue }; let m = CAShapeLayer(), p = UIBezierPath(rect: v.bounds); p.append(UIBezierPath(rect: r.offsetBy(dx: 0, dy: -y))); m.fillRule = .evenOdd; m.path = p.cgPath; v.layer.mask = m
        }
        down.frame = CGRect(x: 4, y: safe + 2, width: 44, height: 44); wait.center = CGPoint(x: r.midX, y: r.midY); if mode != .closed { place(p) }
    }
    /// 動画を開く。再生が始まるまでは、押した絵をそのまま出しておく
    func open(_ id: String, thumb: UIView?) {
        // アプリを閉じても、画面を消しても、音を止めない(App/sites.js の「流し続ける」と組み)。返事を待つ仕事なので、開く動きを止めないように、別の係でする
        Task.detached(priority: .userInitiated) { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) }
        want = id; met = false; no += 1; let n = no; poster.subviews.forEach { $0.removeFromSuperview() }
        for v in [poster, sheet] { v.layer.removeAllAnimations(); v.alpha = 1; v.isHidden = false }; downOn = true
        if let thumb { thumb.frame = poster.bounds; thumb.autoresizingMask = [.flexibleWidth, .flexibleHeight]; poster.addSubview(thumb) }
        wait.startAnimating(); wait.alpha = 0; UIView.animate(withDuration: 0.2, delay: 0.7) { self.wait.alpha = 1 }   // すぐ始まる動画では出さない
        let was = mode; set(.full); slip = 0; touch.isHidden = true; isHidden = false
        if was == .closed { layer.removeAllAnimations(); alpha = 1; place(0); transform = .init(translationX: 0, y: room.height); spring { self.transform = .identity } } else { spring { self.place(0) } }
        // 9秒たっても始まらなければ、動画のページをそのまま見せる(押さないと始まらない動画や、見られない動画の知らせがある)。ページがまだ来ていなければ、輪を出したまま待つ。先に消すと、真っ黒な画面だけが残った(試験 #130)
        Task { [weak self] in for k in 1...40 { try? await Task.sleep(for: .seconds(1)); guard let self, self.no == n, !self.want.isEmpty else { return }; if k == 40 || (k >= 9 && self.met) { self.reveal(); return } } }
    }
    private func reveal() {
        guard !want.isEmpty else { return }; want = ""; wait.stopAnimating()
        UIView.animate(withDuration: 0.22, animations: { self.poster.alpha = 0; self.sheet.alpha = 0 }) { [weak self] _ in guard let self, self.want.isEmpty else { return }; self.poster.isHidden = true; self.sheet.isHidden = true }
    }
    private var downOn = true
    /// 動画のページから届く様子: v=動画の番号 up=ページが来ている on=再生が始まった run=再生中 ctl=操作ボタンが出ている
    func heard(_ d: [String: Any]) {
        if Pad.on, let b = d["box"] as? [Double], b.count == 4, b[2] > 200, b[3] > 100 { let r = CGRect(x: b[0], y: b[1], width: b[2], height: b[3]); if spot?.at != r || spot?.room != room.size { spot = (r, room.size); fit() } }
        if !want.isEmpty, d["v"] as? String == want { if d["up"] as? Bool == true { met = true }; if d["on"] as? Bool == true { reveal() } }
        let run = d["run"] as? Bool == true; running = run; play.accessibilityLabel = run ? "一時停止" : "再生"
        let mark = Symbols.get(run ? "pause.fill" : "play.fill", 20, .semibold); if play.image(for: .normal) !== mark { play.setImage(mark, for: .normal) }
        let c = !want.isEmpty || d["ctl"] as? Bool == true || !run; if c != downOn { downOn = c; if mode == .full, p == 0 { UIView.animate(withDuration: 0.2) { self.down.alpha = c ? 1 : 0 } } }
    }
    /// ページに直接たしかめて、流れていると分かったとき
    func sure() { running = true }
    private func set(_ m: Mode) { guard m != mode else { return }; mode = m; onMode?(m) }
    private func spring(_ a: @escaping () -> Void, _ done: (() -> Void)? = nil) {
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.01 : 0.42, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: a) { _ in done?() }
    }
    #if DEBUG
    /// 「小さくする」の矢印の場所(動画のページの中での位置)
    var debugDown: CGRect { stage.convert(down.frame, to: web) }
    #endif
    func shrink() { endEditing(true); set(.mini); touch.isHidden = false; touch.alpha = 0; spring({ self.slip = 0; self.place(1); self.touch.alpha = 1 }) }
    @objc func grow() { guard mode == .mini else { return }; set(.full); spring({ self.slip = 0; self.place(0); self.touch.alpha = 0 }) { if self.mode == .full { self.touch.isHidden = true } } }
    func close() {
        guard mode != .closed else { return }; let small = mode == .mini; want = ""; wait.stopAnimating(); set(.closed)
        UIView.animate(withDuration: 0.2, animations: { if small { self.alpha = 0 } else { self.transform = .init(translationX: 0, y: self.room.height) } }) { _ in guard self.mode == .closed else { self.alpha = 1; return }; self.isHidden = true; self.alpha = 1; self.transform = .identity }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: superview), v = g.velocity(in: superview), far = max(1, small.minY)
        switch g.state {
        case .began: break
        case .changed: slip = t.x; place(1 + min(0, t.y / far)); alpha = 1 - min(0.6, abs(t.x) / room.width)
        default:
            let ok = g.state == .ended
            if ok, abs(t.x) > small.width * 0.45 || abs(v.x) > 900, abs(t.x) > abs(t.y) { let to = t.x < 0 ? -room.width : room.width; spring({ self.slip = to; self.place(1) }) { self.slip = 0 }; close() }
            else if ok, t.y < -60 || v.y < -700 { alpha = 1; grow() }
            else { spring({ self.alpha = 1; self.slip = 0; self.place(1) }) }
        }
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { g is UIPanGestureRecognizer && g.view === self ? mode == .mini : true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { g is Drag }
}

/// 指の位置を見るだけの係。ふつうの「引く」動きの判定は、Web画面がページの返事を待つあいだ止められるので、指に付いてこない
final class Drag: UIGestureRecognizer {
    enum Step { case began, moved, ended, stopped }
    var may: ((CGPoint) -> Bool)?, on: ((Step, CGFloat, CGFloat) -> Void)?
    private var from: CGPoint?, live = false, last: (CGFloat, TimeInterval) = (0, 0), speed: CGFloat = 0
    private func at(_ t: UITouch) -> CGPoint { t.location(in: view?.superview) }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) {
        guard let t = ts.first, numberOfTouches <= 1, from == nil, may?(at(t)) == true else { from = nil; if live { live = false; on?(.stopped, 0, 0) }; return }
        from = at(t); speed = 0
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) {
        guard let a = from, let t = ts.first else { return }; let q = at(t), y = q.y - a.y, x = abs(q.x - a.x)
        if !live { if x > 10 || y < -10 { from = nil; return }; guard y > 10, y > x * 1.3 else { return }; live = true; last = (q.y, t.timestamp); from = q; on?(.began, 0, 0); return }
        let d = t.timestamp - last.1; if d > 0 { speed = speed * 0.4 + (q.y - last.0) / d * 0.6 }; last = (q.y, t.timestamp); on?(.moved, y, 0)
    }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent) { let l = live, v = (ts.first?.timestamp ?? 0) - last.1 > 0.1 ? 0 : speed; done(); if l { on?(.ended, 0, v) } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent) { let l = live; done(); if l { on?(.stopped, 0, 0) } }
    private func done() { from = nil; live = false; state = .failed }
    override func reset() { super.reset(); if live { live = false; on?(.stopped, 0, 0) }; from = nil }
}

/// YouTubeの下のメニュー。公式アプリと同じ並びで、ショートを見ているあいだも残る
@MainActor final class Dock: UIView {
    var onTap: ((Int) -> Void)?
    private let line = UIView(), icons = [("house", "ホーム"), ("play.rectangle.on.rectangle", "ショート"), ("play.square.stack", "登録チャンネル"), ("person.crop.circle", "マイページ")]
    private var items: [UIButton] = []
    static let height: CGFloat = 50
    var hold: UIMenu? { didSet { items[3].menu = hold } }   // マイページを長押ししたときのメニュー(アカウントの切り替え)
    var selected = 0 { didSet { if selected != oldValue { paint() } } }
    var veiled = false { didSet { if veiled != oldValue { items[3].showsMenuAsPrimaryAction = veiled; paint() } } }   // シークレットモード。マイページは「ログインしていません」と出るだけなので、帽子と眼鏡の印に替えて、押すとすぐメニューを出す
    override init(frame: CGRect) {
        super.init(frame: frame); line.backgroundColor = .separator; addSubview(line)
        for i in icons.indices { let b = UIButton(type: .custom); b.addAction(UIAction { [weak self] _ in self?.onTap?(i) }, for: .touchUpInside); addSubview(b); items.append(b) }; paint()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func paint() {
        for (i, b) in items.enumerated() {
            var c = UIButton.Configuration.plain(); let hat = veiled && i == 3, name = hat ? "シークレット" : icons[i].1; c.image = hat ? Veil.icon(24, on: true) : Symbols.get(icons[i].0 + (i == selected ? ".fill" : ""), 18, .regular); c.imagePlacement = .top; c.imagePadding = hat ? 2 : 4; c.contentInsets = .zero; c.baseForegroundColor = .label; c.indicator = .none
            c.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 10, weight: i == selected ? .semibold : .regular)])); c.titleLineBreakMode = .byClipping
            b.configuration = c; b.accessibilityLabel = name; b.accessibilityTraits = i == selected ? [.button, .selected] : .button
        }
    }
    override func layoutSubviews() { super.layoutSubviews(); line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 0.5); let w = min(bounds.width, Pad.on ? 600 : bounds.width) / CGFloat(items.count), x = (bounds.width - w * CGFloat(items.count)) / 2; for (i, b) in items.enumerated() { b.frame = CGRect(x: x + w * CGFloat(i), y: 2, width: w, height: Self.height - 2) } }
}
