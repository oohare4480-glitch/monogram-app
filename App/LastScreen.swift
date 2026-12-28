import UIKit

/// 最後に見ていたホームの画面を1枚だけ取っておき、次の起動で読み込みを待つあいだ出す。
/// このiPhoneの中の消えてもよい場所に置き、ロック中は読めず、バックアップにも入らない。ログアウトしたら消す
enum LastScreen {
    private static let dir = URL.cachesDirectory.appending(path: "last2")   // ロゴは写しに含めない(前の版の "last" は使わない)
    private static func file(_ dark: Bool) -> URL { dir.appending(path: dark ? "home-dark.jpg" : "home-light.jpg") }
    private static let face = dir.appending(path: "me.png")
    static func save(_ i: UIImage, dark: Bool, me: UIImage?) {
        guard let d = i.jpegData(compressionQuality: 0.8) else { return }; try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "last"))
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? d.write(to: file(dark), options: [.atomic, .completeFileProtection])
        if let p = me?.pngData() { try? p.write(to: face, options: [.atomic, .completeFileProtection]) }
    }
    static func load(dark: Bool, scale: CGFloat) -> UIImage? { (try? Data(contentsOf: file(dark))).flatMap { UIImage(data: $0, scale: scale) } }
    static func me(scale: CGFloat) -> UIImage? { (try? Data(contentsOf: face)).flatMap { UIImage(data: $0, scale: scale)?.withRenderingMode(.alwaysOriginal) } }
    // ---- YouTube("yt")と X("x"): 前回の一番上の画面。用意ができるまで出しておく。ログインし直すときに消す
    private static func file(_ side: String, _ dark: Bool) -> URL { dir.appending(path: side + (dark ? "-dark.jpg" : "-light.jpg")) }
    /// 起動したときに裏で開いておいた絵(切り替えの動きの途中で絵を開くと、引っかかるため)
    @MainActor static var sides: [String: UIImage] = [:]
    @MainActor static func warm(dark: Bool, scale: CGFloat) async {
        for n in ["x", "yt"] { let u = file(n, dark); sides[n] = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: u)).flatMap { UIImage(data: $0, scale: scale) }?.preparingForDisplay() }.value }
    }
    static func save(_ i: UIImage, side: String, dark: Bool) {
        Task.detached(priority: .utility) {
            guard let d = i.jpegData(compressionQuality: 0.8) else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? d.write(to: file(side, dark), options: [.atomic, .completeFileProtection])
        }
    }
    @MainActor static func clear(side: String) { sides[side] = nil; for d in [true, false] { try? FileManager.default.removeItem(at: file(side, d)) } }
    static func clear() { try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "last")); try? FileManager.default.removeItem(at: dir) }
}
