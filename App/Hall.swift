import UIKit

/// インスタの、ログイン前の入口。
/// ログイン前の本物のページは、iPadでは左に寄った小さな箱になる。いちばん目立つ「Instagramを開く」は本家のアプリを開くためのボタンなので、ここで押しても何も起きない。ほかのSNSへ移る所もない(2026-12-29に、本人のiPadで)。
/// そこで、入口だけはアプリの側で出す。名前やパスワードは、ここでは聞かない。「ログイン」を押すと、インスタ自身のログインの画面を開き、上の段(SNSの切り替え)だけを残す
final class Hall: UIView {
    /// door: 入口を画面いっぱいに。row: 上の段だけ(下は、インスタ自身のログインや本人確認の画面)
    enum Face { case off, door, row }
    private(set) var face = Face.off, rising = false   // rising: 入口が、出てくる途中
    let strip = Strip(); var onGo: ((String) -> Void)?   // onGo: 押したボタンの行き先(インスタの中の住所)
    private let door = UIView(), glow = Glow(), row = UIView(), box = UIStackView(), mark = Strip.glyph(92, line: 1.8), enter = UIButton(type: .system), new = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame); isHidden = true; autoresizingMask = [.flexibleWidth, .flexibleHeight]
        for v in [door, glow] { v.frame = bounds; v.autoresizingMask = autoresizingMask }
        door.backgroundColor = Browser.paper; door.isHidden = true; door.alpha = 0; addSubview(door); door.addSubview(glow); addSubview(row); row.addSubview(strip)
        let title = Self.line("Instagramにログイン", Pad.on ? 32 : 28, .bold, .label)   // 説明の文は置かない(2026-12-30に本人が「いらない」)
        title.adjustsFontSizeToFitWidth = true; title.minimumScaleFactor = 0.7; title.numberOfLines = 1; title.accessibilityTraits = .header
        let note = Self.line("次に開くのは、Instagramの公式のページです。\nこのアプリが、パスワードを読むことはありません。", 13, .regular, .tertiaryLabel)
        dress(enter, "ログイン", .filled(), UIColor(red: 74/255, green: 93/255, blue: 249/255, alpha: 1), .white); dress(new, "新しいアカウントを作る", .gray(), nil, .label)
        enter.addAction(UIAction { [weak self] _ in self?.go(self?.enter, "/accounts/login/") }, for: .touchUpInside); new.addAction(UIAction { [weak self] _ in self?.go(self?.new, "/accounts/emailsignup/") }, for: .touchUpInside)
        mark.contentMode = .center; mark.isAccessibilityElement = false; box.axis = .vertical; box.alignment = .fill; box.translatesAutoresizingMaskIntoConstraints = false; door.addSubview(box)
        for (v, gap) in [(mark, 24), (title, 34), (enter, 12), (new, 28), (note, 0)] as [(UIView, CGFloat)] { box.addArrangedSubview(v); box.setCustomSpacing(gap, after: v) }
        let wide = box.widthAnchor.constraint(equalToConstant: 350); wide.priority = .defaultHigh
        let y = box.centerYAnchor.constraint(equalTo: door.safeAreaLayoutGuide.centerYAnchor, constant: 14); y.priority = .defaultHigh
        NSLayoutConstraint.activate([wide, y, box.centerXAnchor.constraint(equalTo: door.centerXAnchor), box.leadingAnchor.constraint(greaterThanOrEqualTo: door.leadingAnchor, constant: 26),
            box.topAnchor.constraint(greaterThanOrEqualTo: door.safeAreaLayoutGuide.topAnchor, constant: Strip.height + 12), enter.heightAnchor.constraint(equalToConstant: 52), new.heightAnchor.constraint(equalToConstant: 52)])
    }
    required init?(coder: NSCoder) { fatalError() }
    private static func line(_ s: String, _ size: CGFloat, _ w: UIFont.Weight, _ c: UIColor) -> UILabel {
        let l = UILabel(), p = NSMutableParagraphStyle(); p.alignment = .center; p.lineSpacing = size * 0.28; l.numberOfLines = 0
        l.attributedText = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: size, weight: w), .foregroundColor: c, .paragraphStyle: p]); return l
    }
    private func dress(_ b: UIButton, _ s: String, _ k: UIButton.Configuration, _ back: UIColor?, _ ink: UIColor) {
        var c = k; c.cornerStyle = .capsule; if let back { c.baseBackgroundColor = back }; c.baseForegroundColor = ink; c.imagePadding = 8
        c.attributedTitle = AttributedString(s, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 17, weight: .semibold)])); b.configuration = c
    }
    /// 押したら、ページが出るまで、ボタンの中で輪を回す
    private func go(_ b: UIButton?, _ p: String) { guard let b, box.isUserInteractionEnabled else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred(); box.isUserInteractionEnabled = false; b.configuration?.showsActivityIndicator = true; onGo?(p) }
    /// ボタンを、また押せるようにする(ページが開けなかったときなど)
    func rest() { box.isUserInteractionEnabled = true; for b in [enter, new] { b.configuration?.showsActivityIndicator = false } }

    /// 出し方を替える。done は、入口が画面を覆いきったとき(それまでは、後ろのページを見せない)
    func turn(_ f: Face, _ done: @escaping () -> Void = {}) {
        guard f != face else { return }; face = f; rest(); isHidden = f == .off; row.backgroundColor = f == .row ? Browser.paper : .clear; glow.breathe(f == .door); rising = f == .door
        switch f {
        case .off: door.isHidden = true; door.alpha = 0
        case .door:
            door.isHidden = false; door.alpha = 0; box.alpha = 0; box.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(translationX: 0, y: 18)
            UIView.animate(withDuration: 0.22, animations: { self.door.alpha = 1 }) { _ in self.rising = false; done() }
            UIView.animate(withDuration: 0.7, delay: 0.1, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: .allowUserInteraction) { self.box.alpha = 1; self.box.transform = .identity }
        case .row: if !door.isHidden { UIView.animate(withDuration: 0.25, animations: { self.door.alpha = 0 }) { _ in if self.face == .row { self.door.isHidden = true } } }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews(); let t = safeAreaInsets.top; row.frame = CGRect(x: 0, y: 0, width: bounds.width, height: t + Strip.height); strip.frame = CGRect(x: 0, y: t, width: bounds.width, height: Strip.height)
        mark.isHidden = bounds.height < 560   // 小さな窓(iPad)では、ボタンが下にはみ出さないように、印を省く
    }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
    /// 上の段だけのときは、その下を触ると、後ろのページに届く
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? { face == .row && p.y >= row.frame.maxY ? nil : super.hitTest(p, with: e) }
    #if DEBUG
    /// 試験から押す(0 は「ログイン」)
    func debugPress(_ i: Int) { (i == 0 ? enter : new).sendActions(for: .touchUpInside) }
    #endif
}

