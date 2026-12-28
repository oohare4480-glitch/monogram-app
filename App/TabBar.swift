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
                let fill = i == selected && i != 3 ? ".fill" : ""
                b.setImage(UIImage(systemName: icons[i].0 + fill, withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: i == selected && i == 3 ? .bold : .medium)), for: .normal)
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
