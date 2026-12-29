import UIKit
import WebKit

/// YouTubeのショートを見る画面。前・今・次の3本(メモリの少ないiPhoneでは今・次の2本)を別々のページで持ち、次は見る前に読み込みだけ済ませておく。
/// 払う動きはiPhone側で描くので、ページが忙しくても指に付いてくる。先に読んだ動画は再生しない(視聴履歴に残さない)
@MainActor final class Reels: UIView {
    final class Slot {
        let tab: Tab, medal = Ring(size: 34); var id = "", seen = false, can = false, busy = false, asked = false
        var scout = false   // 続きの番号をもらうためだけに開いているところ
        init(_ t: Tab) { tab = t }
        var web: WKWebView { tab.web }
    }
    var make: ((@escaping ([String: Any]) -> Void) -> Tab)!, drop: ((Tab) -> Void)?, onAway: ((String) -> Void)?, onFind: (() -> Void)?, onTurn: ((Tab) -> Void)?
    private(set) var isOpen = false, fromList = false
    private var ids: [String] = [], at = 0, slots: [Slot] = [], off: CGFloat = 0, most = Room.small ? 2 : 3, mute = false, asleep = false, calm: Task<Void, Never>?, begged = -Double.infinity, tries = 0
    private let tick = UIImpactFeedbackGenerator(style: .light)
    var current: Slot? { slots.first { ids.indices.contains(at) ? $0.id == ids[at] : true } }
    var tabs: [Tab] { slots.map(\.tab) }
    override init(frame: CGRect) {
        super.init(frame: frame); backgroundColor = .black; clipsToBounds = true; isHidden = true   // 暗い見た目(overrideUserInterfaceStyle)にはしない。YouTubeが「この端末は暗い設定」とクッキーに覚え、次に開く一覧まで黒くなる
        let d = Flick(); d.cancelsTouchesInView = false; d.delaysTouchesEnded = false; addGestureRecognizer(d)
        d.may = { [weak self] in self.map { $0.isOpen && $0.current?.busy == false } ?? false }
        d.on = { [weak self] in self?.pulled($0, $1, $2) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); if off == 0 { place() } }

    // MARK: 開く・閉じる
    /// id が nil なら、おすすめの続きから
    func open(_ id: String?, fromList list: Bool = false) {
        fromList = list; isOpen = true; isHidden = false; asleep = false
        if let id, !(ids.indices.contains(at) && ids[at] == id) { ids = [id]; at = 0; off = 0; tries = 0; begged = -.infinity; for s in slots where s.scout { s.scout = false; s.id = "-" } }   // 前の動画の続きを頼んでいた分は、もう使わない
        fill(); place(); focus()
    }
    /// 見る前に、1本目だけ用意しておく
    func warm() { guard slots.isEmpty else { return }; fill(); focus() }
    func close() { guard isOpen else { return }; calm?.cancel(); calm = nil; isOpen = false; isHidden = true; off = 0; focus(); trim() }
    func pause(_ yes: Bool) { asleep = yes; focus() }
    func lean() { most = 2; trim() }
    func clear() { slots.forEach { drop?($0.tab); $0.web.removeFromSuperview() }; slots = []; ids = []; at = 0 }
    /// 見終わった側のページを手放す
    private func trim() { for s in slots where !(ids.indices.contains(at) && s.id == ids[at]) && !(ids.indices.contains(at + 1) && s.id == ids[at + 1]) && !ids.isEmpty { drop?(s.tab); s.web.removeFromSuperview(); slots.removeAll { $0 === s } } }
    func has(_ w: WKWebView) -> Bool { slots.contains { $0.web === w } }
    func finished(_ w: WKWebView) { if let s = slots.first(where: { $0.web === w }) { tell(s) } }
    /// ページが落ちたら、その1枚だけ作り直す
    func died(_ w: WKWebView) { guard let s = slots.first(where: { $0.web === w }) else { return }; drop?(s.tab); w.removeFromSuperview(); slots.removeAll { $0 === s }; if isOpen { fill(); place(); focus() } }

