import UIKit

/// 読み込み中に出すロゴ。ゆっくり明滅し、光が斜めに通る
final class Medal: UIView {
    private let logo = UIImageView(image: UIImage(named: "Medal")), shine = CAGradientLayer(), cut = CALayer()
    private(set) var isAnimating = false
    init(size: CGFloat = 72) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size)); isUserInteractionEnabled = false; isHidden = true
        logo.frame = bounds; logo.contentMode = .scaleAspectFit; addSubview(logo)
        shine.frame = bounds; shine.colors = [UIColor.clear, UIColor.white.withAlphaComponent(0.65), UIColor.clear].map(\.cgColor); shine.locations = [-0.6, -0.4, -0.2]
        shine.startPoint = CGPoint(x: 0, y: 0.2); shine.endPoint = CGPoint(x: 1, y: 0.8); cut.frame = bounds; cut.contents = logo.image?.cgImage; shine.mask = cut; layer.addSublayer(shine)
        isAccessibilityElement = true; accessibilityLabel = "読み込み中"
        NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize { bounds.size }
    override func didMoveToWindow() { super.didMoveToWindow(); again() }
    func startAnimating() { isAnimating = true; isHidden = false; alpha = 1; again() }
    func stopAnimating() {
        guard isAnimating else { return }; isAnimating = false
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in if !self.isAnimating { self.isHidden = true; self.logo.layer.removeAllAnimations(); self.shine.removeAllAnimations() } }
    }
    @objc private func again() {   // 裏に回ると動きが止まるので、戻ったら付け直す
        guard isAnimating, window != nil else { return }
        let b = CABasicAnimation(keyPath: "opacity"); b.fromValue = 1; b.toValue = 0.55; b.duration = 0.9; b.autoreverses = true; b.repeatCount = .infinity; b.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); logo.layer.add(b, forKey: "b")
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let s = CABasicAnimation(keyPath: "locations"); s.fromValue = [-0.6, -0.4, -0.2]; s.toValue = [1.2, 1.4, 1.6]; s.duration = 1.8; s.repeatCount = .infinity; shine.add(s, forKey: "s")
    }
}

/// 読み直しと読み込み中に出す、細い灰色の輪(公式アプリと同じ見た目)。引いた分だけ線がのび、始まると回り続ける。
/// 回る動きはiPhoneの描く係に任せるので、アプリやページが忙しくても止まらない。ロゴは、アプリを開いた最初だけに出す
final class Ring: UIView {
    private let arc = CAShapeLayer(); private var on = false
    init(size: CGFloat = 24) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size)); isUserInteractionEnabled = false; isAccessibilityElement = true; accessibilityLabel = "読み込み中"
        let w = size / 11; arc.frame = bounds; arc.path = UIBezierPath(arcCenter: CGPoint(x: size / 2, y: size / 2), radius: (size - w) / 2, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        arc.fillColor = nil; arc.lineWidth = w; arc.lineCap = .round; arc.strokeColor = UIColor.systemGray.cgColor; arc.strokeEnd = 0; layer.addSublayer(arc)
        NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func didMoveToWindow() { super.didMoveToWindow(); again() }
    /// 引いた分(0〜1)だけ、線をのばす
    var fill: CGFloat = 0 { didSet { guard !on else { return }; line(max(0, min(1, fill)) * 0.8) } }
    private func line(_ k: CGFloat) { CATransaction.begin(); CATransaction.setDisableActions(true); arc.strokeEnd = k; CATransaction.commit() }
    func startAnimating() {
        isHidden = false; alpha = 1; guard !on else { return }; on = true; let was = arc.strokeEnd; line(0.8)
        if was < 0.79 { let a = CABasicAnimation(keyPath: "strokeEnd"); a.fromValue = was; a.toValue = 0.8; a.duration = 0.25; arc.add(a, forKey: "e") }
        again()
    }
    func stopAnimating() {
        guard on else { return }; on = false; UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in if !self.on { self.isHidden = true; self.reset(); self.isHidden = true } }
    }
    /// 回るのをやめて、線のない初めの姿に戻す(すぐまた引けるように)
    func reset() { on = false; arc.removeAllAnimations(); alpha = 1; isHidden = false; line(0) }
    @objc private func again() {   // 裏に回ると動きが止まるので、戻ったら付け直す
        guard on, window != nil else { return }
        let r = CABasicAnimation(keyPath: "transform.rotation.z"); r.fromValue = 0; r.toValue = CGFloat.pi * 2; r.duration = 0.85; r.repeatCount = .infinity; arc.add(r, forKey: "r")
    }
}

