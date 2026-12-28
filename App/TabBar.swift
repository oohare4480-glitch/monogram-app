import UIKit

/// 公式アプリと同じ並びの、浮いたガラスのメニュー。選んだ印は横に滑る
final class TabBar: UIView {
    var onTap: ((Int) -> Void)?, onHold: (() -> Void)?
    var people: UIMenu? { didSet { items[4].menu = people } }   // プロフィールの絵を長押ししたときのメニュー(アカウントの切り替え)
    /// プロフィールの絵の長押しは、アカウントのメニューにゆずる
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { !(g is UILongPressGestureRecognizer) || people == nil || !items[4].frame.contains(g.location(in: items[4].superview)) }
    private let mark = UIView(), icons = [("house", "ホーム"), ("play.square", "リール"), ("paperplane", "メッセージ"), ("magnifyingglass", "検索"), ("person.crop.circle", "プロフィール")]
    private var items: [UIButton] = [], dot = UIView()
    private(set) var selected = 0
    var avatar: UIImage? { didSet { paint() } }
    var unread = false { didSet { dot.isHidden = !unread } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let glass = UIVisualEffectView()
        if #available(iOS 26, *) { let e = UIGlassEffect(style: .regular); glass.effect = e; glass.cornerConfiguration = .capsule() }
        else { glass.effect = UIBlurEffect(style: .systemThinMaterial); glass.layer.cornerRadius = 28.5; glass.clipsToBounds = true }
        glass.frame = bounds; glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(glass)
        mark.backgroundColor = .label.withAlphaComponent(0.16); mark.layer.cornerCurve = .continuous; mark.isUserInteractionEnabled = false; glass.contentView.addSubview(mark)
        for (i, x) in icons.enumerated() {
            let b = UIButton(type: .custom); b.accessibilityLabel = x.1; b.tintColor = .label; b.adjustsImageWhenHighlighted = false
            b.addAction(UIAction { [weak self] _ in self?.onTap?(i) }, for: .touchUpInside)
            glass.contentView.addSubview(b); items.append(b)
        }
        dot.backgroundColor = .systemRed; dot.layer.cornerRadius = 4; dot.isHidden = true; dot.isUserInteractionEnabled = false; glass.contentView.addSubview(dot)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held)); addGestureRecognizer(hold)
        paint()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func held(_ g: UILongPressGestureRecognizer) { if g.state == .began { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); onHold?() } }

    func select(_ i: Int) {
        guard i != selected else { return }
        selected = i; paint()
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { self.place() }
    }
    private func paint() {
        for (i, b) in items.enumerated() {
            if i == 4, let avatar { b.setImage(avatar, for: .normal) }
            else {
                b.setImage(Symbols.get(icons[i].0 + (i == selected && i != 3 ? ".fill" : ""), 21, i == selected && i == 3 ? .bold : .medium), for: .normal)
            }
            b.accessibilityTraits = i == selected ? [.button, .selected] : .button
        }
    }
    private func place() {
        let w = (bounds.width - 8) / CGFloat(items.count)
        mark.frame = CGRect(x: 4 + w * CGFloat(selected), y: 4, width: w, height: bounds.height - 8); mark.layer.cornerRadius = mark.bounds.height / 2
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = (bounds.width - 8) / CGFloat(items.count)
        for (i, b) in items.enumerated() { b.frame = CGRect(x: 4 + w * CGFloat(i), y: 0, width: w, height: bounds.height) }
        dot.frame = CGRect(x: items[2].frame.midX + 8, y: bounds.midY - 14, width: 8, height: 8)
        place()
    }
}

/// ボタンの印と、下のメニューの字の形を、起動したときに、別の係で一度作っておく。初めて作るときだけ時間がかかり、画面を描く係がすると、
/// YouTubeの画面を用意するところで0.4秒、動画の画面を用意するところで0.3秒、インスタのメニューを押したところで0.1秒止まっていた(試験 #173・#178)
@MainActor enum Symbols {
    private static var made: [String: UIImage] = [:]
    private nonisolated static func key(_ n: String, _ s: CGFloat, _ w: UIImage.SymbolWeight) -> String { "\(n) \(s) \(w.rawValue)" }
    private nonisolated static func draw(_ n: String, _ s: CGFloat, _ w: UIImage.SymbolWeight) -> UIImage? { UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: s, weight: w)) }
    static func get(_ n: String, _ s: CGFloat, _ w: UIImage.SymbolWeight) -> UIImage? {
        let k = key(n, s, w); if let m = made[k] { return m }; let m = draw(n, s, w); made[k] = m; return m
    }
    static func warm() {
        Task.detached(priority: .utility) {
            var m: [String: UIImage] = [:]; func add(_ n: String, _ s: CGFloat, _ w: UIImage.SymbolWeight) { if let i = draw(n, s, w) { m[key(n, s, w)] = i } }
            for n in ["house", "play.square", "paperplane", "person.crop.circle"] { add(n, 21, .medium); add(n + ".fill", 21, .medium) }; add("magnifyingglass", 21, .medium); add("magnifyingglass", 21, .bold)
            for n in ["house", "play.rectangle.on.rectangle", "play.square.stack", "person.crop.circle"] { add(n, 18, .regular); add(n + ".fill", 18, .regular) }
            for (n, s, w) in [("chevron.down", 19, .semibold), ("pause.fill", 20, .semibold), ("play.fill", 20, .semibold), ("xmark", 17, .semibold), ("line.3.horizontal.decrease", 18, .regular), ("magnifyingglass", 18, .regular), ("person.crop.circle", 22, .regular), ("chevron.left", 19, .medium)] as [(String, CGFloat, UIImage.SymbolWeight)] { add(n, s, w) }
            // 絵と字を捨て紙に1回描いて、形を読み込ませる。下のメニューの字の決まり(AttributeContainer)も、初めて使うときに時間がかかる
            let paper = UIGraphicsImageRendererFormat(); paper.scale = 3; let marks = Array(m.values)
            _ = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 40), format: paper).image { _ in
                marks.forEach { $0.draw(at: .zero) }
                for w in [UIFont.Weight.regular, .semibold] { ("ホーム ショート 登録チャンネル マイページ" as NSString).draw(at: .zero, withAttributes: [.font: UIFont.systemFont(ofSize: 10, weight: w)]) }
            }
            _ = NSAttributedString(AttributedString("ホーム", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 10)])))
            let done = m; await MainActor.run { made.merge(done) { a, _ in a } }
        }
    }
}
