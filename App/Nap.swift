import UIKit
import WebKit

/// iPhoneの余裕。ページを先に開いておくか、休ませるかを、ここで決める。
/// 2026-12-28に届いた記録(ビルド150・iPhone 13)では、ページを10枚近く開いたままにしていたため、iPhone全体のメモリが足りなくなって本体が熱くなり、
/// ほかのアプリへ移るところで画面側の処理が10秒進まず、iPhoneに終わらされていた(0x8BADF00D)。その10秒でアプリが使えた計算の時間は0.6秒だけだった
@MainActor enum Room {
    /// メモリが4GBのiPhone。先に開いておくページを、最近使ったものだけにする
    static let small: Bool = {
        #if DEBUG
        if !ProcessInfo.processInfo.arguments.contains("-big") { return true }   // 試験は、余裕のないiPhoneと同じ動きで行う
        #endif
        return ProcessInfo.processInfo.physicalMemory < 5_000_000_000
    }()
    /// 本体が熱いとき・省電力のとき。頼まれていないページは開かない
    static var tired: Bool { ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue || ProcessInfo.processInfo.isLowPowerModeEnabled }
    /// 今、画面で何も動いていないか(指・一覧・切り替え・読み直し)。答えは Deck が入れる
    static var still: () -> Bool = { true }
    static var finger = false   // 指が画面に触れているか(下の Feel が入れる)
    /// 画面が0.6秒続けて止まるまで待つ。写しを撮る・画面を作る・閉じるといった、画面を描く係を止める仕事は、これを待ってから始める(動いている最中に始めると、そこで引っかかる)。most 秒待っても止まらなければ false
    static func quiet(_ most: Double = 20) async -> Bool {
        let end = CACurrentMediaTime() + most; var n = 0; while n < 4 { if CACurrentMediaTime() > end { return false }; try? await Task.sleep(for: .milliseconds(150)); n = still() && !finger ? n + 1 : 0 }; return true
    }
    // MARK: 頼まれる前に開いておくページ
    /// 裏でページを開く順番の札。前の1枚ができあがって休むまで、次は始めない。
    /// 2026-12-29に届いた記録(ビルド315・iPhone 13)では、起動して15秒のあいだにインスタのホーム・X・インスタのショートを重ねて読み込み、空きが0.5GBになって「足りない」と言われ、30秒のところでページがまとめて落ちていた
    static func turn(_ f: @MainActor () async -> Void) async {
        if taken { await withCheckedContinuation { line.append($0) } } else { taken = true }
        await f(); if line.isEmpty { taken = false } else { line.removeFirst().resume() }
    }
    private static var taken = false, line: [CheckedContinuation<Void, Never>] = []
    /// 頼まれる前に、もう1枚開いてよいか。メモリの少ないiPhoneでは、空きが十分あって、しばらく「足りない」と言われていないときだけ。
    /// iPhoneは、空きが全体の15%(4GBなら0.6GB)を切ると「足りない」と言い、5%を切るとページを落とす。1枚読み込むあいだは0.3GBほど使うので、その分を足しておく。
    /// must は、最後に使ったSNS(次に行くことが、いちばん多い)。空きが少なめでも開く(ほかのアプリが残っているだけなら、iPhoneがそちらを片付ける)。more は、開いたあとに残しておきたい分
    static func spare(must: Bool = false, more: Int = 300) -> Bool {
        let t = CACurrentMediaTime()
        // must の1枚だけは、「足りない」と言われたのが1回目なら、25秒たって空きが戻っていれば、早めに開く。2026-12-29に届いた記録(ビルド369)では、起動の9秒後に「足りない」と言われ、その36秒後には空きが0.73GBに戻っていたのに、
        // 1分待つ決まりのため用意されず、YouTubeへ行ったとき、前回の画面が3秒見えていた。そこで開いたとき(空き0.70GB)も、また「足りない」とは言われなかった
        if t < rested { return must && shorts < 2 && t - shortAt > 25 && free >= 620 }
        return !small || free >= (must ? 350 : Int(ProcessInfo.processInfo.physicalMemory / 1_048_576) * 15 / 100 + more)
    }
    private static var rested = 0.0, shorts = 0, shortAt = -1000.0
    /// 足りないと言われた、またはページが落ちた。しばらく(1分・2分・4分・8分)は、頼まれていないページを開かない。続けて届いた分は、1回と数える。15分なにもなければ、数え直す
    static func short() { let t = CACurrentMediaTime(); if t - shortAt > 900 { shorts = 0 }; if t - shortAt > 20 { shorts += 1 }; shortAt = t; rested = max(rested, t + 60 * pow(2, Double(max(1, min(shorts, 4)) - 1))) }
    #if DEBUG
    static var fake: Int? = 4000   // 試験で使う、空きのうその値(MB)。模擬機では、Macの空きが見えてしまうため
    static func debugRest() { rested = 0; shorts = 0; shortAt = -1000 }
    static func debugPass(_ s: Double) { rested -= s; shortAt -= s }   // s 秒たったことにする
    #endif

