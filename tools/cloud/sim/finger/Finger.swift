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
    private func round(_ n: String, home: (CGFloat, CGFloat), folds: Bool = false) {
        note("\(n) ゆっくり引く"); drag((w / 2, 300), (w / 2, 520), 420, hold: 0.5); nap(4)
        note("\(n) 勢いよく引く"); drag((w / 2, 260), (w / 2, 600), 2600); nap(4)
        note("\(n) 少しだけ引く"); drag((w / 2, 300), (w / 2, 390), 500, hold: 0.2); nap(1.6)
        for _ in 0..<4 { drag((w / 2, 660), (w / 2, 220), 3200); nap(0.35) }
        if folds { note("\(n) 滑っているあいだに、下の端から払う"); drag((w * 0.7, h - 72), (w * 0.7, h - 340), 3200); nap(0.35) }   // 浮いた丸いメニューのまわりは投稿なので、そこから払っても送れること(judge.py が見る)
        if folds { note("\(n) 縮んだメニューを広げる"); at(home.0, home.1).tap(); nap(0.8) }   // Xの新しい作りでは、送るとメニューが丸く縮み、1回目は広がるだけ
        note("\(n) ホームを押す"); at(home.0, home.1).tap(); nap(6)
        if folds {   // 一番上へ戻るとX自身も新しい分を取りに行き、読み直しの頼みが捨てられることがある。それでも新しい投稿が出て、「35件のポストを表示」の札が残っていないか
            let left = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "件のポストを表示")).count, new = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "新しい投稿")).count
            note((left == 0 && new > 0 ? "OK" : "NG") + " \(n) 読み直すと、新しい投稿が出て、札が残らない 札\(left) 新しい投稿\(new)")
        }
    }
    func testAll() {
        continueAfterFailure = true; app.launchArguments = ["-finger"]
        // 3つのSNSが開いて落ち着いてから始める(アプリが sync.txt を書く)。ふつうは、setup.sh の warm が先に開いてそろえてある。まだなら、ここで開いて待つ
        let ready = ProcessInfo.processInfo.environment["READY"] ?? "", ok = { FileManager.default.fileExists(atPath: ready) }
        if ok() { app.activate(); nap(3) } else { app.launch(); note("始まり"); for _ in 0..<480 where !ok() { nap(0.5) } }; note(ok() ? "用意ができた" : "用意を待ちきれなかった"); nap(1)
        let f = app.frame; if f.width > 0 { w = f.width; h = f.height }; note("大きさ \(w)x\(h)"); let strip = CGFloat(84)
        round("ig", home: (52, h - 51))
        note("xへ払う"); drag((w - 70, strip), (60, strip), 1400); nap(5); round("x", home: (45, h - 64), folds: true)
        // 短く、速く払っても、隣へ行く
        note("igへ払う"); drag((w / 2 - 50, strip), (w / 2 + 40, strip), 1400); nap(2); note("ytへ払う"); drag((60, strip), (w - 70, strip), 1400); nap(6); round("yt", home: (50, h - 58))
        note("END")
    }
    /// 動画を見ている途中で画面を消す(LOCK1)・ホームへ戻って小さな窓が出てから画面を消す(LOCK2)。音が続くか、戻ると続きから見られるかは、アプリの側(App/Deck.swift の pip)が見て、pip.txt に書く
    func testLock() {
        continueAfterFailure = true; let log = ProcessInfo.processInfo.environment["READY"] ?? "", desk = XCUIApplication(bundleIdentifier: "com.apple.springboard"), key = NSSelectorFromString("pressLockButton")
        func has(_ s: String) -> Bool { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").components(separatedBy: "\n").contains(s) }
        guard XCUIDevice.shared.responds(to: key) else { note("NG 画面を消すボタンを押せない"); return }
        func swipe(_ from: CGFloat, _ to: CGFloat) { desk.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: from)).press(forDuration: 0.03, thenDragTo: desk.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: to)), withVelocity: .fast, thenHoldForDuration: 0) }
        /// 下の端から払って、ホームへ行く。遅い模擬機では1回で効かないことがあるので、閉じるまで3回まで払う
        /// 閉じたかどうかは、アプリの記録(pip.txt)に次の行が足されたことで見る(小さな窓が出ていると、試験の道具には、アプリがまだ前にいるように見える)
        func moved(_ n: String) -> Bool { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").components(separatedBy: "\n").last { !$0.isEmpty } != n }
        func leave(_ n: String) { for i in 1...3 { swipe(0.998, 0.35); note("\(n) 下から払った \(i)回目"); for _ in 0..<48 { if moved(n) { note("\(n) 閉じた"); return }; nap(0.25) } }; note("NG \(n) 払っても閉じない") }
        app.launchArguments = ["-pip", "-lock", "-noread"]; app.launch(); note("始まり")
        for n in ["LOCK1", "LOCK2"] {
            for _ in 0..<700 where !has(n) && !has("END") { nap(0.3) }; guard has(n) else { note("NG \(n) まで進まない"); break }; nap(1)
            if n == "LOCK2" { leave(n); nap(6) }
            XCUIDevice.shared.perform(key); note("\(n) 画面を消した"); nap(12); XCUIDevice.shared.perform(key); nap(1.5); note("\(n) 画面をつけた")
            let a = desk.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.985)); a.press(forDuration: 0.05, thenDragTo: desk.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)), withVelocity: .fast, thenHoldForDuration: 0); nap(2); app.activate(); note("\(n) アプリに戻した")
        }
        // 上の端から通知を引き下ろして、しまう。そのあと、下の端から払ってホームへ行き、戻る(指と同じ触り方)
        func ready(_ n: String) -> Bool { for _ in 0..<400 where !has(n) && !has("END") { nap(0.3) }; if !has(n) { note("NG \(n) まで進まない") }; return has(n) }
        // 通知は左か真ん中、コントロールセンターは右の端から。模擬機では開けないこともあるので、3か所を試す
        if ready("PULL1") {
            nap(1); for x in [0.5, 0.12, 0.95] as [CGFloat] where !moved("PULL1") {
                desk.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0)).press(forDuration: 0.1, thenDragTo: desk.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.7)), withVelocity: .slow, thenHoldForDuration: 0.3); note("PULL1 引き下ろした \(x)"); for _ in 0..<12 where !moved("PULL1") { nap(0.25) } }
            nap(2); app.activate(); note("PULL1 しまった")
        }
        for n in ["SWIPE1", "SWIPE2", "SWIPE3"] where ready(n) { nap(1); leave(n); nap(8); app.activate(); note("\(n) アプリに戻した") }
        for _ in 0..<400 where !has("END") { nap(0.3) }; note("END")
    }
}

