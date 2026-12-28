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
    /// 使った日を覚えておき、この3日に使ったものだけを先に用意する
    static func use(_ k: String) { var u = UserDefaults.standard.dictionary(forKey: "used") as? [String: Double] ?? [:]; u[k] = Date().timeIntervalSince1970; UserDefaults.standard.set(u, forKey: "used") }
    static func lately(_ k: String) -> Bool { Date().timeIntervalSince1970 - when(k) < 3 * 86400 }
    static func when(_ k: String) -> Double { (UserDefaults.standard.dictionary(forKey: "used") as? [String: Double])?[k] ?? 0 }

    // MARK: 速さの記録に残す数字(iPhone全体の様子。何を見ていたかは入らない)
    /// すぐ使えるメモリ(MB)
    static var free: Int {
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
}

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
