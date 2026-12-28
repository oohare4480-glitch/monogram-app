import UIKit

/// アカウントや投稿を開くとき、右から滑り込ませる。戻るときは右へ抜く
@MainActor final class Slide {
    private var later: (() -> Void)?   // 戻るとき、中身が入れ替わるまで待たせている動き
    private(set) var shot: UIView?   // 直前に開いたときの、前の画面の写し(引いて戻るときに使う)
    private var box: UIView?, sheet: UIView?, cover: UIView?
    /// 前の画面の写しを敷き、web を右から(back なら写しを右へ)動かす。中身が出るまでは地の色で隠す
    func run(_ web: UIView, in view: UIView, below bar: UIView, paper: UIColor, back: Bool, kind: String = "push", fit: () -> Void) {
        clear()
        shot = nil; guard let shot = web.snapshotView(afterScreenUpdates: false) else { return fit() }
        let w = view.bounds.width, b = UIView(frame: view.bounds); b.backgroundColor = view.backgroundColor; shot.frame = web.frame; b.addSubview(shot); box = b; self.shot = shot
        fit(); view.layoutIfNeeded()
        let edge: UIView
        if back { view.insertSubview(b, aboveSubview: web); edge = b } else {
            view.insertSubview(b, belowSubview: web)
            let s = UIView(frame: view.bounds); s.backgroundColor = Pad.on && kind == "zoom" ? .black : paper; view.insertSubview(s, belowSubview: web); sheet = s; edge = s
            veil(web, kind == "zoom" ? .black : paper, ring: kind != "zoom")   // ストーリーは、輪を出さずに黒いまま待つ
        }
        shade(edge)
        let zoom = kind == "zoom", up = kind == "up"
        let right = zoom ? CGAffineTransform(scaleX: 0.8, y: 0.8) : up ? CGAffineTransform(translationX: 0, y: view.bounds.height) : CGAffineTransform(translationX: w, y: 0)
        let left = zoom || up ? CGAffineTransform.identity : CGAffineTransform(translationX: -w * 0.3, y: 0)
        let still = UIAccessibility.isReduceMotionEnabled, s = sheet
        if !still { if back { web.transform = left } else { web.transform = right; s?.transform = right; if zoom { web.alpha = 0; s?.alpha = 0 } } }
        let go = { UIView.animate(withDuration: still ? 0.15 : zoom ? 0.28 : 0.38, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
            web.transform = .identity; web.alpha = 1; s?.transform = .identity; s?.alpha = 1
            if still || (zoom && back) { b.alpha = 0 }
            if !still { b.transform = back ? right : left }
        } completion: { [weak self] _ in b.removeFromSuperview(); if self?.box === b { self?.sheet?.removeFromSuperview(); self?.sheet = nil; self?.box = nil } } }
        guard back else { go(); hideLater(); return }
        // 前の画面に入れ替わる前に動かすと、閉じたはずの画面がちらっと見える。入れ替わりの知らせを待つ(長くても0.45秒)
        later = go; Task { try? await Task.sleep(for: .milliseconds(450)); if self.box === b { self.fire() } }
    }
    private func fire() { let g = later; later = nil; g?() }
    /// iPadの向きや窓の大きさが変わると、前の画面の写しは大きさが合わなくなる。地の色で隠し、左端から引いて戻る動きは、そのまま使えるようにする
    static func blank(_ shot: UIView, _ paper: UIColor) {
        guard shot.subviews.last?.tag != 77 else { return }; let v = UIView(frame: shot.bounds); v.tag = 77; v.backgroundColor = paper; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; shot.addSubview(v)
    }
    /// 中身が出たので、隠しを外す
    func show() { fire(); guard let c = cover else { return }; cover = nil; UIView.animate(withDuration: 0.15, animations: { c.alpha = 0 }) { _ in c.removeFromSuperview() } }
    /// 別に用意した画面を、元の画面の上へ重ねる。元の画面はそのまま残す
    func open(_ web: UIView, over root: UIView, in view: UIView, paper: UIColor, done: @escaping () -> Void) {
        clear(); let w = view.bounds.width
        let s = UIView(frame: view.bounds); s.backgroundColor = paper; view.insertSubview(s, aboveSubview: root); view.insertSubview(web, aboveSubview: s); sheet = s; shade(s); veil(web, paper)
        web.isHidden = false; web.transform = .init(translationX: w, y: 0); s.transform = web.transform
        move({ web.transform = .identity; s.transform = .identity; root.transform = .init(translationX: -w * 0.3, y: 0) }) { [weak self] in root.transform = .identity; if self?.sheet === s { s.removeFromSuperview(); self?.sheet = nil; done() } }
        hideLater()
    }
    /// 重ねた画面を抜く準備(指で引くときは、このあと drag で動かす)
    func lift(_ web: UIView, over root: UIView, in view: UIView, paper: UIColor) {
        clear(); let s = UIView(frame: view.bounds); s.backgroundColor = paper; view.insertSubview(s, belowSubview: web); view.insertSubview(root, belowSubview: s); sheet = s; shade(s)
        root.isHidden = false; drag(web, root, 0, view.bounds.width)
    }
    func drag(_ web: UIView, _ root: UIView, _ x: CGFloat, _ w: CGFloat) { web.transform = .init(translationX: x, y: 0); sheet?.transform = web.transform; root.transform = .init(translationX: -(w - x) * 0.3, y: 0) }
    func settle(_ web: UIView, over root: UIView, in view: UIView, close: Bool, done: @escaping () -> Void) {
        let w = view.bounds.width, s = sheet
        move({ self.drag(web, root, close ? w : 0, w) }) { [weak self] in web.transform = .identity; root.transform = .identity; s?.removeFromSuperview(); if self?.sheet === s { self?.sheet = nil }; done() }
    }
    /// 引いて戻りきったとき、前の画面に入れ替わるまで写しを上に出しておく
    func hold(_ shot: UIView, above web: UIView, in view: UIView) {
        clear(); view.insertSubview(shot, aboveSubview: web); box = shot
        later = { [weak self] in UIView.animate(withDuration: 0.12, animations: { shot.alpha = 0 }) { _ in shot.removeFromSuperview(); shot.alpha = 1; if self?.box === shot { self?.box = nil } } }
        Task { try? await Task.sleep(for: .milliseconds(1200)); if self.box === shot { self.fire() } }
    }
    private func move(_ a: @escaping () -> Void, _ done: @escaping () -> Void) {
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.01 : 0.38, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0.4, options: [.allowUserInteraction], animations: a) { _ in done() }
    }
    private func shade(_ v: UIView) { v.layer.shadowColor = UIColor.black.cgColor; v.layer.shadowOpacity = 0.25; v.layer.shadowRadius = 8; v.layer.shadowPath = UIBezierPath(rect: v.bounds).cgPath }
    private func veil(_ web: UIView, _ paper: UIColor, ring: Bool = true) {
        let c = UIView(frame: web.bounds); c.backgroundColor = paper; c.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.addSubview(c); cover = c; guard ring else { return }
        let spin = Ring(size: 30); spin.center = CGPoint(x: c.bounds.midX, y: c.bounds.midY - 24); spin.startAnimating(); spin.alpha = 0; c.addSubview(spin)
        UIView.animate(withDuration: 0.2, delay: 0.5) { spin.alpha = 1 }
    }
    private func hideLater() { if let c = cover { Task { try? await Task.sleep(for: .seconds(4)); if self.cover === c { self.show() } } } }
    private func clear() { later = nil; for v in [box, sheet, cover] { v?.superview?.layer.removeAllAnimations(); v?.removeFromSuperview() }; box = nil; sheet = nil; cover = nil }
}
