import Foundation
import CoreGraphics
import CoreText
import ImageIO
import Vision
import VisionKit

/// 画像の文字を iPhone の中だけで読む。同時に3枚まで(多いとスクロールが引っかかるため)。画像も文字も保存しない。
actor TextReader {
    static let shared = TextReader()
    // 順番の枠は、YouTubeのサムネ(true)と、ほか(false)で分ける。同じ枠だと、YouTubeの読み残しが縦書きの読み取りを待つあいだ、Xの絵まで待たされた
    private var running: [Bool: Int] = [:], waiting: [Bool: [(site: String?, go: CheckedContinuation<Void, Never>)]] = [:], shown = "instagram"   // shown: いま見ているサイト。その絵を、先に開いてある隣のサイトの絵より先に読む
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 10; c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()
    static func allowed(_ u: URL) -> Bool { u.host.map { h in hosts.contains(where: h.hasSuffix) } ?? false }
    private static let hosts = [".cdninstagram.com", ".fbcdn.net", "i.ytimg.com", "pbs.twimg.com"], maxBytes = 15_000_000

    struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    /// 絵の見分け方。YouTubeのサムネは、どの動画でもファイル名が同じ(mqdefault.jpg)なので、動画の番号まで見る。
    /// 前はファイル名だけを見ていて、最初の1枚の結果を全部の動画に使い回していた(サムネの「殺す」が消えなかった原因)
    static func key(_ u: URL) -> String { u.host?.hasSuffix("ytimg.com") == true ? u.path : u.lastPathComponent }
    /// 拡張機能からは小さいサムネ(320×180)で頼まれる。字がつぶれて読めないので、大きい絵から順に試す
    static func sizes(_ u: URL) -> [URL] {
        guard u.host?.hasSuffix("ytimg.com") == true, u.lastPathComponent == "mqdefault.jpg" else { return [u] }
        return ["hq720.jpg", "hqdefault.jpg", "mqdefault.jpg"].map { u.deletingLastPathComponent().appendingPathComponent($0) }
    }
    /// 同じ絵は、大きさ違いのURLでも1回しか読まない
    private var done: [String: Task<[[String: Any]], Error>] = [:], order: [String] = []
    #if DEBUG
    /// 文字を読まない(-finger と -noread)。模擬機の文字認識はとても重く、動きや重さを測るじゃまになるため
    private static let idle = !Set(ProcessInfo.processInfo.arguments).isDisjoint(with: ["-finger", "-ready", "-noread"])
    #endif
    func read(_ url: URL) async throws -> [[String: Any]] {
        #if DEBUG
        if Self.idle { return [] }
        #endif
        guard url.scheme == "https" else { return try await load(url) }
        let k = Self.key(url)
        if let t = done[k] { return try await t.value }
        let t = Task { try await load(url) }; done[k] = t; order.append(k)
        if order.count > 400 { done[order.removeFirst()] = nil }
        do {
            let r = try await t.value
            if half(url) { done[k] = nil; order.removeAll { $0 == k } }   // 縦書きをまだ見ていない絵は、覚えずに、次に頼まれたとき読み直す
            return r
        } catch { done[k] = nil; order.removeAll { $0 == k }; throw error }
    }
    /// 縦書きをまだ見ていない絵(ふつうの読み方だけで返した)。縦書きを読めるまで「問題なし」とは言い切らず、画面のほうが少しあとでもう一度頼んでくる(tools/build_ext.py の readAgain)。
    /// 読んでいる最中にアプリを離れると、戻ったときに時間切れになるので、実機でも起きる。
    /// late は本当に時間切れになった回数。3回だめだった絵は、もう縦書きには頼まない(1回に12秒かかる)。用意の途中や、休んでいるあいだに頼まれた分は数えない。
    /// 前は、それも数えていたので、休んでいるあいだに3回を使い切り、一度も読まないまま「問題なし」として7日も覚えていた。
    /// flat はそのとき読めた行。読み直すときに使い回す(込み合って時間切れになったのに、同じ重い仕事を足さないため)
    private var short: [String: (late: Int, flat: [[String: Any]])] = [:]
    func half(_ url: URL) -> Bool { short[Self.key(url)] != nil }
    /// 縦書きを読む用意がまだ終わっていないだけの絵(時間切れとは違い、待てば読める)。画面のほうは、用意が終わるのを待って読み直す(tools/build_ext.py の readLater)。
    /// 前は、時間切れと同じ扱いで、3分半ほどで読み直しをやめていた。用意がそれより長くかかると、縦書きの絵が出たままになった(試験 #368 では、iOS 27の模擬機で11分半)
    func soon(_ url: URL) async -> Bool { guard half(url) else { return false }; return await Live.late }
    /// 記録に残すひとこと(用意にかかった秒数)
    static var log: ((String) -> Void)?
    private static var told: [String: Int] = [:], sums: [String: (n: Int, all: Double)] = [:], tell = NSLock()
    /// 1枚にかかった秒数。最初の3枚と、3秒より長くかかったときだけ残す(記録があふれないように、12回まで)
    static func took(_ n: String, _ t: Date, _ more: String = "") {
        let s = Date().timeIntervalSince(t); tell.lock(); let k = told[n, default: 0], yes = k < 3 || (s > 3 && k < 12); if yes { told[n] = k + 1 }; let was = sums[n] ?? (n: 0, all: 0.0); sums[n] = (was.n + 1, was.all + s); tell.unlock()
        if yes { log?(String(format: "%@ %.1f秒%@", n, s, more)) }
    }
    /// 前に出してから、何回読んで、あわせて何秒かかったか(重さのうち、文字を読む分がどのくらいかを見るため。App/Trail.swift の「様子」の行に出る)
    static func tally() -> String {
        tell.lock(); let all = sums; sums = [:]; tell.unlock(); var o = ""
        for n in all.keys.sorted() { if let v = all[n] { o += String(format: " %@%d回%.1f秒", n, v.n, v.all) } }; return o
    }

    // MARK: 動いているあいだは読まない
    /// 一覧が最後に動いた時刻と、指が最後に触れた時刻(App/Pull.swift・App/Nap.swift・App/Deck.swift が書く)。
    /// 文字認識は、画面を描くのと同じ計算機を使うので、送っている最中に重なるとコマが落ちる。そこで、1枚読み始める前に、いつも動きが止まるのを待つ。
    /// 前は、止まっているあいだに頼まれた3枚を、次に送り始めても読み続けていた。ビルド413からは、Xの絵も2つの読み方で読むので、重なる時間が倍以上になっていた(2026-12-29の「Xスクロールするとカクカクする」)
    static func stir() { stirred = ProcessInfo.processInfo.systemUptime }
    private static var stirred = -1000.0
    private static func wait(_ since: Double) -> Bool { let n = ProcessInfo.processInfo.systemUptime; return n - stirred < 0.25 && n - since < 3 }   // ずっと送り続けているときも、3秒に1枚は読む(絵が、いつまでも灰色のままにならないように)
    private static func still() { let t = ProcessInfo.processInfo.systemUptime; while wait(t) { Thread.sleep(forTimeInterval: 0.04) } }   // 文字認識の列の中で待つ
    fileprivate static func calm() async { let t = ProcessInfo.processInfo.systemUptime; while wait(t) { try? await Task.sleep(for: .milliseconds(40)) } }
    #if DEBUG
    static func debugCalm() async -> Double { let t = ProcessInfo.processInfo.systemUptime; await calm(); return ProcessInfo.processInfo.systemUptime - t }   // 読み始めるまで、何秒待ったか
    #endif

    /// 文字認識は、専用の1本の列で順に行う。ふつうの Task の中でいくつも同時に動かすと、文字認識どうしが待ち合って止まり、
    /// 同じ場所で動く「このページを開いてよいか」の返事まで止まって、XもYouTubeも開かなくなることがあった
    private static let lane = DispatchQueue(label: "read", qos: .utility), tube = DispatchQueue(label: "read-tube", qos: .utility)   // YouTubeのサムネだけは別の列
    fileprivate static func inLane<T>(on q: DispatchQueue? = nil, _ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { k in (q ?? tube).async { k.resume(with: Result { try autoreleasepool { try f() } }) } }
    }
    /// 最初の1回は文字認識の準備に時間がかかるので、起動したらすぐ、字を書いた絵で済ませておく(白い絵では、字を読む部分が用意されない)
    nonisolated func warmUp() {
        #if DEBUG
        if Self.idle { return }
        #endif
        Task { @MainActor in Live.begin() }
        Self.lane.async {
            let t = Date(); guard let c = CGContext(data: nil, width: 640, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 640, height: 160)); c.textPosition = CGPoint(x: 30, y: 55)
            let f = CTFontCreateWithName("HiraginoSans-W6" as CFString, 60, nil)
            if let a = CFAttributedStringCreate(nil, "今日の天気 abc" as CFString, [kCTFontAttributeName: f] as CFDictionary) { CTLineDraw(CTLineCreateWithAttributedString(a), c) }
            guard let img = c.makeImage() else { return }
            _ = try? Self.recognize(img); let s = Date().timeIntervalSince(t)
            Task { @MainActor in Self.log?(String(format: "文字認識の用意%.1f秒", s)); await Live.warm(img) }
        }
    }

    /// 見ていないサイトの画像は、そのサイトへ戻るまで読まない(動画を見ている裏で読み続けると、動画が重くなる)
    private var rest: Set<String> = [], parked: [(site: String, go: CheckedContinuation<Void, Never>)] = []
    /// also: 裏で開いている最中のサイト。最初に見える絵だけは、写しを取る前に読んでおく
    func only(_ site: Int, _ also: Int = -1) { let a = ["youtube", "instagram", "x"]; if a.indices.contains(site) { shown = a[site] }; rest = Set(a.enumerated().filter { $0.element != shown && $0.offset != also }.map(\.element)); free() }
    /// アプリを離れているあいだは読まない。裏で重い計算を続けると、iPhoneにアプリごと終わらされることがある(動画の音を流しているときは、裏でもアプリが動き続ける)
    private var away = false
    func sleep(_ yes: Bool) { away = yes; free() }
    private func free() { guard !away else { return }; let go = parked.filter { !rest.contains($0.site) }; parked.removeAll { !rest.contains($0.site) }; for p in go { p.go.resume() } }
    private func awake() async { while away { await withCheckedContinuation { parked.append(("", $0)) } } }
    private static func site(_ u: URL) -> String? { u.host.map { $0.hasSuffix("ytimg.com") ? "youtube" : $0.hasSuffix("twimg.com") ? "x" : "instagram" } }

    private func leave(_ t: Bool) { let w = waiting[t, default: []]; if w.isEmpty { running[t, default: 1] -= 1 } else { waiting[t]!.remove(at: w.firstIndex { $0.site == shown } ?? 0).go.resume() } }
    private func fetch(_ u: URL) async -> Data? { guard let (d, r) = try? await session.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200, d.count < Self.maxBytes else { return nil }; return d }
    private func load(_ url: URL) async throws -> [[String: Any]] {
        let k = Self.key(url), was = short[k]; if let was { if was.late >= 3 { return was.flat }; if await Live.late { return was.flat } }   // 何度も時間切れになった絵と、縦書きを読む用意がまだの絵は、取りにも行かない
        // 順番が来たときにもう見ていないサイトなら、順番をゆずって待つ(YouTubeの読み残しが、開いたばかりのXの絵より先に読まれないように)
        let tube = url.host?.hasSuffix("ytimg.com") == true
        while true {
            await awake()
            if let s = Self.site(url), rest.contains(s) { await withCheckedContinuation { parked.append((s, $0)) }; continue }
            if running[tube, default: 0] >= 3 { await withCheckedContinuation { waiting[tube, default: []].append((Self.site(url), $0)) } } else { running[tube, default: 0] += 1 }
            if away { leave(tube); continue }; if let s = Self.site(url), rest.contains(s) { leave(tube); continue }
            break
        }
        defer { leave(tube) }
        // 大きい絵と小さい絵は、同時に取りに行って、同時に読む。順番にすると、1枚ごとの待ち時間がそのまま足し算になる
        let sizes = Self.sizes(url), side = tube && sizes.count > 1 && was == nil ? Task { await fetch(url) } : nil
        let data: Data
        if url.scheme == "data", let i = url.absoluteString.firstIndex(of: ","), let d = Data(base64Encoded: String(url.absoluteString[url.absoluteString.index(after: i)...])) { data = d }
        else if url.scheme == "https", let h = url.host, Self.hosts.contains(where: h.hasSuffix) {
            var got: Data?
            for u in sizes { if let d = await fetch(u) { got = d; break } }
            guard let got else { throw Failure("画像を取れません") }; data = got
        } else { throw Failure("読めない場所の画像です") }
        // どの絵も、2つの読み方で同時に読んで、合わせる。写真の中の文字を選べる機能(テキスト認識表示)は、縦書きも読める。ふつうの文字認識は、縦書きを1文字も読めない。
        // 前は、縦書きを読むのはYouTubeのサムネだけで、インスタの筆文字の「いじめるヤツって…クズが」が、そのまま出ていた(2026-12-29の「なかなかエグい投稿がフィルターされてない」)
        await awake()
        let flat = Task { () -> [[String: Any]] in
            if let was { return was.flat }
            guard tube else { return try await Self.inLane(on: Self.lane) { try Self.recognize(data, 1280) } }
            // サムネの飾り文字は、大きい絵でだけ読める字と、小さい絵でだけ読める字がある(「ぶっ殺す」が、大きいと「ぶつます」になるなど)。
            // 小さい絵は、縮めて作るとYouTubeの小さい絵と少し違い、読めない字が出る。頼まれた小さい絵そのものを取って読む
            let d = await side?.value ?? data; return try await Self.inLane { try Self.recognize(d, 320) }
        }
        let got = await Live.read(data), big = got.lines; await awake()
        var lines = try await flat.value
        if tube, big == nil, was == nil { lines = try await Self.inLane { try Self.recognize(data, 1280) } + lines }   // 使えない機種や、返事が無いときは、大きい絵もふつうの文字認識で読む
        if big == nil, await Live.works { if short.count > 300, let x = short.keys.first(where: { $0 != k }) { short[x] = nil }; short[k] = ((was?.late ?? 0) + (got.tried ? 1 : 0), lines) } else { short[k] = nil }
        if tube { return (big ?? []) + lines }
        // 同じ行が2回入ると、文が長いと見られて判定がゆるくなるので、もう読めている行は足さない
        let have = lines.map(Self.bare).joined(); return lines + (big ?? []).filter { !have.contains(Self.bare($0)) }
    }
    private static func bare(_ l: [String: Any]) -> String { (l["text"] as? String ?? "").filter { !$0.isWhitespace } }

    fileprivate static func open(_ data: Data, _ most: Int) throws -> CGImage {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most]
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { throw Failure("画像を開けません") }
        return img
    }
    private static func recognize(_ data: Data, _ most: Int) throws -> [[String: Any]] {
        try recognize(try open(data, most))
    }
    private static func recognize(_ img: CGImage) throws -> [[String: Any]] {
        still(); let t = Date(); defer { took("文字を読む", t) }; let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: img).perform([q])
        return (q.results ?? []).compactMap { l in l.topCandidates(1).first.map { ["text": $0.string, "confidence": Double($0.confidence)] } }
    }
}