/// 読み込み中の覆い。中身がそろうまで、サイト側の起動画面(ほかのロゴ)を見せない
final class Plate: UIView {
    private let medal = Medal(), ring = Ring(size: 30); private(set) var isAnimating = false
    var plain = false   // 一度開いたあとの読み直しでは、ロゴではなく灰色の輪を出す
    override init(frame: CGRect) { super.init(frame: frame); isHidden = true; addSubview(medal); addSubview(ring) }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); let y = window.map { convert(CGPoint(x: 0, y: $0.bounds.midY), from: $0).y } ?? bounds.midY; medal.center = CGPoint(x: bounds.midX, y: y); ring.center = medal.center }
    override func didMoveToWindow() { super.didMoveToWindow(); setNeedsLayout() }
    func startAnimating() { isAnimating = true; isHidden = false; alpha = 1; superview?.bringSubviewToFront(self); if plain { medal.isHidden = true; ring.startAnimating() } else { ring.isHidden = true; medal.startAnimating() } }
    func stopAnimating() {
        guard isAnimating else { return }; isAnimating = false
        UIView.animate(withDuration: 0.25, animations: { self.alpha = 0 }) { _ in if !self.isAnimating { self.isHidden = true; self.medal.stopAnimating(); self.ring.stopAnimating() } }
    }
}

/// 上の段のロゴ。真ん中に今の画面のロゴ、左右に隣の画面の印が薄く見える。指の動きに合わせて、ロゴがそのまま横へ流れる
final class Strip: UIView {
    static let step: CGFloat = 84, height: CGFloat = 44
    var onPick: ((Int) -> Void)?
    private var items: [(box: UIView, full: UIView, mini: UIView)] = [], at: CGFloat = 1
    init(at i: Int = 1) {
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: Self.height)); tintColor = .label
        // full は真ん中にいるときだけ出る文字、mini はずっと見えている印
        for (full, mini, name) in [(Self.mark("MarkTubeWord"), Self.mark("MarkTube"), "YouTube"), (Self.mark("MarkInstagram"), Self.camera(), "Instagram"), (UIView(), Self.x(26), "X")] as [(UIView, UIView, String)] {
            let b = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44)); for v in [full, mini] { v.center = CGPoint(x: 22, y: 22); b.addSubview(v) }
            b.isAccessibilityElement = true; b.accessibilityLabel = name; b.accessibilityTraits = .button; addSubview(b); items.append((b, full, mini))
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped))); place(CGFloat(i))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); if items.first.map({ $0.box.center.y }) != bounds.midY || wide != bounds.width { wide = bounds.width; place(at) } }
    private var wide: CGFloat = 0
    func place(_ p: CGFloat) {
        at = p
        for (i, v) in items.enumerated() {
            let d = CGFloat(i) - p, f = min(1, abs(d)), far = max(0, min(1, 2 - abs(d)))
            v.box.center = CGPoint(x: bounds.midX + d * Self.step, y: bounds.midY)
            v.box.isAccessibilityElement = far > 0   // 見えていない印は読み上げない
            v.full.alpha = max(0, 1 - 1.7 * f); let small = 1 - 0.45 * f, faint = (1 - 0.58 * f) * far
            switch i {
            case 0:   // 印は左へ寄って、文字のとなりに収まる
                v.mini.center.x = 22 - 32 * (1 - f); v.mini.alpha = faint; v.full.center.x = 22 + 15.5 * (1 - f); v.full.transform = .init(scaleX: small, y: small)
            case 1: v.full.transform = .init(scaleX: small, y: small); v.mini.alpha = max(0, min(1, (f - 0.2) / 0.4)) * faint; v.mini.transform = .init(scaleX: 1.2 - 0.2 * f, y: 1.2 - 0.2 * f)
            default: v.mini.alpha = faint; v.mini.transform = .init(scaleX: 1 - 0.2 * f, y: 1 - 0.2 * f)
            }
        }
    }
    #if DEBUG
    /// 見えている印の、いちばん右の端
    var debugEdge: CGFloat { items.filter { $0.mini.alpha > 0.05 }.map { $0.box.convert($0.mini.frame, to: self).maxX }.max() ?? 0 }
    #endif
    /// 初めてのとき、左右に少し揺れて「横に動かせる」ことを見せる
    func nudge() {
        UIView.animateKeyframes(withDuration: 1.9, delay: 0.9, options: [.calculationModeCubic, .allowUserInteraction]) {
            for (k, p) in [0.62, 1.38, 1.0].enumerated() { UIView.addKeyframe(withRelativeStartTime: Double(k) / 3, relativeDuration: 1 / 3) { self.place(p) } }
        }
    }
    /// 動いている途中なら、いま目に見えている位置
    var shown: CGFloat { guard let b = items.first?.box, let x = b.layer.presentation()?.position.x else { return at }; return (bounds.midX - x) / Self.step }
    func halt() { for v in items { for u in [v.box, v.full, v.mini] { u.layer.removeAllAnimations() } } }
    private func side(_ q: CGPoint) -> Int? { items.indices.first { abs(CGFloat($0) - at) == 1 && abs(items[$0].box.center.x - q.x) < 19 && bounds.contains(q) } }
    // 真ん中のロゴへのタップは下の画面へ通し、左右の印だけを受ける
    override func hitTest(_ q: CGPoint, with e: UIEvent?) -> UIView? { !isHidden && alpha > 0.5 && isUserInteractionEnabled && onPick != nil && side(q) != nil ? self : nil }
    @objc private func tapped(_ g: UITapGestureRecognizer) { if let i = side(g.location(in: self)) { onPick?(i) } }
    private static func mark(_ n: String) -> UIImageView { UIImageView(image: UIImage(named: n)) }
    private static func draw(_ w: CGFloat, _ h: CGFloat, _ f: @escaping (CGRect) -> Void) -> UIImageView { let r = CGRect(x: 0, y: 0, width: w, height: h); return UIImageView(image: UIGraphicsImageRenderer(size: r.size).image { _ in f(r) }) }
    private static func camera() -> UIView { glyph(24) }
    /// カメラの印。大きく出しても、ふちがぼやけないように、その大きさで描き直す。line は線の太さ(24の大きさのとき)
    static func glyph(_ s: CGFloat, line: CGFloat = 2.2) -> UIImageView { draw(s, s) { _ in
        let c = UIGraphicsGetCurrentContext()!, p = CGMutablePath(), r = CGRect(x: 0, y: 0, width: 24, height: 24); c.scaleBy(x: s / 24, y: s / 24)
        func ring(_ q: UIBezierPath, _ w: CGFloat) { p.addPath(q.cgPath.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 1)) }
        ring(UIBezierPath(roundedRect: r.insetBy(dx: 2.2, dy: 2.2), cornerRadius: 6), line); ring(UIBezierPath(ovalIn: r.insetBy(dx: 7.3, dy: 7.3)), line); p.addEllipse(in: CGRect(x: 16.2, y: 5.4, width: 2.6, height: 2.6))
        c.addPath(p); c.clip(); let g = CGGradient(colorsSpace: nil, colors: [UIColor(red: 1, green: 0.8, blue: 0.3, alpha: 1), UIColor(red: 0.96, green: 0.2, blue: 0.35, alpha: 1), UIColor(red: 0.65, green: 0.2, blue: 0.8, alpha: 1)].map(\.cgColor) as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(g, start: .init(x: 2, y: 24), end: .init(x: 22, y: 0), options: []) } }
    private static func x(_ s: CGFloat) -> UIView { let l = UILabel(); l.text = "𝕏"; l.font = .systemFont(ofSize: s, weight: .bold); l.textColor = .label; l.sizeToFit(); return l }
}

