import UIKit
import WebKit

/// iPadでの並べ方。
/// インスタとXのWeb版は、幅が広いとパソコン用の並び(左に縦のメニュー)に替わり、下のメニューもフィルターの効き方もiPhoneと違ってしまう。
/// そこで、ページには「スマホの幅」と伝えて真ん中に置き、iPadの大きさに合わせて字と絵を大きくする(幅の伝え方は App/wide.js)。
/// YouTubeのスマホ版は、タブレット用の並び(一覧は2〜4列、横向きの動画は右に次の動画)を元から持っているので、画面いっぱいに出す
@MainActor enum Pad {
    static let on = UIDevice.current.userInterfaceIdiom == .pad
    /// ページに伝える幅。Xは500、インスタは768からパソコン用の並びになる
    static let phone: CGFloat = 470
    /// インスタとXへの名乗り。iPhone用のアプリをiPadで動かしたとき、iPhoneが付ける名乗りと同じ(作りをiPhoneとそろえるため。ログイン中に変わらないよう、番号も決めておく)
    static let name = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1"
    /// 左の余白に、縦のメニューを置けるか。置けない細い窓では、iPhoneと同じに、下に置く
    static func rail(_ s: CGSize) -> Bool { on && s.width >= phone + 2 * side }
    static let side: CGFloat = 84   // 縦のメニューを置くときの、左右の余白(少なくともこれだけ空ける)
    /// 窓の大きさから、ページの幅と、字と絵を大きくする割合を決める。縦向きは大きめに。横向きは、4対5の写真の投稿1つが、名前から「いいね」の段まで収まる大きさに(時計とロゴの段が68、投稿1つが470の幅で693)。
    /// リール(reel)は画面の上から下まで使う縦長の動画なので、高さに合わせて細くする。細い窓(ほかのアプリと並べたとき)では、iPhoneと同じに画面いっぱい
    static func column(_ s: CGSize, reel: Bool = false) -> (wide: CGFloat, zoom: CGFloat) {
        guard on, s.width > phone else { return (s.width, 1) }
        let room = (rail(s) ? s.width - 2 * side : s.width) / phone, tall = reel ? s.height * 9 / 16 / phone : (s.height - 68) / 693
        let w = (phone * min(room, max(1, min(1.35, (tall * 40).rounded(.down) / 40)))).rounded()
        return (w, w / phone)
    }
    /// 名乗りを決める(iPadだけ)
    static func wear(_ w: WKWebView) { if on { w.customUserAgent = name } }
    /// 左上のボタンの場所。ふつうは、帯の左端から28。iPadの窓の左上に「閉じる・広げる」のボタンが出ているときは、その右へずらす(iPadOS 26から)
    static func corner(_ b: UIView, _ edge: NSLayoutXAxisAnchor, in v: UIView) -> [NSLayoutConstraint] {
        let a = b.centerXAnchor.constraint(equalTo: edge, constant: 28); guard on else { return [a] }; a.priority = .init(999)
        #if compiler(>=6.2)
        if #available(iOS 26, *) { return [a, b.centerXAnchor.constraint(greaterThanOrEqualTo: v.layoutGuide(for: .safeArea(cornerAdaptation: .horizontal)).leadingAnchor, constant: 28)] }
        #endif
        return [a]
    }
    /// 窓の左上のボタンが、x より右へどれだけはみ出しているか
    static func over(_ v: UIView, _ x: CGFloat) -> CGFloat {
        #if compiler(>=6.2)
        if on, #available(iOS 26, *) { return max(0, v.layoutGuide(for: .safeArea(cornerAdaptation: .horizontal)).layoutFrame.minX - x) }
        #endif
        return 0
    }
    /// 左端から指で引いて戻るための受け口。iPhoneでは画面の端から。iPadでは、ページが真ん中にあるので、左の余白のどこからでも
    static func edge(_ t: Any, _ a: Selector) -> UIPanGestureRecognizer {
        if on { return Margin(target: t, action: a) }; let g = UIScreenEdgePanGestureRecognizer(target: t, action: a); g.edges = .left; return g
    }
    /// フィルターの設定の窓を、真ん中に出る枠に入れる。WebKitは、iPadでは「ボタンから出る吹き出し」として作るので、そのまま出すと、出す場所がなくて落ちる(試験 #115)
    static func framed(_ p: UIViewController) -> UIViewController {
        let n = Frame(rootViewController: p), b = n.navigationBar; b.scrollEdgeAppearance = b.standardAppearance; p.navigationItem.title = "フィルターの設定"
        n.modalPresentationStyle = .formSheet; n.preferredContentSize = CGSize(width: 440, height: 660); n.overrideUserInterfaceStyle = .light; n.sheetPresentationController?.selectedDetentIdentifier = .large; return n
    }
    /// WebKitは、この窓を「半分の高さ」から始めようとする。設定は縦に長いので、はじめから全部の高さで出す
    private final class Frame: UINavigationController {
        override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); if let s = sheetPresentationController, s.detents.count > 1 { s.detents = [.large()] } }
    }
    /// 出す場所を決めないとiPadで落ちるもの(下から出るメニューなど)を、真ん中に出す
    static func center(_ c: UIViewController, on v: UIView) {
        guard let p = c.popoverPresentationController else { return }
        p.sourceView = v; p.sourceRect = CGRect(x: v.bounds.midX, y: v.bounds.midY, width: 0, height: 0); p.permittedArrowDirections = []
    }
}

