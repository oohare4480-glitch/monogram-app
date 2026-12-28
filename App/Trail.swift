import MetricKit
import UIKit
import os

/// アプリが途中で落ちたとき、原因を調べるための記録。「画面を替えた」「メモリが足りない」のような出来事と時刻だけを、このiPhoneの中に残す。
/// 見ていた投稿・住所(URL)・アカウントは書かない。自動ではどこへも送らない。落ちた次に開いたとき、本人が「共有」を押したときだけ渡す
@MainActor final class Trail: NSObject, MXMetricManagerSubscriber {
    static let shared = Trail()
    private nonisolated static let file = URL.documentsDirectory.appending(path: "trail.txt"), before = URL.documentsDirectory.appending(path: "trail-before.txt"), crash = URL.documentsDirectory.appending(path: "crash.json")
    private nonisolated static let exits = URL.documentsDirectory.appending(path: "exits.json")   // iPhoneが数えた「アプリの終わり方」の回数
    private var lines: [String] = [], fell = false, pace = false
    nonisolated static let start = CACurrentMediaTime()
    /// 起動したときに1回だけ呼ぶ。前回、画面に出たまま終わっていたら「落ちた」とみなす
    func begin() {
        let old = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? ""
        // 裏へ回ったあとに、遅れて届いた記録が続くことがある。最後の行ではなく、最後に表と裏のどちらにいたかで決める
        fell = old.split(separator: "\n").last { $0.hasSuffix("裏へ") || $0.hasSuffix("表へ") || $0.contains("始まり ビルド") }.map { !$0.hasSuffix("裏へ") } ?? false
        _ = Self.start; let u = UserDefaults.standard, k = "runs-\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "")", n = u.integer(forKey: k) + 1; u.set(n, forKey: k); pace = !fell && n == 3 && !old.isEmpty   // 新しい版の3回目の起動で1度だけ、速さの記録も渡せるようにする
        if fell || pace { try? old.write(to: Self.before, atomically: true, encoding: .utf8) }
        MXMetricManager.shared.add(self); Self.pick(MXMetricManager.shared.pastDiagnosticPayloads); Self.count(MXMetricManager.shared.pastPayloads); let d = UIDevice.current, i = Bundle.main.infoDictionary
        note("始まり ビルド\(i?["CFBundleVersion"] ?? "?") iOS\(d.systemVersion) 発熱\(ProcessInfo.processInfo.thermalState.rawValue) 省電力\(ProcessInfo.processInfo.isLowPowerModeEnabled)")
        pulse(); for (n, t) in [(UIApplication.didEnterBackgroundNotification, "裏へ"), (UIApplication.willEnterForegroundNotification, "表へ"), (UIApplication.willTerminateNotification, "裏へ"), (UIApplication.didReceiveMemoryWarningNotification, "メモリが足りないと言われた")] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note(t) } }
        }
    }
    /// 開いているページの数
    var pages: (() -> String)?
    /// iPhone全体の様子を、はじめの2分は15秒ごと、そのあとは2分ごとに残す(重さの原因を、推測ではなく数字で見るため)
    private func pulse() {
        _ = Room.busy(); Task { for k in 0..<60 { try? await Task.sleep(for: .seconds(k < 8 ? 15 : 120)); let b = Room.busy(); if UIApplication.shared.applicationState == .active { note("様子 忙しさ\(b)% 発熱\(ProcessInfo.processInfo.thermalState.rawValue) 空き\(Room.free)MB ページ\(pages?() ?? "-")") } } }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note("発熱\(ProcessInfo.processInfo.thermalState.rawValue)に変わった") } }
    }
    func note(_ s: String) {
        lines.append(Date().formatted(.dateTime.hour().minute().second()) + " 残り\(os_proc_available_memory() / 1_048_576)MB " + s); if lines.count > 80 { lines.removeFirst() }
        try? lines.joined(separator: "\n").write(to: Self.file, atomically: true, encoding: .utf8)
    }
    /// 前回落ちていたら、記録を共有するか聞く。断ったら、その記録は消す
    func ask(on v: UIViewController) {
        let hit = fell, slow = pace; fell = false; pace = false
        Task {
            try? await Task.sleep(for: .seconds(4)); let hurt = FileManager.default.fileExists(atPath: Self.crash.path); guard hit || hurt || slow, v.view.window != nil, v.presentedViewController == nil else { return }   // iPhoneからの「落ちた場所」の記録は、少し遅れて届く
            let a = UIAlertController(title: hit ? "前回、途中で落ちました" : hurt ? "落ちた記録が見つかりました" : "速さの記録がとれました", message: "原因を調べるための記録を共有できます。入っているのは、画面を切り替えた時刻、画面が出るまでの秒数、iPhoneの忙しさ・熱さ・メモリの残り、落ちた場所だけです。", preferredStyle: .alert)
            func done() { UserDefaults.standard.set(Date(), forKey: "crashSeen"); for f in [Self.before, Self.crash, Self.exits] { try? FileManager.default.removeItem(at: f) } }
            a.addAction(UIAlertAction(title: "共有する", style: .default) { _ in
                let s = UIActivityViewController(activityItems: [Self.before, Self.crash, Self.exits].filter { FileManager.default.fileExists(atPath: $0.path) }, applicationActivities: nil); s.completionWithItemsHandler = { _, ok, _, _ in if ok { done() } }; s.popoverPresentationController?.sourceView = v.view; v.present(s, animated: true)
            })
            a.addAction(UIAlertAction(title: "しない", style: .cancel) { _ in done() }); v.present(a, animated: true)
        }
    }
    nonisolated func didReceive(_ p: [MXDiagnosticPayload]) { Self.pick(p) }
    nonisolated func didReceive(_ p: [MXMetricPayload]) { Self.count(p) }
    /// まだ渡していない、いちばん新しい「落ちた場所」を残す。ほかのアプリを使っているあいだに落ちたものも、ここに届く
    private nonisolated static func pick(_ p: [MXDiagnosticPayload]) {
        let seen = UserDefaults.standard.object(forKey: "crashSeen") as? Date ?? .distantPast
        if let d = p.filter({ $0.crashDiagnostics?.isEmpty == false && $0.timeStampEnd > seen }).max(by: { $0.timeStampEnd < $1.timeStampEnd }) { try? d.jsonRepresentation().write(to: crash, options: .atomic) }
    }
    /// iPhoneが1日ごとにまとめた数字のうち、終わり方・画面の引っかかり・計算の時間・メモリだけを残す
    private nonisolated static func count(_ p: [MXMetricPayload]) {
        guard let d = p.max(by: { $0.timeStampEnd < $1.timeStampEnd }), let all = try? JSONSerialization.jsonObject(with: d.jsonRepresentation()) as? [String: Any] else { return }
        let some = all.filter { ["applicationExitMetrics", "animationMetrics", "applicationResponsivenessMetrics", "cpuMetrics", "memoryMetrics", "timeStampBegin", "timeStampEnd"].contains($0.key) }
        if let j = try? JSONSerialization.data(withJSONObject: some) { try? j.write(to: exits, options: .atomic) }
    }
}

extension UIApplication {
    /// アプリを離れたあとも少しだけ続ける仕事。返ってきたものを呼ぶと終わる。
    /// 呼ばれなくても most 秒で必ず終える。終わりを告げ忘れると、iPhoneが約30秒後にアプリごと終わらせる(ほかのアプリを使っているあいだに落ちて見える)
    func brief(_ most: Double = 5) -> () -> Void {
        var id = UIBackgroundTaskIdentifier.invalid; let end = { if id != .invalid { self.endBackgroundTask(id); id = .invalid } }
        id = beginBackgroundTask(expirationHandler: end); Task { try? await Task.sleep(for: .seconds(most)); end() }; return end
    }
}