    /// ページが落ちた。アプリを離れているあいだや、戻った直後に届いたものは、ほかのアプリのために片付けられただけなので、数えない
    static func fell() { if UIApplication.shared.applicationState == .active, CACurrentMediaTime() - came > 3 { short() } }
    static var came = 0.0   // アプリが表に出た時刻
    /// 最後に指が触れた時刻と、画面の上の端・下の端からの距離
    static var press = (at: -100.0, top: CGFloat.infinity, foot: CGFloat.infinity)
    /// 下の端から払って、アプリを閉じようとしているところか。画面を消すボタン、上から引き下ろす通知やコントロールセンター、電話などで離れるときと見分ける
    static var homing: Bool {
        #if DEBUG
        let most = 15.0   // 模擬機は遅く、払ってから閉じるまでに10秒かかることがある
        #else
        let most = 3.0
        #endif
        return press.foot < 44 && CACurrentMediaTime() - press.at < most
    }
    /// 画面が止まるまで、長くても3分待つ
    static func calm() async { var n = 0; while n < 9, !(await quiet()) { n += 1 } }

    /// 使った日を覚えておき、この3日に使ったものだけを先に用意する
    static func use(_ k: String) { var u = UserDefaults.standard.dictionary(forKey: "used") as? [String: Double] ?? [:]; u[k] = Date().timeIntervalSince1970; UserDefaults.standard.set(u, forKey: "used") }
    static func lately(_ k: String) -> Bool { Date().timeIntervalSince1970 - when(k) < 3 * 86400 }
    static func when(_ k: String) -> Double { (UserDefaults.standard.dictionary(forKey: "used") as? [String: Double])?[k] ?? 0 }

    // MARK: 速さの記録に残す数字(iPhone全体の様子。何を見ていたかは入らない)
    /// すぐ使えるメモリ(MB)
    static var free: Int {
        #if DEBUG
        if let fake { return fake }
        #endif
        var s = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }
        return r == KERN_SUCCESS ? Int((UInt64(s.free_count) + UInt64(s.external_page_count) + UInt64(s.purgeable_count)) * UInt64(getpagesize()) / 1_048_576) : -1
    }
    private static var last: (use: Double, all: Double) = (0, 0)
    /// 前に見てからの、iPhone全体の忙しさ(%)
    static func busy() -> Int {
        var s = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
        guard r == KERN_SUCCESS else { return -1 }; let t = s.cpu_ticks, idle = Double(t.2), all = Double(t.0) + Double(t.1) + Double(t.2) + Double(t.3), was = last; last = (all - idle, all)
        return all > was.all ? Int((all - idle - was.use) / (all - was.all) * 100) : 0
    }
    private static var mine: (use: Double, at: Double) = (0, 0)
    /// そのうち、このアプリ自身の分(%)。ページの中身は、iPhoneの別の係が動かすので入らない。忙しさのもとが、アプリなのかページなのかを分けるため(2026-12-30の「iPhoneがあり得ないほど重くて」)
    static func own() -> Int {
        var r = rusage(); getrusage(RUSAGE_SELF, &r); let user = Double(r.ru_utime.tv_sec) + Double(r.ru_utime.tv_usec) / 1_000_000, sys = Double(r.ru_stime.tv_sec) + Double(r.ru_stime.tv_usec) / 1_000_000
        let use = user + sys, now = CACurrentMediaTime(), was = mine; mine = (use, now)
        let span = (now - was.at) * Double(ProcessInfo.processInfo.activeProcessorCount); return span > 0 ? Int((use - was.use) / span * 100) : 0
    }
}

