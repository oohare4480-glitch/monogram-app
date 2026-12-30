import UIKit
import WebKit

/// YouTube・インスタ・X を横に並べる。横に払うと、札をめくるように切り替わる。上の段(ロゴのところ)は pan、画面のほかの場所は sweep(App/Sweep.swift)が見て、動かし方は同じ。
/// 動かすのは画面の写し(1枚の絵)だけ。本物のWeb画面は動画や読み込みで重く、指に合わせて動かすと引っかかるので、写しの裏でじっとさせておく
final class Deck: UIViewController, UIGestureRecognizerDelegate {
    private let home = Browser(), tick = UISelectionFeedbackGenerator()
    private let stage = UIView(), cap = UIView(), strip = Strip()   // 写しを並べる台と、そのあいだ上の段を覆う帯
    private var sites: [Int: Site] = [:], at = 1, awake = 1, calls: [Double] = [], start: CGFloat = 1, pos: CGFloat = 1, moving = false, turn = 0, spent: [Double] = []   // spent: 払い始めにかかった時間(試験で見る)
    private var cards: [Int: UIView] = [:], looks: [Int: UIView] = [:]   // looks: 最後に見たときの写し。次に戻るとき、めくっているあいだ見せる
    private lazy var pan = Dash(target: self, action: #selector(panned)); private lazy var sweep = Sweep(target: self, action: #selector(panned)); private var typing = false   // typing: キーボードが出ている
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; LastScreen.begin(); add(home); Task { await LastScreen.warm(dark: traitCollection.userInterfaceStyle == .dark, scale: UIScreen.main.scale) }
        stage.backgroundColor = .black; stage.clipsToBounds = true; stage.isHidden = true; cap.isHidden = true; cap.addSubview(strip); view.addSubview(stage); view.addSubview(cap)
        home.strip.onPick = { [weak self] in self?.go($0) }; pan.delegate = self; pan.maximumNumberOfTouches = 1; view.addGestureRecognizer(pan)
        sweep.delegate = self; sweep.maximumNumberOfTouches = 1; sweep.may = { [weak self] in self?.free($0) }; Sweep.now = sweep; view.addGestureRecognizer(sweep)
        for (n, y) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.typing = y } } }
        home.onAccount = { [weak self] in self?.account(1, $0) }; home.onLogin = { [weak self] in self?.renew(1) }; home.onRule = { [weak self] in self?.anew() }; Words.shared.ready = { [weak self] in self?.home.words("more") }
        home.onReady = { [weak self] in
            if !UserDefaults.standard.bool(forKey: "stripHint") { UserDefaults.standard.set(true, forKey: "stripHint"); self?.home.strip.nudge() }
            self?.stock(); self?.tend(); if let me = self, !ProcessInfo.processInfo.arguments.contains(where: { ["-demo", "-accounts", "-finger", "-ready", "-tour", "-pip"].contains($0) }) { Trail.shared.ask(on: me) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(gone), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { Room.came = CACurrentMediaTime(); if let s = self.flatMap({ $0.sites[$0.at] }), s.arrived { s.warmUp() } } }
        Trail.shared.pages = { [weak self] in self?.home.count ?? "-" }; Trail.shared.site = { [weak self] in ["YouTube", "インスタ", "X"][self?.at ?? 1] }; Room.still = { [weak self] in self.map { !$0.moving && !$0.rolling } ?? true }; view.addGestureRecognizer(Feel())
        for (n, y) in [(UIApplication.willResignActiveNotification, true), (UIApplication.didBecomeActiveNotification, false)] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in Task { await TextReader.shared.sleep(y) } } }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (me: Deck, _: UITraitCollection) in me.forget(); Task { await LastScreen.warm(dark: me.traitCollection.userInterfaceStyle == .dark, scale: UIScreen.main.scale) } }
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments; if a.contains("-demo") || a.contains("-accounts") || a.contains("-stall") { Stall.shared.start() }; if a.contains("-demo") { Task { await demo() } }; if a.contains("-accounts") { Task { await people() } }
        if a.contains("-finger") { home.debugLean(); stamp() }; if a.contains("-ready") { home.debugLean(); ready() }; if a.contains("-tour") { home.debugLean(); Task { await tour() } }; if a.contains("-pip") { home.debugLean(); Task { await pip() } }; if a.contains("-finger") || a.contains("-pages") { Task { await pages() } }
        if let i = a.firstIndex(of: "-site"), let n = Int(a[i + 1]) { Task { while !home.canHost { try? await Task.sleep(for: .milliseconds(100)) }; prepare(n); jump(n)
            if a.contains("-reelfar"), let t = sites[n] { await t.reelFar(); return }   // ショートを25本続けて払い、続きが途切れないかを見る(tools/cloud/sim/real.sh shorts)
            if a.contains("-reeltest"), let t = sites[n] { await t.reelTest(); return }   // ショートを自動で送り、次が始まるまでの時間を測る
            guard let k = a.firstIndex(of: "-sitejs"), let w = sites[n]?.debugWeb, let u = URL(string: a[k + 1]) else { return }   // -sitejs URL 秒 JSファイル : その画面で測る
            w.load(URLRequest(url: u)); try? await Task.sleep(for: .seconds(Double(a[k + 2])!))
            let f = a[k + 3].hasPrefix("/") ? a[k + 3] : URL.documentsDirectory.appending(path: a[k + 3]).path   // 実機では書類フォルダに置いたものを使う
            var r = "失敗"; do { r = try await w.callAsyncJavaScript(String(contentsOfFile: f, encoding: .utf8), contentWorld: .page) as? String ?? "失敗" } catch { r = "失敗 \(error)" }; r = "ロックダウン=\(home.conf.defaultWebpagePreferences.isLockdownModeEnabled) 発熱=\(ProcessInfo.processInfo.thermalState.rawValue) 省電力=\(ProcessInfo.processInfo.isLowPowerModeEnabled)\n" + r; try? r.write(to: URL.documentsDirectory.appending(path: "site.txt"), atomically: true, encoding: .utf8) } }   // -site 0(YouTube)か2(X)
        #endif
    }
    private var brim: CGFloat { view.safeAreaInsets.top + Strip.height }   // 上の段の下の端
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews(); let b = view.bounds
        stage.frame = CGRect(x: 0, y: brim, width: b.width, height: b.height - brim); cap.frame = CGRect(x: 0, y: 0, width: b.width, height: brim); strip.frame = CGRect(x: 0, y: brim - Strip.height, width: b.width, height: Strip.height)
    }
    /// iPadの向きや窓の大きさが変わるとき。前の大きさの写しは使えないので捨て、めくっている途中なら、そこで終える
    override func viewWillTransition(to s: CGSize, with c: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: s, with: c); reshape()
    }
    private func reshape() {
        looks = [:]; guard moving else { return }
        turn += 1; strip.halt(); cards.values.forEach { $0.removeFromSuperview() }; cards = [:]; stage.isHidden = true; cap.isHidden = true; moving = false; blank = []; jump(at)
    }
    override var childForStatusBarStyle: UIViewController? { page(at) }
    private func page(_ i: Int) -> UIViewController? { i == 1 ? home : sites[i] }
    /// 今見ている一覧が動いている最中か。裏の用意は、止まってから始める
    private var rolling: Bool { at == 1 ? home.rolling : sites[at]?.rolling == true }
    private func add(_ c: UIViewController) {
        addChild(c); c.view.frame = view.bounds; c.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; c.view.clipsToBounds = true
        if stage.superview == nil { view.addSubview(c.view) } else { view.insertSubview(c.view, belowSubview: stage) }; c.didMove(toParent: self)
    }
    private func prepare(_ i: Int) {
        guard i != 1, (0...2).contains(i), sites[i] == nil, home.canHost else { return }
        let s = Site(i == 0 ? .youtube : .x, home); sites[i] = s; add(s); s.view.isHidden = i != at; s.early = i != at; s.strip.onPick = { [weak self] in self?.go($0) }; s.onAccount = { [weak self] in self?.account(i, $0) }
    }
    private func shut(_ i: Int) { guard let s = sites[i] else { return }; s.close(); s.willMove(toParent: nil); s.view.removeFromSuperview(); s.removeFromParent(); sites[i] = nil }

    // MARK: アカウントの切り替え
    private func account(_ i: Int, _ p: Accounts.Pick) {
        if case .words = p { Words.on.toggle(); home.words(Words.on ? "on" : "off"); Word.show(Words.on ? "題名とコメントを、日本語に訳します" : "題名とコメントを、元の言葉で出します", in: view, foot: Dock.height); return }
        guard !moving, pan.isEnabled, at == i else { return }; let side = Accounts.sides[i], old = Accounts.one(side); if case .drop = p {} else if i == 1 { home.leave() } else { sites[i]?.keep() }   // 戻ったときにすぐ出せるように、今の画面を取っておく
        switch p {
        case .to(let id): guard id != old.id else { return }; Accounts.pick(side, id); renew(i)
        case .add: Accounts.add(side); if Accounts.now(side) != old.id { renew(i) }
        case .back: guard let a = Accounts.other(side) else { return }; Accounts.pick(side, a.id); renew(i); if !old.id.isEmpty, !old.signed { Accounts.drop(side, old.id) }   // ログインしないで戻ったら、作りかけの場所は消す
        case .secret: guard i == 0 else { return }; let on = Accounts.secret == nil; Accounts.hide(on); renew(i); Word.show(on ? "シークレットモードにしました。\n見た動画や検索は、履歴に残りません" : "シークレットモードを終わりました。\nそのあいだの記録は消えます", in: view, foot: Dock.height)
        case .words: return
        case .drop(let id):
            guard let a = Accounts.list(side).first(where: { $0.id == id }) else { return }
            let q = UIAlertController(title: "\(Accounts.title(a, side))を外しますか?", message: "このアプリから、このアカウントのログインを消します。\(Accounts.titles[side]!)のアカウントそのものは消えません。", preferredStyle: .alert)
            q.addAction(UIAlertAction(title: "外す", style: .destructive) { _ in Accounts.drop(side, id) }); q.addAction(UIAlertAction(title: "キャンセル", style: .cancel)); present(q, animated: true)
        }
    }
    /// 選んだアカウントで、その画面を作り直す。前の画面の写しを溶かしながら、前回の画面(なければロゴ)へ替える
    private func renew(_ i: Int) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(); pan.isEnabled = false; sweep.isEnabled = false; view.endEditing(true); let shot = view.snapshotView(afterScreenUpdates: false); if let shot { view.addSubview(shot) }
        Task {
            try? await Task.sleep(for: .milliseconds(120)); await LastScreen.warm(dark: traitCollection.userInterfaceStyle == .dark, scale: UIScreen.main.scale); looks[i] = nil   // 今の画面を取り終わってから閉じる
            if i == 1 { home.renew() } else { shut(i); awake = -1; jump(i) }
            view.layoutIfNeeded(); pan.isEnabled = true; sweep.isEnabled = true
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.01 : 0.28, animations: { shot?.alpha = 0; shot?.transform = CGAffineTransform(scaleX: 1.04, y: 1.04) }) { _ in shot?.removeFromSuperview() }
        }
    }
    /// 隣の画面を、裏で先に開いておく。指が止まっているときに、1枚ずつ。前に使ったほうから
    private func stock() {
        home.hold = true; Task { [weak self] in
            let last = UserDefaults.standard.object(forKey: "deckLast") as? Int ?? 0
            // 前は20秒近く待ってから開いていて、早くXへ行くと、そこから読み込むことになっていた。インスタのホームが出たら、すぐに始める
            // 最後に使ったSNS → インスタの用意(Browser.prepare) → もう1つのSNS の順。前の1枚ができあがって休むまで、次は始めない(Room.turn)。
            // 前は、8秒たったら次を始めていた。iPhoneではXが出るまで8秒かかるので、3枚が重なり、メモリが足りなくなっていた(2026-12-29の記録)
            // 熱いときは、最後に使ったSNSだけを、落ち着いてから開く。メモリの少ないiPhoneでは、この3日に使わなかったSNSは、行くときに開く
            for (i, wait) in [(last, Room.tired ? 6 : 0.6), (last == 0 ? 2 : 0, Room.small && !Self.trying ? 8 : 1.5)] {
                if i != last, Room.tired || (Room.small && !Room.lately("site\(i)") && !Self.trying) { continue }
                try? await Task.sleep(for: .seconds(wait)); while let me = self, me.moving || me.rolling || UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(500)) }
                await self?.fetch(i, must: i == last); self?.home.hold = false   // ここから、インスタの用意が始まる
            }
            self?.home.hold = false
            // 最初の1回は用意に時間がかかるので、指が止まっているあいだに一度だけ空で済ませておく
            _ = await Room.quiet(); guard let self, !self.moving, !self.rolling, self.view.window != nil else { return }; _ = self.page(self.at)?.view.resizableSnapshotView(from: CGRect(x: 0, y: self.brim, width: self.view.bounds.width, height: self.view.bounds.height - self.brim), afterScreenUpdates: false, withCapInsets: .zero)
            self.cap.layoutIfNeeded(); self.stage.layoutIfNeeded(); self.tick.prepare()
        }
    }
    /// 隣の画面を1枚、裏で開いて、写しを取って休ませる。落ちていたら開き直す
    private func fetch(_ i: Int, must: Bool) async {
        await Room.turn {
            await Room.calm(); while UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(500)) }
            guard at != i, !moving, must || !Room.tired, Room.spare(must: must) else { return }
            if sites[i] == nil { prepare(i) } else if sites[i]?.dead == true { sites[i]?.revive() } else { return }
            if let s = sites[i] { await peek(s, i) }
        }
    }
    /// 用意しておいたものが、あとで落ちたり閉じられたりしたら、落ち着いているときに開き直しておく(行ってから開くと、Xは出るまで7秒かかる)。
    /// 見るのは10秒ごと。メモリが足りないと言われたあとは、しばらく待つ(Room.spare)
    private func tend() {
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(10)); guard let self else { return }; guard !Room.tired, !self.home.hold, !self.moving, !self.rolling, UIApplication.shared.applicationState == .active, Room.spare(must: true) else { continue }
                for (k, s) in self.sites where k != self.at { s.nap(true) }   // 裏で、遅れてできあがったもの
                if self.at != 1, self.home.fallen { await Room.turn { await Room.calm(); await self.home.mend() }; continue }
                let last = UserDefaults.standard.object(forKey: "deckLast") as? Int ?? 0
                if let i = [2, 0].filter({ $0 != self.at && Room.lately("site\($0)") && self.sites[$0]?.dead ?? true }).max(by: { Room.when("site\($0)") < Room.when("site\($1)") }), Room.spare(must: i == last) { await self.fetch(i, must: i == last) } else { self.home.refill() }
            }
        }
    }
    /// 先に開いた隣の画面を、今の画面の後ろで描かせて写しを取る。最初にめくったときから、中身が見えるように
    private func peek(_ s: Site, _ i: Int) async {
        guard at != i else { return }; await TextReader.shared.only(at, i); defer { let a = at; Task { await TextReader.shared.only(a) } }; view.sendSubviewToBack(s.view); s.view.isHidden = false; let end = CACurrentMediaTime() + (Self.trying ? 60 : 20)   // 混んだMacの試験では、ページが動き出すまでに20秒かかることがある(#254・#259)
        while !s.arrived, !s.dead, sites[i] === s, CACurrentMediaTime() < end, at != i, !moving { try? await Task.sleep(for: .milliseconds(200)) }
        if at != i, !moving { try? await Task.sleep(for: .milliseconds(900)) }
        // 最初に見える絵を読み終わるまで待ってから写しを取る(長くても6秒)。先に取ると、めくったときに、まだ灰色のままの絵が並んで見える
        let by = CACurrentMediaTime() + 6; while at != i, !moving, sites[i] === s, CACurrentMediaTime() < by, await s.reading() { try? await Task.sleep(for: .milliseconds(250)) }
        let calm = await Room.quiet(); guard sites[i] === s, at != i else { return }
        if calm { s.keep() }; if calm, s.arrived, !moving, view.window != nil, let v = s.view.resizableSnapshotView(from: CGRect(x: 0, y: brim, width: view.bounds.width, height: view.bounds.height - brim), afterScreenUpdates: false, withCapInsets: .zero) { looks[i] = frame(v, i) }
        s.view.isHidden = true; s.pause(true); s.nap(true)
    }
    /// 薄く見えている隣の印を押したとき
    private func go(_ i: Int) { guard !moving, i != at, at != 1 || home.canSwitch else { return }; lift(); settle(i) }

    // MARK: めくる
    /// 今の画面を写しに取り、台に並べる。動いている途中でつかんだら、見えている位置からそのまま続ける
    private func lift() {
        turn += 1; stage.isUserInteractionEnabled = true
        if moving {
            let q = strip.shown; strip.halt(); for v in cards.values { v.layer.removeAllAnimations() }
            for v in [stage, cap] { v.layer.removeAllAnimations(); v.alpha = 1; v.isHidden = false }; place(q); return
        }
        moving = true; let t0 = CACurrentMediaTime(); for k in [at - 1, at + 1] { page(k)?.view.isHidden = false }   // 隣の本物は、写しの裏で早めに描き始めさせる
        let r = CGRect(x: 0, y: brim, width: view.bounds.width, height: view.bounds.height - brim)
        for i in 0...2 {
            let v: UIView
            if i == at, let s = page(i)?.view.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) { v = frame(s, i) } else if i != at, let l = looks[i] { v = l } else { v = frame(nil, i) }
            v.layer.transform = CATransform3DIdentity; v.frame = stage.bounds; cards[i] = v; stage.addSubview(v)
        }
        let t1 = CACurrentMediaTime(); stage.isHidden = false; stage.alpha = 1; strip.isHidden = false; cap.isHidden = false; place(CGFloat(at)); spent = [t1 - t0, CACurrentMediaTime() - t1]
        cap.alpha = 0; UIView.animate(withDuration: 0.12, delay: 0, options: .allowUserInteraction) { self.cap.alpha = 1 }
    }
    /// 写しがまだない画面は、地の色にロゴを置いた札にする
    private func frame(_ s: UIView?, _ i: Int) -> UIView {
        let v = UIView(frame: stage.bounds); v.backgroundColor = tone(i); v.clipsToBounds = true; v.layer.cornerCurve = .continuous; v.tag = s == nil ? 0 : 1
        if let s { s.frame = v.bounds; v.addSubview(s) } else if let x = LastScreen.sides[i == 0 ? "yt" : i == 2 ? "x" : ""], LastScreen.fits(x, i == 2 ? Pad.column(view.bounds.size).wide : view.bounds.width) { let p = UIImageView(image: x); p.contentMode = .top; p.frame = v.bounds; p.autoresizingMask = [.flexibleWidth, .flexibleHeight]; v.addSubview(p) } else { let m = Medal(); m.center = CGPoint(x: v.bounds.midX, y: view.bounds.midY - brim); m.isHidden = false; v.addSubview(m) }
        return v
    }
    private func tone(_ i: Int) -> UIColor { i == 1 ? Browser.paper : sites[i]?.tone ?? Browser.paper }
    /// p は今どこを見ているか(0=YouTube 1=インスタ 2=X)。途中の値なら、2枚が奥行きを付けて並ぶ
    private func place(_ p: CGFloat) {
        TextReader.stir(); pos = p; strip.place(p); let w = stage.bounds.width, calm = UIAccessibility.isReduceMotionEnabled, near = min(2, max(0, Int(p.rounded())))
        for (i, v) in cards {
            let d = CGFloat(i) - p, f = min(1, abs(d)); guard f > 0.0001 else { v.layer.transform = CATransform3DIdentity; v.layer.cornerRadius = 0; v.alpha = 1; continue }
            var t = CATransform3DIdentity; t.m34 = -1 / (1100 * max(1, w / 440)); t = CATransform3DTranslate(t, d * (w + 14) * (calm ? 1 : 0.92), 0, 0)
            if !calm { t = CATransform3DRotate(t, -min(1, max(-1, d)) * 0.36, 0, 1, 0); let k = 1 - 0.1 * sin(f * .pi / 2); t = CATransform3DScale(t, k, k, 1) }
            v.layer.transform = t; v.layer.cornerRadius = min(1, f * 6) * 36; v.alpha = 1 - 0.3 * f
        }
        cap.backgroundColor = tone(near); strip.overrideUserInterfaceStyle = near == 1 ? .unspecified : sites[near]?.style ?? .unspecified
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let w = max(1, view.bounds.width), x = g.translation(in: view).x
        func follow() {
            var p = start - x / w * 1.12; let far = start.rounded(); p = min(far + 1, max(far - 1, p)); if p < 0 { p *= 0.25 } else if p > 2 { p = 2 + (p - 2) * 0.25 }
            if Int(p.rounded()) != Int(pos.rounded()) { tick.selectionChanged(); tick.prepare() }
            place(p)
        }
        switch g.state {
        // 忙しいときは、指の動きがまとめて届く。始まりの時点でもう大きく動いていたら、その分も数える(前は捨てていたので、速く払うと元の画面へ戻されることがあった。試験 #61)
        case .began: if g === sweep { sweep.take() }; lift(); start = pos; g.setTranslation(CGPoint(x: abs(x) > 24 ? x : 0, y: 0), in: view); tick.prepare()
        case .changed: follow()
        case .ended, .cancelled, .failed:
            guard moving else { return }; let v = -((g as? Dash)?.dash ?? 0) / w, from = Int(start.rounded()); if g.state == .ended { follow() }   // 離す直前の動きも数える
            // 勢いよく払ったら、短くても、払った向きの隣へ行く。ゆっくりなら、近いほうへ
            // 勢いの目安は、画面の幅の6割を1秒で動く速さ。iPadは幅が広いので、それだとiPhoneの倍以上の速さが要り、短く払うと戻されていた(試験 #369)。260で頭打ちにする
            let fast = abs(v) * w > min(w * 0.6, 260); var aim = g.state == .ended ? Int(pos.rounded()) : at; if g.state == .ended, fast { aim = v > 0 ? Int(floor(pos + 0.001)) + 1 : Int(ceil(pos - 0.001)) - 1 }
            if g === sweep, abs(x) < 28 { aim = from }   // 画面の途中では、ほんの少し横にずれただけなら、切り替えない
            #if DEBUG
            let known = Int(g.velocity(in: view).x), mine = Int(-v * w), way = Int(x), goal = aim; ear?.put { "  離した 横\(way) 速さ\(mine)(iPhoneの測り方では\(known)) \(from)から\(goal)へ" }
            #endif
            settle(min(2, max(0, min(from + 1, max(from - 1, aim)))), v)
        default: break
        }
    }
    /// 行き先まで滑らせる。重い仕事(画面を作る・止める・動かす)は、滑り終わってからする
    private func settle(_ i: Int, _ v: CGFloat = 1.2) {
        let left = CGFloat(i) - pos; if abs(left) >= 0.5 { tick.selectionChanged() }
        at = i; turn += 1; let n = turn; page(i)?.view.isHidden = false
        let push = abs(left) < 0.02 ? 0 : min(8, max(0, v / left))
        UIView.animate(withDuration: 0.44, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: push, options: [.allowUserInteraction, .beginFromCurrentState]) { self.place(CGFloat(i)); self.setNeedsStatusBarAppearanceUpdate() } completion: { [weak self] _ in self?.land(n) }
        // 休んでいたページは、滑り始めてから起こす(起こした直後は少し止まるが、滑る動きはiPhoneの別の所が描いているので引っかからない)
        Task { try? await Task.sleep(for: .milliseconds(30)); if at == i { rouse(i) } }
    }
    private var blank: Set<Int> = [], roused = 0.0, lag = 0   // blank: 起こしたばかりで、まだ描かれていない画面。roused: 起こしてから描かれるまでの時間、lag: 起きるのが遅いページのまね(どちらも試験用)
    private func rouse(_ i: Int) {
        guard let w = i == 1 ? home.current?.web : sites[i]?.list, w.napping else { return }; blank.insert(i); let t0 = CACurrentMediaTime(); nap(i, false)
        Task { _ = try? await w.callAsyncJavaScript("await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));return 1", contentWorld: .page); roused = CACurrentMediaTime() - t0; if roused > 0.3 { Trail.shared.note(String(format: "%@を起こすのに%.1f秒", ["yt", "インスタ", "x"][i], roused)) }; if lag > 0 { try? await Task.sleep(for: .milliseconds(lag)) }; blank.remove(i) }
    }
    private func nap(_ i: Int, _ yes: Bool) { if i == 1 { home.nap(yes) } else { sites[i]?.nap(yes) } }
    /// めくり終わって落ち着いたら、見ていない画面のページを休ませる。そのまま20秒戻ってこなければ、使っていない用意も閉じる
    private func rest() {
        let n = turn; Task {
            try? await Task.sleep(for: .seconds(2)); let calm = await Room.quiet(); guard n == turn, !moving else { return }; for k in 0...2 where k != at { if calm { await stash(k) }; guard n == turn, !moving else { return }; nap(k, true) }
            guard Room.small else { return }; try? await Task.sleep(for: .seconds(18)); _ = await Room.quiet(); guard n == turn, !moving else { return }; if at != 1 { home.slim() }; for (k, s) in sites where k != at { s.slim() }
        }
    }
    /// 離れた画面を、次に開いたときのために取っておく。今の画面の後ろで少しだけ出して写す。前は切り替わった瞬間に撮っていて、送り始めたところで画面が止まっていた(試験 #171)
    private func stash(_ k: Int) async {
        guard let v = page(k)?.view, v.isHidden, !moving, CACurrentMediaTime() - (k == 1 ? home.shotAt : sites[k]?.shotAt ?? 0) > 120, (k == 1 ? home.current?.web : sites[k]?.list)?.napping == false else { return }; let n = turn
        view.sendSubviewToBack(v); v.isHidden = false; try? await Task.sleep(for: .milliseconds(60)); guard n == turn, !moving else { return }; if k == 1 { home.leave() } else { sites[k]?.keep() }; v.isHidden = true
    }
    private func land(_ n: Int) {
        guard n == turn else { return }
        for (k, v) in cards { if k != at, v.tag == 1 { looks[k] = v } }; looks[at] = nil
        jump(at); stage.isUserInteractionEnabled = false   // ここからは、写しの上から触っても、下のページに届く
        let by = CACurrentMediaTime() + 2, s = (at == 1 ? home.current?.web : sites[at]?.list)?.scrollView; Task {
            // 起こしたばかりのページは、描かれるまで写しを出しておく(前は0.4秒であきらめたので、iPhoneが忙しいと真っ白な画面が見えた。試験 #151)。ページを送り始めたら、もう待たない
            while blank.contains(at), n == turn, CACurrentMediaTime() < by, s?.isDragging != true, s?.isDecelerating != true { try? await Task.sleep(for: .milliseconds(15)) }
            guard n == turn else { return }; blank.remove(at)
            // 写しと本物は同じ絵なので、溶かすと入れ替わりが見えない
            UIView.animate(withDuration: 0.18, delay: 0.03, options: [.allowUserInteraction]) { self.stage.alpha = 0; self.cap.alpha = 0 } completion: { [weak self] _ in
                guard let self, n == self.turn else { return }
                self.stage.isHidden = true; self.cap.isHidden = true; self.cards.values.forEach { $0.removeFromSuperview() }; self.cards = [:]; self.moving = false; self.rest()
            }
        }
    }
    /// 画面 i を表に出し、ほかを休ませる
    private func jump(_ i: Int) {
        at = i; prepare(i); nap(i, false)
        for k in 0...2 { page(k)?.view.isHidden = k != i }; guard awake != i else { return }; awake = i; if i != 1 { Room.use("site\(i)") }; Trail.shared.note("画面\(i)を開く")
        Task { await TextReader.shared.only(i) }; home.pause(i != 1); for (k, s) in sites { s.pause(k != i) }; home.front = sites[i]?.page; if i != 1 { UserDefaults.standard.set(i, forKey: "deckLast") }; setNeedsStatusBarAppearanceUpdate()
    }
    @objc private func forget() { looks = [:] }
    /// フィルターの設定が変わった。前の設定で撮った写しはもう捨ててある(LastScreen.rule)。切り替えのときに見せる絵も捨てて、今の画面を、落ち着いたら撮り直す
    private func anew() { looks = [:]; home.anew(); for s in sites.values { s.anew() } }
    /// アプリを離れた。使っていない用意を閉じて、ほかのアプリにメモリをゆずる(ゆずらないと、iPhone全体が詰まって、このアプリごと終わらされる)
    @objc private func gone() { looks = [:]; guard Room.small else { return }; home.slim(); for s in sites.values { s.slim() } }
    #if DEBUG
    private static let trying = !Set(ProcessInfo.processInfo.arguments).isDisjoint(with: ["-demo", "-finger", "-pages", "-ready", "-tour"])   // 試験では、使った記録がなくても3つとも開く
    #else
    private static let trying = false
    #endif
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning(); Room.short(); let t = CACurrentMediaTime(); calls = calls.filter { t - $0 < 60 } + [t]; if calls.count > 2 { looks = [:] }; guard !moving else { return }
        // 見ていないSNSは、閉じずに、すぐ休ませる。休んでいるページは、足りなくなればiPhoneが先に片付ける。前はここで閉じていて、メモリが足りても、次に行ったとき最初から読み込みになっていた(ビルド315の記録で、Xが出るまで7秒)。
        // 1分のうちに3回言われたら、休ませるだけでは足りていないので、閉じる
        for (k, s) in sites where k != at { if calls.count > 2, !s.sounding { shut(k) } else { s.nap(true) } }
    }
    #if DEBUG
    /// -finger : 上の端に、今の時刻を1コマごとに出す。字と、録画から機械で読むための白黒24マス。録画のどのコマが、いつのものかを合わせるため(tools/cloud/sim/finger)。3つのSNSが開いて落ち着いたら、触り始めてよい合図に sync.txt を書く
    private func stamp() {
        let l = watch; l.frame = CGRect(x: 40, y: 3, width: 76, height: 14); l.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold); l.textColor = .white; l.backgroundColor = .black; l.textAlignment = .center; l.layer.zPosition = 99; view.addSubview(l)
        let d = CADisplayLink(target: self, selector: #selector(ticked)); d.add(to: .main, forMode: .common)
        code.frame = CGRect(x: 120, y: 2, width: 240, height: 10); code.layer.magnificationFilter = .nearest; code.layer.zPosition = 99; view.addSubview(code); ready()
    }
    /// -ready : 3つのSNSが開いて落ち着いたら、触り始めてよい合図に sync.txt を書く(時刻は出さない。iPadの写真を撮る試験用)
    private func ready() {
        Task {
            while !(home.debugHome?.ready == true && sites[0]?.arrived == true && sites[2]?.arrived == true) { try? await Task.sleep(for: .milliseconds(500)) }   // 開けないままなら、触る側が開き直す
            let e = Ear(); ear = e; e.cancelsTouchesInView = false; e.delaysTouchesEnded = false; e.page = { [weak self] in guard let self else { return nil }; return at == 1 ? home.debugHome?.web : sites[at]?.debugWeb }; view.window?.addGestureRecognizer(e)
            try? await Task.sleep(for: .seconds(5)); try? String(format: "%.3f", Date().timeIntervalSince1970).write(to: URL.documentsDirectory.appending(path: "sync.txt"), atomically: true, encoding: .utf8)
        }
    }
    /// 届いた指と、それを受け取った部品を touch.txt に残す。押したのに何も起きなかったとき、アプリまで届いていたのかを見分ける(忙しいMacで、指が1回だけ効かなかった。試験 #142・#146)。
    /// 文字を作るのは、画面を描く係ではさせない(部品の名前を文字にするだけで、触れた瞬間に0.1秒止まっていた。試験 #209)
    private weak var ear: Ear?
    private final class Ear: UIGestureRecognizer {
        private final class Note: @unchecked Sendable { var lines: [String] = [], was = "" }   // desk の上だけで触る
        var page: (() -> WKWebView?)?
        private var moves = 0, end = CGPoint.zero, eye: CADisplayLink?, till = 0.0; private let desk = DispatchQueue(label: "touch"), note = Note()
        /// once: 前と同じ文なら書かない
        func put(once: Bool = false, _ s: @escaping () -> String) {
            let t = Date().timeIntervalSince1970, n = note; desk.async { let l = s(); if once { if l == n.was { return }; n.was = l }; n.lines.append(String(format: "%.2f ", t) + l) }
        }
        private func save() { let n = note; desk.async { try? n.lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "touch.txt"), atomically: true, encoding: .utf8) } }
        private func hear(_ s: String, _ ts: Set<UITouch>) {
            for t in ts { let p = t.location(in: nil), c: AnyClass? = t.view.map { type(of: $0) }; put { "\(s) \(Int(p.x)),\(Int(p.y)) \(c.map { String(describing: $0) } ?? "-")" } }; save()
        }
        /// 触ってから2秒、一覧の位置と、ページの動きの見張り役(送る・戻るなど)の様子を、変わったときだけ残す。指は届いたのに動かないとき、だれが指を取ったのかを見るため
        @objc private func look() {
            if CACurrentMediaTime() > till { eye?.invalidate(); eye = nil; save(); return }; guard let w = page?() else { return }; let s = w.scrollView
            var g: [(AnyClass, String?, Int)] = []; for r in (w.gestureRecognizers ?? []) + (s.gestureRecognizers ?? []) where r.state != .possible { g.append((type(of: r), r.name, r.state.rawValue)) }
            let y = Int(s.contentOffset.y), tall = Int(s.contentSize.height), how = (s.isTracking ? "指" : "") + (s.isDragging ? "引" : "") + (s.isDecelerating ? "滑" : "") + (s.isScrollEnabled ? "" : "止") + (s.panGestureRecognizer.isEnabled ? "" : "無効"), m = moves, all = g
            put(once: true) { "  一覧\(y)/\(tall) \(how) 動き\(m) " + all.map { "\($0.0)\($0.1.map { "(" + $0 + ")" } ?? "")=\($0.2)" }.joined(separator: " ") }
        }
        override func canBePrevented(by g: UIGestureRecognizer) -> Bool {
            let c: AnyClass = type(of: g), v: AnyClass? = g.view.map { type(of: $0) }, n = g.name ?? "", m = moves, p = end; put { "  取られた \(c) \(n) \(v.map { String(describing: $0) } ?? "-") 動き\(m) \(Int(p.x)),\(Int(p.y))" }; return super.canBePrevented(by: g)
        }
        override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) { moves = 0; Stall.shared.touched = CACurrentMediaTime(); hear("下", ts); till = CACurrentMediaTime() + 2; if eye == nil { eye = CADisplayLink(target: self, selector: #selector(look)); eye?.add(to: .main, forMode: .common) } }
        override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) { moves += 1; end = ts.first?.location(in: nil) ?? end }
        override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent) { hear("上", ts); state = .failed }
        override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent) { hear("消", ts); state = .failed }
    }
    private let watch = UILabel(), code = UIView()
    @objc private func ticked() {
        let t = Date().timeIntervalSince1970, c = Int(t * 1000) & 0xFFFFF; watch.text = String(format: "%.3f", t.truncatingRemainder(dividingBy: 1000))
        // 1マス10pt。左から 白・黒・時刻(ミリ秒)の20けた(白が1)・数が合っているかを見る1けた・白。frames.swift の clock が読む
        var on: [UInt8] = [255, 0]; for i in 0..<20 { on.append((c >> (19 - i)) & 1 == 1 ? 255 : 0) }; on.append(c.nonzeroBitCount & 1 == 1 ? 255 : 0); on.append(255)
        if let d = CGDataProvider(data: Data(on) as CFData) { code.layer.contents = CGImage(width: 24, height: 1, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 24, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: d, decode: nil, shouldInterpolate: false, intent: .defaultIntent) }
    }
    /// -pages : どの番号の係が、どのWebページを受け持っているかを、2秒ごとに pages.txt に書く(計算の時間を、ページごとに分けて見るため)
    private func pages() async {
        var lines: [String] = [], had = Set<String>()
        while true { for (n, w) in home.debugPages { let s = "\(w.value(forKey: "_webProcessIdentifier") ?? "?") \(n)"; if had.insert(s).inserted { lines.append(String(format: "%.1f ", Date().timeIntervalSince1970) + s) } }
            try? lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "pages.txt"), atomically: true, encoding: .utf8); try? await Task.sleep(for: .seconds(2)) }
    }
    /// -accounts : にせのサイトで、アカウントの追加・切り替え・取り外しを自動で試し、書類フォルダの accounts.txt に書く(tools/cloud/sim)
    private func people() async {
        var lines: [String] = []; let out = URL.documentsDirectory.appending(path: "accounts.txt"), clock = CACurrentMediaTime
        func say(_ s: String) { lines.append(String(format: "%.2f ", Date().timeIntervalSince1970) + s); let all = lines.joined(separator: "\n"); Self.pen.async { try? all.write(to: out, atomically: true, encoding: .utf8) } }
        func nap(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func check(_ n: String, _ ok: Bool, _ more: String = "") { say((ok ? "OK " : "NG ") + n + " " + more) }
        func until(_ n: String, _ most: Double, _ f: () -> Bool) async { let t = clock(); while !f() { if clock() - t > most { say("NG " + n + " 待っても来ない"); return }; await nap(25) }; say("OK \(n) \(Int((clock() - t) * 1000))ms") }
        func js(_ s: String) async -> String { guard let w = at == 1 ? home.debugHome?.web : sites[at]?.debugWeb else { return "-" }; return (try? await w.callAsyncJavaScript("return String(" + s + ")", contentWorld: .page)) as? String ?? "失敗" }
        func names(_ s: String) -> [String] { Accounts.list(s).map(\.name) }
        func gone(_ n: String) async { await until(n, 40) { (UserDefaults.standard.stringArray(forKey: "accountsTrash") ?? []).isEmpty } }
        /// 今の画面のページで押せる物(ボタン・リンク・入力欄)が、アプリの出しているものに隠れていないか。1つずつ、真ん中と四すみに指を置いたことにして、ページが受け取るかを見る。隠れている物の名前を返す
        func hidden(_ w: WKWebView?) async -> String {
            guard let w else { return "ページがない" }; await nap(700)
            let js = "return JSON.stringify([...document.querySelectorAll('button,a[href],input,[role=button]')].map(e=>{const r=e.getBoundingClientRect();return {n:e.textContent.trim()||e.name||e.id,at:[r.x,r.y,r.width,r.height]}}).filter(e=>e.at[2]>8&&e.at[3]>8&&e.at[1]>=0&&e.at[1]+e.at[3]<=innerHeight+1))"
            let s = (try? await w.callAsyncJavaScript(js, contentWorld: .page)) as? String ?? "[]", all = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [[String: Any]] ?? []; if all.isEmpty { return "押せる物が見つからない" }
            let z = w.scrollView.zoomScale, top = w.scrollView.adjustedContentInset.top; var bad: [String] = []
            for e in all {
                guard let n = e["n"] as? String, let r = e["at"] as? [Double], r.count == 4 else { continue }
                for (fx, fy) in [(0.5, 0.5), (0.06, 0.12), (0.94, 0.12), (0.06, 0.88), (0.94, 0.88)] {
                    let q = w.convert(CGPoint(x: (r[0] + r[2] * fx) * z, y: top + (r[1] + r[3] * fy) * z), to: nil), v = view.window?.hitTest(q, with: nil)
                    if v?.isDescendant(of: w) != true { bad.append("\(n)(\(Int(q.x)),\(Int(q.y)))に\(v.map { String(describing: type(of: $0)) } ?? "なし")"); break }
                }
            }
            return bad.joined(separator: " ")
        }
        func clear(_ n: String, _ w: WKWebView?) async { let h = await hidden(w); check(n + ": 押せる物が、アプリの部品に隠れていない", h.isEmpty, h) }
        /// ホームのほかの画面(プロフィール)で、ログインや本人確認が開いたとき。2026-12-29に、本人のiPhoneで、本人確認の画面の下にある「次へ」がアプリのメニューに隠れて、押せなかった
        func gates() async {
            func tab() -> WKWebView? { home.debugTab(4)?.web }; func at(_ p: String) -> Bool { tab()?.url?.path.hasPrefix(p) == true }; func run(_ s: String) async { _ = try? await tab()?.callAsyncJavaScript(s, contentWorld: .page) }
            home.debugShow(4); await until("プロフィールが開く", 60) { home.debugTab(4)?.ready == true && home.debugBar }; await nap(800)
            await run("location.href='/odd/'"); await until("知らない画面でも、下のメニューがひっこむ", 20) { at("/odd") && !home.debugBar }; await clear("知らない画面", tab()); await run("history.back()"); await until("戻ると、下のメニューも戻る", 20) { !at("/odd") && home.debugBar }
            await run("location.href='https://accountscenter.instagram.com/'"); await until("インスタの本体ではないページが開く", 20) { tab()?.url?.host?.hasPrefix("accountscenter") == true }; await nap(1000); check("そのページでも、ホームへ飛ばされず、下のメニューから戻れる", home.debugIndex == 4 && home.debugBar); await clear("本体ではないページ", tab()); await run("history.back()"); await until("本体に戻る", 20) { tab()?.url?.host == "www.instagram.com" && home.debugBar }; await nap(600)
            await run("location.href='/accounts/login/?pick'"); await until("プロフィールで、ログインの画面が開く", 20) { at("/accounts/login") && !home.debugBar && home.debugPill }; await clear("プロフィールで開いたログインの画面", tab())
            await run("document.querySelector('#in').click()"); await until("本人確認の画面が開く", 20) { at("/auth_platform/challengepicker") && !home.debugBar && !home.debugPill }; await nap(1500); check("本人確認の画面では、下のメニューが出ないまま", !home.debugBar); await clear("本人確認の画面", tab())
            await run("document.querySelector('#next').click()"); await until("コードを入れる画面が開く", 20) { at("/auth_platform/codeentry") && !home.debugBar }; await clear("コードを入れる画面", tab()); let kind = (try? await tab()?.callAsyncJavaScript("return document.querySelector('input').autocomplete", contentWorld: .page)) as? String ?? "-"; check("届いたコードを、キーボードの上に出せる", kind == "one-time-code", kind)
            await run("document.querySelector('#next').click()"); await until("終わると、新しいログインでホームが開く", 60) { home.debugIndex == 0 && home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false && home.debugBar && Accounts.one("ig").name == "@me_two" }; await nap(2500); check("前のログインの画面は残っていない", home.debugAlone)
            home.debugShow(4); await until("もう一度プロフィールが開く", 60) { home.debugTab(4)?.ready == true && home.debugBar }; await nap(500)
            // 同じ画面の上に開く、別のアカウントのログインの窓。「表示」を押しても、確認コードの段へ進んでも、閉じても、開き直さない(2026-12-30の「パスワード入力して表示したら、再起動が起こる」)
            let page = tab(); func left() async -> Bool { let k = (try? await page?.callAsyncJavaScript("return !!document.getElementById('win')", contentWorld: .page)) as? Bool ?? false; return k && page != nil && tab() === page && home.debugIndex == 4 }
            await run("const d=document.createElement('div');d.id='win';d.setAttribute('role','dialog');d.style.cssText='position:fixed;inset:0;z-index:99;background:#0008';d.innerHTML='<form style=\"background:#fff;margin:120px 20px;padding:20px\"><input name=\"username\"><br><input type=\"password\"><button type=\"button\" id=\"eye\">表示</button></form>';document.body.append(d);const i=d.querySelectorAll('input')[1];d.querySelector('#eye').onclick=()=>{i.type='text'}")
            await until("別のアカウントのログインの窓が開くと、下のメニューがひっこむ", 20) { !home.debugBar }; await nap(700); await run("document.querySelector('#eye').click()"); await nap(2500); check("パスワードの「表示」を押しても、開き直さない", await left() && !home.debugBar)
            await run("document.querySelector('#win form').innerHTML='<input name=\"security_code\">'"); await nap(2500); check("窓の中で確認コードの段へ進んでも、開き直さない", await left())
            await run("document.getElementById('win').remove()"); await until("窓を閉じると、下のメニューが戻る", 20) { home.debugBar }; await nap(1500); check("窓を閉じただけでは、開き直さない", page != nil && tab() === page && home.debugIndex == 4)
            await run("document.cookie='acc=;path=/;max-age=0';location.reload()"); await until("別のアカウントに替わると、ホームも開き直す", 60) { home.debugIndex == 0 && home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false && Accounts.one("ig").name == "@me_test" }
        }
        /// ログアウトして、ホームを開き直したとき: アプリの入口が出て、「ログイン」で、上の段の下にログインの画面が開き、終わるとホームに戻る
        func hall() async {
            func top() -> CGFloat { home.debugHome?.web.convert(CGPoint.zero, to: view).y ?? -1 }; func path() -> String { let u = home.debugHome?.web.url; return (u?.host ?? "") + (u?.path ?? "") }; func run(_ s: String) async { _ = try? await home.debugHome?.web.callAsyncJavaScript(s, contentWorld: .page) }
            home.debugShow(0); await nap(500); await run("document.cookie='out=1;path=/;max-age=9999';location.reload()")
            await until("ログアウトすると、入口が出る", 40) { home.debugHall?.face == .door && home.debugHall?.rising == false }; await nap(1500); check("入口では、下のメニューが出ない。ほかのSNSへ移れる", !home.debugBar && home.canSwitch)
            go(0); await until("入口から、YouTubeへ移れる", 20) { !moving && at == 0 }; await nap(600); go(1); await until("入口へ戻れる", 20) { !moving && at == 1 && stage.isHidden }; check("戻っても、入口のまま", home.debugHall?.face == .door)
            await run("document.cookie='tap=1;path=/;max-age=9999';location.reload()"); await until("覚えているアカウントがあれば、本物のページを見せる", 40) { home.debugHall?.face == .row && home.debugHome?.ready == true }; await nap(600); await clear("覚えているアカウントの画面", home.debugHome?.web)
            await run("document.cookie='tap=;path=/;max-age=0';location.reload()"); await until("忘れたら、また入口が出る", 40) { home.debugHall?.face == .door && home.debugHall?.rising == false }; await nap(500)
            home.debugHall?.debugPress(0); await until("「ログイン」で、ログインの画面が開く", 40) { path().hasPrefix("www.instagram.com/accounts/login") && home.debugHall?.face == .row }; await nap(900); check("ログインの画面は、上の段の下から始まる", abs(top() - brim) < 1, "\(top()) \(brim)"); await clear("入口から開いたログインの画面", home.debugHome?.web)
            await run("document.querySelector('#in').click()"); await until("ログインすると、入口がしまわれて、ホームが出る", 60) { home.debugHall == nil && home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false && home.debugBar }; await nap(1200); check("ホームは、画面の上から始まる", abs(top() - (brim - Strip.height)) < 1, "\(top())"); check("新しい名前になる", Accounts.one("ig").name == "@me_two")
            await run("document.cookie='out=;path=/;max-age=0';document.cookie='acc=;path=/;max-age=0'")
        }
        say("--- 前回の写し \(LastScreen.debugList)"); home.debugLean(); await until("インスタのホームが出る", 60) { home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false }
        for i in [1, 2, 0] {
            let s = Accounts.sides[i], t = Accounts.titles[s]!
            func path() -> String {
                let u: URL? = i == 1 ? home.debugHome?.web.url : sites[i]?.debugWeb.url; var p = (u?.host ?? "") + (u?.path ?? "")
                if p.hasSuffix("/") { p.removeLast() }; return p
            }
            func open() -> Bool { guard pan.isEnabled else { return false }; if i == 1 { return home.debugHome?.ready == true }; return sites[i]?.arrived == true }
            func here() -> Bool {
                guard open() else { return false }; if i == 1 { guard let h = home.debugHome else { return false }; return h.crown && h.resting }
                return path() == "x.com/home" || path() == "m.youtube.com"
            }
            func login() -> Bool { let p = path(); return open() && (p == "www.instagram.com/accounts/login" || p == "x.com/i/flow/login" || p == "accounts.google.com/ServiceLogin") }
            func pill() -> Bool { i == 1 ? home.debugPill : sites[i]?.debugPill == true }
            if i != 1 { prepare(i); jump(i) }; await until(t + "が開く", 40) { here() }; await until(t + "の1つ目の名前が分かる", 10) { Accounts.one(s).signed }; await nap(3200)
            let gloom = traitCollection.userInterfaceStyle == .dark, waited = clock(); while LastScreen.debugDate(s, dark: gloom) == nil, clock() - waited < 120 { if i == 1 { home.leave() } else { sites[i]?.keep() }; await nap(1000) }   // 絵の文字を読み終わるまで、写しは残らない(試験のMacでは、読む用意に1分かかることがある)
            check(t + "の写しが残る", LastScreen.debugDate(s, dark: gloom) != nil, "\(Int(clock() - waited))秒待った")
            let first = names(s); _ = await js("localStorage.who='a'"); check(t + "は1つだけ、戻るボタンは出ない", first.count == 1 && !pill(), "\(first)")
            account(i, .add); if i == 1 { home.debugEcho() } else { let late: [String: Any] = i == 0 ? ["signed": true] : ["signed": true, "who": "@me_test"]; sites[i]?.heard(late) }   // 作り直す前の画面から、名前が遅れて届いたことにする
            await until(t + "に追加: ログインの画面が出る", 40) { login() }; await until(t + "の戻るボタンが出る", 5) { pill() }; await clear(t + "のログインの画面", i == 1 ? home.debugHome?.web : sites[i]?.debugWeb); check(t + "の保存場所が分かれている", await js("localStorage.who") == "undefined"); let wide = await js("Math.min(...[...document.querySelectorAll('input')].map(e=>parseFloat(getComputedStyle(e).fontSize)))>=16"); if i == 1 { check(t + "の入力欄は、押しても画面が拡大されない大きさ", wide == "true", wide) }; await nap(i == 1 ? 3000 : 1200); if i == 1 { check("ログインする前に、ほかの画面を裏で開かない", home.debugAlone) }
            account(i, .back); await until(t + "でログインをやめて戻る", 40) { here() }; check(t + "は元のまま", await js("localStorage.who") == "a" && names(s) == first, "\(names(s))"); await gone(t + "の作りかけの場所が消える")
            account(i, .add); await until(t + "にもう一度追加", 40) { login() }; await nap(300); _ = await js("(document.querySelector('#in').click(),1)"); await until(t + "にログインできた", 40) { here() }; await until(t + "の2つ目が覚えられる", 10) { Accounts.one(s).signed }; await nap(3200); let two = Accounts.now(s)
            check(t + "の名前が2つ、戻るボタンは消える", names(s).count == 2 && !pill(), "\(names(s))"); _ = await js("localStorage.who='b'")
            if i != 1 { var f = "0"; let c = clock(); while f == "0", clock() - c < 20 { await nap(300); f = await js("document.querySelectorAll('[data-nf-state]').length") }; check(t + "の2つ目でもフィルターが動く", (Int(f) ?? 0) > 0, "判定済み\(f)") } else { check(t + "の2つ目でもフィルターが動く", await js("!!document.documentElement.dataset.nfActive||document.querySelectorAll('[data-nf-state],[class*=nf-]').length>0") == "true") }
            say("--- 写し \(LastScreen.debugList)"); account(i, .to("")); await until(t + "の画面が替わる", 5) { pan.isEnabled }; check(t + "は、前回の画面がすぐ出る", i == 1 ? home.debugHome?.resting == false : sites[i]?.debugGhost == true); await until(t + "を1つ目へ切り替える", 40) { here() }; check(t + "はログインしたまま(1つ目)", await js("localStorage.who") == "a" && Accounts.now(s).isEmpty); await nap(800)
            account(i, .to(two)); await until(t + "を2つ目へ切り替える", 40) { here() }; check(t + "はログインしたまま(2つ目)", await js("localStorage.who") == "b" && Accounts.now(s) == two); await nap(800)
            account(i, .to("")); await until(t + "を1つ目へ戻す", 40) { here() }; Accounts.drop(s, two); await gone(t + "の2つ目を外して、中身が消える"); check(t + "は1つに戻る", names(s) == first && Accounts.face(s, two) == nil, "\(names(s))"); if i == 1 { await gates(); await hall() }
            if i == 0 {   // シークレットモード: まっさらな場所に替わり、アカウントの一覧も選んでいるものも変わらず、写しを残さず、終わると元の画面に戻って、場所ごと消えるか
                func veil() -> String { sites[0]?.debugVeil ?? "-" }; func copied(_ n: String) -> Bool { LastScreen.debugList.contains("last2-" + n.prefix(4)) }
                await nap(600); check("シークレットモードのボタンが出ている", veil() == "切り", veil()); sites[0]?.debugSecret(); await until("シークレットモードに替わる", 40) { Accounts.secret != nil && here() }; let n = Accounts.secret ?? ""; check("入れたとき、ひとこと出る", Word.debugText.contains("履歴に残りません"), Word.debugText); await nap(600)
                check("まっさらな場所で開く", await js("localStorage.who") == "undefined"); check("覚えを残さない印が付き、住所には残らない", await js("localStorage.getItem('nf-secret')+location.hash") == "1"); check("ボタンが入りになる", veil() == "入り", veil()); check("アカウントの一覧も、選んでいるものも変わらない", names(s) == first && (UserDefaults.standard.string(forKey: "account-yt") ?? "").isEmpty, "\(names(s))")
                var f = "0"; let c = clock(); while f == "0", clock() - c < 20 { await nap(300); f = await js("document.querySelectorAll('[data-nf-state]').length") }; check("シークレットモードでもフィルターが動く", (Int(f) ?? 0) > 0, "判定済み\(f)")
                sites[0]?.keep(); await nap(1500); check("画面の写しを残さない", !copied(n) && !n.isEmpty, LastScreen.debugList)
                _ = await js("(location.href='https://accounts.google.com/ServiceLogin?x=1',1)"); await nap(1500); check("ログインへは進まず、わけを出す", path() == "m.youtube.com" && Word.debugText.contains("ログインできません"), path() + " " + Word.debugText)
                sites[0]?.debugPlay("/watch?v=aaaaaaaaa11"); await until("シークレットモードでも動画が始まる", 90) { sites[0]?.sounding == true }; let m = (try? await sites[0]?.debugFilm?.callAsyncJavaScript("return String(localStorage.getItem('nf-secret'))", contentWorld: .page)) as? String ?? "-"; check("動画も、同じ場所で開く", m == "1", m); sites[0]?.debugClose(); await nap(1000)
                sites[0]?.debugSecret(); await until("シークレットモードを終わる", 40) { Accounts.secret == nil && here() }; await nap(600); check("元のアカウントの画面に戻る", await js("localStorage.who") == "a" && Accounts.now(s).isEmpty && veil() == "切り", veil())
                await gone("シークレットモードの記録が消える"); let left = await WKWebsiteDataStore.allDataStoreIdentifiers; check("場所ごと消えている", !left.contains { $0.uuidString == n }, "残り\(left.count)")
                sites[0]?.debugSecret(); await until("もう一度シークレットモードにする", 40) { Accounts.secret != nil && here() }; check("前とは別の場所になる", Accounts.secret != n); await nap(600); account(0, .to("")); await until("アカウントを選ぶと、シークレットモードが終わる", 40) { Accounts.secret == nil && here() }; await gone("2度目の記録も消える")
            }
        }
        say("END")
    }
    /// -tour : 画面を、縦と横で順に開いて見せる。1つ見せるたびに tour.txt へ SNAP と書き、外の係(tools/cloud/sim/tour.sh)が写真に撮る。撮れると係が tour.shot に枚数を書くので、それまで先へ進まない(遅い Mac で、写真と場面がずれないように)。指は使わないので、遅い Mac でも動く。
    /// -noig を付けると、本物のYouTubeを見る(GitHub の Mac からは「ロボットでないことの確認」が出て、動画の中身は流れない。くぐり抜けず、並び方だけを見る)
    /// 小窓の試験(tools/cloud/sim/pip.sh)。BG と書いたら、台本がアプリを閉じて、しばらくしてまた開く。閉じているあいだに動画が小さな窓に移り、戻ると元の場所で続くか
    private func pip() async {
        var lines: [String] = []; let out = URL.documentsDirectory.appending(path: "pip.txt")
        func say(_ s: String) { lines.append(s); let all = lines.joined(separator: "\n"); Self.pen.async { try? all.write(to: out, atomically: true, encoding: .utf8) } }
        func nap(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func until(_ n: String, _ most: Double, _ f: () -> Bool) async -> Bool { let t = CACurrentMediaTime(); while !f() { if CACurrentMediaTime() - t > most { say("NG \(n) 待っても来ない"); return false }; await nap(0.2) }; return true }
        while !home.canHost { await nap(0.1) }; prepare(0); jump(0); guard let y = sites[0], await until("YouTubeが開く", 60, { y.arrived }) else { say("END"); return }
        say("小窓が使える=\(Pip.works)"); await nap(2); y.debugPlay("/watch?v=aaaaaaaaa11"); guard await until("動画が始まる", 60, { y.sounding }) else { say("END"); return }; await nap(3)
        func look() async -> String { (try? await y.debugFilm?.evaluateJavaScript("(v=>[v.webkitPresentationMode,v.paused?'止':'流',v.currentTime.toFixed(1),document.visibilityState,v.webkitSupportsPresentationMode('picture-in-picture')].join(' '))(document.querySelector('video'))")) as? String ?? "返事なし" }
        func finger() -> String { String(format: "%.1f秒前 上から%.0f 下から%.0f", CACurrentMediaTime() - Room.press.at, Double(min(9999, Room.press.top)), Double(min(9999, Room.press.foot))) }
        /// 閉じてもらい、閉じているあいだと、戻ったあとを見る。小窓が使えない模擬機(iPhone)では、音だけが続けばよい
        let C = NotificationCenter.default; var ears = [(UIApplication.willResignActiveNotification, "アプリwillResignActive"), (UIApplication.didBecomeActiveNotification, "アプリdidBecomeActive"), (UIApplication.didEnterBackgroundNotification, "アプリdidEnterBackground"), (UIApplication.willEnterForegroundNotification, "アプリwillEnterForeground"), (UIScene.willDeactivateNotification, "画面willDeactivate"), (UIScene.didActivateNotification, "画面didActivate"), (UIScene.didEnterBackgroundNotification, "画面didEnterBackground"), (UIScene.willEnterForegroundNotification, "画面willEnterForeground")].map { n, s in C.addObserver(forName: n, object: nil, queue: nil) { _ in MainActor.assumeIsolated { Pip.note("合図 " + s) } } }
        for (n, s) in [(UIWindow.didBecomeVisibleNotification, "窓が見えた"), (UIWindow.didBecomeHiddenNotification, "窓が隠れた")] { ears.append(C.addObserver(forName: n, object: nil, queue: nil) { x in MainActor.assumeIsolated { Pip.note(s + " " + (x.object.map { String(describing: type(of: $0)) } ?? "?")) } }) }
        for (n, s) in [(UIScene.willConnectNotification, "場所が増えた"), (UIScene.didDisconnectNotification, "場所が減った")] { ears.append(C.addObserver(forName: n, object: nil, queue: nil) { x in MainActor.assumeIsolated { Pip.note(s + " \(x.object.map { String(describing: type(of: $0)) } ?? "?") \((x.object as? UIScene)?.session.role.rawValue ?? "-") 全部で\(UIApplication.shared.connectedScenes.count)") } }) }   // 窓を置く場所は、iPhoneが「出してよい」と返事をしたときに、アプリの中に1つ増えるはず
        defer { for e in ears { C.removeObserver(e) } }
        /// 戻ったあとも画面をおおっている、アプリのものではない窓の数(途中で止まると、WebKitの見えない窓が残って、触れなくなる)
        func cover() -> Int { (view.window?.windowScene?.windows ?? []).filter { !$0.isHidden && $0 !== view.window && type(of: $0) == UIWindow.self }.count }
        /// lock: 閉じるかわりに、画面を消す(tools/cloud/sim/finger/Finger.swift の testLock)。窓は見えないので、音が続くかだけを見る
        func away(_ n: String, quick: Bool = false, lock: Bool = false, cut: Bool = false, home: String = "inline", first: (() async -> Void)? = nil) async {
            _ = try? await y.debugFilm?.evaluateJavaScript("(v=>{if(!window.nfBeat)document.addEventListener('timeupdate',(e)=>{if(!e.target.paused)window.nfBeat.push(Date.now()/1000)},true);window.nfBeat=[];v.currentTime=1;v.play();return 0})(document.querySelector('video'))"); await nap(2)   // 見本の動画は90秒しかないので、毎回、頭から。nfBeat: 動画が進んだ時刻
            Pip.debugQuick = quick; Pip.debugCut = cut; Pip.debugBegan = nil; Pip.debugLog = []; await first?(); say("--- \(n) 前: \(await look()) 隠れている=\(y.view.isHidden)"); let t = CACurrentMediaTime(), was = Double((await look()).split(separator: " ").dropFirst(2).first ?? "") ?? -1; say(n)
            while UIApplication.shared.applicationState != .background { if CACurrentMediaTime() - t > 75 { for x in Pip.debugLog { say("    " + x) }; say("NG \(n) 閉じられない(アプリ\(UIApplication.shared.applicationState.rawValue) 画面\(view.window?.windowScene?.activationState.rawValue ?? -9))"); return }; await nap(0.05) }
            let left = CACurrentMediaTime(), from = Date.now.timeIntervalSince1970; var seen = "", beat = left, gap = 0.0, asking = false   // gap: アプリ自身の時計が、いちばん空いた長さ
            func ask() async { let l = await look(), k = "\(Pip.on ? "窓あり" : "窓なし") " + l.split(separator: " ").enumerated().filter { $0.offset != 2 }.map { String($0.element) }.joined(separator: " "); if k != seen { seen = k; say(String(format: "    %.1f秒 %@ %@", CACurrentMediaTime() - left, k, l)) }; asking = false }
            while UIApplication.shared.applicationState != .active { let at = CACurrentMediaTime(); gap = max(gap, at - beat); beat = at; if !asking { asking = true; Task { await ask() } }; await nap(0.4) }   // 返事は待たずに次へ進む。閉じているあいだは、iOS 27では、ページからの返事が開き直すまで来ないことがある(試験 #372)
            let off = CACurrentMediaTime() - left, till = Date.now.timeIntervalSince1970, up = seen.hasPrefix("窓あり"); gap = max(gap, CACurrentMediaTime() - beat); say(String(format: "--- アプリの時計の、いちばん長い空き%.1f秒", gap)); await nap(3)
            // 音が続いていたかは、ページ自身が書き留めた、動画の進み(0.25秒ごとの知らせ)で決める
            let held = (try? await y.debugFilm?.evaluateJavaScript("((a,b)=>{let g=0,at=0,p=null,n=0;for(const t of window.nfBeat||[]){if(t<a-1||t>b+1)continue;n++;if(p&&t-p>g){g=t-p;at=p-a}p=t}return [n?Math.max(g,b-1-p):99,at,n].join(' ')})(\(from),\(till))")) as? String ?? "99 0 0", rest = held.split(separator: " ").compactMap { Double($0) }
            let hole: Double = rest.first ?? 99, at: Double = rest.count > 1 ? rest[1] : 0, heard: Double = rest.last ?? 0, soft = quick || cut || lock
            say((soft ? "--- " : hole < 4 ? "OK " : "NG ") + String(format: "%@ 閉じているあいだ、音がとぎれない いちばん長い空き%.1f秒(閉じてから%.1f秒後) 知らせ%.0f回", n, hole, at, heard)); if quick { _ = await until("\(n) 開き直したあと、また流れる", 40, { y.sounding && y.debugFilm != nil }); await nap(2) }; let l = await look(), now = Double(l.split(separator: " ").dropFirst(2).first ?? "") ?? -1
            for x in Pip.debugLog { say("    " + x) }; if lock || n.hasPrefix("SWIPE") { say("    最後の指 " + finger() + " (離れたのは\(String(format: "%.1f", CACurrentMediaTime() - left))秒前)") }
            say((lock || quick || cut ? "--- " : up == Pip.works ? "OK " : "NG ") + "\(n) 閉じているあいだの小さな窓=\(up)"); say((l.hasPrefix(home + " 流") && !Pip.on && cover() == (home == "inline" ? 0 : 1) ? "OK " : "NG ") + "\(n) 戻ると、元の場所で続く \(l) 残った窓\(cover())")
            say((now - was > off * 0.8 ? "OK " : cut ? "--- " : "NG ") + String(format: "%@ 止まらずに流れ続けた 閉じていた%.1f秒 進んだ%.1f秒", n, off, now - was))   // cut: 出きる前に離れきったときは、窓が出ないこともある。戻ったら続きが流れればよい
        }
        /// 上の端から、通知を引き下ろしてもらう。アプリは閉じていないので、窓は出ないのがよい
        func pull(_ n: String) async {
            Pip.debugQuick = false; Pip.debugLog = []; say(n); let t = CACurrentMediaTime()
            while UIApplication.shared.applicationState == .active { if CACurrentMediaTime() - t > 60 { say("--- \(n) 引き下ろせない 最後の指 \(finger())"); return }; await nap(0.05) }
            let f = finger(); say("    前にいない"); while UIApplication.shared.applicationState != .active, CACurrentMediaTime() - t < 90 { await nap(0.2) }; await nap(2)
            for x in Pip.debugLog { say("    " + x) }; let asked = Pip.debugLog.contains { $0.contains("頼む") }; say((asked ? "NG " : "OK ") + "\(n) 引き下ろしただけでは、窓を出さない 最後の指 \(f)")
        }
        if ProcessInfo.processInfo.arguments.contains("-lock") {
            // LOCK1: 見ている途中で画面を消す(窓は出さない) LOCK2: 払って閉じ、窓が出てから画面を消す(iPhoneが動画を止めるので、続きを流す)
            await away("LOCK1", lock: true); await nap(2); Pip.debugGlow = 0; await away("LOCK2", lock: true); Pip.debugGlow = nil; await nap(2); await pull("PULL1"); for n in ["SWIPE1", "SWIPE2", "SWIPE3"] { await nap(2); await away(n) }; say("END"); return
        }
        if ProcessInfo.processInfo.arguments.contains("-sound") {
            // 小さな窓を使わずに、音だけで流し続けられるか(画面を消したときと同じ)。ページの画面・小窓・ほかのSNSを見ながらの小窓
            await away("BG1"); await nap(2); y.debugShrink(); await nap(2); await away("BG2"); await nap(2); jump(1); await nap(3); await away("BG3"); await nap(2); await away("BG4"); await nap(2); jump(2); await nap(5); await away("BG5"); await nap(1); jump(0); await nap(2); await away("BG6"); say("END"); return
        }
        Pip.debugAny = true; await away("BG1"); await nap(2); await away("BG1B", cut: true); await nap(2); y.debugShrink(); await nap(2); await away("BG2"); await nap(2); await away("BG2B"); await nap(2); jump(1); await nap(4); await away("BG3"); await nap(1); jump(0); await nap(3)
        // BG4: アプリが前にいるあいだに頼み、窓が出てから離れる BG5: 全画面で見ているときに離れる(iPhoneが自分で窓にし、戻ると全画面) BG6: 比べるため、頼むだけで待たない
        await away("BG4", first: { if let w = y.debugFilm { Pip.ask(w) }; let t = CACurrentMediaTime(); while Pip.works, !Pip.on, CACurrentMediaTime() - t < 12 { await nap(0.1) } }); await nap(2)
        func mode(_ m: String) async { _ = try? await y.debugFilm?.evaluateJavaScript("(v=>{v.webkitSetPresentationMode('\(m)');return 0})(document.querySelector('video'))"); await nap(6) }
        await away("BG5", home: Pip.works ? "fullscreen" : "inline", first: { if Pip.works { await mode("fullscreen") } }); await mode("inline"); await away("BG6", quick: true); say("END")
    }
    private func tour() async {
        var lines: [String] = [], way = "p"; let out = URL.documentsDirectory.appending(path: "tour.txt")
        func say(_ s: String) { lines.append(s); let all = lines.joined(separator: "\n"); Self.pen.async { try? all.write(to: out, atomically: true, encoding: .utf8) } }
        func nap(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        var shots = 0; let ack = URL.documentsDirectory.appending(path: "tour.shot"); try? FileManager.default.removeItem(at: ack)
        func taken() -> Int { Int(((try? String(contentsOf: ack, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 }
        func snap(_ n: String) async { shots += 1; say("SNAP \(way)-\(n)"); let t = CACurrentMediaTime(); while taken() < shots, CACurrentMediaTime() - t < 40 { await nap(0.1) } }
        /// 画面が落ち着くまで少し待ってから、写真に撮ってもらう
        func show(_ n: String, _ s: Double = 2) async { await nap(s); await snap(n) }
        func until(_ n: String, _ most: Double, _ f: () -> Bool) async { let t = CACurrentMediaTime(); while !f() { if CACurrentMediaTime() - t > most { say("NG \(n) 待っても来ない"); return }; await nap(0.2) } }
        /// 窓の大きさを変える。画面より横に長いときは、縮めて画面に収める
        func window(_ s: CGSize) {
            guard let win = view.window, win.bounds.size != s else { return }; let b = win.screen.bounds.size, k = min(1, b.width / s.width)
            reshape(); home.reshape(); sites.values.forEach { $0.reshape() }
            win.transform = .identity; win.frame = CGRect(origin: .zero, size: s); if k < 1 { win.transform = CGAffineTransform(scaleX: k, y: k); win.center = CGPoint(x: b.width / 2, y: b.height / 2) }
            win.layoutIfNeeded(); home.reshaped(); sites.values.forEach { $0.reshaped() }
        }
        /// 向きを変える。iPadは、アプリの側からは向きを変えられないので、窓を横長にしてまねる(本当に向きを変える試験は pad.sh)
        func turn(_ land: Bool) async {
            way = land ? "l" : "p"; guard let b = view.window?.screen.bounds.size else { return }; window(land ? CGSize(width: b.height, height: b.width) : b); await nap(3)
            let i = view.safeAreaInsets; say("--- \(way) 画面\(Int(view.bounds.width))x\(Int(view.bounds.height)) 余白 上\(i.top) 下\(i.bottom) 左\(i.left)"); if land != (view.bounds.width > view.bounds.height) { say("NG 向きが変わっていない") }
        }
        /// ページに伝わっている大きさと、画面の中での場所
        func size(_ n: String, _ w: WKWebView?) async {
            guard let w else { say("NG \(n)のページがない"); return }
            let r = (try? await w.callAsyncJavaScript("const r=e=>{const q=e?.getBoundingClientRect();return q?[q.x,q.y,q.width,q.height].map(Math.round).join(','):'-'},C='ytm-rich-item-renderer, ytm-video-with-context-renderer, article',c=[...document.querySelectorAll(C)].map(e=>e.getBoundingClientRect()).filter(q=>q.height>40);const v=visualViewport,lane=Math.round(v.width*v.scale),all=document.documentElement.scrollWidth,due=\(Pad.on)&&!/youtube/.test(location.hostname)?Math.min(470,lane):innerWidth;return JSON.stringify({bad:Math.abs(innerWidth-due)>2||all>innerWidth+(lane<467?0:2),ua:navigator.userAgent.slice(12,60),on:navigator.platform,inner:innerWidth+'x'+innerHeight,wide:all,lane,scale:v.scale,theme:document.querySelector('meta[name=theme-color]')?.content,path:location.pathname,cards:c.length,columns:new Set(c.map(q=>Math.round(q.x))).size,first:r(document.querySelector(C)),player:r(document.querySelector('#movie_player')),video:r(document.querySelector('video'))})", contentWorld: .page)) as? String ?? "失敗"
            let f = w.convert(w.bounds, to: view); say("--- \(n) \(r) 画面での場所 \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) 大きく\(w.scrollView.zoomScale)"); if r.hasPrefix("{\"bad\":true") { say("NG \(n)の並ぶ幅がおかしい(右がはみ出す)") }
        }
        /// 左右の余白に触れても、真ん中のページが受け取るか
        func edges(_ n: String, _ w: WKWebView) { for x in [CGFloat(12), view.bounds.width - 12] { let v = view.hitTest(CGPoint(x: x, y: view.bounds.height * 0.5), with: nil), ok = v.map { $0 === w.scrollView || $0.isDescendant(of: w) } ?? false; say((ok ? "OK " : "NG ") + "\(n)の余白(\(Int(x)))に触れると、ページが受け取る") } }
        /// iPadの縦のメニューが、ページに重ならずに左の余白にあり、どのボタンも押せるか
        func beside() {
            guard Pad.on else { return }; guard let r = home.debugRail else { say("NG 縦のメニューが出ていない"); return }; let l = home.debugLane
            say((r.maxX <= min(l.0.minX, l.1.minX) && r.minX > 8 && r.minY > brim && r.maxY < view.bounds.height ? "OK " : "NG ") + "縦のメニューは、左の余白に収まる \(r) ページ\(l.0) リール\(l.1)")
            let bad = (0..<5).filter { !(view.hitTest(CGPoint(x: r.midX, y: r.minY + 4 + (r.height - 8) / 5 * (CGFloat($0) + 0.5)), with: nil) is UIButton) }; say((bad.isEmpty ? "OK " : "NG ") + "縦のメニューの5つのボタンが押せる \(bad)")
        }
        /// 引いて止めたところ・離して待っているところ
        func tall(_ w: WKWebView) async -> Double { (try? await w.callAsyncJavaScript("return visualViewport.height*visualViewport.scale", contentWorld: .page)) as? Double ?? -1 }
        /// 読み直した新しいページに、まだ上の段がない(にせのサイトの LATE)
        func bald(_ w: WKWebView) async -> Bool { (try? await w.callAsyncJavaScript("return location.pathname==='/'&&document.readyState==='complete'&&!document.querySelector('.top')", contentWorld: .page)) as? Bool ?? false }
        func pull(_ n: String, _ p: Pull?, _ w: WKWebView, _ rest: () -> Bool) async {
            guard let p else { say("NG \(n)の引く動きがない"); return }; w.scrollView.contentOffset.y = 0; await nap(0.6); Pull.debugStay = true; let eye: Blink? = n == "ig" ? Blink({ self.home.debugHome?.crown == true && self.home.debugBar }) : nil; p.debugPull(64); await show(n + "-pull", 0.6); p.debugLet(); await show(n + "-wait", 0.9); let a = await tall(w); p.debugTell(); await nap(0.4); let b = await tall(w); if n == "ig" { let t = CACurrentMediaTime(); var hit = false; while !hit, CACurrentMediaTime() - t < 8 { hit = await bald(w); if !hit { await nap(0.1) } }; say("--- 組み立て中のページを見られた=\(hit)"); if hit { await show("ig-bald", 0.1) } }; Pull.debugStay = false; await until(n + "の読み直しが終わる", 40, rest); await show(n + "-after"); if let k = eye?.stop() { say((k == 0 ? "OK " : "NG ") + "読み直すあいだも、ロゴの段と下のメニューが消えない 消えた\(k)回") }; let c = await tall(w), all = Double(w.bounds.height)
            say((abs(c - all) < 4 ? "OK " : "NG ") + "\(n)の見えている高さが、読み直したあと元に戻る 待つあいだ\(Int(a)) 測り直すと\(Int(b)) 戻ったあと\(Int(c)) 本当は\(Int(all))"); if !p.debugClean { say("NG \(n)の動きの後片付けが残っている") }
        }
        /// Xで、消した投稿の跡が空いたまま残っていないか。送って止めて、見えている投稿のすきまを測る(にせのX xnew.html の __hole)
        func holes(_ w: WKWebView, _ shots: Bool = false) async {
            let deep = (try? await w.callAsyncJavaScript("return window.__old?__old():0", contentWorld: .page)) as? Double ?? 0; w.scrollView.contentOffset.y = CGFloat(deep); await nap(1.5)   // 新しく届いた投稿には、消えるものが無いので飛ばす
            var all: [Int] = []; for k in 0..<8 { w.scrollView.contentOffset.y += 430; await nap(1); all.append(Int((try? await w.callAsyncJavaScript("return window.__hole?__hole():9999", contentWorld: .page)) as? Double ?? 9999)); if shots, k % 2 == 1 { await show("x-list\(k)", 0.2) } }
            let cut = (try? await w.callAsyncJavaScript("return document.querySelectorAll('li.nf-thin').length", contentWorld: .page)) as? Int ?? 0, found = (try? await w.callAsyncJavaScript("return document.documentElement.dataset.nfHole||''", contentWorld: .page)) as? String ?? ""
            say(((all.max() ?? 9999) < 24 && cut > 0 ? "OK " : "NG ") + "Xの、消した投稿の跡が詰まっている すきま\(all)px 消した行\(cut) あとから見つけた分「\(found)」"); w.scrollView.contentOffset.y = 0; await nap(0.5)
        }
        func swipe(_ to: Int) async { lift(); let a = pos; for k in 1...12 { place(a + (CGFloat(to) - a) * 0.45 * CGFloat(k) / 12); await nap(0.016) }; if abs(CGFloat(to) - a) > 0.5 { await show("swipe\(to)", 0.4) }; settle(to, 2); await until("めくり終わる", 20) { !moving }; await nap(1.5) }
        guard ProcessInfo.processInfo.arguments.contains("-noig") else {
            await until("3つとも開く", 240) { home.debugHome?.ready == true && sites[0]?.arrived == true && sites[2]?.arrived == true }; await nap(4)
            if ProcessInfo.processInfo.arguments.contains("-xlist") {   // 早く済む分だけ: Xの一覧と、インスタのログイン前の入口
                await swipe(2); await show("x"); if let x = sites[2] { await holes(x.debugWeb, true) } else { say("NG Xがない") }; await swipe(1); let ig = home.debugHome?.web
                _ = try? await ig?.callAsyncJavaScript("document.cookie='out=1;path=/;max-age=9999';location.reload()", contentWorld: .page); await until("入口が出る", 60) { home.debugHall?.face == .door && home.debugHall?.rising == false }; await show("hall"); view.window?.overrideUserInterfaceStyle = .dark; await nap(1); await show("hall-dark"); view.window?.overrideUserInterfaceStyle = .unspecified
                home.debugHall?.debugPress(0); await until("ログインの画面が開く", 60) { home.debugHall?.face == .row }; await show("login"); _ = try? await home.debugHome?.web.callAsyncJavaScript("document.cookie='out=;path=/;max-age=0';location.href='/'", contentWorld: .page)
                await until("ホームに戻る", 90) { home.debugHall == nil && home.debugHome?.ready == true && home.debugHome?.crown == true }; await show("hall-after"); say("END"); return
            }
            for land in [false, true] {
                await turn(land); if at != 1 { await swipe(1) }; guard let ig = home.debugHome?.web else { continue }; await show("ig"); await size("インスタ", ig); edges("インスタ", ig); beside(); await pull("ig", home.debugPuller, ig) { home.debugHome?.resting == true }
                _ = try? await ig.evaluateJavaScript("(document.querySelector('a[href=\"/user1/\"]')?.click(),1)"); await until("アカウントが開く", 25) { home.debugGuest?.url?.path.hasPrefix("/user1") == true }; await nap(3); await show("ig-user"); await size("アカウント", home.debugGuest); home.debugClose(); await nap(2); await show("ig-closed", 2.5)
                home.settings(); await until("設定の窓が出る", 40) { home.debugSheet != nil }; await nap(1.5); await show("ig-settings", 2.5); say("--- 設定の窓 \(home.debugSheet ?? .zero)"); home.dismiss(animated: false); await until("設定の窓が閉じる", 10) { home.debugSheet == nil }; await nap(1)
                await swipe(2); guard let x = sites[2] else { continue }; await show("x"); await size("X", x.debugWeb); edges("X", x.debugWeb); await holes(x.debugWeb); x.debugSettings(); await until("Xでも設定の窓が出る", 40) { home.debugSheet != nil }; await nap(1); say("--- Xの設定の窓 \(home.debugSheet ?? .zero)"); home.dismiss(animated: false); await until("Xでも設定の窓が閉じる", 10) { home.debugSheet == nil }; await pull("x", x.debugPuller, x.debugWeb) { x.debugState.rest }
                await swipe(1); await swipe(0); guard let y = sites[0] else { continue }; await show("yt"); await size("YouTube", y.debugWeb); await pull("yt", y.debugPuller, y.debugWeb) { y.debugState.rest }
                y.debugPlay("/watch?v=aaaaaaaaa11"); await until("動画が始まる", 90) { y.sounding }; await nap(2); await show("film"); await size("動画", y.debugFilm); await turn(!land); await show("film-turned"); await turn(land); y.debugShrink(); await nap(1.5); await show("mini"); y.debugClose(); await nap(1)
                y.debugSecret(); await until("シークレットモードになる", 60) { sites[0] !== y && sites[0]?.arrived == true && pan.isEnabled }; await show("yt-secret-word", 0.6); await show("yt-secret", 4.5); let edge = sites[0]?.debugGap ?? -1; say((edge > 3 ? "OK " : "NG ") + "シークレットモードのボタンが、隣のロゴと重ならない すきま\(edge)")
                sites[0]?.debugSecret(); await until("シークレットモードを終わる", 60) { Accounts.secret == nil && sites[0]?.arrived == true && pan.isEnabled }; await nap(4)
            }
            await turn(false); await swipe(1); await show("ig-again")
            // ほかのアプリと並べた細い窓のまね(iPadだけ)。窓の幅を変えて、3つとも見る
            if Pad.on, let was = view.window?.bounds.size {
                for (n, w) in [("n", CGFloat(400)), ("m", 600)] {
                    way = n; window(CGSize(width: w, height: was.height)); await nap(2.5); say("--- 細い窓 画面\(Int(view.bounds.width))x\(Int(view.bounds.height))"); await show("ig"); await size("インスタ", home.debugHome?.web)
                    await swipe(2); await show("x"); await size("X", sites[2]?.debugWeb); await swipe(1); await swipe(0); await show("yt"); await size("YouTube", sites[0]?.debugWeb); await swipe(1)
                }
                window(was); await nap(2); way = "p"; await show("ig-wide-again")
            }
            // ログイン前の入口と、ログインの画面。終わったら、もとのログインに戻す
            if at == 1 {
                func run(_ s: String) async { _ = try? await home.debugHome?.web.callAsyncJavaScript(s, contentWorld: .page) }
                await run("document.cookie='out=1;path=/;max-age=9999';location.reload()"); await until("入口が出る", 40) { home.debugHall?.face == .door && home.debugHall?.rising == false }; await show("hall")
                if Pad.on { await turn(true); await show("hall"); view.window?.overrideUserInterfaceStyle = .dark; await nap(1); await show("hall-dark"); await swipe(2); await swipe(1); if home.debugHall?.face != .door { say("NG 払って戻ると、入口が消えている") }; await show("hall-back"); for (n, w) in [("n", CGFloat(400)), ("m", 600)] { way = n; window(CGSize(width: w, height: 600)); await show("hall") }; await turn(true) }
                home.debugHall?.debugPress(0); await until("ログインの画面が開く", 40) { home.debugHall?.face == .row }; await show("login"); await size("ログインの画面", home.debugHome?.web); view.window?.overrideUserInterfaceStyle = .unspecified; await turn(false); await show("login")
                await run("document.cookie='out=;path=/;max-age=0';location.href='/'"); await until("ホームに戻る", 60) { home.debugHall == nil && home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false }; await show("hall-after")
            }
            // ページが落ちたとき(メモリが足りないiPhoneで起きる): 開き直すあいだも、ロゴの段と下のメニューが残るか
            if at == 1, let ig = home.debugHome?.web, let p = ig.value(forKey: "_webProcessIdentifier") as? Int32, p > 0 {
                _ = try? await ig.callAsyncJavaScript("localStorage.late=1", contentWorld: .page); await nap(0.5); let eye = Blink({ self.home.debugHome?.crown == true && self.home.debugBar }); kill(p, SIGKILL); await until("ページが落ちたと分かる", 15) { home.debugHome?.ready == false }; await show("ig-killed", 1)
                await until("落ちたページを開き直す", 60) { home.debugHome?.ready == true }; let k = eye.stop(); say((k == 0 ? "OK " : "NG ") + "開き直すあいだも、ロゴの段と下のメニューが残る 消えた\(k)回"); await show("ig-killed-after")
                // 前回の画面が残っていれば、輪ではなく、その画面を出しておく
                home.leave(); await nap(2); _ = try? await ig.callAsyncJavaScript("localStorage.late=1", contentWorld: .page); await nap(0.5)
                if let p = ig.value(forKey: "_webProcessIdentifier") as? Int32, p > 0 {
                    kill(p, SIGKILL); await until("もう一度落ちたと分かる", 15) { home.debugHome?.ready == false }; say((home.debugStale ? "OK " : "NG ") + "開き直すあいだ、前回の画面を出しておく"); await show("ig-killed-shade", 1)
                    await until("もう一度開き直す", 60) { home.debugHome?.ready == true }; await nap(1); say((!home.debugStale ? "OK " : "NG ") + "開き直したら、前回の画面をどける"); await show("ig-killed-shade-after")
                } else { say("NG もう一度落とすページが見つからない") }
            } else { say("NG 落とすページが見つからない") }
            say("END"); return
        }
        while !home.canHost { await nap(0.2) }; prepare(0); jump(0); guard let y = sites[0] else { say("END"); return }
        y.debugWeb.load(URLRequest(url: URL(string: "https://m.youtube.com/results?search_query=%E5%A4%A9%E6%B0%97")!)); await nap(16)
        for land in [false, true] {
            await turn(land); await nap(3); await show("yt-list"); await size("YouTubeの一覧", y.debugWeb)
            let h = (try? await y.debugWeb.callAsyncJavaScript("return [...document.querySelectorAll('a[href*=\"/watch?v=\"]')].find(a=>a.getBoundingClientRect().height>40)?.getAttribute('href')||''", contentWorld: .page)) as? String ?? ""; say("--- 開く動画 \(h.isEmpty ? "見つからない" : "あり")")
            if !h.isEmpty { y.debugPlay(h); await nap(20); say("--- 動画は\(y.sounding ? "流れている" : "流れていない(この Mac では、確認の画面で止められる)")"); await show("yt-film"); await size("動画", y.debugFilm); await turn(!land); await nap(2); await show("yt-film-turned"); await size("動画(向きを変えた)", y.debugFilm); await turn(land); await nap(1); y.debugShrink(); await nap(1.5); await show("yt-mini"); y.debugClose(); await nap(1) }
            y.debugShorts(); await nap(20); await show("yt-shorts"); await size("ショート", y.debugReels.current?.web); await turn(!land); await show("yt-shorts-turned"); await turn(land); y.debugTop(); await nap(4)
            if y.debugWeb.url?.path != "/results" { y.debugWeb.load(URLRequest(url: URL(string: "https://m.youtube.com/results?search_query=%E5%A4%A9%E6%B0%97")!)); await nap(10) }
        }
        await turn(false)   // 本物のXは、この Mac からは確認の画面で止められるので、開かない
        say("END")
    }
    private nonisolated static let pen = DispatchQueue(label: "pen", qos: .userInitiated)
    private final class Pulse { var last = 0.0, gaps: [Double] = []; @objc func tick(_ l: CADisplayLink) { if last > 0 { gaps.append((l.timestamp - last) * 1000) }; last = l.timestamp } }
    /// -demo : にせのサイトで、切り替え・読み直し・流し続けるのを自動で試し、書類フォルダの demo.txt に書く(tools/cloud/sim)
    private func demo() async {
        var lines: [String] = []; let out = URL.documentsDirectory.appending(path: "demo.txt"), clock = CACurrentMediaTime
        func say(_ s: String) { lines.append(String(format: "%.2f ", Date().timeIntervalSince1970) + s); let all = lines.joined(separator: "\n"); Self.pen.async { try? all.write(to: out, atomically: true, encoding: .utf8) } }
        func nap(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func check(_ n: String, _ ok: Bool, _ more: String = "") { say((ok ? "OK " : "NG ") + n + " " + more) }
        func until(_ n: String, _ most: Double, _ f: () -> Bool) async { let t = clock(); while !f() { if clock() - t > most { say("NG " + n + " 待っても来ない"); return }; await nap(25) }; say("OK \(n) \(Int((clock() - t) * 1000))ms") }
        func roll(_ w: WKWebView, _ d: CGFloat, _ n: Int, _ see: () -> Void) async { for _ in 0..<n { let s = w.scrollView; s.contentOffset.y = max(0, s.contentOffset.y + d); await nap(16); see() } }
        func beat(_ n: String, _ f: () async -> Void) async { let p = Pulse(), l = CADisplayLink(target: p, selector: #selector(Pulse.tick)); l.add(to: .main, forMode: .common); await f(); l.invalidate(); say("--- \(n): \(p.gaps.count)コマ 34ms超え\(p.gaps.filter { $0 > 34 }.count)回 最大\(Int(p.gaps.max() ?? 0))ms") }
        func clean() -> Bool { !moving && cards.isEmpty && stage.isHidden && cap.isHidden && [0, 1, 2].allSatisfy { page($0)?.view.isHidden != ($0 == at) } }
        func js(_ w: WKWebView?, _ s: String) async -> String { guard let w else { return "-" }; return (try? await w.callAsyncJavaScript("return String(" + s + ")", contentWorld: .page)) as? String ?? "失敗" }
        /// 指で引く動きのまね
        func swipe(_ to: Int, hold: Int = 0) async {
            let t = clock(); lift(); let cost = Int((clock() - t) * 1000), from = pos; for k in 1...16 { place(from + (CGFloat(to) - from) * 0.5 * CGFloat(k) / 16); await nap(12) }; await nap(hold)
            say("--- 払い始め\(cost)ms \(spent.map { Int($0 * 1000) })"); settle(to, 2)
        }
        Live.debugMiss = true   // どの絵も、1回目は時間切れになったことにする。あとで読み直して消せるかまで見る
        home.debugLean(); await until("インスタのホームが出る", 60) { home.debugHome.map { $0.ready && $0.crown && $0.resting } ?? false }; guard let ig = home.debugHome?.web else { say("END"); return }; await nap(800)
        var gone = 0; let see = { if self.home.debugHome?.crown != true { gone += 1 } }
        await beat("インスタを送る") { await roll(ig, 24, 80, see); await roll(ig, -18, 40, see); await roll(ig, 30, 60, see) }; check("送ってもロゴの段が消えない", gone == 0, "消えた\(gone)回 位置\(Int(ig.scrollView.contentOffset.y))"); await nap(500)

        await until("YouTubeの写しができる", 75) { looks[0] != nil }; say("--- YouTube 用意=\(sites[0]?.arrived ?? false)"); await until("Xを開き始める", 45) { sites[2] != nil }; await until("Xの写しができる", 75) { looks[2] != nil }; await nap(300); do { let n = Trail.shared.debugMost; check("裏で開くページは、1枚ずつ", n == 1, "\(n)枚"); let k = Trail.shared.debugTold; usleep(300_000); await nap(100); check("画面が止まった長さが、記録に残る", Trail.shared.debugTold > k) }
        func paint(_ n: String, _ w: WKWebView?) async { let t = clock(); _ = try? await w?.callAsyncJavaScript("await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));return 1", contentWorld: .page); say("--- \(n): 戻ってから描き始めるまで\(Int((clock() - t) * 1000))ms") }
        func seen(_ n: String, _ w: WKWebView, _ card: String) async {
            let s = w.scrollView, r = await js(w, "(()=>{const a=[...document.querySelectorAll('\(card)')],b=a.map(e=>e.getBoundingClientRect()),v=a.filter((e,i)=>b[i].height>4&&b[i].bottom>60&&b[i].top<innerHeight),h=document.elementFromPoint(innerWidth/2,innerHeight/2);return ['見える'+v.filter(e=>+getComputedStyle(e).opacity>.9).length,'範囲'+v.length,'全部'+a.length,v[0]?.dataset.nfState,'高さ'+document.documentElement.scrollHeight,'y'+scrollY,innerWidth+'x'+innerHeight,document.visibilityState,h?.localName,document.documentElement.dataset.nfActive].join(' ')})()")
            check(n + "の一覧が見えている", Int(r.dropFirst(3).prefix { $0.isNumber }) ?? 0 > 0, "\(r) / 枠\(w.frame) 中\(s.frame) 位置\(s.contentOffset.y) 大きさ\(s.contentSize.height) 透け\(w.alpha) \(s.transform == .identity)")
        }
        await beat("Xへ") { await swipe(2, hold: 1200); await until("めくり終わる", 5) { clean() } }; await until("Xのホームが出る", 30) { sites[2]?.debugWeb.alpha == 1 && sites[2]?.debugState.bar == true }; guard let x = sites[2] else { say("END"); return }; await nap(1200)
        let y0 = x.debugState.top; var moved = 0; let eye = { let s = x.debugState; if s.top != y0 || !s.bar { moved += 1 } }
        await beat("Xを送る") { await roll(x.debugWeb, 24, 80, eye); await roll(x.debugWeb, -18, 40, eye); await roll(x.debugWeb, 30, 40, eye) }; check("Xを送っても、上の段と画面の位置が変わらない", moved == 0, "変わった\(moved)回 高さ\(y0)"); await nap(500)
        // 一覧に画面の大きさを教える係にだけ、高さを高めに伝えられているか(App/sites.js の grow。ほかの部品には本当の高さ)。送っているあいだは、絵の文字を読み始めないか
        let tall = await js(x.debugWeb, "await (async()=>{let g=[0,0];const f=()=>{g=[innerWidth,innerHeight]},a=innerHeight;window.addEventListener('resize',f,{passive:true});await new Promise((r)=>setTimeout(r,1500));window.removeEventListener('resize',f);return (g[1]>a*1.5&&innerHeight===a?'OK ':'')+g+' '+a+' '+innerHeight})()"); check("Xの一覧にだけ、画面を高めに伝える", tall.hasPrefix("OK"), tall)
        let hold = Task { await TextReader.debugCalm() }; await roll(x.debugWeb, 24, 60, eye); let held0 = await hold.value; check("送っているあいだは、絵の文字を読み始めない", held0 > 0.7, String(format: "%.1f秒待った", held0)); await roll(x.debugWeb, -24, 60, eye); await nap(500)
        say("--- 起こしてから描かれるまで\(Int(roused * 1000))ms"); check("見ていないインスタのページは休んでいる", ig.napping && ig.window == nil); say("--- 開いているページ \(home.count)")
        /// ホームを押したとき、流れて戻るか(飛ばずに、少しずつ上へ動いて、一番上で終わる)
        func flow(_ n: String, _ w: WKWebView, _ tap: () -> Void, _ trace: () -> [CGFloat]) async {
            let y = w.scrollView.contentOffset.y, t = clock(); tap(); await nap(120); while w.scrollView.contentOffset.y > 1, clock() - t < 4 { await nap(20) }; await nap(60)
            let a = Array(trace().dropFirst()), h = w.bounds.height, big = zip(a, a.dropFirst()).map { $0 - $1 }.max() ?? 9999, back = zip(a, a.dropFirst()).contains { $1 > $0 + 1 }
            check(n + "のホームを押すと、流れて一番上へ戻る", y > 1500 && a.count >= 12 && big < h * 0.45 && !back && w.scrollView.contentOffset.y <= 1, "\(Int(y))から \(a.count)コマ 1コマの最大\(Int(big)) 高さ\(Int(h)) \(Int((clock() - t) * 1000))ms")
        }
        await roll(x.debugWeb, 60, 60, eye); await nap(300); await beat("Xの読み直し") { await flow("X", x.debugWeb, { x.debugHome() }, { x.debugTrace }); await nap(250); await until("Xの読み直しが終わる", 12) { x.debugState.rest } }
        check("Xは中身だけ新しくなる", await js(x.debugWeb, "document.body.innerText.includes('新しい投稿')") == "true" && x.debugWeb.scrollView.transform == .identity); await nap(500)
        // 電波が悪くて、新しいページが届かないとき(サーバーが、ページだけ返さなくなる): しばらくであきらめて、今の一覧に戻る
        func giveUp(_ n: String, _ w: WKWebView, _ least: Double, _ p: Pull?, _ go: () -> Void, _ rest: () -> Bool) async {
            _ = await js(w, "fetch('/hang?60')"); await nap(500); let t = clock(); go(); await nap(500); let on = !rest(); await until(n + "の届かない読み直しをあきらめる", 30, rest); let took = clock() - t; await nap(400)
            check(n + "は、あきらめたあとも前の一覧がそのまま使える", on && took > least && p?.may?() == true && p?.debugClean == true, "\(Int(took))秒"); await seen(n, w, "article"); _ = await js(w, "fetch('/hang?0')"); await nap(500)
        }
        await giveUp("X", x.debugWeb, 11, x.debugPuller, { x.debugHard() }, { x.debugState.rest })
        _ = await js(x.debugWeb, "dispatchEvent(new Event('nf-me'))"); await until("Xのメニューが開いたら段が引っ込む", 8) { !x.debugState.bar && x.debugState.top == y0 }; await nap(300); _ = await js(x.debugWeb, "(layers.innerHTML='',1)"); await until("閉じたら戻る", 8) { x.debugState.bar && x.debugState.top == y0 }

        // 絵を読む・自分の絵を取る・メモリが足りなくなる、を続けて起こしても落ちないか(本物のXは絵が多く、iPhoneではここが苦しい)
        check("Xの自分の絵が出る", x.debugFace); x.debugWeb.scrollView.contentOffset.y = 0
        // 模擬機の文字認識は、1枚に1分以上かかることがある。消えるまで3分待ち、かかった時間も残す。k は、絵の住所に入っている文字
        func wiped(_ n: String, _ w: WKWebView, _ k: String) async {
            let t = clock(); var s = "true"
            while s != "false", clock() - t < 180 { await nap(500); s = await js(w, "(a=>a.length?a.some(i=>{const e=i.closest('article'),c=e.closest('[data-testid=cellInnerDiv]')||e;return[e,c].every(n=>n.getBoundingClientRect().height>4&&getComputedStyle(n).visibility!=='hidden'&&+getComputedStyle(n).opacity>.05)}):'絵がない')([...document.querySelectorAll('article img[src*=\(k)]')])") }
            check(n, s == "false", "\(s == "true" ? "見えたまま " : s == "false" ? "" : s + " ")\(Int(clock() - t))秒")
        }
        var since = clock(); await wiped("Xの絵を読んで、合わない投稿を消す", x.debugWeb, "BAD")
        /// 縦書きを読む用意が終わるまで待つ。模擬機では何分もかかることがある(試験 #368 は、iOS 27で11分半)。終わったあと、読み直して消えるかを見る
        if Live.works { let t = clock(); while Live.late, clock() - t < 900 { await nap(500) }; if clock() - t > 1 { say(String(format: "--- 縦書きの用意を待った%.0f秒", clock() - t)) } }
        if Live.works { await wiped("Xの、縦書きの筆文字の投稿も消す", x.debugWeb, "FUDE") }
        func starve() { UIApplication.shared.perform(Selector(("_performMemoryWarning"))) }
        for k in 0..<4 { starve(); await nap(120); await swipe(k % 2 == 0 ? 1 : 2, hold: 80); starve(); await until("メモリが足りないまま切り替える\(k + 1)", 8) { clean() } }; check("下のメニューは、ページより手前のまま", home.debugOver); await until("Xを開き直せる", 30) { at == 2 && sites[2]?.arrived == true }; Room.debugRest(); calls = []; await nap(500)
        await until("離れたインスタが休む", 8) { ig.napping }; lag = 1200; var held = 0.0, reach = false; let mid = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        await beat("インスタへ戻る") { await swipe(1); let t = clock(); while stage.alpha > 0, !stage.isHidden, clock() - t < 6 { if awake == 1 { reach = reach || view.hitTest(mid, with: nil)?.isDescendant(of: ig) == true }; await nap(15) }; held = clock() - t; lag = 0; await until("めくり終わる", 5) { clean() } }
        check("起きるのが遅いページは、描かれるまで前の絵を出しておく", held > 1.15 && reach, "\(Int(held * 1000))ms 待つあいだも触れる=\(reach)"); await paint("インスタ", ig); say("--- 起こしてから描かれるまで\(Int(roused * 1000))ms"); check("戻ったインスタのページは起きている", !ig.napping && ig.window != nil); gone = 0; await nap(300)
        await roll(ig, 24, 60, see); await roll(ig, -18, 40, see); await roll(ig, 30, 60, see); check("SNSを切り替えたあとに送っても、ロゴの段が消えない", gone == 0, "消えた\(gone)回")
        for k in 0..<4 { lift(); settle(k % 2 == 0 ? 2 : 1); await nap(140) }; lift(); place(1.4); await nap(60); settle(1); await until("続けて何度も払っても片付く", 6) { clean() }; check("最後はインスタ", at == 1 && home.debugHome?.crown == true)
        if Live.works { ig.scrollView.contentOffset.y = 0; await wiped("インスタの、縦書きの筆文字の投稿を消す", ig, "FUDE") }   // 前は、縦書きを読むのがYouTubeのサムネだけで、そのまま出ていた(2026-12-29の「なかなかエグい投稿がフィルターされてない」)
        await roll(ig, 60, 50, see); await nap(300); let eye2 = Blink({ self.home.debugHome?.crown == true && self.home.debugBar }); await beat("インスタの読み直し") { await flow("インスタ", ig, { home.debugTap() }, { home.debugTrace }); await nap(600); await until("インスタの読み直しが終わる", 14) { home.debugHome?.resting == true } }; do { let k = eye2.stop(); check("読み直すあいだも、ロゴの段と下のメニューが消えない", k == 0, "消えた\(k)回") }; check("元の位置に戻る", ig.scrollView.transform == .identity && home.debugHome?.crown == true); await nap(600); await seen("インスタ", ig, "article")
        await until("読み直したあと、ページに「操作中」と伝わる", 20) { ig.scrollView.subviews.contains(where: \.isFirstResponder) }; check("「操作中」が、ページの中へ届く", await js(ig, "document.hasFocus()") == "true")
        await giveUp("インスタ", ig, 9, home.debugPuller, { home.debugTap() }, { home.debugHome?.resting == true }); check("あきらめても、ロゴの段と下のメニューが出ている", home.debugHome?.crown == true && home.debugBar)

        // メニューの切り替え: 隠れたホームは休み、戻すと、元の場所(下のメニューの後ろ)で起きる
        home.debugShow(3); await until("インスタの別のメニューが開く", 40) { home.debugTab(3)?.ready == true }; await nap(600); home.debugDoze(); check("隠れたホームのページは休んでいる", ig.napping && ig.window == nil); await nap(1500)
        await beat("ホームへ戻す") { let t = clock(); home.debugShow(0); say("--- 押してから戻るまで\(Int((clock() - t) * 1000))ms"); await nap(700) }; check("戻したホームは起きていて、下のメニューが手前にある", !ig.napping && ig.window != nil && !ig.isHidden && home.debugOver); await seen("メニューから戻ったインスタ", ig, "article")
        let box = UIView(frame: view.bounds), lid = UIView(), two = [WKWebView(), WKWebView()]; for v in two as [UIView] + [lid] { box.addSubview(v) }; view.insertSubview(box, at: 0); two.forEach { $0.nap() }; let off = box.subviews.count; two.forEach { $0.wake() }
        check("2枚いっしょに休ませても、起こしたときの重なりの順は変わらない", off == 1 && box.subviews == two as [UIView] + [lid]); box.removeFromSuperview()

        // メモリの決まり(2026-12-29に届いた記録で、ページがまとめて落ちたり、Xを自分で閉じたりしていた): 足りないと言われても、見ていないXは閉じずに休ませる。1分に3回言われたら閉じて、すぐ片付ける。
        // 空きが少ないあいだは開かない。空きが戻ったり、裏で落ちたりしたら、見ている画面のじゃまをせずに開き直しておく
        func end(_ w: WKWebView?) { if let p = w?.value(forKey: "_webProcessIdentifier") as? Int32, p > 0 { kill(p, SIGKILL) } else { say("NG 落とすページが見つからない") } }
        func same() -> Bool { at == 1 && clean() && home.debugHome?.ready == true && !ig.napping }
        Room.use("site0"); Room.use("site2"); Room.debugRest(); calls = []; await until("離れたXが休む", 15) { sites[2]?.debugWeb.napping == true }
        do {
            weak var old = sites[2]?.debugWeb; for _ in 0..<2 { starve(); await nap(400) }; check("足りないと2回言われても、休んでいるXは閉じない", old != nil && sites[2]?.debugWeb === old && old?.napping == true && sites[2]?.arrived == true)
            starve(); await nap(300); check("3回目で閉じる", sites[2] == nil && sites[0] == nil); await until("閉じたXのページが、すぐ片付く", 6) { old == nil }
        }
        await nap(12000); check("しばらくは、開き直さない", sites[2] == nil && sites[0] == nil && home.debugAlone, home.count); Room.debugRest(); Room.fake = 300; await nap(12000); check("空きが少ないあいだも、開き直さない", sites[2] == nil && sites[0] == nil && home.debugAlone, home.count)
        Room.fake = 500; await until("空きが少し戻ると、最後に使ったXだけ、裏で開き直す", 60) { sites[2]?.arrived == true && sites[2]?.debugWeb.napping == true }; await nap(12000); check("ほかは、まだ開かない", same() && sites[0] == nil && home.debugAlone, home.count)
        Room.fake = 4000; end(sites[2]?.debugWeb); await until("裏のXが落ちたと分かる", 15) { sites[2]?.dead == true }; check("落ちてすぐは、開き直さない", !Room.spare(must: true)); Room.debugPass(26); Room.fake = 700; let early = Room.spare(must: true), rest = Room.spare(); Room.fake = 500; check("25秒たって空きが戻っていれば、最後に使ったものだけは開いてよい", early && !rest && !Room.spare(must: true)); Room.fake = 4000; Room.debugRest(); await until("落ちたXを、裏で開き直しておく", 60) { sites[2]?.dead == false && sites[2]?.arrived == true && sites[2]?.debugWeb.napping == true }; check("そのあいだも、見ているインスタはそのまま", same())
        await until("残りも、裏で開き直しておく", 120) { sites[0]?.arrived == true && !home.debugAlone }; await nap(1500); await swipe(2); await until("めくり終わる", 5) { clean() }; await seen("開き直したX", sites[2]?.debugWeb ?? ig, "article"); await until("離れたインスタが休む", 12) { ig.napping }
        end(ig); await until("裏のインスタが落ちたと分かる", 15) { home.fallen }; Room.debugRest(); await until("落ちたインスタを、裏で開き直して休ませる", 60) { !home.fallen && home.debugHome?.ready == true && ig.napping }; check("そのあいだも、見ているXはそのまま", at == 2 && clean() && sites[2]?.debugWeb.napping == false)
        await swipe(1); await until("めくり終わる", 5) { clean() }; check("戻ると、ロゴの段と下のメニューがある", home.debugHome?.crown == true && home.debugBar && home.debugOver); await seen("開き直したインスタ", ig, "article")

        await swipe(0); await until("めくり終わる", 5) { clean() }; await until("YouTubeのホームが出る", 30) { sites[0]?.debugWeb.alpha == 1 }; guard let y = sites[0] else { say("END"); return }; await paint("YouTube", y.debugWeb); await nap(1000)
        let want = Live.works ? "101011" : "101111"; var left = ""; since = clock(); say("--- テキスト認識表示(縦書き用)が使える=\(Live.works)")
        while left != want, clock() - since < 180 { await nap(500); left = await js(y.debugWeb, "[...document.querySelectorAll('ytm-rich-item-renderer')].slice(0,6).map(e=>e.getBoundingClientRect().height>4?1:0).join('')") }
        check("サムネの文字で消す(2枚目=殺す 4枚目=縦書き だけが消える)", left == want, "\(left) \(Int(clock() - since))秒"); say("--- テキスト認識表示の1枚ごとの秒数(xは時間切れ) " + Live.debugTimes.joined(separator: " ") + " 用意中=\(Live.late)")
         await seen("YouTube", y.debugWeb, "ytm-rich-item-renderer")
        await roll(y.debugWeb, 60, 50, {}); await nap(300); _ = await js(y.debugWeb, "window.__same=1"); await beat("YouTubeの読み直し") { await flow("YouTube", y.debugWeb, { y.debugTop() }, { y.debugTrace }); await nap(600); await until("YouTubeの読み直しが終わる", 16) { y.debugState.rest } }; check("YouTubeは、ページごとではなく中身だけ新しくなる", await js(y.debugWeb, "window.__same===1&&document.body.innerText.includes('新しい動画')") == "true"); check("動きの後片付けが残っていない", y.debugPuller.debugClean); await nap(1500); await seen("読み直したYouTube", y.debugWeb, "ytm-rich-item-renderer"); await nap(2500); y.debugWeb.scrollView.contentOffset.y = 40; await nap(1500); await seen("少し送ったYouTube", y.debugWeb, "ytm-rich-item-renderer")
        // ショート: 続けて払っても、行き止まりにならないか。続きの番号は、住所から開いたときにしか届かない(本物も同じ。前は9本ほどで払えなくなった)。メモリの少ないiPhoneと同じ、2枚の持ち方で試す
        let r = y.debugReels; func flick(_ n: Int) async -> (Int, Int, Double) {
            var done = 0, wall = 0, slow = 0.0
            for _ in 0..<n { if !r.debugTurn(1) { wall += 1; let t = clock(); while clock() - t < 20, !r.debugTurn(1) { await nap(250) }; if clock() - t >= 20 { break } }; done += 1; let t = clock(); while r.current?.can != true, clock() - t < 20 { await nap(50) }; slow = max(slow, clock() - t); await nap(1000) }
            return (done, wall, slow)
        }
        r.lean(); y.debugShorts(); await until("ショートが始まる", 60) { r.current?.can == true }; await nap(1500); var f = await flick(26); check("ショートを26本続けて払っても、行き止まりにならない", f.0 == 26 && f.1 == 0, "払えた\(f.0) 行き止まり\(f.1)回 次が映るまで最大\(Int(f.2 * 1000))ms \(r.debugState)")
        r.open("shortvid500", fromList: true); await until("一覧で選んだショートが始まる", 40) { r.current?.can == true && r.current?.id == "shortvid500" }; await until("続きの番号が届く", 30) { r.debugLeft > 3 }; f = await flick(8); check("一覧で選んだ1本からも、続けて払える", f.0 == 8 && f.1 == 0, "払えた\(f.0) 行き止まり\(f.1)回 \(r.debugState)"); y.debugTop(); await nap(1200); check("ショートを閉じると、元の一覧に戻る", !r.isOpen)
        y.debugPlay("/watch?v=aaaaaaaaa11"); await until("動画が始まる", 60) { y.sounding }; await nap(2500)
        // YouTubeは、始める直前に自分で音を消す(見本も同じ順番で消す)。1本目も、続けて押した2本目も、音が戻って流れ続けるか
        func voice(_ n: String, _ v: String) async { let t = clock(); var s = ""; repeat { s = await js(y.debugFilm, "(v=>[v.muted,v.paused,v.currentTime>0,location.search].join(' '))(document.querySelector('video'))"); if s == "false false true ?v=" + v { break }; await nap(200) } while clock() - t < 20; check(n, s == "false false true ?v=" + v, s) }
        await voice("YouTubeが自分で消した音を、すぐ戻す", "aaaaaaaaa11"); y.debugPlay("/watch?v=aaaaaaaaa12"); await voice("続けて押した2本目も、音が出る", "aaaaaaaaa12"); await nap(1500); check("音を戻しても、止まらない", await js(y.debugFilm, "document.querySelector('video').paused") == "false" && y.sounding)
        // 動画の左上の矢印に、YouTubeの「○秒後に次の動画を再生」が重ならないか
        let line = await js(y.debugFilm, "(document.getElementById('player-endscreen').hidden=false,(r=>[r.left,r.top,r.width,r.height].join(' '))(document.getElementById('upnext-in-message').getBoundingClientRect()))").split(separator: " ").compactMap { Double($0) }, down = y.debugDown
        check("「○秒後に次の動画を再生」が、矢印に重ならない", line.count == 4 && down.width > 20 && !down.intersects(CGRect(x: line[0], y: line[1], width: line[2], height: line[3])), "\(line) 矢印\(down)"); await nap(700); _ = await js(y.debugFilm, "document.getElementById('player-endscreen').hidden=true")
        func away(_ n: String, film: Bool = true) async {
            let a = Double(await js(y.debugFilm, "document.querySelector('video').currentTime")) ?? -1, t = clock(); say(n)
            while UIApplication.shared.applicationState != .background { if clock() - t > 100 { say("NG 閉じられない"); return }; await nap(100) }; let left = clock()
            var beat = clock(), gap = 0.0; while UIApplication.shared.applicationState != .active { await nap(200); gap = max(gap, clock() - beat); beat = clock() }; let off = clock() - left; guard film else { return }; let b = Double(await js(y.debugFilm, "document.querySelector('video').currentTime")) ?? -1
            check(n + " アプリを閉じているあいだも流れ続ける", b - a > off * 0.85, String(format: "閉じていた%.1f秒 進んだ%.1f秒 止められていた%.1f秒", off, b - a, gap) + " 再生中=\(y.sounding)")
        }
        check("フィルターの裏方は、見ているあいだ作り直されない", home.debugBorn == 1, "\(home.debugBorn)回"); await away("BG1"); await nap(1500); y.debugShrink(); await nap(900); await swipe(1); await until("めくり終わる", 5) { clean() }; await nap(2500); check("小窓の音は、インスタへ移っても続く", y.sounding); await until("音を流していても、YouTubeの一覧のページは休む", 12) { y.debugWeb.napping }; check("音を流していても、YouTubeの一覧のページは休んでいる", y.debugWeb.napping); await away("BG2"); check("アプリを閉じているあいだに、使っていない用意を手放す", home.debugAlone, "ページ\(home.count)"); await nap(1000)
        // アプリを離れるときの写し。前の作り方(次に描くのを待つ)では、離れているあいだ返事が来ないことを、並べて確かめる
        ig.scrollView.contentOffset.y = 0; await nap(600); home.debugOld = 0; await away("BG3", film: false); say("--- 前の作り方の写しの返事 \(home.debugOld)秒(-1は、離れているあいだに来なかった)")
        check("フィルターのボタンがXに出る", (sites[2] ?? x).debugSift); say("--- 写し \(LastScreen.debugList)")
        // 前回の画面の写し。「ぼかす」で見ていた画面を残しておくと、「完全に消す」に変えたあとも、開いた直後の数秒だけ見える(2026-12-29の知らせ)。設定の窓から本当に切り替えて、同じ順番で確かめる
        let gloom = traitCollection.userInterfaceStyle == .dark; func pict() -> Date? { LastScreen.debugDate("yt", dark: gloom) }
        func choose(_ v: String) async {
            home.debugPopup = nil; y.debugSettings(); await until("設定の窓が出る(\(v))", 40) { self.home.debugSheet != nil && self.home.debugPopup != nil }; await nap(1500)
            let r = try? await home.debugPopup?.callAsyncJavaScript("const a=document.getElementById('action');a.value='\(v)';a.dispatchEvent(new Event('change'));return a.value", contentWorld: .page); check("設定の窓で選べる", r as? String == v, "\(r ?? "-")"); await nap(800)
            home.dismiss(animated: false); await until("設定の窓が閉じる(\(v))", 10) { self.home.debugSheet == nil }
        }
        let yellow = "[...document.querySelectorAll('.nf-banner')].filter(e=>{const r=e.getBoundingClientRect();return r.height>0&&r.bottom>0&&r.top<innerHeight}).length"
        await swipe(0); await until("YouTubeへ戻る", 8) { clean() && self.at == 0 }; y.debugClose(); y.debugWeb.scrollView.contentOffset.y = 0; await nap(3500); let begun = Date(); y.keep(); await until("ふつうの画面は、写しに残る", 15) { pict().map { $0 > begun } ?? false }
        await choose("blur"); await until("設定を変えると、前の設定の写しを捨てる", 15) { pict() == nil }; _ = await js(y.debugWeb, "gloom()"); var bands = "0"; let asked = clock(); while bands == "0", clock() - asked < 30 { await nap(300); bands = await js(y.debugWeb, yellow) }
        check("「ぼかす」では、黄色い帯が見えている(この試験の前提)", (Int(bands) ?? 0) > 0, bands); await nap(4000); y.keep(); await nap(2500); check("黄色い帯が見えている画面は、写しに残さない", pict() == nil)
        await choose("remove"); await until("「完全に消す」に戻すと、落ち着いたところで撮り直す", 60) { pict() != nil }; bands = await js(y.debugWeb, "document.querySelectorAll('.nf-banner').length"); check("撮り直した画面に、黄色い帯はない", bands == "0", bands)
        // 題名とコメントの和訳(App/words.js・App/Words.swift)。本物の翻訳はシミュレータでは動かないので、「訳:」を付けるだけのまね
        _ = await js(y.debugWeb, "(()=>{const a=document.createElement('h3');a.id='tongue';a.className='media-item-headline';a.innerHTML='<span>Hello bread</span>';document.querySelector('.page-container').prepend(a);return 1})()")
        func tongueText() async -> String { await js(y.debugWeb, "document.getElementById('tongue').textContent") }
        func tongueIs(_ s: String, _ to: String) async { var g = ""; let t0 = clock(); while g != to, clock() - t0 < 12 { await nap(200); g = await tongueText() }; check(s, g == to, g) }
        await tongueIs("英語の題名が、日本語になる", "訳:Hello bread"); account(0, .words); await tongueIs("切ると、元の言葉に戻る", "Hello bread"); account(0, .words); await tongueIs("入れると、また日本語になる", "訳:Hello bread")
        _ = await js(y.debugWeb, "(document.getElementById('tongue').remove(),1)")
        // iPhoneの明るさとはちがう色のページ(YouTubeの設定だけを暗くしたとき)でも、上の帯と文字の色が合うか
        func shade() -> CGFloat { var w: CGFloat = -1, a: CGFloat = 0; y.tone.resolvedColor(with: traitCollection).getWhite(&w, alpha: &a); return w }
        let flat = shade(); _ = await js(y.debugWeb, "(document.documentElement.style.background='rgb(15, 15, 15)')"); await until("ページが暗くなると、上の帯も暗くなる", 8) { abs(shade() - 15 / 255) < 0.01 && y.style == .dark }
        _ = await js(y.debugWeb, "(document.documentElement.style.background='')"); await until("ページが戻ると、帯も戻る", 8) { abs(shade() - flat) < 0.01 }
        await swipe(1); await until("インスタへ移る", 8) { clean() && self.at == 1 }; await nap(600); await swipe(2); await until("Xへ移る", 8) { clean() && self.at == 2 }; let z = sites[2] ?? x; z.debugWeb.scrollView.contentOffset.y = 0; await nap(3000); z.keep(); await until("Xの写しも、撮り直せる", 20) { LastScreen.debugDate("x", dark: gloom) != nil }; say("--- 写し \(LastScreen.debugList)")
        say("END")
    }
    #endif
    // 上の段から横向きに払い始めたときだけ動く。その間は、画面側のスクロールや戻る動きより先に見る
    private func top(_ g: UIGestureRecognizer) -> Bool { g.location(in: view).y < brim + 6 }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool { g === sweep || high(t) }
    private func high(_ t: UITouch) -> Bool { t.location(in: view).y < brim + 6 && presentedViewController == nil && (moving || ((at != 1 || home.canSwitch) && sites[at]?.watching != true)) }
    // 少し斜めに払っても効くようにする(前は、ほぼ真横でないと始まらず、引っかかって感じた)
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { if g === sweep { return !pan.held }; let t = pan.translation(in: view), v = pan.velocity(in: view); return max(abs(t.x), abs(v.x) * 0.03) >= max(abs(t.y), abs(v.y) * 0.03) * 0.7 }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool { g === sweep ? (o as? UIScreenEdgePanGestureRecognizer)?.edges.contains(.right) == true : o is UIPanGestureRecognizer && top(g) }   // iPhone標準の「右端から引いて進む」よりは、切り替えを先に
    /// 画面の途中を横に払って切り替えるときの、ほかの動きとの順番。左端から引いて戻る動きが先(戻る所がなければ、あちらはすぐにあきらめる)。一覧を送る動きとは、同時に見ておく
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRequireFailureOf o: UIGestureRecognizer) -> Bool { g === sweep && (o is Margin || (o as? UIScreenEdgePanGestureRecognizer)?.edges.contains(.left) == true) }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { g === sweep && o.view is UIScrollView && o is UIPanGestureRecognizer }
    /// 画面の途中に触れたとき、そこから横に払って切り替えてよいか(だめなら nil)。上の段は、前からある受け口が見る。文を打っているとき・動画の小窓の上・横の動きをページが使う画面では、切り替えない。
    /// 左端のすぐ内側から右へ払うのは「戻る」のつもりのことが多いので、戻る所がある画面では、右へは切り替えない(2。数の意味は App/Sweep.swift の own)
    private func free(_ t: UITouch) -> Int? {
        guard presentedViewController == nil, !typing, !high(t) else { return nil }; if moving { return 0 }
        var v = t.view; while let x = v, x !== view { if x is Cinema { return nil }; v = x.superview }
        let ok: Bool, deep: Bool, web: WKWebView?
        if at == 1 { ok = home.canSweep; deep = home.deep; web = home.current?.web } else { let s = sites[at]; ok = s?.canSweep == true; deep = s?.deep == true; web = s?.list }
        guard ok else { return nil }; guard deep, let web else { return 0 }
        let edge: CGFloat = web.convert(CGPoint.zero, to: view).x + 44; return t.location(in: view).x < edge ? 2 : 0
    }
}
extension UIGestureRecognizer { var held: Bool { state == .began || state == .changed } }

/// YouTube か X の画面1枚。中のメニューはWeb版のものをそのまま使い、フィルターはインスタと同じものが効く
/// 見えない板。on のあいだだけ指を受け取り、ふだんは下のページへそのまま通す
/// Xの下のメニューの所に重ねておく、見えない板。指は受け取らず、触れた瞬間に一覧が滑っていたかだけを覚えて、下のページへ渡す(指が着くと一覧はすぐ止まるので、あとからは分からない)。
/// 前は、滑っているあいだはこの板が指を受け取っていた。新しいXのメニューは浮いた丸い形で、まわりに投稿が見えているので、そこから払っても送れず、押しても一覧が止まらなかった(試験 #255)
private final class Lid: UIView { var on: (() -> Bool)?; private(set) var hit = false; override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { hit = super.point(inside: p, with: e) && on?() == true; return false } }
final class Site: UIViewController, UIGestureRecognizerDelegate, WKNavigationDelegate, WKUIDelegate {
    enum Kind { case youtube, x
        var url: URL { URL(string: self == .youtube ? "https://m.youtube.com/" : "https://x.com/home")! }
        // この画面の中で開くもの(本体とログインに要るもの)。ほかのリンクはSafariへ
        var inside: [String] { (self == .youtube ? ["youtube.com", "youtu.be"] : ["x.com", "twitter.com"]) + ["accounts.google.com", "accounts.google.co.jp", "appleid.apple.com"] }
    }
    private let whose: String   // この画面が、どのアカウントのものか
    private let veiled: Bool, veil = UIButton(type: .system)   // veiled: シークレットモードの画面か veil: その切り替えのボタン
    private let kind: Kind, home: Browser, medal = Plate(), web: WKWebView
    let strip: Strip
    private let bar = UIView(), find = UIButton(type: .system), sift = UIButton(type: .system), face = UIButton(type: .custom); private var faceURL = "", turning = false, whole = false, rough = false; private lazy var pull = Pull(web); private var missed = false, lost = 0, turnAt = 0.0; private var top: NSLayoutConstraint!, state = ["mode": "bar"] as [String: Any]
    private let slide = Slide(), dock = Dock(), aback = UIButton(type: .system); private var low: NSLayoutConstraint!, stale: UIView?, turnNo = 0, fresh = false   // fresh: 読み込み直しを頼んで、まだ前のページのまま
    // 動画を見る画面(YouTubeだけ)。一覧とは別に開くので、閉じると元の場所のまま
    private var film: Tab?, cinema: Cinema?, warm = false
    private let reels = Reels(); private var awayFrom: String?, went = false, lit = 0   // ショートから別の画面へ行ったら、戻ったときに続きを出す
    var watching: Bool { cinema?.mode == .full }
    var deep: Bool { !page.past.isEmpty }   // 戻る所がある画面か
    /// 画面の途中を横に払って、ほかのSNSへ切り替えてよいか。動画を見る画面と、Xで写真や動画を大きく見る画面では、横の動きをページが使う
    var canSweep: Bool { !watching && presentedViewController == nil && (kind == .youtube || path.range(of: "/(photo|video)/[0-9]", options: .regularExpression) == nil) }
    /// 小窓の動画が鳴っているか。ほかのSNSへ移っても、音は止めない
    var sounding: Bool { cinema.map { $0.mode != .closed && $0.running } ?? false }
    var tone: UIColor { bar.backgroundColor ?? Browser.paper }
    var arrived: Bool { web.alpha == 1 }
    var style: UIUserInterfaceStyle { strip.overrideUserInterfaceStyle }
    private(set) var page: Tab!
    var onAccount: ((Accounts.Pick) -> Void)?
    private lazy var pill = BackPill(side, in: view) { [weak self] in self?.onAccount?($0) }
    private var look: [NSKeyValueObservation] = [], shown = true; private(set) var dead = false; var early = false   // dead: 見ていないあいだに落ちたページ。early: 先に開いただけで、まだ一度も見せていない
    private let lane = Lane(), rails = [UIView(), UIView()]; private var zoom: CGFloat = 1   // iPadのX: 真ん中の柱と、その両わきの細い線(App/Pad.swift)。YouTubeは画面いっぱい
    override func loadView() { let v = Side(frame: UIScreen.main.bounds); v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; if kind == .x { v.page = { [weak self] in self?.web } }; view = v }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); zoom = lane.fit(view.bounds.size) }
    override func viewWillTransition(to s: CGSize, with c: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: s, with: c); reshape(); c.animate(alongsideTransition: nil) { [weak self] _ in self?.reshaped() }
    }
    func reshape() { for l in page.past { Slide.blank(l.shot, view.backgroundColor ?? Browser.paper) }; lid.frame = .zero; pull.turned() }
    func reshaped() { pull.fitted() }
    /// iPadのXで、写真や動画を大きく見ているあいだは、左右の余白も黒くする
    private func mat() {
        guard Pad.on, kind == .x else { return }; let big = path.range(of: "/(photo|video)/[0-9]", options: .regularExpression) != nil
        view.backgroundColor = big ? .black : bar.backgroundColor; for r in rails { r.isHidden = big; r.backgroundColor = light ? UIColor(white: 0, alpha: 0.08) : UIColor(white: 1, alpha: 0.16) }
    }
    init(_ k: Kind, _ h: Browser) { let id = Accounts.now(k == .youtube ? "yt" : "x"); whose = id; veiled = k == .youtube && Accounts.secret != nil; kind = k; home = h; strip = Strip(at: k == .youtube ? 0 : 2); web = WKWebView(frame: .zero, configuration: h.made(id, run: k == .x)); super.init(nibName: nil, bundle: nil); page = Tab(web, k == .youtube ? "youtube" : "x", h) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = Browser.paper
        #if DEBUG
        web.isInspectable = true
        #endif
        Pad.wear(web); lane.put(in: view, column: kind == .x)
        web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false; web.isOpaque = false; web.backgroundColor = .clear
        pull.frozen = kind != .x; pull.may = { [weak self] in self.map { $0.web.alpha == 1 && $0.stale == nil && !$0.turning } ?? false }; pull.onPull = { [weak self] in self?.again(pulled: true) }
        for (b, n, l) in [(sift, "line.3.horizontal.decrease", "フィルターの設定"), (find, "magnifyingglass", "検索")] { b.setImage(Symbols.get(n, 18, .regular), for: .normal); b.tintColor = .label; b.accessibilityLabel = l; b.isHidden = true }
        sift.addAction(UIAction { [weak self] _ in guard let self else { return }; self.home.settings(self.page) }, for: .touchUpInside)
        find.addAction(UIAction { [weak self] _ in self?.web.evaluateJavaScript("delete document.documentElement.dataset.nfBar;document.querySelector('.topbar-button-search-button')?.click();0"); self?.web.becomeFirstResponder() }, for: .touchUpInside)
        // シークレットモードの切り替え(YouTubeだけ)。検索の左に置く
        veil.setImage(Veil.icon(veiled ? 30 : 24, on: veiled), for: .normal); veil.tintColor = .label; veil.accessibilityLabel = "シークレットモード"; veil.accessibilityValue = veiled ? "入り" : "切り"; veil.isHidden = true; dock.veiled = veiled
        veil.addAction(UIAction { [weak self] _ in self?.onAccount?(.secret) }, for: .touchUpInside)
        // Xの自分の絵。押すと、Xのメニュー(プロフィール・ブックマークなど)が開く
        face.setImage(Symbols.get("person.crop.circle", 22, .regular), for: .normal); face.tintColor = .label; face.accessibilityLabel = "プロフィールのメニュー"; face.isHidden = true
        face.addAction(UIAction { [weak self] _ in self?.web.evaluateJavaScript("dispatchEvent(new Event('nf-me'));0") }, for: .touchUpInside)
        // 長押しでアカウントを切り替える(Xは左上の絵、YouTubeはマイページ)
        let people = Accounts.menu(side) { [weak self] in self?.onAccount?($0) }; if kind == .x { face.menu = people; if let i = Accounts.face(side, whose) { face.setImage(i, for: .normal) } } else { dock.hold = people }
        bar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(crested)))
        reels.translatesAutoresizingMaskIntoConstraints = false
        for v in [web, reels, bar, medal, strip, sift, find, veil, face, aback, dock] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let g = view.safeAreaLayoutGuide; top = web.topAnchor.constraint(equalTo: g.topAnchor, constant: Strip.height); medal.backgroundColor = Browser.paper
        low = web.bottomAnchor.constraint(equalTo: kind == .youtube ? dock.topAnchor : view.bottomAnchor); dock.isHidden = kind == .x; dock.backgroundColor = Browser.paper; dock.onTap = { [weak self] in self?.tapped($0) }
        aback.setImage(Symbols.get("chevron.left", 19, .medium), for: .normal); aback.tintColor = .label; aback.accessibilityLabel = "戻る"; aback.isHidden = true; aback.addAction(UIAction { [weak self] _ in guard let self else { return }; if self.reels.isOpen { self.hideReels() } else { self.back() } }, for: .touchUpInside)
        let e = Pad.edge(self, #selector(turned)); e.delegate = self; e.name = "turn"; web.addGestureRecognizer(e); web.scrollView.panGestureRecognizer.require(toFail: e)
        if kind == .x { lid.on = { [weak self] in self.map { $0.web.scrollView.isDecelerating && !$0.pull.rising && !$0.pull.busy } ?? false }; let t = UITapGestureRecognizer(target: self, action: #selector(footed)); t.name = "foot"; t.delegate = self; t.cancelsTouchesInView = false; web.addGestureRecognizer(t); view.insertSubview(lid, aboveSubview: web) }
        NSLayoutConstraint.activate([dock.leadingAnchor.constraint(equalTo: view.leadingAnchor), dock.trailingAnchor.constraint(equalTo: view.trailingAnchor), dock.bottomAnchor.constraint(equalTo: view.bottomAnchor), dock.topAnchor.constraint(equalTo: g.bottomAnchor, constant: -Dock.height),
            aback.centerYAnchor.constraint(equalTo: sift.centerYAnchor), aback.widthAnchor.constraint(equalToConstant: 44), aback.heightAnchor.constraint(equalToConstant: 44)])
        NSLayoutConstraint.activate([top, low, web.leadingAnchor.constraint(equalTo: lane.leadingAnchor), web.trailingAnchor.constraint(equalTo: lane.trailingAnchor),
            medal.topAnchor.constraint(equalTo: view.topAnchor), medal.bottomAnchor.constraint(equalTo: view.bottomAnchor), medal.leadingAnchor.constraint(equalTo: view.leadingAnchor), medal.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.bottomAnchor.constraint(equalTo: g.topAnchor, constant: Strip.height), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.topAnchor.constraint(equalTo: g.topAnchor), strip.heightAnchor.constraint(equalToConstant: Strip.height), strip.leadingAnchor.constraint(equalTo: view.leadingAnchor), strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            face.centerYAnchor.constraint(equalTo: strip.centerYAnchor), face.widthAnchor.constraint(equalToConstant: 44), face.heightAnchor.constraint(equalToConstant: 44),
            veil.centerXAnchor.constraint(equalTo: find.centerXAnchor, constant: -44), veil.centerYAnchor.constraint(equalTo: strip.centerYAnchor), veil.widthAnchor.constraint(equalToConstant: 44), veil.heightAnchor.constraint(equalToConstant: 44),
            find.centerXAnchor.constraint(equalTo: lane.trailingAnchor, constant: -28), sift.widthAnchor.constraint(equalToConstant: 44), find.widthAnchor.constraint(equalToConstant: 44), sift.heightAnchor.constraint(equalToConstant: 44), find.heightAnchor.constraint(equalToConstant: 44), sift.centerYAnchor.constraint(equalTo: strip.centerYAnchor), find.centerYAnchor.constraint(equalTo: strip.centerYAnchor)])
        NSLayoutConstraint.activate(Pad.corner(aback, lane.leadingAnchor, in: view) + Pad.corner(face, lane.leadingAnchor, in: view) + (kind == .x ? [sift.centerXAnchor.constraint(equalTo: lane.trailingAnchor, constant: -28)] : Pad.corner(sift, lane.leadingAnchor, in: view)))
        if Pad.on, kind == .x { for (i, r) in rails.enumerated() { r.translatesAutoresizingMaskIntoConstraints = false; view.insertSubview(r, at: 0); NSLayoutConstraint.activate([r.topAnchor.constraint(equalTo: view.topAnchor), r.bottomAnchor.constraint(equalTo: view.bottomAnchor), r.widthAnchor.constraint(equalToConstant: 1), i == 0 ? r.trailingAnchor.constraint(equalTo: lane.leadingAnchor) : r.leadingAnchor.constraint(equalTo: lane.trailingAnchor)]) } }
        NSLayoutConstraint.activate([reels.topAnchor.constraint(equalTo: g.topAnchor), reels.bottomAnchor.constraint(equalTo: dock.topAnchor), reels.leadingAnchor.constraint(equalTo: view.leadingAnchor), reels.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        reels.make = { [weak self] f in
            let me = self!, w = WKWebView(frame: .zero, configuration: me.home.made(me.whose)), t = Tab(w, "youtube", me.home); Pad.wear(w)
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
        NotificationCenter.default.addObserver(self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
        if kind == .youtube { NotificationCenter.default.addObserver(self, selector: #selector(leaving), name: UIScene.willDeactivateNotification, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(came), name: UIApplication.didBecomeActiveNotification, object: nil) }
        Trail.shared.note("\(side)を開き始めた 空き\(Room.free)MB"); cover(); web.alpha = 0; home.adopt(page) { [weak self] in self?.heard($0) }; web.load(URLRequest(url: first))
    }
    private var first: URL { Accounts.start(side) ?? kind.url }
    /// 用意ができるまでの覆い。前回の一番上の画面を、なければロゴを出す
    private var ghost: UIImageView?, kept = false; private(set) var shotAt = -Double.infinity   // shotAt: 最後に写しを取った時刻
    private var side: String { kind == .x ? "x" : "yt" }
    private var toneKey: String { "tone-" + side + (home.traitCollection.userInterfaceStyle == .dark ? "-dark" : "-light") }   // 写しといっしょに覚えておく、上の段の色。この画面を作っている途中は、自分では明るさがまだ分からないので、インスタの画面に聞く
    private var born = CACurrentMediaTime(), timed = false, laps: [Double] = []
    private func cover() {
        let s = home.view.bounds.size; guard ghost == nil, let i = LastScreen.sides[side], LastScreen.fits(i, kind == .x ? Pad.column(s).wide : s.width) else { if ghost == nil { medal.startAnimating() }; return }
        let v = UIImageView(image: i); v.contentMode = .top; v.clipsToBounds = true; v.isUserInteractionEnabled = true; v.translatesAutoresizingMaskIntoConstraints = false
        if let c = UserDefaults.standard.array(forKey: toneKey) as? [Double], c.count == 3 { shade(UIColor(red: c[0], green: c[1], blue: c[2], alpha: 1)) }
        v.backgroundColor = view.backgroundColor; view.insertSubview(v, belowSubview: bar); ghost = v; dress()   // 前回の画面といっしょに、自分の絵も出しておく
        NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: bar.bottomAnchor), v.bottomAnchor.constraint(equalTo: web.bottomAnchor), v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
    }
    private func uncover() { guard let g = ghost else { return }; ghost = nil; dress(); UIView.animate(withDuration: 0.25, animations: { g.alpha = 0 }) { _ in g.removeFromSuperview() } }
    /// 一番上を見ているとき、その画面を取っておく(次に開いたとき、すぐ出すため)
    func keep() {
        guard !veiled, web.alpha == 1, ghost == nil, stale == nil, !turning, !pull.busy, !pull.rising, path == (kind == .x ? "/home" : "/"), !reels.isOpen, cinema?.mode ?? .closed == .closed, state["mode"] as? String == "bar", (state["n"] as? Double ?? 0) > 0 || state["feed"] as? Bool == true, web.scrollView.contentOffset.y < 60, view.window != nil, !view.isHidden else { return }
        let c = WKSnapshotConfiguration(), y = pull.top, dark = traitCollection.userInterfaceStyle == .dark; c.rect = CGRect(x: 0, y: y, width: web.bounds.width, height: web.bounds.height - y); c.afterScreenUpdates = false; kept = true; shotAt = CACurrentMediaTime()
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; if (bar.backgroundColor ?? Browser.paper).resolvedColor(with: traitCollection).getRed(&r, green: &g, blue: &b, alpha: &a) { UserDefaults.standard.set([Double(r), Double(g), Double(b)], forKey: toneKey) }
        LastScreen.take(web, c, side: side, dark: dark, id: whose) { [weak self] in self?.shotAt = -.infinity }   // 残せなかったら、次の機会にすぐ撮り直す
    }
    /// 画面が落ち着いたら、写しを取っておく。まだ読んでいない絵が見えていたら、3秒おきに見直して、読み終わってから撮る(長くても20秒ほど)
    private func keepSoon() {
        guard !kept else { return }; kept = true
        Task { [weak self] in
            for k in 0..<6 {
                try? await Task.sleep(for: .seconds(k == 0 ? 2.5 : 3)); guard await Room.quiet(30), let self, self.shown else { return }
                if (try? await self.web.evaluateJavaScript(LastScreen.neat)) as? Bool == true { self.keep(); return }
            }
        }
    }
    /// フィルターの設定が変わった。今の設定で撮り直す
    func anew() { kept = false; shotAt = -.infinity; if web.alpha == 1, ghost == nil { keepSoon() } }
    private var listed = ""   // Xの一覧の作りと、消した投稿の跡が詰まらなかった数(前に記録へ残した分)
    /// 画面から届く、上の段の様子(App/sites.js)。bar=こちらの帯でサイトの帯を隠す veil=上に窓が出ているので、位置はそのままで帯だけ引っ込める none=出さない
    func heard(_ d: [String: Any]) {
        if d["done"] as? Bool == true { slide.show(); return }
        if let k = d["slide"] as? String { slid(k, d); return }
        if kind == .x, let y = d["top"] as? Double, y > 0 { foot = max(0, web.bounds.height - web.scrollView.adjustedContentInset.top - y * zoom); pull.foot = foot; lid.frame = foot > 20 && foot < 160 ? CGRect(x: web.frame.minX, y: web.frame.maxY - foot, width: web.frame.width, height: foot) : .zero }
        if kind == .x, let k = d["knob"] as? [Double] { let t = web.scrollView.adjustedContentInset.top; pull.knob = k.count == 4 ? CGRect(x: k[0] * zoom, y: t + k[1] * zoom, width: k[2] * zoom, height: k[3] * zoom) : .zero }
        if kind == .x, let l = d["list"] as? String, !l.isEmpty, l != listed { listed = l; Trail.shared.note("Xの一覧の作り \(l)") }
        if d["home"] as? Bool == true { climb(); return }
        if let o = d["open"] as? String { play(o, d); return }
        if let id = d["short"] as? String { showReels(id); return }
        if let ok = d["fresh"] as? Bool {
            guard turning, !fresh else { return }
            // Xで新しい投稿が届かなかったときは、いちど普通に終える(新しい投稿がなかっただけのことが多い)。続けて2回届かなければ、ページごと読み直す
            if ok || (kind == .x && d["no"] == nil && d["other"] == nil && !missed) { missed = !ok; lost = 0; noted(ok ? "中身だけ" : "新しい投稿なし"); settled() }
            else if d["other"] != nil { hard() }   // Xのホームのほかで、その場では新しくできない画面
            else { missed = false; lost += 1; rough = lost > 1; Trail.shared.note("\(side)の読み直し 中身だけでは届かず"); hard() }   // 続けて2回だめなら、この画面では、はじめからページごと読み直す
            return
        }
        if fresh { return }; if let l = d["laps"] as? [Double] { laps = l }; if d["ready"] as? Bool == true { reveal() }; let was = paper; state = d; if paper != was { tint() }; dress(); if d["signed"] as? Bool == true { Accounts.seen(side, whose, name: d["who"] as? String) }; if let u = d["me"] as? String { portrait(u) }; if kind == .x, signing { LastScreen.clear(side: side, id: whose); uncover() }
    }
    private var path: String { web.url?.path ?? "/" }
    /// Xの、ログインしていないときの画面か
    private var signing: Bool { let p = path; return p == "/" || ["/login", "/logout", "/i/flow", "/i/jf"].contains { p.hasPrefix($0) } }
    /// アプリを閉じたとき、流れていた動画の続きを流してもらう(流すかどうかは App/sites.js が決める)
    @objc private func left() {
        keep()
        // 「流れているか」では決めない。iPhoneが先に動画を止めて、その知らせが先に届くと、流れていなかったことになる(試験 #49)。自分で止めた動画は、ページのほうで流さない
        guard let w = cinema.map({ $0.mode != .closed }) == true ? film?.web : kind == .x && shown ? web : nil else { return }
        // 必ず終わりを告げる。ページが止まると返事が来ないことがあり、返事を待ったままだと、iPhoneがアプリごと終わらせてしまう
        // 音の出ている動画がなければ、すぐに終える(アプリを離れた直後に動き続けると、次に開いたアプリのじゃまになる)
        let end = UIApplication.shared.brief(8), js = "(()=>{const on=[...document.querySelectorAll('video')].some(v=>!v.muted&&v.currentTime>0&&!v.ended);if(on)dispatchEvent(new Event('nf-bg'));return on})()"; var none = false
        Task { for _ in 0..<12 where !none { w.evaluateJavaScript(js) { r, _ in if r as? Bool == false { none = true } }; try? await Task.sleep(for: .milliseconds(300)) }; end() }
    }
    /// アプリを離れるとき、流れている動画を小さな窓に移す。戻ったら、元の場所で続ける(App/Pip.swift)。これは、画面が離れる直前に呼ばれる。
    /// 窓を出すのは、下の端から払って閉じるときだけ(ホームボタンのある機種では見分けられないので、いつも)。画面を消したとき、通知を引き下ろしたとき、電話がかかったときなどは、窓を出さずに音だけを流し続ける
    @objc private func leaving(_ n: Notification) {
        guard sounding, let w = film?.web, let win = view.window, win.windowScene === n.object as? UIWindowScene else { return }; var go = Room.homing || win.safeAreaInsets.bottom == 0
        #if DEBUG
        go = go || Pip.debugAny
        #endif
        if !go { Trail.shared.note(String(format: "小窓は頼まない 最後の指は%.1f秒前、下から%.0f", min(999, CACurrentMediaTime() - Room.press.at), Double(min(9999, Room.press.foot)))) }   // 払って閉じたのに窓が出なかったと言われたら、ここで分かる
        Pip.leave(w, show: go)
    }
    @objc private func came() { if let w = film?.web { Pip.close(w) { [weak self] in self?.mend(w) } } }
    /// 小さな窓が、出る途中で止まったとき。同じ動画を、同じ所から開き直す(止まったままの窓は、ページを手放すと片付く)
    private func mend(_ w: WKWebView) {
        guard film?.web === w, let m = cinema?.mode, m != .closed else { return }
        Task {
            let p = (try? await w.evaluateJavaScript("(v=>{const u=new URL(location.href);u.searchParams.set('t',Math.floor(v?.currentTime||0)+'s');return u.pathname+u.search})(document.querySelector('video'))")) as? String ?? ""
            guard film?.web === w else { return }; dropFilm(); guard p.hasPrefix("/watch") else { return }; play(p, [:]); if m == .mini { cinema?.shrink() }
        }
    }
    // MARK: 開く・戻る
    private func slid(_ k: String, _ d: [String: Any]) {
        guard shown, stale == nil, web.alpha == 1 else { return }; let b = d["back"] as? Bool == true; web.endEditing(true)
        slide.run(web, in: view, below: bar, paper: view.backgroundColor ?? Browser.paper, back: b, kind: k) {}
        if b { if !page.past.isEmpty { page.past.removeLast() } } else if let s = slide.shot, let f = d["from"] as? String { page.past.append((f, s)); if page.past.count > 5 { page.past.removeFirst() } }
    }
    private func back() { web.evaluateJavaScript("dispatchEvent(new Event('nf-turn'));0") }
    /// Xの下のメニューはページの中にあるので、一覧がまだ滑っているときに押すと、iPhoneは「止めるために触った」と受け取り、押したことにならない。本物のアプリは1回で効くので、そのときだけ、こちらから押す。下の帯に重ねた板は、触ったときに滑っていたかを覚えるだけで、指は受け取らない(受け取ると、丸いメニューのまわりの投稿から払っても送れなくなる)
    private let lid = Lid()
    @objc private func footed(_ g: UITapGestureRecognizer) {
        let p = g.location(in: web); web.evaluateJavaScript("dispatchEvent(new CustomEvent('nf-tap',{detail:[\(Int(p.x / zoom)),\(Int((p.y - web.scrollView.adjustedContentInset.top) / zoom))]}));0")
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool { g.name != "foot" || lid.hit }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { g.name == "foot" }   // 滑っている一覧に触れると、送る係がすぐ指を取る。それと一緒に効くように
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g.name == "foot" { return true }
        guard g.name == "turn", stale == nil, let b = web.backForwardList.backItem?.url.path else { return false }
        while let l = page.past.last, l.path != b { page.past.removeLast() }
        return !page.past.isEmpty
    }
    @objc private func turned(_ p: UIPanGestureRecognizer) {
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
    /// 読み直す。中身だけを新しくし、できない画面はページごと読み直す(そのあいだは今の一覧の写しを出しておき、サイトの起動ロゴを見せない)
    private func again(pulled: Bool = false, felt: Bool = false) {
        guard !turning else { return }; guard web.alpha == 1 else { page.past = []; medal.startAnimating(); fresh = true; web.reload(); return }
        turning = true; turnNo += 1; turnAt = CACurrentMediaTime(); let n = turnNo; if !pulled { if !felt { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; pull.start() }
        // ホームは、ホームをもう一度押したのと同じにして、新しい一覧だけを受け取る(App/sites.js の nf-fresh)。Xのほかの画面も、X自身がその場で新しくできれば、そうする。YouTubeは中身が丸ごと入れ替わるので、そのあいだは今の一覧の写しを出しておく
        guard !rough, kind == .x || path == "/" else { hard(); return }
        if kind == .youtube { stale = pull.freeze() }
        Task { [weak self] in
            _ = try? await self?.web.evaluateJavaScript("dispatchEvent(new Event('nf-fresh'));0")
            try? await Task.sleep(for: .seconds(10)); if let self, n == self.turnNo, self.turning, !self.fresh { self.hard() }   // 返事がないとき
        }
    }
    var rolling: Bool { turning || stale != nil || pull.moving || film?.web.scrollView.going == true }
    private func hard() {
        page.past = []; if stale == nil { stale = pull.freeze() }; whole = true; fresh = true; web.reload(); let n = turnNo
        // 電波が悪くて、12秒たっても新しいページが届き始めなければ、あきらめて今の一覧に戻す(前のページはまだ残っていて、そのまま使える。放っておくと、最長60秒、写しのまま固まって見えた。試験 #157)
        Task { [weak self] in try? await Task.sleep(for: .seconds(12)); guard let self, n == self.turnNo, self.fresh, self.turning else { return }; self.noted("届かない"); self.fresh = false; self.web.stopLoading(); self.settled() }
    }
    private func noted(_ s: String) { Trail.shared.note(String(format: "%@の読み直し %@ %.1f秒", side, s, CACurrentMediaTime() - turnAt)) }
    /// 上の段の真ん中を押したら一番上へ。もう上にいれば読み直す
    @objc private func crested(_ g: UITapGestureRecognizer) {
        guard abs(g.location(in: bar).x - bar.bounds.midX) < 62, !reels.isOpen, web.alpha == 1 else { return }
        climb(load: false)
    }
    private var foot: CGFloat = 0   // Xの下のメニューの高さ
    /// ホームをもう一度押したとき: 流れるように一番上へ戻り、着いたら続けて読み直す。もう上にいれば、すぐ読み直す
    private func climb(load: Bool = true) {
        guard !turning, stale == nil, !pull.rising, !pull.busy else { return }; guard web.alpha == 1 else { again(); return }
        let s = web.scrollView, up = s.contentOffset.y > 4 - s.adjustedContentInset.top; guard up else { again(); return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred(); Task { if await pull.rise(foot: kind == .x ? foot : 0, into: load), load { again(felt: true) } }
    }
    private func portrait(_ s: String) {
        guard s != faceURL, let u = URL(string: s), u.scheme == "https", TextReader.allowed(u) || [".ggpht.com", ".googleusercontent.com"].contains(where: { u.host?.hasSuffix($0) == true }) else { return }; faceURL = s; let id = whose
        Task {
            guard let (data, _) = try? await URLSession(configuration: .ephemeral).data(from: u), Accounts.list(side).contains(where: { $0.id == id }), let img = await Accounts.round(data, 30, side, id) else { return }; face.setImage(img, for: .normal)
        }
    }
    // MARK: YouTubeの下のメニューと動画
    private static let roots = ["/", "/shorts/", "/feed/subscriptions", "/feed/you"]
    private func go(_ p: String) { Task { _ = try? await web.callAsyncJavaScript("dispatchEvent(new CustomEvent('nf-go', { detail: p }))", arguments: ["p": p], contentWorld: .page) } }
    private func tapped(_ i: Int) {
        if i == 1 { if !reels.isOpen { UISelectionFeedbackGenerator().selectionChanged(); showReels(nil) }; return }
        if reels.isOpen { awayFrom = nil; UISelectionFeedbackGenerator().selectionChanged(); hideReels(); if path != Self.roots[i], !(i == 3 && path == "/feed/library") { page.past = []; dock.selected = i; go(Self.roots[i]) }; return }
        if i == dock.selected {
            if path != Self.roots[i], !(i == 3 && path == "/feed/library") { page.past = []; go(Self.roots[i]); return }
            climb(); return
        }
        UISelectionFeedbackGenerator().selectionChanged(); page.past = []; dock.selected = i; go(Self.roots[i])
    }
    private func showReels(_ id: String?) {
        guard kind == .youtube else { return }; Room.use("shorts"); web.endEditing(true); if cinema?.mode == .mini { cinema?.close() }; if cinema?.mode != .full { dropFilm() }   // 使っていない動画の画面は手放して、その分を先読みに回す
        awayFrom = nil; web.still(true); if !reels.isOpen { lit = dock.selected == 1 ? 0 : dock.selected }; reels.open(id, fromList: id != nil); medal.stopAnimating(); dress(); setNeedsStatusBarAppearanceUpdate()
    }
    private func hideReels() { guard reels.isOpen else { return }; reels.close(); dock.selected = lit; web.still(!shown); home.front = page; dress(); setNeedsStatusBarAppearanceUpdate() }
    private func prepareFilm() {
        guard kind == .youtube, film == nil else { return }
        let w = WKWebView(frame: view.bounds, configuration: home.made(whose, run: true)), t = Tab(w, "youtube", home), c = Cinema(w); film = t; cinema = c; Pad.wear(w)
        #if DEBUG
        w.isInspectable = true
        #endif
        w.navigationDelegate = self; w.uiDelegate = self; t.free = false; w.allowsLinkPreview = false; w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.contentInsetAdjustmentBehavior = .never; w.scrollView.bounces = false
        view.addSubview(c); viewDidLayoutSubviews()
        c.onMode = { [weak self] m in guard let self else { return }
            self.web.still(m != .closed || !self.shown); w.still(m == .closed || (!self.shown && !self.sounding)); if m == .closed { w.evaluateJavaScript("document.querySelector('video')?.pause();0") }
            self.home.front = m == .full ? t : self.page; UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
        }
        home.adopt(t) { [weak self, weak c] d in guard let self, let c else { return }
            if let u = d["away"] as? String { c.shrink(); self.away(u); return }; if d["pip"] != nil { Pip.heard(d, w); return }
            self.warm = true; c.heard(d)
        }
        w.still(true)
    }
    /// 一覧で押された動画を開く
    private func play(_ href: String, _ d: [String: Any]) {
        guard let u = URL(string: href, relativeTo: URL(string: "https://m.youtube.com/")), fits(u), u.path == "/watch", let id = URLComponents(url: u, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "v" })?.value else { return }
        Room.use("film"); prepareFilm(); guard let c = cinema else { return }; var thumb: UIView?
        if let r = d["at"] as? [Double], r.count == 4, r[2] > 100, r[3] > 50 { thumb = web.resizableSnapshotView(from: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]), afterScreenUpdates: false, withCapInsets: .zero) }
        c.open(id, thumb: thumb); c.web.still(false); if c.web.napping { Task { try? await Task.sleep(for: .milliseconds(20)); c.web.wake(); watch(c, u, href) } } else { watch(c, u, href) }   // せり上がる動きを先に始めてから起こす
    }
    private func watch(_ c: Cinema, _ u: URL, _ href: String) {
        if warm { Task { _ = try? await c.web.callAsyncJavaScript("dispatchEvent(new CustomEvent('nf-go', { detail: p }))", arguments: ["p": href], contentWorld: .page) } }
        else if var q = URLComponents(url: u, resolvingAgainstBaseURL: true) { q.fragment = "nfplayer"; if let u = q.url { c.web.load(URLRequest(url: u)) } }
    }
    private func away(_ s: String) {
        guard let u = URL(string: s) else { return }
        if u.host?.hasSuffix("youtube.com") == true { if u.path == "/redirect" { if let q = URLComponents(url: u, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "q" })?.value, let x = URL(string: q) { _ = stay(x) } } else { go(u.path + (u.query.map { "?" + $0 } ?? "")) } }
        else if stay(u) { web.load(URLRequest(url: u)) }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); if let c = cinema { c.safe = view.safeAreaInsets.top; c.foot = view.safeAreaInsets.bottom + Dock.height; c.fit() }; seat() }
    /// シークレットモードのボタン。iPadで細い窓にしたときは、隣のロゴに重なるので引っ込める(マイページの長押しからは、いつでも切り替えられる)
    private func seat() { let off = find.isHidden || lane.layoutFrame.width < 374; if veil.isHidden != off { veil.isHidden = off } }
    private func dress() {
        if let a = awayFrom, !reels.isOpen { if path != a { went = true } else if went { awayFrom = nil; showReels(nil); return } }
        let host = web.url?.host ?? "", mine = kind.inside.prefix(2).contains { host == $0 || host.hasSuffix("." + $0) } || host.isEmpty
        let m = reels.isOpen ? "none" : mine ? state["mode"] as? String ?? "bar" : "none", n = CGFloat(truncating: state["n"] as? NSNumber ?? 0)
        strip.isHidden = m != "bar"; bar.isHidden = m != "bar"; sift.isHidden = m != "bar"; find.isHidden = kind == .x || m != "bar"; seat(); face.isHidden = kind != .x || m != "bar" || (n == 0 && state["feed"] as? Bool != true && ghost == nil); face.showsMenuAsPrimaryAction = n == 0; find.alpha = state["find"] as? Bool == true ? 1 : 0
        let back = pill.show(!host.isEmpty && !reels.isOpen && (!mine || (kind == .x && signing)))
        page.free = !mine; if !mine { LastScreen.clear(side: side, id: whose); uncover() }; if web.isOpaque == mine { web.isOpaque = !mine; web.backgroundColor = mine ? .clear : .white; web.scrollView.backgroundColor = web.backgroundColor; web.overrideUserInterfaceStyle = mine ? .unspecified : .light; if mine { tint() } else { shade(.white) } }   // AppleやGoogleのログイン画面は地の色を持たないことがあり、黒い地に黒い字になる
        if kind == .youtube {
            let p = path, deep = (m == "bar" || p == "/results") && mine && !Self.roots.contains(p) && p != "/feed/library" && !p.hasPrefix("/shorts") && web.canGoBack; aback.isHidden = !deep && !(reels.isOpen && reels.fromList); if deep { sift.isHidden = true }
            if reels.isOpen { dock.selected = 1 } else if let i = p == "/" ? 0 : p.hasPrefix("/shorts") ? 1 : p == Self.roots[2] ? 2 : ["/feed/you", "/feed/library", "/feed/history", "/account"].contains(p) ? 3 : nil { dock.selected = i }
            if p.hasPrefix("/shorts"), cinema?.mode == .mini { cinema?.close() }
            let dark = p.hasPrefix("/shorts") || reels.isOpen; dock.overrideUserInterfaceStyle = dark ? .dark : light ? .light : .dark; dock.backgroundColor = dark ? .black : bar.backgroundColor; view.backgroundColor = dark ? .black : bar.backgroundColor
        }
        // 一覧を下げて待っているあいだは、画面の大きさを変えない(終わってから合わせる)
        let y = m == "bar" || m == "veil" ? Strip.height - min(64, max(0, n)) * zoom : 0; mat(); if !pull.busy { if top.constant != y { top.constant = y }; if !pull.rising { ground(back) }; pull.top = m == "none" ? 0 : Strip.height - y; if kind == .x, !pull.rising { let t = CGFloat(truncating: state["hat"] as? NSNumber ?? 0) - n; pull.hat = m == "bar" && t > 20 && t < 90 ? t * zoom : 0 } }
    }
    /// ページの下の端。「戻る」を出しているあいだは、それに隠れないように短くする(ページの一番下にボタンがあることが多い)
    private func ground(_ back: Bool) {
        let safe = view.safeAreaInsets.bottom, y = back ? (kind == .x ? 0 : Dock.height + safe) - safe - BackPill.room : 0; if low.constant != y { low.constant = y }; if kind == .youtube, dock.isHidden != back { dock.isHidden = back }
    }
    private var light = false { didSet { if light != oldValue { setNeedsStatusBarAppearanceUpdate() } } }
    private func tint() {
        guard web.url != nil, stale == nil, ghost == nil, let c = paper ?? web.themeColor ?? web.underPageBackgroundColor else { return }; shade(c)
    }
    /// YouTubeのページの、本当の地の色(App/sites.js が見て知らせる)。ページが名乗る色(themeColor)だけに頼ると、暗いページの上と下に白い帯が付くことがあった(2026-12-29に届いた写真。iPhoneは明るい表示で、YouTubeだけを暗くしていた)
    private var paper: UIColor? {
        guard kind == .youtube, ["m.youtube.com", "www.youtube.com"].contains(web.url?.host ?? ""), let p = state["paper"] as? [Double], p.count == 3 else { return nil }
        return UIColor(red: p[0] / 255, green: p[1] / 255, blue: p[2] / 255, alpha: 1)
    }
    private func shade(_ c: UIColor) {
        view.backgroundColor = c; bar.backgroundColor = c; pull.paper = c; defer { dress() }; defer { for v in [strip, sift, find, veil, face, aback] { v.overrideUserInterfaceStyle = light ? .light : .dark } }; var w: CGFloat = 0, a: CGFloat = 0; light = c.resolvedColor(with: traitCollection).getWhite(&w, alpha: &a) && w > 0.55
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { watching ? .lightContent : reels.isOpen ? .lightContent : web.alpha == 0 && ghost == nil ? .default : light ? .darkContent : .lightContent }
    private func settled() { let s = stale; stale = nil; turning = false; whole = false; if s != nil || pull.busy { pull.finish(s) { [weak self] in self?.dress(); self?.tint() } } }   // 読み直しの待ちを片付ける
    private func reveal() {
        medal.stopAnimating(); medal.plain = true; if ghost != nil { uncover(); tint() }
        if !timed { timed = true; Trail.shared.note(String(format: "%@が出るまで%.1f秒%@ 段%d 空き%dMB", side, CACurrentMediaTime() - born, Trail.laps(laps, since: born), state["n"] as? Int ?? -1, Room.free)); laps = [] }
        keepSoon()
        if whole, !fresh { noted("ページごと"); settled() }; warmUp(); guard web.alpha == 0 else { return }; UIView.animate(withDuration: 0.25) { self.web.alpha = 1; self.setNeedsStatusBarAppearanceUpdate() } }
    /// 一覧が出て落ち着いたら、動画の画面を裏で用意しておく(押してすぐ始まるように)。メモリの少ないiPhoneでは、動画とショートのうち、最後に使ったほうだけにする
    private var warming = false
    func warmUp() {
        guard kind == .youtube, film == nil, !warming, !Room.tired else { return }; warming = true
        Task { [weak self] in   // 重い読み込みなので、一覧を送っている最中には始めない(指が止まって4秒たってから)
            var still = 0, y = CGFloat.infinity; while still < 4, let me = self, me.film == nil, me.shown { try? await Task.sleep(for: .seconds(1)); let n = me.web.scrollView.contentOffset.y; still = n == y && !me.rolling && !Room.finger && Room.still() && !me.path.hasPrefix("/shorts") && !me.reels.isOpen ? still + 1 : 0; y = n }
            await Room.turn { [weak self] in await self?.brew() }; self?.warming = false
        }
    }
    private func brew() async {
        func may() -> Bool { film == nil && shown && !reels.isOpen && UIApplication.shared.applicationState == .active && !Room.tired }
        // 空きが足りなければ、インスタの使っていない用意を先に閉じる(20秒たてば、どのみち閉じる)。それでも足りなければ、押されてから開く
        guard may() else { return }; if !Room.spare() { home.slim(); try? await Task.sleep(for: .seconds(1.5)) }; await Room.calm(); guard may(), Room.spare(more: 100) else { return }
        if Room.small, Room.when("shorts") > Room.when("film") { reels.warm(); try? await Task.sleep(for: .seconds(6)); return }
        prepareFilm(); film?.web.load(URLRequest(url: URL(string: "https://m.youtube.com/#nfplayer")!)); for _ in 0..<40 where !warm && film != nil { try? await Task.sleep(for: .milliseconds(250)) }
        if !Room.small { try? await Task.sleep(for: .seconds(3)); if shown, !reels.isOpen, cinema?.mode == .closed, UIApplication.shared.applicationState == .active { reels.warm() } }
    }
    override func didReceiveMemoryWarning() { super.didReceiveMemoryWarning(); page.past = []; slim() }
    /// 使っていない用意(閉じてある動画の画面と、ショートの先読み)を手放して、メモリをiPhoneに返す
    func slim() { if cinema?.mode == .closed { dropFilm() }; if reels.isOpen { reels.lean() } else { reels.clear() } }
    /// ほかのSNSを見ているあいだ、一覧のページを窓から外して休ませる(App/Nap.swift)。小窓の動画は別のページなので、音は止まらない
    func nap(_ yes: Bool) { if !yes { web.wake() } else if !shown, arrived, ghost == nil, stale == nil, !turning, !pull.busy, !pull.rising { web.nap(); if cinema?.mode == .closed { film?.web.nap() } } }
    var list: WKWebView { web }
    private func dropFilm() { if let f = film { Pip.forget(); home.release(f) }; cinema?.removeFromSuperview(); film = nil; cinema = nil; warm = false }
    func pause(_ yes: Bool) {
        shown = !yes; let m = cinema?.mode ?? .closed; web.still(yes || m != .closed || reels.isOpen); reels.pause(yes)
        // 小窓の音は、ほかのSNSへ移っても続ける。アプリに届いている「再生中」は、いちど閉じて戻ったあとには古いことがある(試験 #51)。止める前に、ページへ直接たしかめる
        if yes, m != .closed, !sounding, let f = film, let c = cinema {
            Task { let on = (try? await f.web.evaluateJavaScript("(()=>{const v=document.querySelector('video');return !!v&&!v.paused&&!v.ended})()")) as? Bool == true; guard self.film === f else { return }; if on { c.sure() } else if !self.shown { f.web.still(true) } }
        } else { film?.web.still(m == .closed || (yes && !sounding)) }
        if !yes { early = false; if dead { revive() } else if arrived { warmUp() } } }
    /// 見ていないあいだに落ちたページを開き直す
    func revive() { guard dead else { return }; dead = false; timed = false; born = CACurrentMediaTime(); Trail.shared.note("\(side)を開き直し始めた 空き\(Room.free)MB"); web.wake(); cover(); web.reload() }
    /// 今見えている所に、文字を読み終わっていない絵があるか
    func reading() async -> Bool { (try? await web.evaluateJavaScript("[...document.querySelectorAll('.nf-ocr-wait')].some(e=>{const r=e.getBoundingClientRect();return r.height>0&&r.bottom>0&&r.top<innerHeight})")) as? Bool == true }
    func close() { shown = false; look = []; dropFilm(); reels.clear(); home.release(page) }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url else { return .cancel }
        guard let f = a.targetFrame else { return .allow }
        if !f.isMainFrame || ["about", "blob", "data"].contains(u.scheme) { return .allow }
        if w === web, pushy(u) { return .cancel }; if barred(w, u) { return .cancel }
        return stay(u) ? .allow : .cancel
    }
    /// シークレットモードのあいだは、ログインへ進ませない(ログインすると、見たものがそのアカウントに残る)。開いている途中に、YouTubeが自分でたしかめに行く分は通す
    private func barred(_ w: WKWebView, _ u: URL) -> Bool {
        guard veiled, ["accounts.google.com", "accounts.google.co.jp"].contains(u.host ?? ""), w !== web || web.alpha == 1 else { return false }
        Word.show("シークレットモードのあいだは、ログインできません", in: view, foot: Dock.height); return true
    }
    /// ログイン前のXは、投稿を押すとApp Storeへ飛ばそうとする。同じ投稿のふつうのページを、ここで開く
    private func pushy(_ u: URL) -> Bool {
        guard kind == .x else { return false }; if u.host == "apps.apple.com" || u.scheme == "itms-apps" || u.scheme == "twitter" { return true }
        guard fits(u), u.query?.contains("launch_app_store") == true else { return false }
        if u.path != path, u.path.count > 1, let to = URL(string: "https://x.com" + u.path) { slid("push", ["from": path]); web.load(URLRequest(url: to)) }; return true
    }
    private func fits(_ u: URL) -> Bool { u.scheme == "https" && u.host.map { h in kind.inside.contains { h == $0 || h.hasSuffix("." + $0) } } == true }
    private func stay(_ u: URL) -> Bool { if fits(u) { return true }; if u.scheme == "https" || u.scheme == "http" { UIApplication.shared.open(u) }; return false }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { if w === web, web.alpha == 0, let h = w.url?.host, !kind.inside.prefix(2).contains(where: { h == $0 || h.hasSuffix("." + $0) }) { reveal() }   // Googleのログイン画面からは「用意ができた」が届かないので、開いたら見せる
        if reels.has(w) { reels.finished(w); return }; if !shown || (w === film?.web && cinema?.mode == .closed) { w.still(true) } }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { if w === web { fresh = false; turnNo += 1; let k = turnNo; Task { [weak self] in try? await Task.sleep(for: .seconds(12)); if let self, k == self.turnNo, !self.fresh { self.reveal() } } } }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { if w === web { reveal() } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let e = e as NSError; if e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" { return }
        if reels.has(w) { hideReels(); reels.clear() } else if w === film?.web { cinema?.close(); dropFilm() }; fresh = false; settled(); medal.stopAnimating(); uncover(); guard shown, presentedViewController == nil else { return }
        let a = UIAlertController(title: "開けませんでした", message: e.localizedDescription, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "もう一度", style: .default) { [weak self] _ in guard let self else { return }; self.medal.startAnimating(); self.web.load(URLRequest(url: self.web.url ?? self.first)) })
        a.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(a, animated: true)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { Trail.shared.note("\(kind)のページが落ちた \(w === web ? "一覧" : w === film?.web ? "動画" : "ショート")\(shown && !early ? "" : "(裏)") 空き\(Room.free)MB"); Room.fell(); if reels.has(w) { reels.died(w); return }; if w === film?.web { cinema?.close(); dropFilm(); return }; if w !== web { return }; fresh = false; settled(); web.alpha = 0; page.past = []; if shown, !early { cover(); w.reload() } else { dead = true } }
    // GoogleやAppleでのログインは、小さな窓を開いて結果を元の画面へ返す
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, u.scheme != "about", u.absoluteString != "" {
            if w === web, pushy(u) { return nil }; if barred(w, u) { return nil }
            if !fits(u) { _ = stay(u); return nil }
            // ログインの画面から開く窓は、行き先がXの中でも別の窓にする(そこからAppleへ進み、結果を元の画面へ返すため。同じ画面で開くと返す先がなくなる)
            let signing = ["/login", "/i/flow", "/i/jf", "/account"].contains { w.url?.path.hasPrefix($0) == true }
            if !signing, u.host?.contains("google") != true, u.host?.contains("apple") != true { w.load(a.request); return nil }
        }
        let p = WKWebView(frame: view.bounds, configuration: c); p.navigationDelegate = self; p.uiDelegate = self; p.overrideUserInterfaceStyle = .light; p.backgroundColor = .white; Pad.wear(p); present(LoginSheet.wrap(p), animated: true); return p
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
    var debugFace: Bool { face.image(for: .normal)?.renderingMode == .alwaysOriginal }
    var debugReels: Reels { reels }
    func debugShorts() { tapped(1) }
    var debugState: (top: CGFloat, bar: Bool, rest: Bool) { (top.constant, !bar.isHidden, !turning && !pull.busy && stale == nil) }
    func debugAgain() { again() }
    func debugHard() { guard !turning else { return }; turning = true; turnNo += 1; turnAt = CACurrentMediaTime(); pull.start(); hard() }
    func debugTop() { tapped(0) }
    var debugPill: Bool { !pill.isHidden }
    var debugGhost: Bool { ghost != nil }
    func debugSettings() { sift.sendActions(for: .touchUpInside) }
    var debugSift: Bool { !sift.isHidden && sift.alpha > 0 && sift.superview != nil }
    /// シークレットモードのボタンの様子と、隣のロゴとのすきま(検索とのすきまも見て、狭いほう)
    var debugVeil: String { veil.isHidden || veil.alpha == 0 ? "なし" : (veil.accessibilityValue ?? "-") }
    var debugGap: CGFloat { let w: CGFloat = veiled ? 15 : 12; return min(veil.center.x - w - strip.convert(CGPoint(x: strip.debugEdge, y: 0), to: view).x, find.center.x - 12 - veil.center.x - w) }
    func debugSecret() { veil.sendActions(for: .touchUpInside) }
    func debugHome() { heard(["home": true, "top": Double(web.bounds.height - 80)]) }
    var debugTrace: [CGFloat] { pull.trace }
    var debugPuller: Pull { pull }
    func debugPlay(_ s: String) { play(s, [:]) }
    func debugShrink() { cinema?.shrink() }
    var debugDown: CGRect { cinema?.debugDown ?? .zero }
    func debugClose() { cinema?.close() }
    private final class Beat { var last = 0.0, gaps: [Double] = []; @objc func tick(_ l: CADisplayLink) { if last > 0 { gaps.append((l.timestamp - last) * 1000) }; last = l.timestamp } }
    /// 本物のYouTube(ログインなし)で、ショートを続けて払えるか。最初に届く番号は10本前後なので、25本進めれば、続きをもらえていることになる。1本ごとに、番号が届くまで待った秒数と、映るまでの秒数を site.txt に残す。
    /// GitHubのMacからは、動画が流れない(ロボットでないかの確認になる)ことがある。それでも番号は届くので、映らなくても先へ進む
    func reelFar() async {
        func now() -> Double { CACurrentMediaTime() }; var log: [String] = [], late = 0, dark = 0; func put(_ s: String) { log.append(s); try? log.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "site.txt"), atomically: true, encoding: .utf8) }
        func shown(_ most: Double) async -> Double { let t = now(); while now() - t < most { if reels.current?.can == true { return now() - t }; try? await Task.sleep(for: .milliseconds(50)) }; return -1 }
        while web.alpha == 0 { try? await Task.sleep(for: .milliseconds(200)) }; try? await Task.sleep(for: .seconds(2)); reels.lean(); debugShorts(); put(String(format: "開いてから映るまで%.1f秒 ", await shown(20)) + reels.debugState)
        for k in 1...25 {
            let t = now(); while !reels.debugTurn(1) { if now() - t > 40 { put("NG \(k)本目へ進めない \(reels.debugState)"); return }; try? await Task.sleep(for: .milliseconds(200)) }
            let held = now() - t, c = await shown(8); late += held > 1 ? 1 : 0; dark += c < 0 ? 1 : 0; put(String(format: "%d 番号待ち%.1f 映るまで%.1f 残り%d ", k, held, c, reels.debugLeft) + reels.debugState); try? await Task.sleep(for: .milliseconds(900))
        }
        put("OK ショートを25本続けて払えた 番号を待った\(late)回 映らなかった\(dark)本 \(reels.debugState)")
    }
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

#if DEBUG
/// 画面が描かれるたびに見張り、だめだった回数を数える(試験で使う)
@MainActor final class Blink: NSObject {
    private var link: CADisplayLink?, bad = 0; private let ok: () -> Bool
    init(_ f: @escaping () -> Bool) { ok = f; super.init(); let l = CADisplayLink(target: self, selector: #selector(look)); l.add(to: .main, forMode: .common); link = l }
    @objc private func look() { if !ok() { bad += 1 } }
    func stop() -> Int { link?.invalidate(); link = nil; return bad }
}
#endif