    // MARK: 3本の受け持ち
    private func fill() {
        if calm != nil, current?.id == (ids.indices.contains(at) ? ids[at] : "") { return }
        if ids.isEmpty { if slots.isEmpty { load(add(), "") }; return }
        let ready = current?.can == true && current?.id == ids[at]
        // 今の1本が映るまでは、ほかを読み込まない。次が済んでから、前へ戻る分を用意する
        var want = [at]; if ready, at + 1 < ids.count { want.append(at + 1); if at > 0, most > 2, slots.contains(where: { $0.id == ids[at + 1] && $0.can }) { want.append(at - 1) } }
        let keep = Set([at, at + 1, at - 1].filter(ids.indices.contains).map { ids[$0] })
        for i in want where !slots.contains(where: { $0.id == ids[i] }) {
            // ページの中で次の動画へ移ると、YouTubeはその1本しか送ってこない(続きの番号は、住所から開いたときにだけ届く)。残りが少なくなったら、見る前の1枚を住所から開き直して、続きをもらっておく。
            // これをしないと、最初に届いた9本ほどで行き止まりになり、払えなくなる(2026-12-29に本物で確かめた。開き直しは6本に1度ほど)
            let whole = i > at && ids.count - i < 4
            if let s = slots.first(where: { !keep.contains($0.id) }) { load(s, ids[i], whole: whole) }
            else if slots.count < most { load(add(), ids[i]) }
            else if i >= at, let s = slots.first(where: { $0.id != ids[at] && (at + 1 >= ids.count || $0.id != ids[at + 1]) }) { load(s, ids[i], whole: whole) }
        }
        if ready, at + 1 >= ids.count { beg() }
    }
    /// 続きの番号が1つもないとき(一覧から選んだ1本をページの中で開いた直後や、続きが届かなかったとき): 裏の1枚で同じ動画を住所から開き、続きの番号をもらう。それでも届かなければ、次はおすすめを最初から開いて、そこで始まった1本を続きにする
    private func beg() {
        guard isOpen, !ids.isEmpty, at + 1 >= ids.count, CACurrentMediaTime() - begged > 8, let s = slots.first(where: { $0 !== current }) ?? (slots.count < most ? add() : nil) else { return }
        begged = CACurrentMediaTime(); tries += 1; if tries > 1 { Trail.shared.note("ショートの続きが届かない \(tries)") }
        load(s, "", whole: true, from: tries % 2 == 1 ? ids[at] : ""); s.scout = true; place()
        if tries < 6 { Task { [weak self] in try? await Task.sleep(for: .seconds(9)); self?.beg() } }   // 届いていれば、何もしない
    }
    private func add() -> Slot {
        weak var me: Slot?; let t = make { [weak self] d in if let s = me { self?.heard(s, d) } }; let s = Slot(t); me = s; slots.append(s)
        s.web.isOpaque = false; s.web.backgroundColor = .black; s.web.scrollView.backgroundColor = .black; s.web.scrollView.contentInsetAdjustmentBehavior = .never; s.web.scrollView.bounces = false; s.web.allowsLinkPreview = false; t.free = false; s.web.allowsBackForwardNavigationGestures = false
        s.web.frame = CGRect(x: (bounds.width - wide) / 2, y: 0, width: wide, height: bounds.height); addSubview(s.web); s.web.addSubview(s.medal); return s
    }
    /// whole: ページの中で移らず、住所から開き直す(続きの番号が届く)。from: 番号を決めないまま、この動画の続きをもらうとき
    private func load(_ s: Slot, _ id: String, whole: Bool = false, from: String? = nil) {
        let first = whole || s.web.url == nil; s.id = id; s.seen = false; s.can = false; s.busy = false; s.asked = false; s.scout = false; s.web.still(true); s.web.scrollView.alpha = 0; s.medal.startAnimating()
        guard first, let u = URL(string: "https://m.youtube.com/shorts/\(from ?? id)#nfreel") else { send(s); return }
        if s.web.url?.path == u.path { s.web.reload() } else { s.web.load(URLRequest(url: u)) }   // 同じ住所をもう一度開いても、#の違いだけなら読み直してくれない
    }
    /// ページの幅。iPadでは、縦長の動画がそのまま収まる幅にして、真ん中に出す(左右は黒)
    private var wide: CGFloat { Pad.on ? min(bounds.width, max(360, (bounds.height * 9 / 16).rounded())) : bounds.width }
    private func place() {
        let h = bounds.height, w = wide
        for s in slots {
            let i = ids.firstIndex(of: s.id) ?? (ids.isEmpty ? at : at + 9); let near = abs(i - at) <= 1
            // 次の1本は画面のすぐ下に置く。隠すと、ページが裏に回ったと思って読み込みを止める
            s.web.bounds = CGRect(x: 0, y: 0, width: w, height: h); s.web.center = CGPoint(x: bounds.width / 2, y: h / 2 + (near ? CGFloat(i - at) * (h + 8) : h * 3) + off); s.medal.center = CGPoint(x: w / 2, y: h / 2)
        }
    }
    private func focus() { let c = current; for s in slots { tell(s) }; if isOpen, let c { onTurn?(c.tab); if !asleep { watch(c) } } }
    /// 8秒たっても映らないときは、1度だけ読み直す
    private func watch(_ s: Slot) {
        guard !s.can, !s.asked else { return }; s.asked = true; let id = s.id
        Task { [weak self, weak s] in try? await Task.sleep(for: .seconds(8)); guard let self, let s, self.isOpen, !self.asleep, s === self.current, !s.can, id.isEmpty || s.id == id else { return }
            s.web.reload() }
    }
    private func tell(_ s: Slot) { let on = isOpen && !asleep && s === current; s.web.still(!on) { [weak self, weak s] in if let s { self?.send(s) } } }   // 止めているのが解けてから、再生を頼む
    private func send(_ s: Slot) {
        let on = isOpen && !asleep && s === current
        Task { _ = try? await s.web.callAsyncJavaScript("dispatchEvent(new CustomEvent('nf-reel', { detail: { on, mute, id, list } }))", arguments: ["on": on, "mute": mute, "id": s.id, "list": fromList], contentWorld: .page) }
    }

