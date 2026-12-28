import Foundation
import CoreGraphics
import ImageIO
import Vision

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

    /// 最初の1回は文字認識の準備に数秒かかるので、起動したらすぐ白い絵で済ませておく
    nonisolated func warmUp() {
        Task.detached(priority: .userInitiated) {
            let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            guard let img = c?.makeImage() else { return }
            let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: img).perform([q])
        }
    }

    /// 見ていないサイトの画像は、そのサイトへ戻るまで読まない(動画を見ている裏で読み続けると、動画が重くなる)
    private var rest: Set<String> = [], parked: [(site: String, go: CheckedContinuation<Void, Never>)] = []
    func only(_ site: Int) {
        rest = Set(["youtube", "instagram", "x"].enumerated().filter { $0.offset != site }.map(\.element))
        let go = parked.filter { !rest.contains($0.site) }; parked.removeAll { !rest.contains($0.site) }; for p in go { p.go.resume() }
    }
    private static func site(_ u: URL) -> String? { u.host.map { $0.hasSuffix("ytimg.com") ? "youtube" : $0.hasSuffix("twimg.com") ? "x" : "instagram" } }

    private func load(_ url: URL) async throws -> [[String: Any]] {
        if let s = Self.site(url) { while rest.contains(s) { await withCheckedContinuation { parked.append((s, $0)) } } }
        if running >= 3 { await withCheckedContinuation { waiting.append($0) } } else { running += 1 }
        defer { if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() } }
        let data: Data
        if url.scheme == "data", let i = url.absoluteString.firstIndex(of: ","), let d = Data(base64Encoded: String(url.absoluteString[url.absoluteString.index(after: i)...])) { data = d }
        else if url.scheme == "https", let h = url.host, Self.hosts.contains(where: h.hasSuffix) {
            var got: Data?
            for u in Self.sizes(url) { let (d, r) = try await session.data(from: u); if (r as? HTTPURLResponse)?.statusCode == 200, d.count < Self.maxBytes { got = d; break } }
            guard let got else { throw Failure("画像を取れません") }; data = got
        } else { throw Failure("読めない場所の画像です") }
        // サムネの飾り文字は、大きい絵でだけ読める字と、小さい絵でだけ読める字がある(「ぶっ殺す」が、大きいと「ぶつます」になるなど)。両方読んで、合わせる
        let sizes = url.host?.hasSuffix("ytimg.com") == true ? [1280, 320] : [1280]
        return try await Task.detached(priority: .utility) { try sizes.flatMap { n in try autoreleasepool { try Self.recognize(data, n) } } }.value
    }

    private static func recognize(_ data: Data, _ most: Int) throws -> [[String: Any]] {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most]
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { throw Failure("画像を開けません") }
        let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: img).perform([q])
        return (q.results ?? []).compactMap { l in l.topCandidates(1).first.map { ["text": $0.string, "confidence": Double($0.confidence)] } }
    }
}
