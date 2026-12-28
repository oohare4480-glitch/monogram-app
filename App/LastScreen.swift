import UIKit

/// 最後に見ていた一番上の画面を1枚だけ取っておき、次に開いたとき、読み込みを待つあいだ出す。
/// このiPhoneの中の消えてもよい場所に、アカウントごとに分けて置く。ロック中は読めず、バックアップにも入らない。ログアウトしたら消す
enum LastScreen {
    /// 最初からあるアカウントは last2、足したアカウントは last2-番号(ロゴは写しに含めない)
    private static func dir(_ side: String, _ id: String?) -> URL { let n = id ?? Accounts.now(side); return URL.cachesDirectory.appending(path: n.isEmpty ? "last2" : "last2-" + n) }
    private static func file(_ side: String, _ dark: Bool, _ id: String? = nil) -> URL { dir(side, id).appending(path: (side == "ig" ? "home" : side) + (dark ? "-dark.jpg" : "-light.jpg")) }
    private static func face(_ id: String? = nil) -> URL { dir("ig", id).appending(path: "me.png") }
    /// id は、写しを取り始めたときのアカウント。途中で切り替わっても、ほかのアカウントの写しにしない
    static func save(_ i: UIImage, side: String, dark: Bool, id: String, me: UIImage? = nil) {
        let u = file(side, dark, id), d = u.deletingLastPathComponent(), f = face(id)
        Task.detached(priority: .utility) {
            guard let j = i.jpegData(compressionQuality: 0.8) else { return }
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try? j.write(to: u, options: [.atomic, .completeFileProtection])
            if let p = me?.pngData() { try? p.write(to: f, options: [.atomic, .completeFileProtection]) }
        }
    }
    /// 今の画面の幅に合う写しか(iPadは、向きや窓の大きさで幅が変わる。合わない写しは出さない)
    static func fits(_ i: UIImage, _ wide: CGFloat) -> Bool { abs(i.size.width - wide) < 2 || UIDevice.current.userInterfaceIdiom != .pad }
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
    #endif
    @MainActor static func clear(side: String, id: String? = nil) {
        if id == nil || id == Accounts.now(side) { sides[side] = nil }
        for u in [file(side, true, id), file(side, false, id)] + (side == "ig" ? [face(id)] : []) { try? FileManager.default.removeItem(at: u) }
    }
}
