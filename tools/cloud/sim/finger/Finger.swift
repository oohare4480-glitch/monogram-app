import XCTest
import ObjectiveC
import UIKit

/// 模擬のiPhoneの画面を、本物の指と同じ触り方でさわる。アプリの中から位置を書き換える試験(-demo)では出ない、指を離した瞬間のはね返りや、指の速さの違いを見るため
final class Finger: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.yoshihama.checkerapp"), out = ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/finger.txt"
    private var w: CGFloat = 402, h: CGFloat = 874
    /// 回り続ける輪があると、試験の道具は「動きが止まるまで」長く待ってしまう。待たせない
    override class func setUp() { super.setUp(); hurry() }
    static func hurry() {
        guard let c = NSClassFromString("XCUIApplicationProcess") else { return }
        for n in ["waitForQuiescenceIncludingAnimationsIdle:", "waitForQuiescenceIncludingAnimationsIdle:isPreEvent:"] {
            if let m = class_getInstanceMethod(c, NSSelectorFromString(n)) { let b: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }; method_setImplementation(m, imp_implementationWithBlock(b)) }
        }
    }
    private func note(_ s: String) {
        let l = String(format: "%.3f ", Date().timeIntervalSince1970) + s + "\n"
        if let f = FileHandle(forWritingAtPath: out) { f.seekToEndOfFile(); f.write(l.data(using: .utf8)!); f.closeFile() } else { try? l.write(toFile: out, atomically: true, encoding: .utf8) }
    }
    private func nap(_ s: Double) { Thread.sleep(forTimeInterval: s) }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ v: CGFloat, hold: Double = 0) { at(a.0, a.1).press(forDuration: 0.02, thenDragTo: at(b.0, b.1), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: hold) }

    /// どのSNSでも同じことをする: ゆっくり引いて離す・勢いよく引いて離す・少しだけ引く・下まで送って、まだ滑っているうちにホームを押す(本物のアプリは、滑っている途中でも1回で効く)
    private func round(_ n: String, home: (CGFloat, CGFloat)) {
        note("\(n) ゆっくり引く"); drag((w / 2, 300), (w / 2, 520), 420, hold: 0.5); nap(4)
        note("\(n) 勢いよく引く"); drag((w / 2, 260), (w / 2, 600), 2600); nap(4)
        note("\(n) 少しだけ引く"); drag((w / 2, 300), (w / 2, 390), 500, hold: 0.2); nap(1.6)
        for _ in 0..<4 { drag((w / 2, 660), (w / 2, 220), 3200); nap(0.35) }
        note("\(n) ホームを押す"); at(home.0, home.1).tap(); nap(5)
    }
    func testAll() {
        continueAfterFailure = true; app.launchArguments = ["-finger"]
        // 3つのSNSが開いて落ち着くまで待つ(アプリが sync.txt を書く)。裏の読み込みと重なると、動きではなくMacの遅さを測ってしまう。
        // 動き始めたばかりのMacは混んでいて、1ページ目が開けないまま終わることがある(#92)。そのときは開き直す
        let ready = ProcessInfo.processInfo.environment["READY"] ?? "", ok = { FileManager.default.fileExists(atPath: ready) }
        for n in 0..<3 where !ok() { app.launch(); note(n == 0 ? "始まり" : "開き直し"); for _ in 0..<170 where !ok() { nap(0.5) } }; note(ok() ? "用意ができた" : "用意を待ちきれなかった"); nap(1)
        let f = app.frame; if f.width > 0 { w = f.width; h = f.height }; note("大きさ \(w)x\(h)"); let strip = CGFloat(84)
        round("ig", home: (52, h - 51))
        note("xへ払う"); drag((w - 70, strip), (60, strip), 1400); nap(5); round("x", home: (60, h - 40))
        // 短く、速く払っても、隣へ行く
        note("igへ払う"); drag((w / 2 - 50, strip), (w / 2 + 40, strip), 1400); nap(2); note("ytへ払う"); drag((60, strip), (w - 70, strip), 1400); nap(6); round("yt", home: (50, h - 58))
        note("END")
    }
}

