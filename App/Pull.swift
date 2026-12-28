import UIKit
import WebKit

/// 引っ張って読み直す動き。引いた分だけ灰色の輪の線がのび、離すと、その位置から一覧が止まる所まで1つの動きで戻る。新しい中身がそろうと、その場で入れ替えてから、一覧が上へ戻る。
/// 動きはぜんぶiPhone側で描くので、ページが読み込みで忙しくても引っかからない。インスタ・YouTube・Xで同じものを使う
@MainActor final class Pull: NSObject {
    static let hold: CGFloat = 56, need: CGFloat = 76
    private let web: WKWebView   // 片付ける順番で先に消えていることがないよう、しっかり持っておく(Web画面からこちらへは弱くつながるだけなので、輪にはならない)
    private let den = UIView(), ring = Ring(), tap = UIImpactFeedbackGenerator(style: .light)   // den: 一覧の上に空いたすき間。輪はこの中だけに見え、一覧が戻ると一緒に隠れる
    private var look: NSKeyValueObservation?, armed = false, since = 0.0, leaf: UIView?, leafY: CGFloat = 0, sole: UIView?
    private(set) var busy = false
    var top: CGFloat = 0   // Web画面の上のうち、アプリの帯で隠れている高さ。輪はこの下に出す
    var foot: CGFloat = 0   // Web画面の下のうち、いつも同じ場所に出ている段(Xのメニュー)の高さ。一覧を下げても、ここは動かさない
    var frozen = true   // 読み直すあいだ、今の一覧の写しを出しておくか。中身だけが入れ替わるXでは出さない(そのまま触れるように)
    var onPull: (() -> Void)?, may: (() -> Bool)?
    init(_ w: WKWebView) {
        web = w; super.init(); w.scrollView.alwaysBounceVertical = true
        den.clipsToBounds = true; den.isUserInteractionEnabled = false; den.isHidden = true; den.addSubview(ring); w.insertSubview(den, aboveSubview: w.scrollView)
        look = w.scrollView.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
        w.scrollView.panGestureRecognizer.addTarget(self, action: #selector(panned))
    }
    private var rest: CGFloat { -web.scrollView.adjustedContentInset.top }
    private var calm: Bool { UIAccessibility.isReduceMotionEnabled }
    /// すき間の高さに合わせて、輪の場所を決める。輪は一覧のすぐ上に付いて下りてきて、開ききったら真ん中に残る
    private func gap(_ y: CGFloat) {
        den.frame = CGRect(x: 0, y: top, width: web.bounds.width, height: max(0, y)); ring.center = CGPoint(x: web.bounds.midX, y: y < Self.hold ? y - Self.hold / 2 : y / 2)
    }
    private func moved() {
        let s = web.scrollView, y = rest - s.contentOffset.y
        if busy || rising { if busy, y > 0.5, !s.isTracking, CACurrentMediaTime() - since < 0.2 { s.contentOffset.y = rest }; return }   // 離した直後のはね返りは、こちらの動きに任せる
        guard y > 0.5, may?() != false else { if !den.isHidden { den.isHidden = true; bare() }; armed = false; return }
        #if DEBUG
        spy()
        #endif
        if den.isHidden { den.isHidden = false; ring.reset() }; if sole == nil, s.isTracking { shoe(y) }
        gap(y); ring.fill = (y - 16) / (Self.need - 16); guard s.isTracking else { return }
        if y > Self.need * 0.5, !armed { tap.prepare() }
        if y >= Self.need, !armed { armed = true; tap.impactOccurred() } else if y < Self.need * 0.85 { armed = false }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard g.state == .ended, armed, !busy else { return }
        settle(max(0, rest - web.scrollView.contentOffset.y), g.velocity(in: web).y); onPull?()
    }
    // MARK: 一番上へ流れて戻る
    private(set) var rising = false
    private var link: CADisplayLink?, path = (from: CGFloat(0), to: CGFloat(0), start: 0.0, time: 0.0), sheet: UIView?, shot: UIView?, landed: CheckedContinuation<Bool, Never>?, floor: CGFloat = 0
    #if DEBUG
    var trace: [CGFloat] = []   // 1コマごとの位置(試験で見る)
    // -finger : 一覧がどれだけ下がって見えているかを、1コマごとに書類フォルダの pull.txt に残す(tools/cloud/sim/finger.sh)
    private static let spying = ProcessInfo.processInfo.arguments.contains("-finger"); private var eye: CADisplayLink?, lines: [String] = []
    private func spy() { guard Self.spying, eye == nil else { return }; let l = CADisplayLink(target: self, selector: #selector(seen)); l.add(to: .main, forMode: .common); eye = l }
    @objc private func seen(_ l: CADisplayLink) {
        let s = web.scrollView, y = max(0, rest - s.contentOffset.y) + (s.layer.presentation()?.transform.m42 ?? s.transform.ty), v = leaf.map { leafY + ($0.layer.presentation()?.transform.m42 ?? 0) } ?? y
        lines.append(String(format: "%.4f %@ %.1f %.1f %@", Date().timeIntervalSince1970, web.url?.host ?? "-", y, v, (s.isTracking ? "指" : "") + (busy ? "待" : "") + (rising ? "流" : "") + (leaf != nil ? "写" : "")))
        guard !busy, !rising, !s.isTracking, y < 0.5 else { return }; eye?.invalidate(); eye = nil
        let u = URL.documentsDirectory.appending(path: "pull.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + lines.joined(separator: "\n") + "\n").write(to: u, atomically: true, encoding: .utf8); lines = []
    }
    /// 指で引いたまま止めたところ・離したところを、写真に撮る(試験で見る)
    func debugPull(_ y: CGFloat) { den.isHidden = false; ring.reset(); shoe(0); web.scrollView.contentOffset.y = rest - y; gap(y); ring.fill = (y - 16) / (Self.need - 16) }
    func debugLet() { settle(max(0, rest - web.scrollView.contentOffset.y), 0); onPull?() }
    var debugClean: Bool { den.isHidden && leaf == nil && sole == nil && sheet == nil && web.scrollView.transform == .identity }
    #endif
    /// 一番上まで、速く流れるように戻る。着いたら true(途中で指が触れたら、そこで止めて false)。
    /// ずっと下にいるときは、今の画面の写しを流しながら、本物を上から数画面の所へ移して続きを流す(長い距離をそのまま流すと、描くのが追いつかず真っ白になる)。
    /// into: 着いたところで止まらず、そのまま読み直しの位置まで1つの動きで下げる
    func rise(foot: CGFloat = 0, into: Bool = false) async -> Bool {
        let s = web.scrollView, goal = rest; guard !rising, !busy else { return false }
        guard s.contentOffset.y > goal + 4 else { if into { start() }; return true }
        s.stopScrollingAndZooming(); if calm { s.contentOffset.y = goal; if into { start() }; return true }; rising = true   // はずみで流れているなら、まず止める
        #if DEBUG
        trace = [s.contentOffset.y]; spy()
        #endif
        let h = max(1, web.bounds.height - top - foot), span = h * 2.6; var from = s.contentOffset.y
        if from - goal > span * 1.15 {
            let r = CGRect(x: 0, y: top, width: web.bounds.width, height: h)
            if let v = web.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) {
                let b = UIView(frame: r); b.clipsToBounds = true; b.isUserInteractionEnabled = false; v.frame = b.bounds; b.addSubview(v); web.insertSubview(b, belowSubview: den); sheet = b; shot = v
            }
            from = goal + span; s.contentOffset.y = from; try? await Task.sleep(for: .milliseconds(80))   // そのあいだに、上のほうの投稿を組み立てさせる
        }
        floor = goal; path = (from, into ? goal - Self.hold : goal, CACurrentMediaTime(), 0.3 + 0.28 * min(1, (from - goal) / span) + (into ? 0.08 : 0))
        return await withCheckedContinuation { k in landed = k; let l = CADisplayLink(target: self, selector: #selector(flow)); l.add(to: .main, forMode: .common); link = l }
    }
    @objc private func flow(_ l: CADisplayLink) {
        let s = web.scrollView, k = min(1, max(0, (l.targetTimestamp - path.start) / path.time)), u = pow(k, 0.8), e = u * u * (3 - 2 * u); if s.isTracking { land(false); return }
        let p = path.from + (path.to - path.from) * e, y = max(0, floor - p)
        s.contentOffset.y = max(floor, p); shot?.transform = .init(translationX: 0, y: path.from - p)
        if y > 0 { if den.isHidden { den.isHidden = false; ring.startAnimating(); shoe(0) }; s.transform = .init(translationX: 0, y: y); gap(y) }
        #if DEBUG
        trace.append(s.contentOffset.y)
        #endif
        if k >= 1 { land(true) }
    }
    private func land(_ ok: Bool) {
        link?.invalidate(); link = nil; sheet?.removeFromSuperview(); sheet = nil; shot = nil; rising = false
        if ok, path.to < floor { busy = true; since = CACurrentMediaTime(); if frozen { picture(Self.hold) } }
        else if web.scrollView.transform != .identity { UIView.animate(withDuration: 0.2, delay: 0, options: .allowUserInteraction) { self.web.scrollView.transform = .identity; self.gap(0) } completion: { _ in if !self.busy { self.den.isHidden = true; self.ring.reset(); self.bare() } } }
        landed?.resume(returning: ok); landed = nil
    }

    // MARK: 下げて待つ・戻す
    /// 一番上で、一覧を少し下げて待つ
    func start() {
        guard !busy, !rising else { return }; settle(0, 0)
        #if DEBUG
        spy()
        #endif
    }
    /// 今 y だけ下がっている一覧を、待つ位置へ動かす。はね返りと別々に動かすと2つの動きが重なって見えるので、ここから先はこの動き1つだけにする
    private func settle(_ y: CGFloat, _ speed: CGFloat) {
        let s = web.scrollView, d = Self.hold - y; busy = true; armed = false; since = CACurrentMediaTime(); if sole == nil { shoe(y) }; if frozen { picture(y) }
        if y > 0 { s.stopScrollingAndZooming(); s.contentOffset.y = rest; Task { [weak self] in guard let self, self.busy, !s.isTracking else { return }; s.stopScrollingAndZooming(); if s.contentOffset.y < self.rest { s.contentOffset.y = self.rest } } }
        UIView.performWithoutAnimation { s.transform = .init(translationX: 0, y: y); den.isHidden = false; gap(y) }; ring.startAnimating()
        UIView.animate(withDuration: calm ? 0.01 : 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: abs(d) > 4 ? max(-3, min(6, speed * 0.3 / d)) : 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            s.transform = .init(translationX: 0, y: Self.hold); self.gap(Self.hold); self.leaf?.transform = .init(translationX: 0, y: d)
        }
    }
    /// 今の一覧の写しを、本物の上に重ねる。y は、今下がっている分
    private func picture(_ y: CGFloat) {
        leaf?.superview?.removeFromSuperview(); leaf = nil
        let b = CGRect(x: 0, y: top, width: web.bounds.width, height: web.bounds.height - top - foot), r = CGRect(x: 0, y: top + y, width: b.width, height: b.height - y)
        guard r.height > 1, let v = web.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        let box = UIView(frame: b); box.clipsToBounds = true; v.frame = CGRect(x: 0, y: y, width: r.width, height: r.height); box.addSubview(v); web.insertSubview(box, belowSubview: den); leaf = v; leafY = y
    }
    /// いつも同じ場所に出ている下の段は、写しを置いて動かないように見せる(一覧を下げると、ページごと一緒に下がってしまうため)
    private func shoe(_ y: CGFloat) {
        guard foot > 20, foot < 160, sole == nil else { return }; let h = web.bounds.height, r = CGRect(x: 0, y: h - foot + y, width: web.bounds.width, height: foot - y)
        guard r.height > 20, let v = web.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        v.isUserInteractionEnabled = false; v.frame = CGRect(x: 0, y: h - foot, width: r.width, height: r.height); web.insertSubview(v, belowSubview: den); sole = v
    }
    private func bare() { sole?.removeFromSuperview(); sole = nil }
    /// 読み直すあいだ見せておく、今の一覧の写し
    func freeze() -> UIView? { if leaf == nil { picture(busy ? Self.hold : 0) }; return leaf?.superview }
    /// 新しい中身がそろった。その場で写しから入れ替えて、一覧を元の位置へ戻す。早く済んでも、輪が一瞬で消えてちらつかないように少しだけ待つ
    func finish(_ shot: UIView? = nil, _ done: (() -> Void)? = nil) {
        let l = leaf, up = -leafY; leaf = nil
        guard busy else { UIView.animate(withDuration: 0.2, animations: { shot?.alpha = 0 }) { _ in shot?.removeFromSuperview(); done?() }; return }
        let s = web.scrollView, left = max(0, 0.6 - (CACurrentMediaTime() - since))
        UIView.animate(withDuration: 0.16, delay: left, options: [.curveLinear, .allowUserInteraction]) { shot?.alpha = 0 }
        UIView.animate(withDuration: calm ? 0.01 : 0.4, delay: left + (shot == nil ? 0 : 0.07), usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            s.transform = .identity; l?.transform = .init(translationX: 0, y: up); self.gap(0)
        } completion: { [weak self] _ in
            shot?.removeFromSuperview(); l?.superview?.removeFromSuperview(); guard let self else { return }
            s.transform = .identity; if s.frame != self.web.bounds { s.frame = self.web.bounds }
            self.bare(); self.den.isHidden = true; self.ring.reset(); self.busy = false; done?()
        }
    }
}