/// 写真の中の文字を選べる機能(テキスト認識表示)で読む。縦書きも読める。読むのは iPhone の中だけ
@MainActor enum Live {
    private static let analyzer = ImageAnalyzer()
    static var works: Bool { ImageAnalyzer.isSupported }
    // 最初の用意に、数秒から数分かかることがある(模擬機では約3分)。用意のあいだは、起動から15秒までなら待ち、そのあとは待たずにふつうの読み方だけで返す
    private static var patience = Date.distantPast, warming = false
    /// 本体がとても熱い(4段階のいちばん上)か。iPhoneが自分で動きを遅くしているので、重い読み方は、冷めるまで頼まない。
    /// 2026-12-30に届いた記録では、この熱さのとき1枚を読むのに30秒かかり、iPhone全体が「あり得ないほど重い」状態だった。読み残した絵は、冷めてから読み直す(tools/build_ext.py の readLater)
    nonisolated static var hot: Bool { ProcessInfo.processInfo.thermalState == .critical }
    static var late: Bool { warming || hot }   // まだ読めない(用意ができていない・熱すぎる)
    static func begin() { guard works else { return }; warming = true; patience = Date().addingTimeInterval(15) }
    /// 用意は途中でやめない(時間切れで取り消すと、いつまでも用意が終わらないため)
    static func warm(_ img: CGImage) async {
        guard warming else { return }; let t = Date(), r = await once(img, nil); warming = false
        TextReader.log?(String(format: "縦書きの用意%.1f秒%@", Date().timeIntervalSince(t), r == nil ? " 失敗" : ""))
    }
    /// 読めた行。使えないとき、用意ができていないとき、返事が無いときは nil。tried は、本当に頼んでみたか(用意の途中や、休んでいるあいだなら false)
    struct Got { let lines: [[String: Any]]?, tried: Bool }
    /// 1枚ずつ順に読む。まとめて頼むと、中で順番待ちになった分まで「返事が無い」と数えてしまい、縦書きを読みのがした
    static func read(_ data: Data) async -> Got {
        guard works, !hot else { return Got(lines: nil, tried: !works) }; guard let img = try? await TextReader.inLane({ try TextReader.open(data, 1280) }) else { return Got(lines: nil, tried: true) }
        #if DEBUG
        if debugMiss { let h = data.hashValue; if missed.insert(h).inserted { return Got(lines: nil, tried: true) } }
        #endif
        while warming { if Date() > patience { return Got(lines: nil, tried: false) }; try? await Task.sleep(for: .milliseconds(100)) }
        if busy { await withCheckedContinuation { line.append($0) } } else { busy = true }
        defer { if line.isEmpty { busy = false } else { line.removeFirst().resume() } }
        guard Date() >= quiet, !hot else { return Got(lines: nil, tried: false) }; await TextReader.calm()
        let t = Date(), r = await once(img, 12); TextReader.took("縦書きも読む", t, r == nil ? " 時間切れ" : "")
        #if DEBUG
        debugTimes.append(String(format: "%.1f", Date().timeIntervalSince(t)) + (r == nil ? "x" : ""))
        #endif
        if r != nil { misses = 0 } else { misses += 1; if misses >= 3 { misses = 0; quiet = Date().addingTimeInterval(60) } }   // 3枚続けてだめなら、1分は頼まない(1枚ごとに12秒待たされるため)。前は2分で、込んでいるあいだに頼まれた絵を読み直すまでが長すぎた(試験 #318)
        return Got(lines: r, tried: true)
    }
    #if DEBUG
    static var debugTimes: [String] = []   // 1枚ごとの秒数。xは、時間切れか失敗
    static var debugMiss = false; private static var missed = Set<Int>()   // debugMiss: どの絵も、1回目は時間切れになったことにする
    #endif
    private static var busy = false, line: [CheckedContinuation<Void, Never>] = [], misses = 0, quiet = Date.distantPast
    private static func once(_ img: CGImage, _ most: Double?) async -> [[String: Any]]? {
        var c = ImageAnalyzer.Configuration([.text]); c.locales = ["ja-JP", "en-US"]
        return await withCheckedContinuation { k in
            var open = true
            func end(_ r: [[String: Any]]?) { if open { open = false; k.resume(returning: r) } }
            let t = Task { @MainActor in
                let r = try? await analyzer.analyze(img, orientation: .up, configuration: c)
                end(r.map { $0.transcript.split(separator: "\n").map { ["text": String($0), "confidence": 0.5] } })
            }
            if let most { Task { @MainActor in try? await Task.sleep(for: .seconds(most)); if open { t.cancel(); end(nil) } } }
        }
    }
}