/// iPadの画面を、縦と横で順に開いて写真に撮る(tools/cloud/sim/pad.sh)。前半はにせのサイト、後半は本物のYouTubeとX(ログインなし)の並びを見る
final class Pad: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.yoshihama.checkerapp"), env = ProcessInfo.processInfo.environment
    private var w: CGFloat = 820, h: CGFloat = 1180, way = "p", count = 0
    private let top: CGFloat = 46   // 上の段(ロゴ)の真ん中
    override class func setUp() { super.setUp(); Finger.hurry() }
    private func note(_ s: String) {
        let l = String(format: "%.1f ", Date().timeIntervalSince1970) + s + "\n", out = env["OUT"] ?? "/tmp/pad.txt"
        if let f = FileHandle(forWritingAtPath: out) { f.seekToEndOfFile(); f.write(l.data(using: .utf8)!); f.closeFile() } else { try? l.write(toFile: out, atomically: true, encoding: .utf8) }
    }
    private func nap(_ s: Double) { Thread.sleep(forTimeInterval: s) }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ v: CGFloat, hold: Double = 0) { at(a.0, a.1).press(forDuration: 0.02, thenDragTo: at(b.0, b.1), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: hold) }
    private func turn(_ n: String) { way = n; XCUIDevice.shared.orientation = n == "p" ? .portrait : .landscapeLeft; nap(3); let f = app.frame; w = f.width; h = f.height; note("向き \(n) \(w)x\(h)") }
    private func shot(_ n: String) {
        count += 1; let f = String(format: "%02d-%@-%@.jpg", count, way, n); note("写真 " + f)
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.75)?.write(to: URL(fileURLWithPath: (env["SHOTS"] ?? "/tmp") + "/" + f))
    }
    /// ページの中のリンクを、名前で探して押す。見えていないページにも同じ名前があるので、押せるものを選ぶ
    private func link(_ n: String) -> Bool { let q = app.links.matching(NSPredicate(format: "label == %@", n)); for i in 0..<min(4, q.count) { let e = q.element(boundBy: i); if e.exists, e.isHittable { e.tap(); return true } }; note("リンクが見つからない " + n); return false }
    func testFake() {
        continueAfterFailure = true; app.launchArguments = ["-ready"]; let ready = env["READY"] ?? "", ok = { FileManager.default.fileExists(atPath: ready) }
        for n in 0..<3 where !ok() { app.launch(); note(n == 0 ? "始まり" : "開き直し"); for _ in 0..<170 where !ok() { nap(0.5) } }; note(ok() ? "用意ができた" : "用意を待ちきれなかった")
        for n in ["p", "l"] {
            turn(n); let m: CGFloat = 30; shot("ig")
            drag((m, h * 0.7), (m, h * 0.3), 1800); nap(2); shot("ig-margin-scroll")
            at(w / 2 - 157, h - 51).tap(); nap(5); note("ig 余白で引く"); drag((m, h * 0.3), (m, h * 0.3 + 240), 420, hold: 1.5); nap(4); shot("ig-pulled")
            if link("user1") { nap(3); shot("ig-user"); drag((1, h / 2), (w * 0.6, h / 2), 1200); nap(2.5); shot("ig-back") }
            drag((w - 70, top), (60, top), 2600); nap(5); shot("x")
            drag((m, h * 0.7), (m, h * 0.3), 1800); nap(2); shot("x-margin-scroll")
            for _ in 0..<3 { drag((w / 2, h * 0.75), (w / 2, h * 0.25), 3200); nap(0.3) }; note("x ホームを押す"); at(w / 2, h - 40).tap(); nap(5); shot("x-home")
            drag((60, top), (w - 70, top), 2600); nap(3); drag((60, top), (w - 70, top), 2600); nap(6); shot("yt")
            at(w / 2, 230).tap(); nap(5); shot("film"); drag((w * 0.3, 220), (w * 0.3, h * 0.85), 1500); nap(2.5); shot("mini")
            at(w / 2 - 75, h - 45).tap(); nap(5); shot("shorts"); at(w / 2 - 225, h - 45).tap(); nap(2)
            drag((w - 70, top), (60, top), 2600); nap(3)
        }
        turn("p"); shot("ig-again"); note("END")
    }
    func testReal() {
        continueAfterFailure = true; let js = env["JS"] ?? "", docs = env["DOCS"] ?? ""
        func info() { let u = docs + "/site.txt"; note((try? String(contentsOfFile: u, encoding: .utf8)) ?? "数字が届いていない"); try? FileManager.default.removeItem(atPath: u) }
        for n in ["p", "l"] {
            let other = n == "p" ? "l" : "p"
            app.launchArguments = ["-noig", "-noread", "-site", "0", "-sitejs", "https://m.youtube.com/results?search_query=%E5%A4%A9%E6%B0%97", "16", js]; app.launch(); nap(6); turn(n); nap(16); shot("yt-list"); info()
            at(w * 0.3, 260).tap(); nap(10); shot("yt-film"); turn(other); nap(3); shot("yt-film-turned"); turn(n); nap(2)
            drag((w * 0.3, 220), (w * 0.3, h * 0.85), 1500); nap(3); shot("yt-mini"); at(w / 2 - 75, h - 45).tap(); nap(14); shot("yt-shorts"); turn(other); nap(2); shot("yt-shorts-turned"); turn(n)
            app.launchArguments = ["-noig", "-noread", "-site", "2", "-sitejs", "https://x.com/NASA", "12", js]; app.launch(); nap(6); turn(n); nap(14); shot("x-user"); info()
            drag((30, h * 0.7), (30, h * 0.3), 1800); nap(2); shot("x-user-scroll")
        }
        note("END")
    }
}