/// iPadの画面を、縦と横で順に開き、指と同じ触り方で送る・引く・戻る・切り替えるのを写真に撮る(tools/cloud/sim/pad.sh)。にせのサイトだけを使う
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
    /// ページの中のリンクを、名前で探して押す。見えていないページにも同じ名前があるので、押せるものを選ぶ。次の画面の字(then)が出なければ、場所を記録に残して、もう一度押す(試験 #142 では、Xの1回目が効かなかった)
    private func link(_ n: String, then: String) -> Bool {
        let q = app.links.matching(NSPredicate(format: "label == %@", n)), came = { self.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", then)).firstMatch.exists }
        for i in 0..<min(4, q.count) {
            let e = q.element(boundBy: i); guard e.exists, e.isHittable else { continue }; let f = e.frame; note("\(n) を押す \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"); e.tap()
            for _ in 0..<8 { nap(0.4); if came() { return true } }
            note("NG \(n) を押しても開かない"); shot("stuck"); at(f.midX, f.midY).tap(); nap(3); note(came() ? "もう一度押したら開いた" : "もう一度押しても開かない"); return true
        }
        note("リンクが見つからない " + n); return false
    }
    /// iPadの、左の余白に縦に並ぶメニューを、名前で探して、指で押す
    private func menu(_ n: String) {
        let e = app.buttons.matching(NSPredicate(format: "label == %@", n)).allElementsBoundByIndex.first { $0.isHittable && $0.frame.maxX < 100 }; guard let e else { note("NG 縦のメニューに「\(n)」がない"); shot("no-menu"); return }
        let f = e.frame; note("メニューの\(n) \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"); at(f.midX, f.midY).tap()
    }
    /// 左から右へ引いて戻る。途中で止めて、前の画面が後ろに見えているところも撮る
    private func back(_ n: String, _ x: CGFloat) { note(n + " 途中まで"); drag((x, h / 2), (x + w * 0.2, h / 2), 300, hold: 0.4); nap(1.5); shot("kept"); note(n); drag((x, h / 2), (x + w * 0.55, h / 2), 1200); nap(2.5) }
    /// 起動して最初に触れたとき、ちゃんと送れるか。左の余白と真ん中を交代で、何度も起動し直して確かめる(試験 #146・#186・#196 では、余白の最初の1回だけ動かなかった)
    func testFirst() {
        continueAfterFailure = true; let ready = env["READY"] ?? "", dir = (ready as NSString).deletingLastPathComponent
        let began = Date(); for k in 0..<6 where Date().timeIntervalSince(began) < 600 {   // 遅いMacでは、途中までにする
            try? FileManager.default.removeItem(atPath: ready); app.launchArguments = ["-ready", "-stall"]; app.launch(); note("起動 \(k)")
            for _ in 0..<300 where !FileManager.default.fileExists(atPath: ready) { nap(0.5) }
            let f = app.frame, x: CGFloat = k % 2 == 0 ? 30 : f.width / 2; w = f.width; h = f.height; nap(k < 2 ? 0.5 : 4); shot("first\(k)a"); note("送る \(k) x\(Int(x))")
            drag((x, h * 0.7), (x, h * 0.3), 1800); nap(2.5); shot("first\(k)b"); note("触った記録 \(k)\n" + ((try? String(contentsOfFile: dir + "/touch.txt", encoding: .utf8)) ?? "-"))
            try? FileManager.default.copyItem(atPath: dir + "/stall.txt", toPath: ((env["OUT"] ?? "/tmp/x") as NSString).deletingLastPathComponent + "/stall-first\(k).txt")   // 触れた前後に、画面が止まった所
        }
        note("END")
    }
    func testFake() {
        continueAfterFailure = true; app.launchArguments = ["-ready", "-stall"]; let ready = env["READY"] ?? "", ok = { FileManager.default.fileExists(atPath: ready) }
        if ok() { app.activate(); nap(3) } else { app.launch(); note("始まり"); for _ in 0..<480 where !ok() { nap(0.5) } }; note(ok() ? "用意ができた" : "用意を待ちきれなかった")
        for n in ["p", "l"] {
            turn(n); let m: CGFloat = 30; shot("ig")
            drag((m, h * 0.82), (m, h * 0.42), 1800); nap(2); shot("ig-margin-scroll")   // 余白の、縦のメニューの下から始める
            menu("ホーム"); nap(5); note("ig 余白で引く"); drag((m, h * 0.3), (m, h * 0.3 + 240), 420, hold: 1.5); nap(4); shot("ig-pulled")
            if link("user1", then: "フォロワー") { nap(1.5); shot("ig-user"); back("ig 端から戻る", 2); shot("ig-back") }
            menu("プロフィール"); nap(6); shot("ig-profile"); menu("リール"); nap(6); shot("ig-reels"); menu("ホーム"); nap(3); shot("ig-home")
            drag((w - 70, top), (60, top), 2600); nap(5); shot("x"); nap(6); shot("x-later")   // Macが忙しいと、休んでいたページが描かれるまで何秒もかかる。遅いだけか、描かれないままかを、2枚で見分ける
            if link("なまえ1", then: "ポスト") { nap(1.5); shot("x-post"); back("x 余白から戻る", max(2, (w - 470 * 1.3) / 2 - 30)); shot("x-back") }
            drag((m, h * 0.7), (m, h * 0.3), 1800); nap(2); shot("x-margin-scroll"); nap(5); shot("x-margin-later")
            for _ in 0..<3 { drag((w / 2, h * 0.75), (w / 2, h * 0.25), 3200); nap(0.3) }; note("x ホームを押す"); at(w / 2, h - 40).tap(); nap(5); shot("x-home")
            drag((60, top), (w - 70, top), 2600); nap(3); drag((60, top), (w - 70, top), 2600); nap(6); shot("yt")
            at(w / 2, 230).tap(); nap(5); shot("film"); drag((w * 0.3, 220), (w * 0.3, h * 0.85), 1500); nap(2.5); shot("mini")
            at(w / 2 - 75, h - 45).tap(); nap(5); shot("shorts"); at(w / 2 - 225, h - 45).tap(); nap(2)
            drag((w - 70, top), (60, top), 2600); nap(3)
        }
        turn("p"); shot("ig-again"); note("END")
    }
}