    // MARK: ページからの知らせ
    private func heard(_ s: Slot, _ d: [String: Any]) {
        if let m = d["mute"] as? Bool { if s === current { mute = m }; return }
        if let u = d["away"] as? String { if s === current { if let r = u.range(of: #"^(https://(m|www)\.youtube\.com)?/shorts/[\w-]{11}"#, options: .regularExpression) { open(String(u[r].suffix(11)), fromList: fromList) } else { onAway?(u) } }; return }
        if d["find"] != nil { if s === current { onFind?() }; return }
        if let q = d["seq"] as? [String] { if ids.isEmpty || s.id.isEmpty || ids.contains(s.id) { grow(q) }; return }
        guard d["reel"] != nil else { return }; let v = d["v"] as? String ?? ""
        if s.id.isEmpty, v.count == 11 {
            if s.scout { guard !ids.contains(v) else { return }; s.scout = false; s.id = v; ids.append(v); place() }
            else { s.id = v; let more = ids.filter { $0 != v }; ids = [v] + more; at = 0 }
            // 番号なしの住所で開くと、番号が決まったあとに動画の読み込みが止まることがある。番号つきの住所に変わったところで読み直すほうが早い
            if d["can"] as? Bool != true { s.web.reload(); return } }
        guard v == s.id else { return }
        s.busy = d["busy"] as? Bool == true; let could = s.can; s.can = d["can"] as? Bool == true || could
        if !s.seen, d["face"] as? Bool == true || s.can { s.seen = true; s.medal.stopAnimating(); s.web.scrollView.alpha = 1 }
        if s.can != could { if isOpen { fill(); place() }; if s === current { tell(s) } }
    }
    private func grow(_ q: [String]) { let n = ids.count; var had = Set(ids); for i in q where i.count == 11 && had.insert(i).inserted { ids.append(i) }; if ids.count > n { tries = 0; begged = -.infinity }; if isOpen { fill(); place() } }

    // MARK: 払う
    private func pulled(_ s: Drag.Step, _ y: CGFloat, _ v: CGFloat) {
        let h = max(1, bounds.height)
        switch s {
        case .began: slots.forEach { $0.web.layer.removeAllAnimations() }; current?.web.scrollView.panGestureRecognizer.isEnabled = false; tick.prepare()
        case .moved: off = y; if (y < 0 && !ids.indices.contains(at + 1)) || (y > 0 && at == 0) { off = y * 0.3 }; place()
        case .ended, .stopped:
            slots.forEach { $0.web.scrollView.panGestureRecognizer.isEnabled = true }
            var to = at; if s == .ended { if off < -h * 0.22 && v < 200 || v < -350 && off < 0 { to = at + 1 } else if off > h * 0.22 && v > -200 || v > 350 && off > 0 { to = at - 1 } }
            if !ids.indices.contains(to) { if to > at { later(beg: true) }; to = at }; turn(to, v)
        }
    }
    /// 滑っているあいだは次の用意を始めない(動きと再生の始まりを先にする)
    private func later(beg more: Bool = false) { calm?.cancel(); calm = Task { [weak self] in try? await Task.sleep(for: .milliseconds(600)); guard !Task.isCancelled, let self else { return }; self.calm = nil; if self.isOpen { self.fill(); if more { self.beg() }; self.place() } } }
    private func turn(_ to: Int, _ v: CGFloat) {
        let h = bounds.height + 8, moved = to != at
        if moved { off += CGFloat(to - at) * h; at = to; if slots.contains(where: { $0.id == ids[at] }) { later() } else { fill() }; focus() }
        place()   // 基準を新しい1本に置き直す(見た目の位置は変わらない)
        let left = off; off = 0
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.01 : 0.34, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: min(12, abs(v) / max(1, abs(left))), options: [.allowUserInteraction, .beginFromCurrentState]) { self.place() }
    }
    #if DEBUG
    var debugState: String { "at=\(at) ids=\(ids.count) " + slots.map { "[\($0.id) \($0.can ? "済" : "-") \($0.busy ? "窓" : "")]" }.joined() }
    func debugTurn(_ n: Int) -> Bool { guard ids.indices.contains(at + n) else { if n > 0 { beg() }; return false }; turn(at + n, n > 0 ? -1500 : 1500); return true }
    var debugLeft: Int { ids.count - 1 - at }
    #endif
}

/// 上下に払う指を見るだけの係。Web画面がページの返事を待っていても、指に付いてくる
final class Flick: UIGestureRecognizer {
    var may: (() -> Bool)?, on: ((Drag.Step, CGFloat, CGFloat) -> Void)?
    private var from: CGPoint?, live = false, last: (CGFloat, TimeInterval) = (0, 0), speed: CGFloat = 0
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) {
        guard let t = ts.first, from == nil, (e.allTouches?.count ?? 1) == 1, may?() == true else { if live { live = false; on?(.stopped, 0, 0) }; from = nil; return }
        from = t.location(in: view); speed = 0
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) {
        guard let a = from, let t = ts.first else { return }; let q = t.location(in: view), y = q.y - a.y, x = abs(q.x - a.x)
        if !live { if x > 12, x > abs(y) { from = nil; return }; guard abs(y) > 10, abs(y) > x * 1.2, may?() == true else { return }; live = true; last = (q.y, t.timestamp); from = q; on?(.began, 0, 0); return }
        let d = t.timestamp - last.1; if d > 0 { speed = speed * 0.4 + (q.y - last.0) / d * 0.6 }; last = (q.y, t.timestamp); on?(.moved, y, 0)
    }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent) { let l = live, v = (ts.first?.timestamp ?? 0) - last.1 > 0.1 ? 0 : speed; done(); if l { on?(.ended, 0, v) } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent) { let l = live; done(); if l { on?(.stopped, 0, 0) } }
    private func done() { from = nil; live = false; state = .failed }
    override func reset() { super.reset(); if live { live = false; on?(.stopped, 0, 0) }; from = nil }
}

extension WKWebView {
    private static var key: UInt8 = 0
    /// 音と動画を止める・解く。WebKitは止めた回数を数えていて、2度止めると1度では解けないので、変わったときだけ伝える
    func still(_ yes: Bool, _ done: (() -> Void)? = nil) {
        guard (objc_getAssociatedObject(self, &Self.key) as? Bool ?? false) != yes else { done?(); return }
        objc_setAssociatedObject(self, &Self.key, yes, .OBJC_ASSOCIATION_RETAIN_NONATOMIC); setAllMediaPlaybackSuspended(yes) { MainActor.assumeIsolated { done?() } }
    }
}
