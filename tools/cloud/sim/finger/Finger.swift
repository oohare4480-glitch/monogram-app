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

/// 画面のどこを横に払っても、SNSが切り替わるか(App/Sweep.swift)。縦や斜めに送る・写真の列を送る・時間のバーを動かす・左端から戻る動きの、じゃまをしないことも見る(tools/cloud/sim/sweep.sh)
final class Sweep: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.yoshihama.checkerapp"), env = ProcessInfo.processInfo.environment
    private var w: CGFloat = 402, h: CGFloat = 874, dir = "", count = 0
    override class func setUp() { super.setUp(); Finger.hurry() }
    private func note(_ s: String) {
        let l = String(format: "%.1f ", Date().timeIntervalSince1970) + s + "\n", out = env["OUT"] ?? "/tmp/sweep.txt"
        if let f = FileHandle(forWritingAtPath: out) { f.seekToEndOfFile(); f.write(l.data(using: .utf8)!); f.closeFile() } else { try? l.write(toFile: out, atomically: true, encoding: .utf8) }
    }
    private func nap(_ s: Double) { Thread.sleep(forTimeInterval: s) }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    private func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ v: CGFloat = 1300, hold: Double = 0) { at(a.0, a.1).press(forDuration: 0.02, thenDragTo: at(b.0, b.1), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: hold) }
    private func shot(_ n: String) { count += 1; try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.6)?.write(to: URL(fileURLWithPath: (env["SHOTS"] ?? "/tmp") + String(format: "/%02d-%@.jpg", count, n))) }
    /// 今どのSNSか(0=YouTube 1=インスタ 2=X)。アプリの足あとの、最後の「画面Nを開く」で分かる
    private func now() -> Int {
        let s = (try? String(contentsOfFile: dir + "/trail.txt", encoding: .utf8)) ?? ""; var k = 1
        for l in s.components(separatedBy: "\n") { if let r = l.range(of: "画面[0-2]を開く", options: .regularExpression) { k = Int(l[r].dropFirst(2).prefix(1)) ?? k } }; return k
    }
    private func check(_ n: String, _ ok: Bool, _ more: String = "") { note((ok ? "OK " : "NG ") + n + (ok ? "" : " " + more)); if !ok { shot("ng") } }
    /// i 番のSNSへ移るまで待ち(長くても6秒)、そのあとも変わらないかを見る。違っていたら、上の段を払って直してから、次へ進む
    private func goes(_ i: Int, _ n: String) {
        for _ in 0..<24 where now() != i { nap(0.25) }; nap(1.3); let k = now(); check(n, k == i, "今は\(k)"); guard k != i else { return }
        let y: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 46 : 84; for _ in 0..<4 where now() != i { let l = now() < i; drag((l ? w - 60 : 60, y), (l ? 60 : w - 60, y)); nap(2.5) }; note("--- 直した 今は\(now())")
    }
    private func box(_ s: String) -> CGRect {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", s)).firstMatch; if e.waitForExistence(timeout: 8) { return e.frame }; note("NG 「\(s)」が見つからない"); shot("ng"); return CGRect(x: w * 0.3, y: h * 0.4, width: w * 0.4, height: 40)
    }
    private func word(_ s: String) -> String { let e = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch; return e.waitForExistence(timeout: 5) ? e.label : "-" }
    private func has(_ s: String, _ t: Double = 5) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: t) }
    /// 名前のうち、画面の真ん中あたりに見えているものを1つ押す(一覧がどこまで送られているかは、そのときしだい)
    private func tap(_ names: [String]) -> Bool {
        for _ in 0..<3 { for s in names { let e = app.links.matching(NSPredicate(format: "label == %@", s)).firstMatch; guard e.exists else { continue }; let f = e.frame, pad = UIDevice.current.userInterfaceIdiom == .pad; if f.midY > h * (pad ? 0.13 : 0.16), f.midY < h * (pad ? 0.9 : 0.8), f.midX > 0, f.midX < w { at(f.midX, f.midY).tap(); nap(2); return true } }; nap(3) }
        note("NG 押せる名前が見つからない \(names)"); shot("ng"); return false
    }

    /// 列の上を払って、列が動き、SNSは変わらないこと。Macが遅いと、指の動きが1回にまとまって届き、列が動けないことがある(試験 #365)。そのときだけ、もう一度払う
    private func row(_ n: String, _ k: String, _ was: String, to: String? = nil, _ i: Int, _ go: () -> Void) {
        go(); nap(1.3); if word(k) == was, now() == i { note("--- 動かなかったので、もう一度"); go(); nap(1.3) }
        let s = word(k), t = now(); check(n, (to.map { $0 == s } ?? (s != was)) && t == i, s + " 今は\(t)")
    }

    /// 3つのSNSが開いて落ち着くまで待ってから始める
    private func begin() {
        continueAfterFailure = true; app.launchArguments = ["-ready"]; let ready = env["READY"] ?? "", ok = { FileManager.default.fileExists(atPath: ready) }; dir = (ready as NSString).deletingLastPathComponent
        if ok() { app.activate(); nap(3) } else { app.launch(); note("始まり"); for _ in 0..<480 where !ok() { nap(0.5) } }; note(ok() ? "用意ができた" : "NG 用意を待ちきれなかった")
        let f = app.frame; if f.width > 0 { w = f.width; h = f.height }; note("大きさ \(w)x\(h)"); shot("start")
    }
    /// 下からせり上がる窓の一番下の行と、長押しで出るメニューを、指で押せるか。インスタの「アカウントを切り替える」の一番下にある「既存のアカウントにログイン」が、アプリの下のメニューに隠れて押せなかった(2026-12-30の
    /// 「他のアカウントにログインが隠れている」「そもそも押せない」)。にせの画面(tools/cloud/sim/me.html)は、投稿が0件の自分のプロフィール。iPhoneだけ(iPadのメニューは左の余白にある)
    func testSheet() {
        begin(); let pro = app.buttons["プロフィール"].firstMatch, add = app.buttons["アカウントを追加"].firstMatch, row = app.buttons["既存のアカウントにログイン"].firstMatch, top: CGFloat = 84, low = h - 51
        func seen() -> Bool { pro.exists && pro.isHittable }; func wait(_ s: Double, _ ok: () -> Bool) -> Bool { for _ in 0..<Int(s * 4) { if ok() { return true }; nap(0.25) }; return ok() }
        // 下のメニューを、何度も押す。どれも1回で効くか(試験 #401 で、プロフィールの最初の1回だけが、押した0.1秒あとに取り消された)
        let names = ["ホーム", "リール", "メッセージ", "検索", "プロフィール"]; func press(_ i: Int) -> Int { let b = app.buttons[names[i]].firstMatch, f = b.frame; for k in 1...4 { at(f.midX, f.midY).tap(); if wait(2, { b.isSelected }) { return k } }; return 9 }
        var late: [String] = []; for (k, i) in [4, 0, 4, 2, 4, 3, 4, 0, 4, 0, 4].enumerated() { let n = press(i); if n > 1 { late.append("\(k + 1)番目の\(names[i])は\(n)回目") }; nap(k == 0 ? 3 : 0.7) }; check("下のメニューは、どれも1回で効く", late.isEmpty, late.joined(separator: " "))
        check("投稿が0件のプロフィールが開く", has("写真をシェア", 30)); nap(3); shot("me"); check("下のメニューは出たまま", seen())
        at(w / 2, top).tap(); check("名前を押すと、アカウントの一覧が開く", row.waitForExistence(timeout: 8)); check("下のメニューが引っこむ", wait(3) { !seen() }); nap(1); shot("sheet"); note("一番下の行 \(row.exists ? row.frame : .zero)")
        at(w / 2, 160).tap(); check("外を押すと閉じて、下のメニューが戻る", wait(5) { seen() && !row.exists }); nap(1); shot("closed")
        // メッセージの一覧でも、名前を押すと同じ窓が開く
        _ = press(2); check("メッセージの一覧が開く", app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "メッセージをさがす")).firstMatch.waitForExistence(timeout: 30)); nap(3); check("メッセージの一覧でも、下のメニューは出たまま", seen())
        at(w / 2, top).tap(); check("メッセージの一覧でも、窓が開くと下のメニューが引っこむ", row.waitForExistence(timeout: 8) && wait(3) { !seen() }); nap(1); shot("inbox"); at(w / 2, 160).tap(); check("閉じると戻る", wait(5) { seen() && !row.exists }); nap(1); _ = press(4); nap(3)
        at(w / 2, top).tap(); if row.waitForExistence(timeout: 8) { nap(1); let f = row.frame; at(f.midX, f.midY).tap() }; check("一番下の「既存のアカウントにログイン」を押すと、ログインの窓が開く", has("別のアカウントにログイン", 8)); nap(1.5); shot("login"); check("下のメニューは引っこんだまま", !seen())
        let eye = app.buttons["表示"].firstMatch; if eye.exists { eye.tap() }; nap(3); check("パスワードの「表示」を押しても、開き直さない", app.buttons["非表示"].firstMatch.exists); shot("eye")
        let go = app.buttons["ログイン"].firstMatch; if go.exists { go.tap() }; check("ログインすると、ホームが開く", wait(40) { seen() && !has("別のアカウントにログイン", 0.2) }); nap(4); shot("signed")
        // 長押し
        at(w - 52, low).press(forDuration: 0.9); check("プロフィールの絵を長押しすると、アカウントのメニューが出る", add.waitForExistence(timeout: 5)); nap(0.6); shot("hold")
        if add.exists {
            add.tap(); check("「アカウントを追加」を押すと、ログインの画面が開く", has("ログイン(試験)", 30)); nap(1.5); shot("add"); let back = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "に戻る")).firstMatch
            check("前のアカウントに戻るボタンが出る", back.waitForExistence(timeout: 10)); if back.exists { back.tap() }; check("押すと、前のアカウントのホームに戻る", wait(40) { seen() }); nap(4); shot("back")
        }
        let l = w * 0.24, r = w * 0.76, m = h * 0.6
        drag((r, m), (l, m)); goes(2, "Xへ"); nap(2); let face = app.buttons["プロフィールのメニュー"].firstMatch; if face.waitForExistence(timeout: 8) { let f = face.frame; at(f.midX, f.midY).press(forDuration: 0.9) }; check("Xの自分の絵を長押しすると、アカウントのメニューが出る", add.waitForExistence(timeout: 5)); nap(0.6); shot("x-hold"); at(w / 2, h * 0.8).tap(); nap(1.5)
        for i in [1, 0] { drag((l, m), (r, m)); goes(i, i == 1 ? "インスタへ" : "YouTubeへ"); nap(1) }
        let mine = app.buttons["マイページ"].firstMatch; if mine.waitForExistence(timeout: 8) { let f = mine.frame; at(f.midX, f.midY).press(forDuration: 0.9) }; check("YouTubeのマイページを長押しすると、アカウントのメニューが出る", add.waitForExistence(timeout: 5) && app.buttons["シークレットモードにする"].firstMatch.exists); nap(0.6); shot("yt-hold"); at(w / 2, h * 0.3).tap(); nap(1.5)
        drag((r, m), (l, m)); goes(1, "またインスタへ"); at(52, low).press(forDuration: 0.9); check("ホームを長押しすると、フィルターの設定が開く", wait(6) { !seen() }); nap(2); shot("settings"); note("END")
    }

    func testSweep() {
        begin(); let pad = UIDevice.current.userInterfaceIdiom == .pad, edge: CGFloat = pad ? max(2, (w - 470 * 1.3) / 2 - 30) : 2
        let l = w * 0.24, r = w * 0.76, m = h * 0.6
        // インスタのホーム。横に動く部品の上では、そちらが先
        var b = box("物語3"); row("ストーリーの列は、列が動く", "列 ", "列 0", 1) { drag((r, b.midY), (l, b.midY), 900) }
        for _ in 0..<3 where word("列 ") != "列 0" { drag((l, b.midY), (r + 40, b.midY), 1500); nap(1.2) }; check("列を元へ戻せる", word("列 ") == "列 0" && now() == 1, word("列 ") + " 今は\(now())")
        b = box("写真A"); row("iPhoneが送る写真の列は、写真が動く", "写真A ", "写真A 1/3", to: "写真A 2/3", 1) { drag((b.maxX - 50, b.midY), (b.minX + 50, b.midY), 900) }
        b = box("写真B"); row("プログラムが送る写真の列も、写真が動く", "写真B ", "写真B 1/3", to: "写真B 2/3", 1) { drag((b.maxX - 50, b.midY), (b.minX + 50, b.midY), 900) }; shot("rows")
        for _ in 0..<2 { drag((b.maxX - 50, b.midY), (b.minX + 50, b.midY), 900); nap(1) }; goes(2, "写真の列が最後まで来ていれば、SNSが切り替わる"); drag((l, m), (r, m)); goes(1, "Xの投稿の上から右へ払うと、インスタへ戻る")
        // 縦と斜め
        drag((w / 2, h * 0.7), (w / 2, h * 0.4), 1500); nap(1.2); check("縦に送っても、切り替わらない", now() == 1, "今は\(now())"); drag((w * 0.68, h * 0.68), (w * 0.46, h * 0.4), 1800); nap(1.5); check("斜めに送っても、切り替わらない", now() == 1, "今は\(now())")
        drag((w / 2, m), (w / 2 - 20, m), 200); nap(1.2); check("少し横にずれただけでは、切り替わらない", now() == 1, "今は\(now())")
        drag((w / 2 + 40, m), (w / 2 - 50, m), 1600); goes(2, "短く速く払っても、切り替わる")
        // X
        b = box("時間のバー"); row("時間のバーの上では、バーが動く", "バー ", "バー 0", 2) { drag((b.maxX - 40, b.midY), (b.minX + 40, b.midY), 700) }
        if tap(["なまえ0", "なまえ2", "なまえ3"]) {
            check("Xの投稿が開く", has("ポスト")); drag((edge, h / 2), (edge + w * 0.55, h / 2), 1200); nap(2); check("左端から引くと、SNSは変わらず、一覧へ戻る", now() == 2 && !has("ポスト", 1), "今は\(now())"); shot("x-back")
        }
        if tap(["なまえ0", "なまえ2", "なまえ3"]) {
            if !pad { drag((30, m), (30 + w * 0.5, m), 1200); nap(2); check("投稿の、左端の少し内側から右へ払っても、SNSは変わらない", now() == 2 && has("ポスト"), "今は\(now())") }
            note("HOLD Xの投稿からインスタへ"); drag((l, m), (l + w * 0.56, m), 500, hold: 4); goes(1, "Xの投稿の画面の途中から右へ払うと、インスタへ") ; drag((r, m), (l, m)); goes(2, "またXへ"); check("Xの投稿は、開いたまま", has("ポスト")); drag((edge, h / 2), (edge + w * 0.55, h / 2), 1200); nap(2)
        }
        drag((edge, h / 2), (edge + w * 0.6, h / 2), 1200); goes(1, "戻る所がなければ、左端から払っても切り替わる")
        // インスタの、重ねて開いた画面
        for _ in 0..<2 { drag((w / 2, h * 0.4), (w / 2, h * 0.62), 900); nap(1) }; nap(4)
        if tap((0..<14).map { "user\($0)" }) {
            for _ in 0..<12 where !has("フォロワー") { nap(1) }; check("インスタのプロフィールが開く", has("フォロワー")); shot("ig-user"); note("HOLD プロフィールからXへ"); drag((r, m), (r - w * 0.56, m), 500, hold: 4); goes(2, "プロフィールの画面からも、Xへ"); drag((l, m), (r, m)); goes(1, "インスタへ戻る"); check("プロフィールは、開いたまま", has("フォロワー")); shot("ig-user-back")
            drag((edge, h / 2), (edge + w * 0.55, h / 2), 1200); nap(2.5); check("左端から引くと、ホームへ戻る", now() == 1 && !has("フォロワー", 1), "今は\(now())"); shot("ig-home")
        }
        // YouTube
        drag((l, m), (r, m)); goes(0, "インスタから右へ払うと、YouTubeへ"); b = box("札2"); row("YouTubeの札の列は、列が動く", "札の列 ", "札の列 0", 0) { drag((r, b.midY), (l, b.midY), 900) }
        drag((l, m), (r, m)); nap(1.5); check("端のYouTubeで、さらに右へ払っても、そのまま", now() == 0, "今は\(now())"); shot("yt-end")
        for _ in 0..<2 { drag((w / 2, h * 0.72), (w / 2, h * 0.3), 3000); nap(0.1) }; drag((r, m), (l, m), 1600); goes(1, "一覧が滑っている途中でも、横に払うと切り替わる")
        drag((l, m), (r, m)); goes(0, "YouTubeへ"); for _ in 0..<2 { drag((w / 2, h * 0.35), (w / 2, h * 0.7), 1500); nap(0.6) }; nap(3)
        app.buttons["ショート"].firstMatch.tap(); nap(6); shot("shorts"); note("HOLD ショートからインスタへ"); drag((r, m), (r - w * 0.56, m), 500, hold: 4); goes(1, "ショートからも、インスタへ"); drag((l, m), (r, m)); goes(0, "ショートへ戻る"); shot("shorts-back")
        app.buttons["ホーム"].firstMatch.tap(); nap(3); at(w / 2, h * 0.45).tap(); nap(6); shot("film"); drag((r, h * 0.7), (l, h * 0.7)); nap(2); check("動画を大きく見ているあいだは、切り替わらない", now() == 0, "今は\(now())"); if now() != 0 { goes(0, "直す") }
        drag((w * 0.3, h * 0.2), (w * 0.3, h * 0.85), 1500); nap(2.5); shot("mini"); drag((r, h * 0.35), (l, h * 0.35)); goes(1, "小窓にすれば、一覧から切り替わる"); shot("end"); note("END")
    }
}
