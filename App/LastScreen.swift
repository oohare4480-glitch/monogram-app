import UIKit
import WebKit

/// 最後に見ていた一番上の画面を1枚だけ取っておき、次に開いたとき、読み込みを待つあいだ出す。
/// このiPhoneの中の消えてもよい場所に、アカウントごとに分けて置く。ロック中は読めず、バックアップにも入らない。ログアウトしたら消す。
/// 写しは、次に開いた直後の数秒、本物の代わりに必ず見える。だから、黄色い帯やぼかしが写る画面は残さず(neat)、フィルターの設定や中身が変わったら前の写しを全部捨てる(rule)。
/// 2026-12-29に届いた写真では、「ぼかす」で見ていたころの写しが、「完全に消す」に変えたあとも、開いた直後の3秒だけ見えていた
enum LastScreen {
    /// 最初からあるアカウントは last2、足したアカウントは last2-番号(ロゴは写しに含めない)
    private static func dir(_ side: String, _ id: String?) -> URL { let n = id ?? Accounts.now(side); return URL.cachesDirectory.appending(path: n.isEmpty ? "last2" : "last2-" + n) }
    private static func file(_ side: String, _ dark: Bool, _ id: String? = nil) -> URL { dir(side, id).appending(path: (side == "ig" ? "home" : side) + (dark ? "-dark.jpg" : "-light.jpg")) }
    private static func face(_ id: String? = nil) -> URL { dir("ig", id).appending(path: "me.png") }
    /// 今の画面を撮って残す。残してよい画面かは、同じ瞬間にページへ聞く。撮るのは、呼ばれたその場で始める(呼んだすぐあとに、画面を隠すことがある)。
    /// id は、写しを取り始めたときのアカウント。途中で切り替わっても、ほかのアカウントの写しにしない。missed は、残さなかったときに呼ぶ
    @MainActor static func take(_ w: WKWebView, _ c: WKSnapshotConfiguration, side: String, dark: Bool, id: String, me: UIImage? = nil, missed: @escaping () -> Void = {}) {
        let end = UIApplication.shared.brief(), p = Pair()
        let go = { guard let ok = p.neat, p.shot else { return }; if ok, let i = p.image { save(i, side: side, dark: dark, id: id, me: me, done: end) } else { missed(); end() } }
        w.evaluateJavaScript(neat) { r, _ in p.neat = r as? Bool == true; go() }
        w.takeSnapshot(with: c) { i, _ in p.image = i; p.shot = true; go() }
    }
    private final class Pair { var neat: Bool?, shot = false, image: UIImage? }
    /// ページへの聞き方。黄色い帯・ぼかし・まだ読んでいない絵・まだ調べていない投稿が、1つでも見えていれば false(写しの中の帯は、押しても何も起きない)
    static let neat = #"(()=>![...document.querySelectorAll('.nf-banner,.nf-blurred,.nf-hidden,.nf-ocr-wait,[data-nf-state="pending"]')].some(e=>{const r=e.getBoundingClientRect();return r.width>1&&r.height>1&&r.bottom>0&&r.top<innerHeight}))()"#
    /// done は、書き終わってから呼ぶ(アプリを離れるとき、書き終わるまで止められないように)
    @MainActor private static func save(_ i: UIImage, side: String, dark: Bool, id: String, me: UIImage?, done: @escaping () -> Void) {
        let u = file(side, dark, id), d = u.deletingLastPathComponent(), f = face(id), n = era
        Task.detached(priority: .utility) {
            let j = i.jpegData(compressionQuality: 0.8), now = await era
            if let j, n == now {   // 絵を作っているあいだに捨てることになったら、書かない
                try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try? j.write(to: u, options: [.atomic, .completeFileProtection])
                if let p = me?.pngData() { try? p.write(to: f, options: [.atomic, .completeFileProtection]) }
            }
            await MainActor.run { done() }
        }
    }
    // ---- 写しを捨てるとき
    @MainActor private static var era = 0   // 何回捨てたか
    /// 起動して、最初の写しを開く前に1回呼ぶ。フィルターの中身(辞書や、絵の文字の読み方)が前と違えば、前の写しを捨てる。中身の印は tools/build_ext.py が stamp.txt に書く
    @MainActor static func begin() {
        guard let u = Bundle.main.url(forResource: "ext", withExtension: nil)?.appending(path: "stamp.txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return }; rule(s, "shotMade")
    }
    /// 写しを撮ったときの決まり。前と違えば、前の写しを全部捨てて true を返す(残しておくと、今なら消える投稿が、開いた直後だけ見える)
    @MainActor @discardableResult static func rule(_ s: String, _ key: String) -> Bool {
        guard UserDefaults.standard.string(forKey: key) != s else { return false }; UserDefaults.standard.set(s, forKey: key); era += 1; sides = [:]
        let c = URL.cachesDirectory, m = FileManager.default
        for d in (try? m.contentsOfDirectory(atPath: c.path)) ?? [] where d.hasPrefix("last2") { let p = c.appending(path: d); for f in (try? m.contentsOfDirectory(atPath: p.path)) ?? [] where f.hasSuffix(".jpg") { try? m.removeItem(at: p.appending(path: f)) } }   // 自分の絵(me.png)は残す
        return true
    }
    /// 今の画面の幅に合う写しか(iPadは、向きや窓の大きさで幅が変わる。合わない写しは出さない)
    @MainActor static func fits(_ i: UIImage, _ wide: CGFloat) -> Bool { !Pad.on || abs(i.size.width - wide) < 2 }
    // ---- インスタ: 起動してすぐ、その場で開く
    static func load(dark: Bool, scale: CGFloat) -> UIImage? { (try? Data(contentsOf: file("ig", dark))).flatMap { UIImage(data: $0, scale: scale) } }
    static func me(scale: CGFloat) -> UIImage? { (try? Data(contentsOf: face())).flatMap { UIImage(data: $0, scale: scale)?.withRenderingMode(.alwaysOriginal) } }
    // ---- YouTube("yt")と X("x"): 起動したときに、裏で開いておく(切り替えの動きの途中で絵を開くと、引っかかるため)
    @MainActor static var sides: [String: UIImage] = [:]
    @MainActor static func warm(dark: Bool, scale: CGFloat) async {
        for n in ["x", "yt"] { let u = file(n, dark); sides[n] = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: u)).flatMap { UIImage(data: $0, scale: scale) }?.preparingForDisplay() }.value }
    }
    #if DEBUG
    /// 残してある写しの一覧(試験で見る)
    @MainActor static var debugList: String {
        let c = URL.cachesDirectory, m = FileManager.default; var out: [String] = []
        for d in (try? m.contentsOfDirectory(atPath: c.path)) ?? [] where d.hasPrefix("last2") { let f = (try? m.contentsOfDirectory(atPath: c.appending(path: d).path)) ?? []; out.append("\(d.prefix(10)):\(f.sorted().joined(separator: ","))") }
        return "\(out.joined(separator: " / ")) 開いてある:\(sides.keys.sorted().joined(separator: ","))"
    }
    /// 写しを書いた時刻(なければ nil)
    static func debugDate(_ side: String, dark: Bool) -> Date? { (try? FileManager.default.attributesOfItem(atPath: file(side, dark).path))?[.modificationDate] as? Date }
    #endif
    @MainActor static func clear(side: String, id: String? = nil) {
        if id == nil || id == Accounts.now(side) { sides[side] = nil }
        for u in [file(side, true, id), file(side, false, id)] + (side == "ig" ? [face(id)] : []) { try? FileManager.default.removeItem(at: u) }
    }
}
