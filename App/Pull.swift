import UIKit
import WebKit

/// 引っ張って読み直す動き。指に合わせてロゴが出て、離すと一覧が少し下がったまま待ち、新しい中身がそろうと、ロゴが引っ込みながら一覧が元の位置へすべり込む。
/// 動きはぜんぶiPhone側で描くので、ページが読み込みで忙しくても引っかからない。インスタ・YouTube・Xで同じものを使う
@MainActor final class Pull: NSObject {
    static let hold: CGFloat = 60, need: CGFloat = 78
    private let web: WKWebView   // 片付ける順番で先に消えていることがないよう、しっかり持っておく(Web画面からこちらへは弱くつながるだけなので、輪にはならない)
    private let medal = Medal(size: 30), tap = UIImpactFeedbackGenerator(style: .light)
    private var look: NSKeyValueObservation?, armed = false, since = 0.0
    private(set) var busy = false
    var top: CGFloat = 0   // Web画面の上のうち、アプリの帯で隠れている高さ。ロゴはこの下に出す
    var onPull: (() -> Void)?, may: (() -> Bool)?
    init(_ w: WKWebView) {
        web = w; super.init(); w.scrollView.alwaysBounceVertical = true; w.insertSubview(medal, aboveSubview: w.scrollView)
        look = w.scrollView.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
        w.scrollView.panGestureRecognizer.addTarget(self, action: #selector(panned))
    }
    private func moved() {
        guard !busy else { return }
        let s = web.scrollView, y = -(s.contentOffset.y + s.adjustedContentInset.top)
        guard y > 0.5, may?() != false else { if !medal.isHidden { medal.isHidden = true }; armed = false; return }
        let k = min(1, y / Self.need), z = 0.5 + 0.5 * k
        medal.isHidden = false; medal.alpha = max(0, k * 1.5 - 0.5); medal.transform = CGAffineTransform(rotationAngle: (k - 1) * .pi * 0.8).scaledBy(x: z, y: z); medal.center = CGPoint(x: web.bounds.midX, y: top + y / 2)
        guard s.isTracking else { return }
        if k > 0.4, !armed { tap.prepare() }
        if k >= 1, !armed { armed = true; tap.impactOccurred() } else if k < 0.85 { armed = false }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard g.state == .ended, armed, !busy else { return }; start(); onPull?()
    }
    /// 一覧を少し下げて待つ
    func start() {
        guard !busy else { return }; busy = true; armed = false; since = CACurrentMediaTime()
        let s = web.scrollView, from = medal.isHidden; medal.startAnimating()
        if from { medal.alpha = 0; medal.transform = .init(scaleX: 0.4, y: 0.4); medal.center = CGPoint(x: web.bounds.midX, y: top + 6) }
        UIView.animate(withDuration: calm ? 0.01 : 0.42, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            s.transform = .init(translationX: 0, y: Self.hold); self.medal.alpha = 1; self.medal.transform = .identity; self.medal.center = CGPoint(x: self.web.bounds.midX, y: self.top + Self.hold / 2)
        }
    }
    /// 読み直すあいだ見せておく、今の一覧の写し(ロゴの下から先だけ)
    func freeze() -> UIView? {
        let y = top + (busy ? Self.hold : 0), r = CGRect(x: 0, y: y, width: web.bounds.width, height: web.bounds.height - y)
        guard r.height > 1, let v = web.resizableSnapshotView(from: r, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        v.frame = r; web.insertSubview(v, belowSubview: medal); return v
    }
    /// 新しい中身がそろった。写しを溶かしながら、一覧を元の位置へ戻す。早く済んでも、ロゴが一瞬で消えてちらつかないように少しだけ待つ
    func finish(_ shot: UIView? = nil, _ done: (() -> Void)? = nil) {
        guard busy else { UIView.animate(withDuration: 0.2, animations: { shot?.alpha = 0 }) { _ in shot?.removeFromSuperview(); done?() }; return }
        let s = web.scrollView, left = max(0, 0.7 - (CACurrentMediaTime() - since))
        UIView.animate(withDuration: calm ? 0.01 : 0.5, delay: left, usingSpringWithDamping: 0.95, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            s.transform = .identity; shot?.transform = .init(translationX: 0, y: -Self.hold)
            self.medal.alpha = 0; self.medal.transform = .init(scaleX: 0.4, y: 0.4); self.medal.center.y = self.top + 4
        } completion: { [weak self] _ in
            shot?.removeFromSuperview(); guard let self else { return }
            s.transform = .identity; if s.frame != self.web.bounds { s.frame = self.web.bounds }
            self.medal.stopAnimating(); self.medal.isHidden = true; self.busy = false; done?()
        }
        UIView.animate(withDuration: 0.26, delay: left, options: [.curveEaseOut, .allowUserInteraction]) { shot?.alpha = 0 }
    }
    private var calm: Bool { UIAccessibility.isReduceMotionEnabled }
}
