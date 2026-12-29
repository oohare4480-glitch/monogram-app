import UIKit
import WebKit

/// 引っ張って読み直す動き。引いた分だけ灰色の輪の線がのび、離すと、その位置から一覧が止まる所まで1つの動きで戻る。新しい中身がそろうと、その場で入れ替えてから、一覧が上へ戻る。
/// 動きはぜんぶiPhone側で描くので、ページが読み込みで忙しくても引っかからない。インスタ・YouTube・Xで同じものを使う
@MainActor final class Pull: NSObject {
    static let hold: CGFloat = 56, need: CGFloat = 70
    private let web: WKWebView   // 片付ける順番で先に消えていることがないよう、しっかり持っておく(Web画面からこちらへは弱くつながるだけなので、輪にはならない)
    // den: 一覧の上に重ねておく、見えない大きな板。輪・すき間の地の色・動かさない段の写しは、ぜんぶこの中に置く。well: その中の、一覧の上に空くすき間を見せる窓(輪はここだけに見える)。
    // 引いているあいだは、Web画面のすぐ下にある部品を、足さない・外さない・大きさを変えない。すると、iPhoneがWeb画面を並べ直し、引いている一覧を毎コマ元の位置へ戻してしまう
    // (大きさを変えたときは、指に半分も付いてこなかった。試験 #61・#63。段の写しを差し込んだときは、Xの一覧がまったく下がらなかった。#87)
    private let den = UIView(), well = UIView(), fill = UIView(), ring = Ring(), tap = UIImpactFeedbackGenerator(style: .light)
    private var look: NSKeyValueObservation?, armed = false, primed = false, ending = false, since = 0.0, leaf: UIView?, leafY: CGFloat = 0, sole: UIView?, cap: UIView?
    private(set) var busy = false
    var top: CGFloat = 0 { didSet { if top != oldValue, !den.isHidden { well.frame.origin.y = top + hat } } }   // Web画面の上のうち、アプリの帯で隠れている高さ。輪はこの下に出す
    /// 帯のすぐ下で、いつも同じ場所に出ている段(Xの「おすすめ・フォロー中」)の高さ。本物のアプリと同じように、ここは動かさず、その下にすき間を空ける。ページの中の段は一覧と一緒に下がってしまうので、写しを置き、下がった分は地の色(paper)で隠す
    var hat: CGFloat = 0
    /// すき間を埋める地の色。ページごと読み直すと、すき間からページの元の段や真っ白な画面がのぞくので、いつも埋めておく
    var paper: UIColor? { didSet { fill.backgroundColor = paper } }
    var foot: CGFloat = 0   // Web画面の下のうち、いつも同じ場所に出ている段(Xのメニュー)の高さ。一覧を下げても、ここは動かさない
    var knob: CGRect = .zero   // その段の右上に浮いている、投稿のボタン(X)の場所。ここも動かさない
    var frozen = true   // 読み直すあいだ、今の一覧の写しを出しておくか。中身だけが入れ替わるXでは出さない(そのまま触れるように)
    var onPull: (() -> Void)?, may: (() -> Bool)?
    init(_ w: WKWebView) {
        web = w; super.init(); w.scrollView.alwaysBounceVertical = true
        den.frame = w.bounds; den.autoresizingMask = [.flexibleWidth, .flexibleHeight]; den.isUserInteractionEnabled = false; den.isHidden = true; well.clipsToBounds = true; fill.isHidden = true; well.addSubview(fill); well.addSubview(ring); den.addSubview(well); w.insertSubview(den, aboveSubview: w.scrollView)
        look = w.scrollView.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
        w.scrollView.panGestureRecognizer.addTarget(self, action: #selector(panned))
    }
    private var rest: CGFloat { -web.scrollView.adjustedContentInset.top }
    private var calm: Bool { UIAccessibility.isReduceMotionEnabled }
    // MARK: ずらす
    /// 一覧の中身を、今どれだけ下へずらしているか。Web画面の部品そのものは動かさず、中身の絵だけをずらす(部品を動かしても、iPhoneがWeb画面を並べ直すたびに元の場所へ戻され、待つあいだ輪が投稿に重なっていた。試験 #63)
    private var shift: CGFloat = 0, runs = 0, hush = false
    private var bed: CALayer { web.scrollView.layer }
    private func slip(_ y: CGFloat) { shift = y; CATransaction.begin(); CATransaction.setDisableActions(true); bed.sublayerTransform = y == 0 ? CATransform3DIdentity : CATransform3DMakeTranslation(0, y, 0); CATransaction.commit() }
    /// いま画面に出ている、一覧の下がり具合。写しは画面に出ている絵から作るので、切り取る場所もこれに合わせる(合わせないと、貼った瞬間に少しずれて見える)
    private var shown: CGFloat { let p = bed.presentation() ?? bed; return max(0, rest - p.bounds.origin.y) + p.sublayerTransform.m42 }
    /// 一覧・写し・輪を、同じばねで一緒に、一覧の下がりが to になる所まで動かす。動きはiPhoneの描く係が受け持つので、アプリやページが忙しくても引っかからない。
    /// speed は、離した瞬間に一覧が動いていた速さ。そのまま引き継ぐので、勢いよく引いて離すと、少し行き過ぎてから戻る。前の動きの途中で呼んでも、前の動きに足すだけなので、速さが急に変わらない
    private func glide(_ to: CGFloat, speed: CGFloat = 0, delay: Double = 0, _ done: @escaping () -> Void = {}) {
        let far = to - shift, was = ring.center.y, low = fill.center.y; runs += 1; let key = "glide\(runs)"
        func run(_ l: CALayer, _ path: String, _ d: CGFloat) {
            guard !calm, abs(d) > 0.1 else { return }; let a = CASpringAnimation(keyPath: path); a.mass = 1; a.stiffness = 330; a.damping = 2 * sqrt(330); a.isAdditive = true
            a.fromValue = -d; a.toValue = 0; a.initialVelocity = abs(far) > 1 ? speed / far : 0; a.duration = a.settlingDuration
            a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) + delay; a.fillMode = .backwards; l.add(a, forKey: key)   // 始まりの時刻を決めておく。決めないと、描く係に届くまでの1コマだけ、動き終わった所が見えることがある(試験 #66・#255)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true); CATransaction.setCompletionBlock(done)
        run(bed, "sublayerTransform.translation.y", far); if let v = leaf { run(v.layer, "transform.translation.y", far); v.transform = v.transform.translatedBy(x: 0, y: far) }
        gap(to); run(ring.layer, "position.y", ring.center.y - was); if !fill.isHidden { run(fill.layer, "position.y", fill.center.y - low) }; slip(to); CATransaction.commit(); if to == 0 { tell() }
    }
    /// 一覧を元の位置へ戻したことを、Web画面に知らせる。Web画面は、一覧が送られたときや大きさが変わったときにしか「見えている範囲」を測り直さない。
    /// 下げて待つあいだに測った範囲(下げたぶん短い)のままだと、いつも下に出ている段(Xのメニュー)が、次に送るまで上にずれたまま残ることがある(試験 #131)。1だけ送って、すぐ戻す
    private func tell() { let s = web.scrollView; guard !s.isTracking, !s.isDecelerating else { return }; let o = s.contentOffset; hush = true; s.contentOffset.y = o.y + 1; s.contentOffset = o; hush = false }
    /// 一覧の下がりに合わせて、輪の場所を決める。輪は一覧のすぐ上に付いて下りてきて、開ききったら真ん中に残る
    private func gap(_ y: CGFloat) { let x = web.bounds.midX; ring.center = CGPoint(x: x, y: y < Self.hold ? y - Self.hold / 2 : y / 2); if !fill.isHidden { fill.center = CGPoint(x: x, y: y - fill.bounds.height / 2) } }
    private func open() {
        if den.frame != web.bounds { den.frame = web.bounds }; let r = CGRect(x: 0, y: top + hat, width: web.bounds.width, height: Self.hold * 5); if well.frame != r { well.frame = r }; den.isHidden = false
        fill.isHidden = paper == nil; fill.bounds = CGRect(origin: .zero, size: r.size)
    }
    private func moved() {
        if web.window != nil { TextReader.stir(); Flow.shared.stir() }; if hush { return }; let s = web.scrollView, y = rest - s.contentOffset.y
        #if DEBUG
        // 指で引いている途中なのに、だれかが一覧を元の位置へ戻した: だれなのかを残す
        if Self.spying { if s.isTracking, !busy, !rising, was > 6, y < 0.5 { undone += 1; if undone < 3 { lines.append("戻された " + Thread.callStackSymbols.dropFirst(2).prefix(26).map { $0.split(separator: " ").dropFirst(3).prefix(3).joined(separator: " ") }.joined(separator: " < ")) } else { lines.append("戻された") } }; was = s.isTracking && !busy && !rising ? y : 0 }
        #endif
        if busy || rising {
            if busy, y > 0.5, !s.isTracking, CACurrentMediaTime() - since < 0.2 { s.contentOffset.y = rest }   // 離した直後のはね返りは、こちらの動きに任せる
            else if busy, !ending {   // 待っているあいだに送られたら、輪も一覧と一緒に上へ行く
                ring.center.y = Self.hold / 2 + (y > 0 ? y / 2 : y); if !fill.isHidden { fill.center.y = Self.hold + y - fill.bounds.height / 2 }
                if y < -24, let c = cap { cap = nil; UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { c.alpha = 0 } completion: { _ in c.removeFromSuperview() } }   // 送ると、ページの段は引っ込む
            }
            return
        }
        guard y > 0.5, may?() != false else { if !den.isHidden { den.isHidden = true; bare() }; armed = false; primed = false; return }
        #if DEBUG
        spy()
        #endif
        if den.isHidden { open(); ring.reset() }; if s.isTracking, (foot > 20 && sole == nil) || (hat > 20 && cap == nil) { shoe() }
        gap(y); ring.fill = (y - 16) / (Self.need - 16); guard s.isTracking else { return }
        if y > Self.need * 0.5, !primed { primed = true; tap.prepare() }
        if y >= Self.need, !armed { armed = true; tap.impactOccurred() } else if y < Self.need * 0.85 { armed = false }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard g.state == .ended, armed, !busy else { return }
        settle(max(0, rest - web.scrollView.contentOffset.y), max(-700, min(700, g.velocity(in: web).y * 0.46))); onPull?()   // 引いているあいだの一覧は、指の半分くらいの速さで動く
    }
    // MARK: 一番上へ流れて戻る
    private(set) var rising = false
    /// 一覧が動いている最中か(指で送っている・滑っている・読み直して下がっている・一番上へ戻っている)
    var moving: Bool { let s = web.scrollView; return busy || rising || s.isTracking || s.isDragging || s.isDecelerating }
    private var link: CADisplayLink?, path = (from: CGFloat(0), to: CGFloat(0), start: 0.0, time: 0.0), sheet: UIView?, shot: UIView?, landed: CheckedContinuation<Bool, Never>?, floor: CGFloat = 0
    #if DEBUG
    var trace: [CGFloat] = []   // 1コマごとの位置(試験で見る)
    // -finger : 一覧がどれだけ下がって見えているかを、1コマごとに書類フォルダの pull.txt に残す(tools/cloud/sim/finger.sh)
    private static let spying = ProcessInfo.processInfo.arguments.contains("-finger"); private var eye: CADisplayLink?, lines: [String] = [], was: CGFloat = 0, undone = 0
    private func spy() { guard Self.spying, eye == nil else { return }; let l = CADisplayLink(target: self, selector: #selector(seen)); l.add(to: .main, forMode: .common); eye = l }
    @objc private func seen(_ l: CADisplayLink) {
        let s = web.scrollView, y = shown, v = leaf.map { leafY + ($0.layer.presentation()?.transform.m42 ?? 0) } ?? y
        // 最後の2つは、指そのものが動いた分(一覧が指に付いてきているかを見る)と、下がる所の上の端が画面のどこか(録画から位置を測る)
        lines.append(String(format: "%.4f %@ %.1f %.1f %@ %.0f %.0f", Date().timeIntervalSince1970, web.url?.host ?? "-", y, v, "・" + (s.isTracking ? "指" : "") + (busy ? "待" : "") + (rising ? "流" : "") + (leaf != nil ? "写" : ""), s.isTracking ? s.panGestureRecognizer.translation(in: web).y : 0, web.convert(CGPoint(x: 0, y: top + hat), to: nil).y))
        guard !busy, !rising, !s.isTracking, y < 0.5 else { return }; eye?.invalidate(); eye = nil
        let u = URL.documentsDirectory.appending(path: "pull.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + lines.joined(separator: "\n") + "\n--\n").write(to: u, atomically: true, encoding: .utf8); lines = []
    }
    /// 指で引いたまま止めたところ・離したところを、写真に撮る(試験で見る)
    func debugPull(_ y: CGFloat) { open(); ring.reset(); shoe(); web.scrollView.contentOffset.y = rest - y; gap(y); ring.fill = (y - 16) / (Self.need - 16) }
    static var debugStay = false   // 待っているところを写真に撮り終わるまで、戻るのを待たせる
    func debugLet() { settle(max(0, rest - web.scrollView.contentOffset.y), 0); onPull?() }
    func debugTell() { tell() }   // 下げて待つあいだに、Web画面が見えている範囲を測り直すことがある。それを、わざと起こす
    var debugClean: Bool { den.isHidden && leaf == nil && sole == nil && cap == nil && sheet == nil && shift == 0 && CATransform3DIsIdentity(bed.sublayerTransform) && !busy }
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
        if y > 0 { if den.isHidden { open(); ring.startAnimating(); shoe() }; slip(y); gap(y) }
        #if DEBUG
        trace.append(s.contentOffset.y)
        #endif
        if k >= 1 { land(true) }
    }
    private func land(_ ok: Bool) {
        link?.invalidate(); link = nil; sheet?.removeFromSuperview(); sheet = nil; shot = nil; rising = false
        if ok, path.to < floor { busy = true; since = CACurrentMediaTime(); if frozen { picture(Self.hold) }; Task { [weak self] in try? await Task.sleep(for: .milliseconds(300)); self?.recap() } }
        else if shift > 0 { glide(0) { [weak self] in guard let self, !self.busy, !self.rising else { return }; self.den.isHidden = true; self.ring.reset(); self.bare(); self.tell() } }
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
        let s = web.scrollView; busy = true; ending = false; armed = false; primed = false; since = CACurrentMediaTime(); shoe(); if frozen { picture(y) }
        if y > 0 { s.stopScrollingAndZooming(); s.contentOffset.y = rest; Task { [weak self] in guard let self, self.busy, !s.isTracking else { return }; s.stopScrollingAndZooming(); if s.contentOffset.y < self.rest { s.contentOffset.y = self.rest } } }
        open(); slip(y); gap(y); ring.startAnimating(); glide(Self.hold, speed: speed)
    }
    /// 今の一覧の写しを、本物の上に重ねる。y は、今下がっている分
    private func picture(_ y: CGFloat) {
        leaf?.superview?.removeFromSuperview(); leaf = nil; let on = shown
        let b = CGRect(x: 0, y: top, width: web.bounds.width, height: web.bounds.height - top - foot), r = CGRect(x: 0, y: top + on, width: b.width, height: b.height - on)
        guard r.height > 1, let v = web.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        let box = UIView(frame: b); box.clipsToBounds = true; v.frame = CGRect(x: 0, y: y, width: r.width, height: r.height); box.addSubview(v); web.insertSubview(box, belowSubview: den); leaf = v; leafY = y
    }
    /// いつも同じ場所に出ている上と下の段は、写しを置いて動かないように見せる(一覧を下げると、ページごと一緒に下がってしまうため)
    private func shoe() {
        let h = web.bounds.height, w = web.bounds.width, on = shown
        /// 画面の from から tall の分を写し、いつもの場所(y から high の分)に置く。段そのものが少し透けていることがあるので、地の色を敷く
        func lay(_ from: CGFloat, _ tall: CGFloat, at y: CGFloat, _ high: CGFloat) -> UIView? {
            guard let v = web.resizableSnapshotView(from: CGRect(x: 0, y: from, width: w, height: tall), afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
            let b = UIView(frame: CGRect(x: 0, y: y, width: w, height: high)); b.isUserInteractionEnabled = false; b.clipsToBounds = true; b.backgroundColor = paper; v.frame = CGRect(x: 0, y: 0, width: w, height: tall); b.addSubview(v); den.addSubview(b); return b
        }
        if foot > 20, foot < 160, sole == nil, foot - on > 20 {
            // 右下に投稿のボタンが浮いていれば、その柱の分だけ上まで写す(写さないと、ボタンだけが一覧と一緒に下がって、メニューの後ろへ沈む)
            let k = knob.height > 20 && knob.maxY < h - foot + 5 ? min(140, h - foot - knob.minY) : 0, f = foot + k; sole = lay(h - f + on, f - on, at: h - f, f)
            if k > 0, let b = sole {
                let p = UIBezierPath(rect: CGRect(x: 0, y: k, width: w, height: foot)), m = CAShapeLayer(), r = knob.width / 2
                p.append(UIBezierPath(roundedRect: CGRect(x: knob.minX, y: 0, width: knob.width, height: k), byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: r, height: r))); m.path = p.cgPath; b.layer.mask = m
            }
        }
        if hat > 20, hat < 90, cap == nil { cap = lay(top + on, hat, at: top, hat) }
    }
    /// 下から流れて戻ったときは、上の段(送っているあいだは引っ込んでいる)が、まだ出てくる途中の写しになっていることがある。出そろったころに撮り直して、上に重ねる。今の段は fill の下に隠れているので、一覧だけから撮る
    private func recap() {
        let s = web.scrollView; guard busy, !ending, let c = cap, abs(s.contentOffset.y - rest) < 1 else { return }; let r = CGRect(x: 0, y: s.contentOffset.y + top + shown, width: c.bounds.width, height: c.bounds.height)
        guard let v = s.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        v.frame = c.bounds; v.alpha = 0; c.addSubview(v); UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { v.alpha = 1 }
    }
    private func bare() { sole?.removeFromSuperview(); sole = nil; cap?.removeFromSuperview(); cap = nil }
    /// iPadの向きや窓の大きさが変わるとき。前の大きさの写しはしまい、待っている途中なら、大きさが決まってから輪の場所を合わせ直す
    func turned() { if rising { land(false) }; leaf?.superview?.isHidden = true; bare() }
    func fitted() { guard !den.isHidden else { return }; open(); gap(shift) }
    /// 読み直すあいだ見せておく、今の一覧の写し
    func freeze() -> UIView? { if leaf == nil { picture(busy ? Self.hold : 0) }; return leaf?.superview }
    /// 新しい中身がそろった。その場で写しから入れ替えて、一覧を元の位置へ戻す。早く済んでも、輪が一瞬で消えてちらつかないように少しだけ待つ
    func finish(_ shot: UIView? = nil, _ done: (() -> Void)? = nil) {
        #if DEBUG
        if Self.debugStay { Task { while Self.debugStay { try? await Task.sleep(for: .milliseconds(100)) }; finish(shot, done) }; return }
        #endif
        let l = leaf; guard busy else { leaf = nil; UIView.animate(withDuration: 0.2, animations: { shot?.alpha = 0 }) { _ in shot?.removeFromSuperview(); done?() }; return }
        guard !ending else { return }; ending = true; let s = web.scrollView, left = max(0, 0.6 - (CACurrentMediaTime() - since))
        // 待っているあいだに送られていたら、その分は戻さない(読んでいる所を動かさない)
        if shot == nil, !s.isTracking, !s.isDecelerating { let k = min(shift, max(0, s.contentOffset.y - rest)); if k > 0 { s.contentOffset.y -= k; slip(shift - k) } }
        UIView.animate(withDuration: 0.16, delay: left, options: [.curveLinear, .allowUserInteraction]) { shot?.alpha = 0 }
        // 下のメニューの写しは、一覧が戻りきるころに、うすくして外す。新しいXのメニューは浮いていて、まわりに投稿が見えるので、いきなり外すと、その投稿だけが急に替わって見えた
        if let b = sole, !calm { UIView.animate(withDuration: 0.16, delay: left + 0.32, options: [.curveLinear, .allowUserInteraction]) { b.alpha = 0 } }
        glide(0, delay: left + (shot == nil ? 0 : 0.07)) { [weak self] in
            shot?.removeFromSuperview(); l?.superview?.removeFromSuperview(); guard let self else { done?(); return }
            self.leaf = nil; self.bare(); self.den.isHidden = true; self.ring.reset(); self.ending = false; self.busy = false; self.tell(); done?()
        }
    }
}
