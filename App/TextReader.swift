import Foundation
import CoreGraphics
import ImageIO
import Vision
import VisionKit

/// 画像の文字を iPhone の中だけで読む。同時に3枚まで(多いとスクロールが引っかかるため)。画像も文字も保存しない。
actor TextReader {
    static let shared = TextReader()
    private var running = 0, waiting: [CheckedContinuation<Void, Never>] = []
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
    func read(_ url: URL) async throws -> [[String: Any]] {
        guard url.scheme == "https" else { return try await load(url) }
        let k = Self.key(url)
        if let t = done[k] { return try await t.value }
        let t = Task { try await load(url) }; done[k] = t; order.append(k)
        if order.count > 400 { done[order.removeFirst()] = nil }
        do { return try await t.value } catch { done[k] = nil; order.removeAll { $0 == k }; throw error }
    }

    /// 文字認識は、専用の1本の列で順に行う。ふつうの Task の中でいくつも同時に動かすと、文字認識どうしが待ち合って止まり、
    /// 同じ場所で動く「このページを開いてよいか」の返事まで止まって、XもYouTubeも開かなくなることがあった
    private static let lane = DispatchQueue(label: "read", qos: .utility)
    fileprivate static func inLane<T>(_ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { k in lane.async { k.resume(with: Result { try autoreleasepool { try f() } }) } }
    }
    /// 最初の1回は文字認識の準備に数秒かかるので、起動したらすぐ白い絵で済ませておく
    nonisolated func warmUp() {
        Self.lane.async {
            let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            guard let img = c?.makeImage() else { return }
            let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: img).perform([q])
            // テキスト認識表示も、最初の1回は用意に時間がかかる。画面が出たあとに、同じ白い絵で済ませておく
            let d = NSMutableData(); guard let o = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil) else { return }; CGImageDestinationAddImage(o, img, nil); CGImageDestinationFinalize(o); let png = d as Data
            Task { @MainActor in try? await Task.sleep(for: .seconds(3)); _ = await Live.read(png) }
        }
    }

    /// 見ていないサイトの画像は、そのサイトへ戻るまで読まない(動画を見ている裏で読み続けると、動画が重くなる)
    private var rest: Set<String> = [], parked: [(site: String, go: CheckedContinuation<Void, Never>)] = []
    func only(_ site: Int) { rest = Set(["youtube", "instagram", "x"].enumerated().filter { $0.offset != site }.map(\.element)); free() }
    /// アプリを離れているあいだは読まない。裏で重い計算を続けると、iPhoneにアプリごと終わらされることがある(動画の音を流しているときは、裏でもアプリが動き続ける)
    private var away = false
    func sleep(_ yes: Bool) { away = yes; free() }
    private func free() { guard !away else { return }; let go = parked.filter { !rest.contains($0.site) }; parked.removeAll { !rest.contains($0.site) }; for p in go { p.go.resume() } }
    private func awake() async { while away { await withCheckedContinuation { parked.append(("", $0)) } } }
    private static func site(_ u: URL) -> String? { u.host.map { $0.hasSuffix("ytimg.com") ? "youtube" : $0.hasSuffix("twimg.com") ? "x" : "instagram" } }

    private func leave() { if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() } }
    private func load(_ url: URL) async throws -> [[String: Any]] {
        // 順番が来たときにもう見ていないサイトなら、順番をゆずって待つ(YouTubeの読み残しが、開いたばかりのXの絵より先に読まれないように)
        while true {
            await awake()
            if let s = Self.site(url), rest.contains(s) { await withCheckedContinuation { parked.append((s, $0)) }; continue }
            if running >= 3 { await withCheckedContinuation { waiting.append($0) } } else { running += 1 }
            if away { leave(); continue }; if let s = Self.site(url), rest.contains(s) { leave(); continue }
            break
        }
        defer { leave() }
        let data: Data
        if url.scheme == "data", let i = url.absoluteString.firstIndex(of: ","), let d = Data(base64Encoded: String(url.absoluteString[url.absoluteString.index(after: i)...])) { data = d }
        else if url.scheme == "https", let h = url.host, Self.hosts.contains(where: h.hasSuffix) {
            var got: Data?
            for u in Self.sizes(url) { let (d, r) = try await session.data(from: u); if (r as? HTTPURLResponse)?.statusCode == 200, d.count < Self.maxBytes { got = d; break } }
            guard let got else { throw Failure("画像を取れません") }; data = got
        } else { throw Failure("読めない場所の画像です") }
        // サムネの飾り文字は、大きい絵でだけ読める字と、小さい絵でだけ読める字がある(「ぶっ殺す」が、大きいと「ぶつます」になるなど)。両方読んで、合わせる
        // 大きい絵は、写真の中の文字を選べる機能(テキスト認識表示)と同じ読み方で読む。ふつうの文字認識は、縦書きの「明日殺す」などを1文字も読めないため。
        // 使えない機種や、返事が無いときは、ふつうの文字認識で読む
        await awake(); guard url.host?.hasSuffix("ytimg.com") == true else { return try await Self.inLane { try Self.recognize(data, 1280) } }
        let big = await Live.read(data); await awake()
        // 小さい絵は、縮めて作るとYouTubeの小さい絵と少し違い、読めない字が出る(「ぶっ殺す」など)。頼まれた小さい絵そのものを取って読む
        var small = data
        if let (d, r) = try? await session.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200, d.count < Self.maxBytes { small = d }
        let little = small
        return (big ?? []) + (try await Self.inLane { try (big == nil ? Self.recognize(data, 1280) : []) + Self.recognize(little, 320) })
    }

    fileprivate static func open(_ data: Data, _ most: Int) throws -> CGImage {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most]
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { throw Failure("画像を開けません") }
        return img
    }
    private static func recognize(_ data: Data, _ most: Int) throws -> [[String: Any]] {
        let img = try open(data, most)
        let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: img).perform([q])
        return (q.results ?? []).compactMap { l in l.topCandidates(1).first.map { ["text": $0.string, "confidence": Double($0.confidence)] } }
    }
}

