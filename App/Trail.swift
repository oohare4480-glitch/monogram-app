import MetricKit
import UIKit
import os

/// アプリが途中で落ちたとき、原因を調べるための記録。「画面を替えた」「メモリが足りない」のような出来事と時刻だけを、このiPhoneの中に残す。
/// 見ていた投稿・住所(URL)・アカウントは書かない。自動ではどこへも送らない。落ちた次に開いたとき、本人が「共有」を押したときだけ渡す
@MainActor final class Trail: NSObject, MXMetricManagerSubscriber {
    static let shared = Trail()
    private nonisolated static let file = URL.documentsDirectory.appending(path: "trail.txt"), before = URL.documentsDirectory.appending(path: "trail-before.txt"), crash = URL.documentsDirectory.appending(path: "crash.json")
    private var lines: [String] = [], fell = false
    /// 起動したときに1回だけ呼ぶ。前回、画面に出たまま終わっていたら「落ちた」とみなす
    func begin() {
        let old = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? ""; fell = !old.isEmpty && !old.hasSuffix("裏へ")
        if fell { try? old.write(to: Self.before, atomically: true, encoding: .utf8) }
        MXMetricManager.shared.add(self); let d = UIDevice.current, i = Bundle.main.infoDictionary
        note("始まり ビルド\(i?["CFBundleVersion"] ?? "?") iOS\(d.systemVersion)")
        for (n, t) in [(UIApplication.didEnterBackgroundNotification, "裏へ"), (UIApplication.willEnterForegroundNotification, "表へ"), (UIApplication.willTerminateNotification, "裏へ"), (UIApplication.didReceiveMemoryWarningNotification, "メモリが足りないと言われた")] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note(t) } }
        }
    }
    func note(_ s: String) {
        lines.append(Date().formatted(.dateTime.hour().minute().second()) + " 残り\(os_proc_available_memory() / 1_048_576)MB " + s); if lines.count > 80 { lines.removeFirst() }
        try? lines.joined(separator: "\n").write(to: Self.file, atomically: true, encoding: .utf8)
    }
    /// 前回落ちていたら、記録を共有するか聞く。断ったら、その記録は消す
    func ask(on v: UIViewController) {
        guard fell else { return }; fell = false
        Task {
            try? await Task.sleep(for: .seconds(4)); guard v.view.window != nil, v.presentedViewController == nil else { return }   // iPhoneからの「落ちた場所」の記録は、少し遅れて届く
            let a = UIAlertController(title: "前回、途中で落ちました", message: "原因を調べるための記録を共有できます。入っているのは、画面を切り替えた時刻、メモリの残り、落ちた場所だけです。", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "共有する", style: .default) { _ in
                let s = UIActivityViewController(activityItems: [Self.before, Self.crash].filter { FileManager.default.fileExists(atPath: $0.path) }, applicationActivities: nil); s.popoverPresentationController?.sourceView = v.view; v.present(s, animated: true)
            })
            a.addAction(UIAlertAction(title: "しない", style: .cancel) { _ in for f in [Self.before, Self.crash] { try? FileManager.default.removeItem(at: f) } }); v.present(a, animated: true)
        }
    }
    nonisolated func didReceive(_ p: [MXDiagnosticPayload]) { if let d = p.last(where: { $0.crashDiagnostics?.isEmpty == false }) { try? d.jsonRepresentation().write(to: Self.crash, options: .atomic) } }
}