/// 指が画面に触れているかだけを見る係。自分からは何も始めず、ほかの動きのじゃまもしない
final class Feel: UIGestureRecognizer {
    init() { super.init(target: nil, action: nil); cancelsTouchesInView = false; delaysTouchesEnded = false }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent) {
        Room.finger = true; TextReader.stir(); guard let w = view?.window, let y = t.first?.location(in: w).y else { return }; Room.press = (CACurrentMediaTime(), y, w.bounds.height - y)
    }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent) { left(e) }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent) { left(e) }
    private func left(_ e: UIEvent) { if (e.touches(for: self) ?? []).allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) { state = .failed } }   // 最後の1本が離れたら、次に備える
    override func reset() { super.reset(); Room.finger = false }
    override func canPrevent(_ g: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by g: UIGestureRecognizer) -> Bool { false }
}
extension UIScrollView { var going: Bool { isTracking || isDragging || isDecelerating } }

extension WKWebView {
    private struct Near { weak var view: UIView? }
    /// 休む前にいた場所。above は、自分より手前に重なっていたもの(近い順)
    private final class Seat { weak var host: UIView?; var above: [Near] = [], lines: [NSLayoutConstraint] = [], back: () -> Void = {} }
    private static var seatKey: UInt8 = 0
    private var seat: Seat? { get { objc_getAssociatedObject(self, &Self.seatKey) as? Seat } set { objc_setAssociatedObject(self, &Self.seatKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) } }
    var napping: Bool { seat != nil }
    /// ページを窓から外して休ませる。隠すだけ(isHidden)では、ページは「見えている」と思っていて、絵を描くのも時計も止まらず、iPhoneもメモリを片付けられない。
    /// 大きさと、送った位置はそのまま残る
    func nap() {
        guard seat == nil, let p = superview, window != nil, let k = p.subviews.firstIndex(of: self) else { return }; let s = Seat(), rule = configuration.preferences, was = rule.inactiveSchedulingPolicy
        // 位置の決まりは、外すと消える。自分の側から結んだものだけを覚えておき、戻すときに結び直す
        s.host = p; s.above = p.subviews.dropFirst(k + 1).map { Near(view: $0) }; s.lines = p.constraints.filter { $0.firstItem === self }
        // 裏でも動かし続けるページ(動画とX)も、休ませているあいだは、iPhoneにまるごと止めてもらう(止まるとき、ページは要らないメモリを返す)
        rule.inactiveSchedulingPolicy = .suspend; s.back = { rule.inactiveSchedulingPolicy = was }; seat = s; removeFromSuperview()
    }
    /// 元の場所へ戻す。戻した直後に、iPhoneがページの返事を待って少し止まる(長くて0.25秒)ので、指で動かし始めるところでは呼ばない
    func wake() {
        guard let s = seat else { return }; seat = nil; s.back(); guard superview == nil, let p = s.host else { return }
        // すぐ手前にいたものも休んでいることがあるので、今もそこにあるものを探す(見つからないまま足すと、下のメニューの上にかぶさってしまう)
        if let o = s.above.compactMap(\.view).first(where: { $0.superview === p }) { p.insertSubview(self, belowSubview: o) } else { p.addSubview(self) }
        NSLayoutConstraint.activate(s.lines)
    }
}
