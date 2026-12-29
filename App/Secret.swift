import UIKit

/// シークレットモードの印(帽子と眼鏡)。on なら、丸く塗った中に抜く(入りのあいだの見た目)。仕組みは App/Accounts.swift の「シークレットモード」
@MainActor enum Veil {
    private static var made: [String: UIImage] = [:]
    static func icon(_ s: CGFloat, on: Bool = false) -> UIImage {
        let k = "\(s) \(on)"; if let i = made[k] { return i }
        let i = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { r in
            let c = r.cgContext, q: CGFloat = on ? 0.7 : 1; c.setFillColor(UIColor.black.cgColor); c.setStrokeColor(UIColor.black.cgColor)
            if on { c.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s)); c.setBlendMode(.clear) }
            c.translateBy(x: s * (1 - q) / 2, y: s * (1 - q) / 2); c.scaleBy(x: s * q / 24, y: s * q / 24)
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            // 帽子の山(てっぺんが少しへこむ)と、つば
            let h = CGMutablePath(); h.move(to: at(7.3, 9.1)); h.addLine(to: at(8.6, 4.7)); h.addCurve(to: at(10.65, 3.7), control1: at(8.85, 3.8), control2: at(9.8, 3.35)); h.addCurve(to: at(13.35, 3.7), control1: at(11.5, 4.05), control2: at(12.5, 4.05)); h.addCurve(to: at(15.4, 4.7), control1: at(14.2, 3.35), control2: at(15.15, 3.8)); h.addLine(to: at(16.7, 9.1)); h.closeSubpath()
            h.addRoundedRect(in: CGRect(x: 2.4, y: 10.3, width: 19.2, height: 1.7), cornerWidth: 0.85, cornerHeight: 0.85); c.addPath(h); c.fillPath()
            // 眼鏡
            let g = CGMutablePath(); g.addEllipse(in: CGRect(x: 4, y: 13.8, width: 6.4, height: 6.4)); g.addEllipse(in: CGRect(x: 13.6, y: 13.8, width: 6.4, height: 6.4)); g.move(to: at(10.2, 16.5)); g.addCurve(to: at(13.8, 16.5), control1: at(11.2, 15.7), control2: at(12.8, 15.7))
            c.setLineWidth(1.6); c.setLineCap(.round); c.addPath(g); c.strokePath()
        }.withRenderingMode(.alwaysTemplate)
        made[k] = i; return i
    }
}

/// 画面の下に、少しのあいだだけ出すひとこと。指はじゃましない
final class Word: UIView {
    private static weak var last: Word?
    private init(_ s: String) {
        super.init(frame: .zero); isUserInteractionEnabled = false; backgroundColor = .label; layer.cornerRadius = 14; layer.cornerCurve = .continuous
        let l = UILabel(); l.text = s; l.font = .systemFont(ofSize: 14, weight: .semibold); l.textColor = .systemBackground; l.numberOfLines = 0; l.textAlignment = .center; l.translatesAutoresizingMaskIntoConstraints = false; addSubview(l)
        NSLayoutConstraint.activate([l.topAnchor.constraint(equalTo: topAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12), l.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), l.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)])
    }
    required init?(coder: NSCoder) { fatalError() }
    /// foot: 下のメニューの高さ(その上に出す)
    static func show(_ s: String, in v: UIView, foot: CGFloat) {
        last?.leave(); let w = Word(s); last = w; w.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(w)
        NSLayoutConstraint.activate([w.centerXAnchor.constraint(equalTo: v.centerXAnchor), w.bottomAnchor.constraint(equalTo: v.safeAreaLayoutGuide.bottomAnchor, constant: -foot - 14), w.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, constant: -32), w.widthAnchor.constraint(lessThanOrEqualToConstant: 420)])
        v.layoutIfNeeded(); w.alpha = 0; w.transform = .init(translationX: 0, y: 12)
        UIView.animate(withDuration: 0.25, delay: 0.1, options: .curveEaseOut) { w.alpha = 1; w.transform = .identity }
        UIAccessibility.post(notification: .announcement, argument: s)
        Task { [weak w] in try? await Task.sleep(for: .seconds(3.5)); w?.leave() }
    }
    #if DEBUG
    static var debugText: String { (last?.subviews.first as? UILabel)?.text ?? "" }
    #endif
    private func leave() { UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() } }
}
