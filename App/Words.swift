import NaturalLanguage
import SwiftUI
import Translation
import UIKit

/// YouTubeの題名とコメントの和訳(2026-12-30の「YouTubeのコメント欄やタイトルが全部和訳される様にして」)。ページとのやり取りは App/words.js。
/// 訳すのは、iPhoneに入っている翻訳(Appleの Translation)。文はiPhoneの外へ出ない。言葉ごとの辞書は、初めて使うときにiPhoneが「ダウンロードしますか」と聞く。シミュレータでは動かない
@MainActor final class Words {
    static let shared = Words()
    private static let box = UserDefaults.standard
    static var on: Bool {
        get { !box.bool(forKey: "wordsOff") }
        set { box.set(!newValue, forKey: "wordsOff"); if newValue { box.removeObject(forKey: "wordsAsked") } }   // 入れ直したら、断った辞書も、もう一度だけ聞く
    }
    var ready: (() -> Void)?   // 辞書が使えるようになった
    private var rooms: [String: TranslationSession] = [:], count: [String: Int] = [:], busy = false, noted = 0, host: UIViewController?
    private let target = Locale.Language(identifier: "ja")

    /// ページから届いた文を訳して返す。文字=訳 空=訳さない null=辞書がまだ
    func answer(_ b: Any) async -> [String: Any] {
        guard Self.on else { return ["off": true] }
        guard let d = b as? [String: Any], let t = d["t"] as? [String], let c = d["c"] as? [String], t.count == c.count, t.count <= 40 else { return ["out": [String]()] }
        #if DEBUG
        if CommandLine.arguments.contains("-demo") { return ["out": t.map { "訳:" + $0 }] }
        #endif
        guard #available(iOS 26, *) else { return ["off": true] }
        while busy { try? await Task.sleep(for: .milliseconds(60)) }; busy = true; defer { busy = false }
        let tongues = await Task.detached(priority: .userInitiated) { c.map { Words.tongue($0) } }.value
        var out: [Any] = Array(repeating: "", count: t.count)
        for k in Set(tongues.compactMap { $0 }).sorted() {
            let at = tongues.indices.filter { tongues[$0] == k }, from = Locale.Language(identifier: k)
            if rooms[k] == nil {
                let s = await LanguageAvailability().status(from: from, to: target)
                if s == .supported { for i in at { out[i] = NSNull() }; want(k, at.count); continue }
                guard s == .installed else { continue }; rooms[k] = TranslationSession(installedSource: from, target: target)
            }
            guard let room = rooms[k] else { continue }; let began = CACurrentMediaTime()
            let job = Task { try await room.translations(from: at.map { TranslationSession.Request(sourceText: t[$0]) }) }
            let limit = Task { try? await Task.sleep(for: .seconds(20)); if !Task.isCancelled { job.cancel() } }
            do {
                let r = try await job.value; limit.cancel(); for (i, x) in zip(at, r) { out[i] = x.targetText }
                let s = CACurrentMediaTime() - began; noted += 1; if noted <= 3 || s > 3 { Trail.shared.note(String(format: "和訳 %@ %d件 %.1f秒", k, at.count, s)) }
            } catch { limit.cancel(); rooms[k] = nil; for i in at { out[i] = NSNull() }; Trail.shared.note("和訳 \(k) できなかった \((error as NSError).domain) \((error as NSError).code)") }
        }
        return ["out": out]
    }

    /// 何語か。日本語や、分からないときは nil。短い英語はほかの言葉と取り違えやすいので、自信がなければ英語とみなす。漢字だけの短い文は、日本語かもしれないので訳さない
    nonisolated static func tongue(_ s: String) -> String? {
        let r = NLLanguageRecognizer(); r.processString(s); let h = r.languageHypotheses(withMaximum: 4)
        guard let top = h.max(by: { $0.value < $1.value }), top.key != .japanese, top.key != .undetermined else { return nil }
        let letters = s.unicodeScalars.filter { $0.properties.isAlphabetic }, latin = letters.allSatisfy { $0.value < 0x250 }
        if [.simplifiedChinese, .traditionalChinese].contains(top.key) { return letters.count >= 6 && top.value >= 0.8 ? top.key.rawValue : nil }
        if latin, top.value < 0.6 || letters.count < 12 { return NLLanguage.english.rawValue }
        return top.key.rawValue
    }

    /// 辞書を入れてよいか、iPhoneの窓で聞く。言葉ごとに1回だけ。英語はすぐ、ほかの言葉は3つ見かけてから
    private func want(_ k: String, _ n: Int) {
        count[k, default: 0] += n; var asked = Self.box.stringArray(forKey: "wordsAsked") ?? []
        guard host == nil, k == "en" || count[k, default: 0] > 2, !asked.contains(k), UIApplication.shared.applicationState == .active, !Room.finger,
              let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first, let root = w.rootViewController, root.presentedViewController == nil else { return }
        asked.append(k); Self.box.set(asked, forKey: "wordsAsked")
        let v = UIHostingController(rootView: Asker(source: Locale.Language(identifier: k), target: target) { [weak self] ok in self?.asked(k, ok) }); host = v
        v.view.backgroundColor = .clear; v.view.isUserInteractionEnabled = false; v.view.frame = CGRect(x: w.bounds.midX, y: w.bounds.midY, width: 1, height: 1); root.addChild(v); root.view.addSubview(v.view); v.didMove(toParent: root)
        Trail.shared.note("和訳の辞書を頼んだ \(k)")
    }
    private func asked(_ k: String, _ ok: Bool) {
        guard let v = host else { return }; host = nil; v.willMove(toParent: nil); v.view.removeFromSuperview(); v.removeFromParent(); Trail.shared.note("和訳の辞書 \(k) \(ok ? "入れた" : "断った")")
        // 窓を閉じても、ダウンロードは裏で続くことがある。使えるようになるまで、10分まで見にいく
        Task { for _ in 0..<120 { if await LanguageAvailability().status(from: Locale.Language(identifier: k), to: target) == .installed { ready?(); return }; try? await Task.sleep(for: .seconds(5)) } }
    }

    private struct Asker: View {
        let source: Locale.Language, target: Locale.Language, done: (Bool) -> Void
        var body: some View {
            Color.clear.translationTask(source: source, target: target) { session in
                do { try await session.prepareTranslation(); done(true) } catch { done(false) }
            }
        }
    }
}