/// インスタのホームの上の段。ロゴも「+」もお知らせもアプリ側で描き、いつも同じ場所に出しておく。
/// Web側の段は、送ると引っ込んだり作り直されたりするので、見えなくして使わない(前はその動きに合わせてロゴを出し消ししていて、ロゴだけ消えることがあった)
final class Crown: UIView {
    let strip = Strip()
    var onPlus: ((UIView) -> Void)?, onSift: (() -> Void)?, onHeart: (() -> Void)?, onLogo: (() -> Void)?
    var lead: CGFloat = 0 { didSet { if lead != oldValue { setNeedsLayout() } } }   // iPadの窓の左上のボタンを避ける分
    private let plus = UIButton(type: .system), sift = UIButton(type: .system), heart = UIButton(type: .system), dot = UIView()
    var news = false { didSet { dot.isHidden = !news || heart.isHidden } }
    var hasHeart = true { didSet { heart.isHidden = !hasHeart; dot.isHidden = !news || !hasHeart } }
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: Strip.height)); backgroundColor = Browser.paper
        for (b, n, l) in [(plus, "plus", "作成"), (sift, "line.3.horizontal.decrease", "フィルターの設定"), (heart, "heart", "お知らせ")] {
            b.setImage(Symbols.get(n, 21, .medium), for: .normal); b.tintColor = .label; b.accessibilityLabel = l; addSubview(b)
        }
        plus.addAction(UIAction { [weak self] _ in guard let self else { return }; self.onPlus?(self.plus) }, for: .touchUpInside)
        sift.addAction(UIAction { [weak self] _ in self?.onSift?() }, for: .touchUpInside); heart.addAction(UIAction { [weak self] _ in self?.onHeart?() }, for: .touchUpInside)
        dot.backgroundColor = .systemRed; dot.layer.cornerRadius = 4; dot.isHidden = true; dot.isUserInteractionEnabled = false; addSubview(dot); addSubview(strip)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews(); let y = bounds.midY; strip.frame = bounds
        for (b, x) in [(plus, 28 + lead), (sift, bounds.width - 72), (heart, bounds.width - 28)] { b.frame = CGRect(x: x - 22, y: y - 22, width: 44, height: 44) }
        dot.frame = CGRect(x: bounds.width - 21, y: y - 13, width: 8, height: 8)
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) { if abs(g.location(in: self).x - bounds.midX) < 62 { onLogo?() } }
}