/// 写真の中の文字を選べる機能(テキスト認識表示)で読む。縦書きも読める。読むのは iPhone の中だけ
@MainActor enum Live {
    private static let analyzer = ImageAnalyzer()
    static var works: Bool { ImageAnalyzer.isSupported }
    /// 読めた行。使えないとき、返事が無いときは nil。
    /// 1枚ずつ順に読む。まとめて頼むと、中で順番待ちになった分まで「返事が無い」と数えてしまい、縦書きを読みのがした。間に合わなければ、もう1度だけ長く待つ
    static func read(_ data: Data) async -> [[String: Any]]? {
        guard works, Date() >= quiet, let img = try? await TextReader.inLane({ try TextReader.open(data, 1280) }) else { return nil }
        if busy { await withCheckedContinuation { line.append($0) } } else { busy = true }
        defer { if line.isEmpty { busy = false } else { line.removeFirst().resume() } }
        for most in [10.0, 20.0] {
            let t = Date(), r = await once(img, most)
            #if DEBUG
            debugTimes.append(String(format: "%.1f", Date().timeIntervalSince(t)) + (r == nil ? "x" : ""))
            #endif
            if let r { misses = 0; return r }
        }
        misses += 1; if misses >= 3 { misses = 0; quiet = Date().addingTimeInterval(120) }   // 3枚続けてだめなら、2分は頼まない(1枚ごとに30秒待たされるため)
        return nil
    }
    #if DEBUG
    static var debugTimes: [String] = []   // 1枚ごとの秒数。xは、時間切れか失敗
    #endif
    private static var busy = false, line: [CheckedContinuation<Void, Never>] = [], misses = 0, quiet = Date.distantPast
    private static func once(_ img: CGImage, _ most: Double) async -> [[String: Any]]? {
        var c = ImageAnalyzer.Configuration([.text]); c.locales = ["ja-JP", "en-US"]
        return await withCheckedContinuation { k in
            var open = true
            func end(_ r: [[String: Any]]?) { if open { open = false; k.resume(returning: r) } }
            let t = Task { @MainActor in
                let r = try? await analyzer.analyze(img, orientation: .up, configuration: c)
                end(r.map { $0.transcript.split(separator: "\n").map { ["text": String($0), "confidence": 0.5] } })
            }
            Task { @MainActor in try? await Task.sleep(for: .seconds(most)); if open { t.cancel(); end(nil) } }
        }
    }
}
