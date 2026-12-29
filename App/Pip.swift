import AVKit
import os
import UIKit
import WebKit

/// アプリを閉じても、YouTubeの動画を小さな窓で出し続ける(ピクチャ・イン・ピクチャ)。窓を出すのは、ページの動画を映しているWebKitで、アプリは頼むだけ。
/// iPhoneは、画面(UIScene)が「前にいて動いている」あいだに始めた窓しか許さない。だから、いちばん早い合図(UIScene.willDeactivate)の中で頼み、窓が出るまで、その場で待つ。
/// その次の合図(UIApplication.willResignActive)では、もう「前にいない」ことになっていて、断られた(試験 #314)。ページとのやりとりは何往復もあるので、頼むだけ頼んで戻ると、いつも間に合わない。
/// もう1つ、順番の決まりがある。iPhoneが「窓を出してよい」と返事をする前にページが始めようとすると、断られたことがページに伝わらず、途中で止まったままになる(試験 #322 の6回目)。
/// そうなると、WebKitの見えない窓が画面をおおって、アプリに触れなくなる。だから、頼んだ直後にページを少しだけ止めて、返事を先に届かせる(hold。止めるのは App/sites.js)。それでも止まったら、戻ったときに動画を開き直す(again)
@MainActor enum Pip {
    /// 合図の中で待つ長さ。窓が出れば、そこで待つのをやめる(ふつうは1秒前後)。出きる前に離れきると、窓が出ないまま動画が止まることがあった(試験 #341)ので、出るのが遅いときのために長めにとる。
    /// 10秒止まると、iPhoneにアプリごと終わらされるので、それよりずっと短くする
    private static var most: Double {
        #if DEBUG
        return debugQuick ? 0 : 8   // GitHubのMacの模擬機は、とても遅い
        #else
        return 3
        #endif
    }
    /// 頼んだあと、ページを止めておく長さ(ミリ秒)。このあいだに、iPhoneの返事が届く(模擬機では、0.01〜1.5秒かかった)
    private static var hold: Int {
        #if DEBUG
        return debugQuick ? 0 : 2500
        #else
        return 250
        #endif
    }
    /// on: 窓が出ている asked: 頼んで、まだ返事がない late: 出る前に戻ってきたので、出たらすぐしまう big: 全画面で見ている(このときは、iPhoneが自分で窓にする)
    private(set) static var on = false; private static var asked = false, late = false, big = false, at = 0.0
    static var works: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    private static var begin: String { "(()=>{const v=[...document.querySelectorAll('video')].find(v=>!v.paused&&!v.ended&&v.readyState>2);if(!v)return '流れていない';if(v.webkitPresentationMode!=='inline')return v.webkitPresentationMode==='fullscreen'?'全画面':'もう窓';if(!v.webkitSupportsPresentationMode?.('picture-in-picture'))return '使えない';if(v.disablePictureInPicture)v.disablePictureInPicture=false;v.nfHold=\(hold);v.webkitSetPresentationMode('picture-in-picture');return ''})()" }
    private static func end(_ m: String) -> String { "(()=>{for(const v of document.querySelectorAll('video'))if(v.webkitPresentationMode==='picture-in-picture')v.webkitSetPresentationMode('\(m)')})()" }
    /// 頼むだけ。返事は heard に届く
    static func ask(_ w: WKWebView) {
        guard works, !on, !asked else { return }; asked = true; late = false; at = CACurrentMediaTime(); let n = at; note("頼む")
        w.evaluateJavaScript(begin) { r, _ in guard n == at, r as? String != "" else { return }; asked = false; note("頼まない " + (r as? String ?? "返事なし")) }
    }
    /// 離れる合図の中で呼ぶ。show: 窓を出してよいか
    static func leave(_ w: WKWebView, show: Bool) {
        light = glow(w); _ = lock; guard show, !big else { return }; ask(w); guard asked else { return }; let n = at
        #if DEBUG
        inside = true; defer { inside = false }; var was = ""
        #endif
        while asked, !on, CACurrentMediaTime() - n < most {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            #if DEBUG
            let now = "\(UIApplication.shared.applicationState.rawValue)\(w.window?.windowScene?.activationState.rawValue ?? -9)"; if now != was { was = now; note("待つあいだの様子 " + now) }
            if debugCut, let b = debugBegan, CACurrentMediaTime() - b > 0.3 { note("動き出したところで、待つのをやめる"); break }
            #endif
        }
        Trail.shared.note(String(format: "小窓 %@ %.2f秒", on ? "出た" : asked ? "まだ" : "出ない", CACurrentMediaTime() - n)); note("合図から戻る")
    }
    /// アプリに戻ったとき。窓をしまって、元の場所(全画面で見ていたなら全画面)で続ける。頼んだきり、出たとも断られたとも言ってこないときは、途中で止まっている。again で動画を開き直してもらう
    static func close(_ w: WKWebView, again: (() -> Void)? = nil) {
        carry(w); guard on || asked else { return }; late = !on; note("しまう"); w.evaluateJavaScript(end(big ? "fullscreen" : "inline")); guard late, let again else { return }
        let n = at, rest = max(0.4, most + 1.5 - (CACurrentMediaTime() - n))
        Task { try? await Task.sleep(for: .seconds(rest)); guard n == at, asked, !on else { return }; Trail.shared.note("小窓 途中で止まったので、動画を開き直す"); note("途中で止まっていた"); forget(); again() }
    }
    /// 頼んだ窓が出ないまま、元の場所へ戻された。離れているあいだに動画も止まっているので、アプリに戻ったら続きを流す(頼むのは、流れている動画だけ)
    private static var lost = false
    private static func carry(_ w: WKWebView) {
        guard lost else { return }; lost = false; note("続きを流す"); w.evaluateJavaScript("(()=>{const v=[...document.querySelectorAll('video')].find(v=>v.paused&&!v.ended&&v.currentTime>0);v?.play().catch(()=>{});return !!v})()") { r, _ in if r as? Bool == true { Trail.shared.note("小窓 出なかったので、続きを流す") } }
    }
    /// 動画の画面を手放すとき
    static func forget() { on = false; asked = false; late = false; big = false; lost = false }
    /// ページから届く、窓の様子(App/sites.js)
    static func heard(_ d: [String: Any], _ w: WKWebView) {
        let e = d["ev"] as? String ?? "", m = d["pip"] as? String ?? ""; note("\(e) \(m)"); if e == "pause" { halted(w); return }
        if e == "webkitpresentationmodechanged", m != "picture-in-picture" { big = m == "fullscreen" }
        #if DEBUG
        if e == "webkitpresentationmodechanged", m == "picture-in-picture" { debugBegan = CACurrentMediaTime() + Double(hold) / 1000 }
        #endif
        if e == "enterpictureinpicture" { on = true; asked = false; if late { late = false; close(w) } }   // 出る途中で戻ってきたら、出たところでしまう(途中では、しまう頼みが聞いてもらえない)
        else if m != "picture-in-picture" { let no = asked; on = false; asked = false; if no { Trail.shared.note("小窓 断られた"); lost = true; if UIApplication.shared.applicationState == .active { carry(w) } } }
    }
    /// 離れているあいだに、窓の動画が止まった。窓の一時停止を押したのか、画面を消したのか(窓を出したまま画面を消すと、iPhoneが動画を止める)。画面を消したのなら、音を流し続ける。
    /// 消えたことを教えてくれる仕組みはないが、消えた画面の明るさは0と読める。見分けた結果は、速さの記録に残す(本物のiPhoneでいつもそうなのかは、まだ確かめていない)
    private static func halted(_ w: WKWebView) {
        let end = UIApplication.shared.brief(8)
        Task { [weak w] in
            var b: CGFloat = 1; for s in [0, 100, 200, 300, 600] { try? await Task.sleep(for: .milliseconds(s)); b = glow(w); if b < 0.001 { break } }
            let dark = light > 0.01 && b < 0.001; Trail.shared.note(String(format: "小窓が止まった 明るさ%.2f→%.2f %@", Double(light), Double(b), dark ? "画面を消したので、音を続ける" : "本人が止めた")); note(dark ? "続きを流す" : "止めたまま")
            if dark, let w { _ = try? await w.evaluateJavaScript("dispatchEvent(new Event('nf-lock'));0"); try? await Task.sleep(for: .seconds(1)) }; end()
        }
    }
    private static var light: CGFloat = 0   // 離れる直前の明るさ
    /// 画面を消して10秒ほどすると、鍵がかかった知らせが来る。上の見分けが外れたときに、記録から分かるように残す
    private static let lock = NotificationCenter.default.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Trail.shared.note("画面に鍵がかかった" + (Pip.on ? "(小窓が出ている)" : "")) } }
    private static func glow(_ w: WKWebView?) -> CGFloat {
        #if DEBUG
        if let debugGlow, UIApplication.shared.applicationState == .background { return debugGlow }
        #endif
        return (w?.window?.windowScene?.screen ?? UIScreen.main).brightness
    }
    static func note(_ s: String) {
        #if DEBUG
        let a = UIApplication.shared, k = a.connectedScenes.first.map { $0.activationState.rawValue } ?? -9
        let l = String(format: "%.2f %@ (アプリ%d 場面%d%@)", CACurrentMediaTime() - at, s, a.applicationState.rawValue, k, inside ? " 待つ中" : ""); debugLog.append(l); os_log("%{public}@", log: OSLog(subsystem: "nf.pip", category: "nf"), l)
        #endif
    }
    #if DEBUG
    static var debugAny = false, debugGlow: CGFloat?   // debugAny: 指で払わなくても窓を出す(試験では、別のアプリを開いて離れるため) debugGlow: 離れているあいだの、画面の明るさのうその値
    static var inside = false   // 合図の中で待っているあいだ
    static var debugQuick = false, debugLog: [String] = []   // debugQuick: 比べるための始め方。頼むだけで、待たずに戻る
    static var debugCut = false, debugBegan: Double?   // debugCut: 窓が動き出したところで、待つのをやめて離れる(本物のiPhoneで、待つ長さのあいだに出きらないときと同じにする) debugBegan: 窓が動き出すはずの時刻(ページを止めておくのが終わるとき)
    #endif
}