/// ページを置く帯。iPhoneでは画面いっぱい、iPadのインスタとXでは真ん中の柱
@MainActor final class Lane: UILayoutGuide {
    private var wide: NSLayoutConstraint?, reel = false
    func put(in v: UIView, column: Bool, reel: Bool = false) {
        self.reel = reel
        v.addLayoutGuide(self); NSLayoutConstraint.activate([topAnchor.constraint(equalTo: v.topAnchor), bottomAnchor.constraint(equalTo: v.bottomAnchor)])
        guard column, Pad.on else { NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: v.leadingAnchor), trailingAnchor.constraint(equalTo: v.trailingAnchor)]); return }
        let w = widthAnchor.constraint(equalToConstant: Pad.column(v.bounds.size, reel: reel).wide); wide = w; NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: v.centerXAnchor), w])
    }
    /// 窓の大きさに合わせ直し、ページがどれだけ大きく見えるか(ページの中の1が、画面のいくつか)を返す
    func fit(_ s: CGSize) -> CGFloat { guard let wide else { return 1 }; let c = Pad.column(s, reel: reel); if wide.constant != c.wide { wide.constant = c.wide }; return c.zoom }
}

/// 左の余白(ページの左端の少し内側まで。余白がないときは、窓の左端)から右へ引いたときだけ始まる。縦に動いたら、すぐにあきらめて、一覧を送る動きへ譲る
final class Margin: UIPanGestureRecognizer {
    var reach: CGFloat = 18   // 左端から、どれだけ内側までを受け口にするか
    private var from: CGPoint?
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) {
        guard from == nil else { if state == .possible { state = .failed } else { for t in ts { ignore(t, for: e) } }; return }   // 2本目の指
        guard let v = view, let w = v.window, let q = ts.first?.location(in: w), ts.count == 1, q.x < v.convert(CGPoint.zero, to: w).x + reach else { state = .failed; return }
        from = q; super.touchesBegan(ts, with: e)
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) {
        if state == .possible, let a = from, let q = ts.first?.location(in: view?.window) { let x = q.x - a.x, y = abs(q.y - a.y); if x < -4 || (y > 6 && y > x) { state = .failed; return } }
        super.touchesMoved(ts, with: e)
    }
    override func reset() { super.reset(); from = nil }
}

/// ページの左右の余白に触れても、真ん中のページを送ったり、引いて読み直したり、左端から戻ったりできるようにする(iPadは、端を持って親指で送ることが多い)
final class Side: UIView {
    var page: (() -> WKWebView?)?
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
        let v = super.hitTest(p, with: e)
        guard v === self, Pad.on, let w = page?(), w.superview === self, !w.isHidden, w.alpha > 0.5, p.y >= w.frame.minY, p.y < w.frame.maxY, p.x < w.frame.minX || p.x >= w.frame.maxX else { return v }
        return w.scrollView
    }
}
