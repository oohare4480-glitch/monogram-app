import MetricKit
import UIKit
import os

/// アプリが途中で落ちたとき、原因を調べるための記録。「画面を替えた」「メモリが足りない」のような出来事と時刻だけを、このiPhoneの中に残す。
/// 見ていた投稿・住所(URL)・アカウントは書かない。自動ではどこへも送らない。落ちた次に開いたとき、本人が「共有」を押したときだけ渡す
@MainActor final class Trail: NSObject, MXMetricManagerSubscriber {
    static let shared = Trail()
    private nonisolated static let file = URL.documentsDirectory.appending(path: "trail.txt"), before = URL.documentsDirectory.appending(path: "trail-before.txt"), crash = URL.documentsDirectory.appending(path: "crash.json")
    private nonisolated static let hangs = URL.documentsDirectory.appending(path: "hangs.json")   // 画面が止まったとき、何をしていたか(iPhoneが取った足あと)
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
        pulse(); watch(); for (n, t) in [(UIApplication.didEnterBackgroundNotification, "裏へ"), (UIApplication.willEnterForegroundNotification, "表へ"), (UIApplication.willTerminateNotification, "裏へ"), (UIApplication.didReceiveMemoryWarningNotification, "メモリが足りないと言われた")] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note(n == UIApplication.didReceiveMemoryWarningNotification ? t + " 空き\(Room.free)MB ページ\(Trail.shared.pages?() ?? "-")" : t); if n == UIApplication.willTerminateNotification { Trail.desk.sync {} } else if t == "裏へ" { Trail.hold() } } }
        }
    }
    /// 開いているページの数
    var pages: (() -> String)?
    #if DEBUG
    var debugTold: Int { told }
    /// 裏で開いたページが、いちばん多いときに何枚重なっていたか(試験で見る)
    var debugMost: Int { var on = 0, most = 0; for l in lines { if l.contains("を開き始めた") { on += 1; most = max(most, on) } else if l.contains("が出るまで"), !l.contains("インスタが出るまで") { on = max(0, on - 1) } }; return most }
    #endif
    /// 今見ているSNSの名前(一覧のなめらかさを、SNSごとに分けて残すため)
    var site: (() -> String)?
    /// iPhone全体の様子を、はじめの2分は15秒ごと、そのあとは2分ごとに残す(重さの原因を、推測ではなく数字で見るため)
    private func pulse() {
        _ = Room.busy(); _ = Room.own(); Task { for k in 0..<60 { try? await Task.sleep(for: .seconds(k < 8 ? 15 : 120)); let b = Room.busy(), me = Room.own(); if UIApplication.shared.applicationState == .active { let read = TextReader.tally(); note("様子 忙しさ\(b)%(アプリ\(me)%) 発熱\(ProcessInfo.processInfo.thermalState.rawValue) 空き\(Room.free)MB\(stops.n > 0 ? String(format: " 止まり%d回%.1f秒", stops.n, stops.all) : "")\(Flow.shared.tell())\(read) ページ\(pages?() ?? "-")"); stops = (0, 0) } } }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note("発熱\(ProcessInfo.processInfo.thermalState.rawValue)に変わった") } }
    }
    /// 書き込みは別の係がする。前は画面を描く係が、ディスクに書き終わるまで待っていて、SNSを切り替えた瞬間や読み直しが済んだ瞬間に、毎回少し止まっていた(試験 #171 で最大0.37秒)
    private nonisolated static let desk = DispatchQueue(label: "trail", qos: .userInitiated)
    /// アプリを離れるとき、「裏へ」を書き終わるまでは止められないようにする(書けていないと、次に開いたとき「途中で落ちた」とまちがえる)
    private static func hold() { let end = UIApplication.shared.brief(3); desk.async { Task { @MainActor in end() } } }
    func note(_ s: String) {
        lines.append(Date().formatted(.dateTime.hour().minute().second()) + " 残り\(os_proc_available_memory() / 1_048_576)MB " + s); if lines.count > 160 { if lines[50] != "…" { lines[50] = "…" }; lines.remove(at: 51) }   // 起動した直後の50行は残し、そのあとを古い順に消す(いちばん知りたいのは、起動してすぐの様子)
        let all = lines; Self.desk.async { try? all.joined(separator: "\n").write(to: Self.file, atomically: true, encoding: .utf8) }
    }
    /// 画面が出るまでの内訳。どれも、開き始めてからの秒数(ページから届いた時刻を、アプリの時計に合わせる。App/sites.js と tools/prefilter.js の laps)
    static func laps(_ l: [Double], since t: Double) -> String {
        guard l.count == 11, l[0] > 0 else { return "" }; let a = l[0] / 1000 - (Date().timeIntervalSince1970 - (CACurrentMediaTime() - t))
        return " (" + zip(["読み始め", "返事", "組み立て", "部品が届く", "一覧を頼む", "一覧が届く", "投稿が並ぶ", "上の段", "見せる"], l.enumerated()).compactMap { n, e in e.offset == 0 ? String(format: "%@%.1f", n, a) : e.element > 0 ? String(format: "%@%.1f", n, a + e.element / 1000) : nil }.joined(separator: " ") + " 計算\(Int(l[9]))ms\(l[10] > 0 ? " 新しい作り" : ""))"
    }
    /// 画面を描く係が、続けてどれだけ止まったか。仕事の始めと終わりの時刻だけで測る(動きには響かない)。0.1秒を超えたら数えて「様子」の行に出し、0.25秒を超えたら1つずつ書く。
    /// 模擬機で見つかる止まりは、混んだMacのせいのものが多い。本物のiPhoneで、いつ止まったかを知るため
    private var stops = (n: 0, all: 0.0), told = 0
    private func watch() {
        var from = 0.0; let when: [(CFRunLoopActivity, CFIndex)] = [(.afterWaiting, CFIndex.min), (.beforeTimers, CFIndex.min), (.beforeWaiting, CFIndex.max)]
        for (a, k) in when {
            let o = CFRunLoopObserverCreateWithHandler(nil, a.rawValue, true, k) { _, _ in
                let now = CACurrentMediaTime(), d = from > 0 ? now - from : 0; from = a == .beforeWaiting ? 0 : now
                if d > 0.1 { MainActor.assumeIsolated { Trail.shared.stopped(d) } }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        }
    }
    private func stopped(_ d: Double) {
        guard UIApplication.shared.applicationState == .active else { return }; stops.n += 1; stops.all += d
        if d > 0.25, told < 40 { told += 1; note(String(format: "画面が%.1f秒止まった%@", d, Room.finger ? " 指で触っていた" : Room.still() ? "" : " 動いていた")) }
    }
    /// 前回落ちていたら、記録を共有するか聞く。断ったら、その記録は消す
    func ask(on v: UIViewController) {
        let hit = fell, slow = pace; fell = false; pace = false
        Task {
            try? await Task.sleep(for: .seconds(4)); let hurt = FileManager.default.fileExists(atPath: Self.crash.path); guard hit || hurt || slow, v.view.window != nil, v.presentedViewController == nil else { return }   // iPhoneからの「落ちた場所」の記録は、少し遅れて届く
            let a = UIAlertController(title: hit ? "前回、途中で落ちました" : hurt ? "落ちた記録が見つかりました" : "速さの記録がとれました", message: "原因を調べるための記録を共有できます。入っているのは、画面を切り替えた時刻、画面が出るまでの秒数、\(UIDevice.current.model)の忙しさ・熱さ・メモリの残り、落ちた場所と止まった場所だけです。", preferredStyle: .alert)
            func done() { UserDefaults.standard.set(Date(), forKey: "crashSeen"); for f in [Self.before, Self.crash, Self.hangs, Self.exits] { try? FileManager.default.removeItem(at: f) } }
            a.addAction(UIAlertAction(title: "共有する", style: .default) { _ in
                let s = UIActivityViewController(activityItems: [Self.before, Self.crash, Self.hangs, Self.exits].filter { FileManager.default.fileExists(atPath: $0.path) }, applicationActivities: nil); s.completionWithItemsHandler = { _, ok, _, _ in if ok { done() } }; Pad.center(s, on: v.view); v.present(s, animated: true)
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
        if let d = p.filter({ $0.hangDiagnostics?.isEmpty == false && $0.crashDiagnostics?.isEmpty != false && $0.timeStampEnd > seen }).max(by: { $0.timeStampEnd < $1.timeStampEnd }) { try? d.jsonRepresentation().write(to: hangs, options: .atomic) }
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

#if DEBUG
/// 画面を描く係(メインスレッド)が止まったとき、何をしていたかを stall.txt に残す(試験だけ)。見張りの係が4ミリ秒ごとに見て、30ミリ秒より長く続いている仕事があれば、
/// その間の足あと(呼び出しの列)を取っておき、80ミリ秒を超えたものを書く。Macの sample は、模擬機のアプリでは、動いているあいだもずっと「待ち」と出て、使えなかった(試験 #164)
final class Stall: @unchecked Sendable {
    static let shared = Stall()   // 画面を描く係から、はじめて呼ぶこと
    var touched = 0.0   // 指が触れた時刻。そのあと3秒は、短い止まり(34ミリ秒から)も残す
    private let main = mach_thread_self(), deep = 90, most = 500, low: UInt, high: UInt, book: UnsafeMutablePointer<UInt>, since: UnsafeMutablePointer<Double>
    private var names: [UInt: String] = [:]
    private init() {
        let t = pthread_self(); high = UInt(bitPattern: pthread_get_stackaddr_np(t)); low = high - UInt(pthread_get_stacksize_np(t))
        book = UnsafeMutablePointer<UInt>.allocate(capacity: 90 * 500); since = UnsafeMutablePointer<Double>.allocate(capacity: 1); since.initialize(to: 0)
    }
    func start() {
        let when: [(CFRunLoopActivity, CFIndex)] = [(.afterWaiting, CFIndex.min), (.beforeTimers, CFIndex.min), (.beforeWaiting, CFIndex.max)], since = self.since
        for (a, k) in when {
            let o = CFRunLoopObserverCreateWithHandler(nil, a.rawValue, true, k) { _, _ in since.pointee = a == .beforeWaiting ? 0 : CACurrentMediaTime() }
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        }
        let t = Thread { [self] in watch() }; t.qualityOfService = .userInteractive; t.name = "stall"; t.start()
    }
    private func watch() {
        var n = 0, from = 0.0, out = "", told = 0; let file = URL.documentsDirectory.appending(path: "stall.txt"); _ = snap(0)
        while true {
            usleep(4000); let s = since.pointee, now = CACurrentMediaTime()
            if n > 0, s != from { if now - from > (now - touched < 3 ? 0.034 : 0.08), told < 120 { told += 1; out += tell(n, now - from); try? out.write(to: file, atomically: true, encoding: .utf8) }; n = 0 }
            if s > 0, now - s > 0.03, n < most { from = s; if snap(n) { n += 1 } }
        }
    }
    /// 今この瞬間の足あとを、k番目の場所に書く。相手を止めているあいだは、メモリを新しく使わない(相手が持ったままの鍵を待って、両方止まってしまうため)
    private func snap(_ k: Int) -> Bool {
        let p = book + k * deep, lo = low, hi = high, d = deep, m = main, mask: UInt = 0x7FFF_FFFF_FFFF; p.initialize(repeating: 0, count: d)
        #if arch(arm64)
        var s = arm_thread_state64_t(), c = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / 4); let kind = ARM_THREAD_STATE64
        #else
        var s = x86_thread_state64_t(), c = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / 4); let kind = x86_THREAD_STATE64
        #endif
        let room = Int(c); guard thread_suspend(m) == KERN_SUCCESS else { return false }
        let ok = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: natural_t.self, capacity: room) { thread_get_state(m, kind, $0, &c) } } == KERN_SUCCESS
        if ok {
            #if arch(arm64)
            p[0] = UInt(s.__pc) & mask; var f = UInt(s.__fp) & mask
            #else
            p[0] = UInt(s.__rip) & mask; var f = UInt(s.__rbp) & mask
            #endif
            var i = 1
            while i < d, f >= lo, f + 16 <= hi, f & 7 == 0, let q = UnsafePointer<UInt>(bitPattern: f) { p[i] = q[1] & mask; i += 1; let n = q[0] & mask; if n <= f { break }; f = n }
        }
        thread_resume(m); return ok
    }
    private func name(_ a: UInt) -> String {
        if let s = names[a] { return s }; var i = Dl_info(), s = "?"
        if dladdr(UnsafeRawPointer(bitPattern: a), &i) != 0 { s = (i.dli_fname == nil ? "" : (String(cString: i.dli_fname) as NSString).lastPathComponent) + " " + (i.dli_sname == nil ? "-" : String(String(cString: i.dli_sname).prefix(120))) }
        names[a] = s; return s
    }
    private final class Node { var n = 0, kids: [String: Node] = [:], order: [String] = [] }
    /// 同じ道をまとめて、外側から順に書く。1割より少ない枝は省く。枝分かれしたところだけ字下げする
    private func tell(_ n: Int, _ long: Double) -> String {
        let root = Node()
        for k in 0..<n {
            var path: [String] = []; for i in 0..<deep { let a = book[k * deep + i]; if a == 0 { break }; path.append(name(a)) }
            if let i = path.firstIndex(where: { $0.contains("CFRunLoopRun") }) { path.removeSubrange(i...) }
            var at = root; for s in path.reversed() { let next: Node; if let v = at.kids[s] { next = v } else { next = Node(); at.kids[s] = next; at.order.append(s) }; next.n += 1; at = next }
        }
        var out = "\n" + String(format: "%.2f", Date().timeIntervalSince1970 - long) + " \(Int(long * 1000))ミリ秒止まった(見た回数\(n))\n"
        func walk(_ v: Node, _ d: Int) { for s in v.order { guard let k = v.kids[s], k.n * 10 >= n else { continue }; out += String(repeating: " ", count: min(d, 40)) + "\(k.n) \(s)\n"; walk(k, v.order.count > 1 ? d + 1 : d) } }
        walk(root, 0); return out
    }
}
#endif

/// 一覧を送っているあいだの、なめらかさ。1コマごとの間隔を測り、1コマ半より空いたら「抜けた」と数える。送っているあいだだけ動き、結果は「様子」の行に、SNSごとに出る(「カクカクする」と言われたとき、どのSNSで、どのくらい抜けているかを見るため)
@MainActor final class Flow: NSObject {
    static let shared = Flow()
    private struct Sum { var all = 0.0, lost = 0.0, worst = 0.0 }
    private var link: CADisplayLink?, last = 0.0, seen = 0.0, side = "", sums: [String: Sum] = [:]
    func stir() {
        seen = CACurrentMediaTime(); guard link == nil else { return }; last = 0; side = Trail.shared.site?() ?? ""
        let l = CADisplayLink(target: self, selector: #selector(beat)); l.add(to: .main, forMode: .common); link = l
    }
    @objc private func beat(_ l: CADisplayLink) {
        if CACurrentMediaTime() - seen > 0.12 { l.invalidate(); link = nil; return }
        if last > 0 {
            let d: Double = l.timestamp - last, one: Double = max(l.duration, 0.004), late: Double = one * 1.5; var s = sums[side] ?? Sum(); s.all += d
            if d > late { s.lost += d - one; s.worst = max(s.worst, d) }; sums[side] = s
        }
        last = l.timestamp
    }
    /// 前に出してからの分。2秒より短い分は、次に回す
    func tell() -> String {
        var o = ""; for k in sums.keys.sorted() { guard let s = sums[k], s.all > 2 else { continue }; let part: Double = s.lost / s.all * 100, most: Double = s.worst * 1000; o += String(format: " %@を送った%.0f秒 抜け%.1f%% 最長%.0fミリ秒", k, s.all, part, most); sums[k] = nil }; return o
    }
}