/// 入口の後ろの、ゆっくり明るくなったり暗くなったりする色。ふちが見えないように、外へ行くほどなだらかに消す
private final class Glow: UIView {
    private let warm = CAGradientLayer(), cool = CAGradientLayer(); private var on = false
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false
        for l in [warm, cool] { l.type = .radial; l.startPoint = CGPoint(x: 0.5, y: 0.5); l.endPoint = CGPoint(x: 1, y: 1); l.locations = [0, 0.25, 0.5, 0.75, 1]; layer.addSublayer(l) }
        paint(); registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (me: Glow, _: UITraitCollection) in me.paint() }
        NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func paint() {
        let a: CGFloat = traitCollection.userInterfaceStyle == .dark ? 0.32 : 0.2
        for (l, c) in [(warm, UIColor(red: 1, green: 0.45, blue: 0.28, alpha: 1)), (cool, UIColor(red: 0.62, green: 0.24, blue: 0.95, alpha: 1))] { l.colors = [1, 0.84, 0.5, 0.16, 0].map { c.withAlphaComponent(a * $0).cgColor } }
    }
    override func layoutSubviews() {
        super.layoutSubviews(); let s = min(1000, max(bounds.width, bounds.height) * 0.86), y = bounds.midY - bounds.height * 0.12
        CATransaction.begin(); CATransaction.setDisableActions(true); for (l, k) in [(warm, CGFloat(-0.15)), (cool, 0.15)] { l.bounds = CGRect(x: 0, y: 0, width: s, height: s); l.position = CGPoint(x: bounds.midX + s * k, y: y) }; CATransaction.commit()
    }
    func breathe(_ yes: Bool) { on = yes; again() }
    @objc private func again() {   // 裏に回ると動きが止まるので、戻ったら付け直す。20秒ほどで静かに止まる(出しっぱなしのあいだ、ずっと描き続けて熱くならないように)。本体が熱いときは、はじめから動かさない
        for l in [warm, cool] { l.removeAllAnimations() }; guard on, !UIAccessibility.isReduceMotionEnabled, !Room.tired else { return }
        for (l, d) in [(warm, 0.0), (cool, 2.6)] { let b = CABasicAnimation(keyPath: "opacity"); b.fromValue = 1; b.toValue = 0.62; b.duration = 5.2; b.autoreverses = true; b.repeatCount = 2; b.timeOffset = d; b.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); l.add(b, forKey: "b") }
    }
}
