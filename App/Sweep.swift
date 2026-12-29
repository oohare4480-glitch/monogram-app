import UIKit
import WebKit

/// 横に払う指の速さを、触れた時刻から自分でも測る。アプリが忙しいと、指の動きがまとめて1回で届いて、iPhoneの測る速さが小さく出る。速く払っても、元の画面へ戻されていた(試験 #365 #369)
class Dash: UIPanGestureRecognizer {
    private var path: [(when: TimeInterval, x: CGFloat)] = []   // 触れた所から離した所まで。同じ場所のままの分は入れない
    private var up: TimeInterval = 0
    /// 離したときの横の速さ(1秒にいくつ動くか)。止めてから離したら0
    var dash: CGFloat {
        let known: CGFloat = velocity(in: view).x; if path.count < 2 { return known }
        let end = path[path.count - 1]; if up - end.when > 0.1 { return known }
        let near = path.dropLast().first { end.when - $0.when < 0.12 }, head = near ?? path[path.count - 2], time: TimeInterval = end.when - head.when
        let mine: CGFloat = time > 0.004 ? (end.x - head.x) / CGFloat(time) : known; return mine * known < 0 || abs(mine) < abs(known) ? known : mine
    }
    fileprivate func note(_ ts: Set<UITouch>, _ e: UIEvent) {
        guard let t = ts.first else { return }; up = t.timestamp
        for q in e.coalescedTouches(for: t) ?? [t] { let x: CGFloat = q.location(in: view).x; if let l = path.last, q.timestamp <= l.when || x == l.x { continue }; path.append((q.timestamp, x)) }
        if path.count > 60 { path.removeFirst(path.count - 60) }
    }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) { if path.isEmpty { note(ts, e) }; super.touchesBegan(ts, with: e) }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) { note(ts, e); super.touchesMoved(ts, with: e) }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent) { note(ts, e); super.touchesEnded(ts, with: e) }
    override func reset() { super.reset(); path = []; up = 0 }
}

/// 画面のどこを横に払っても、SNSを切り替えるための受け口(2026-12-29の「アプリ画面適当に横にスワイプしたら、SNS切り替わる様にして。上のロゴだけじゃ無くて」)。上の段(ロゴのところ)は、前からある受け口が見る。
/// 縦に動いたら、すぐにあきらめる。はっきり横に動いたときだけ始まる。一覧を送る動きは待たせない(待たせると、滑っている一覧に触れても、すぐには止まらなくなる)。始まったら、一覧のほうを放させる。
/// 指の下に、その向きへまだ動けるもの(ストーリーや写真の列・時間のバー)があれば、そちらへ譲る。列が端まで来ていれば、SNSのほうが動く
final class Sweep: Dash {
    static weak var now: Sweep?
    var may: ((UITouch) -> Int?)?   // 触れた所で、始めてよいか(答えは Deck が入れる)。nil なら始めない。数は、そこで譲る向き(own と同じ)
    private var from: CGPoint?, rows: [UIScrollView] = [], base = 0, own = 0, since = 0.0, way: CGFloat = 0   // rows: 指の下の、送れるもの(内側から) own: ページの部品が自分で使う向き(1=指を左へ 2=右へ)
    static let least: CGFloat = 14   // これだけ横に動いたら始まる
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent) {
        guard from == nil else { if state == .possible { state = .failed } else { for t in ts { ignore(t, for: e) } }; return }   // 2本目の指
        guard let t = ts.first, ts.count == 1, let b = may?(t) else { state = .failed; return }
        from = t.location(in: view); base = b; own = b; var v = t.view; while let x = v, x !== view { if let s = x as? UIScrollView { rows.append(s) }; v = x.superview }
        super.touchesBegan(ts, with: e)
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent) {
        note(ts, e)
        if state == .possible {
            guard let a = from, let q = ts.first?.location(in: view) else { return }; let x: CGFloat = q.x - a.x, y: CGFloat = abs(q.y - a.y), far: CGFloat = abs(x), steep: CGFloat = far * 0.8; way = x
            if y > 6, y > steep { state = .failed; return }
            if far > 5, far > y, taken { state = .failed; return }
            guard far >= Self.least else { return }
        }
        super.touchesMoved(ts, with: e)
    }
    override func reset() { super.reset(); from = nil; rows = []; base = 0; own = 0; since = 0; way = 0 }
    /// 指の下のものが、払った向きへまだ動けるか。ページ全体は、幅がほんの少しはみ出しているだけのことがあるので、大目に見る
    private var taken: Bool {   // 1つの式に詰めこまない(詰めこんだ前の形では、組み立てが20分たっても終わらなかった。試験 #349。分けたら1分半)
        let left: Bool = way < 0, bit: Int = left ? 1 : 2, asked: Int = own & bit; if asked != 0 { return true }
        for s in rows where s.isScrollEnabled {
            let more: CGFloat = s.contentSize.width - s.bounds.width; guard more > 1 else { continue }
            let slack: CGFloat = s.superview is WKWebView ? 14 : 3, inset: UIEdgeInsets = s.adjustedContentInset, x: CGFloat = s.contentOffset.x
            let end: CGFloat = more + inset.right - slack, head: CGFloat = slack - inset.left
            if left ? x < end : x > head { return true }
        }
        return false
    }
    /// 始まった。触れて動き始めていた一覧は、ここで放させる
    func take() { since = CACurrentMediaTime(); for g in rows.map(\.panGestureRecognizer) where g.isEnabled { g.isEnabled = false; g.isEnabled = true } }
    /// ページから: 指の下の部品が、自分で横の動きを使う(App/sites.js)。知らせが少し遅れて、もう始まっていたら、やめて譲る
    func told(_ w: Int) { guard from != nil else { return }; own = base | w; if state == .began || state == .changed, CACurrentMediaTime() - since < 0.15, taken { state = .cancelled } }
}
