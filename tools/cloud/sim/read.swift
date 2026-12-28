// サムネの絵の文字を、本物の文字認識(Vision)がどう読むかを書き出す(GitHubのMacで動かす試験)。
// 使い方: swiftc -parse-as-library read.swift ../../../App/TextReader.swift -o read; ./read 番号の一覧.txt 出力.json   絵の大きさごとに、行・場所・自信・候補3つを残す
import Foundation
import Vision
import ImageIO
import CoreGraphics

@main struct Read {
static let ids = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
static func get(_ id: String, _ n: String) -> Data? {
    var r: Data?; let s = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URL(string: "https://i.ytimg.com/vi/\(id)/\(n).jpg")!) { d, q, _ in if (q as? HTTPURLResponse)?.statusCode == 200 { r = d }; s.signal() }.resume(); s.wait(); return r
}
static func box(_ b: CGRect) -> [Double] { [b.minX, 1 - b.maxY, b.width, b.height].map { (Double($0) * 1000).rounded() / 1000 } }   // 左・上・幅・高さ
static func read(_ d: Data) -> [String: Any] {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return [:] }
    let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
    let t = Date(); try? VNImageRequestHandler(cgImage: img).perform([q]); let ms = Int(Date().timeIntervalSince(t) * 1000)
    let c = VNDetectTextRectanglesRequest(); c.reportCharacterBoxes = true; try? VNImageRequestHandler(cgImage: img).perform([c])
    let lines: [[String: Any]] = (q.results ?? []).map { l in ["b": box(l.boundingBox), "c": l.topCandidates(3).map { [$0.string, (Double($0.confidence) * 100).rounded() / 100] as [Any] }] }
    let rects: [[String: Any]] = (c.results ?? []).map { l in ["b": box(l.boundingBox), "n": l.characterBoxes?.count ?? 0] }
    return ["w": img.width, "h": img.height, "ms": ms, "lines": lines, "rects": rects]
}
static func main() async {
    let out = Store(), all = ids
    DispatchQueue.concurrentPerform(iterations: all.count) { i in autoreleasepool {
        var o: [String: Any] = [:]; let id = all[i]
        if let d = get(id, "mqdefault") { o["mq"] = read(d) }
        if let d = get(id, "hq720") ?? get(id, "hqdefault") { o["hq"] = read(d) }
        out.put(id, o)
    } }
    // アプリの読み取り(App/TextReader.swift)を、拡張機能から頼まれるのと同じ形で通す
    await withTaskGroup(of: Void.self) { g in for id in all { g.addTask {
        let t = Date(), r = (try? await TextReader.shared.read(URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")!)) ?? [["text": "(読めず)", "confidence": 0.0]]
        out.add(id, "app", ["lines": r, "ms": Int(Date().timeIntervalSince(t) * 1000)])
    } } }
    try! JSONSerialization.data(withJSONObject: out.all, options: [.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2])); print("読んだ絵 \(out.all.count)本")
}
}
final class Store: @unchecked Sendable {
    private let lock = NSLock(); private(set) var all: [String: [String: Any]] = [:]
    func put(_ k: String, _ v: [String: Any]) { lock.lock(); all[k] = v; lock.unlock() }
    func add(_ k: String, _ n: String, _ v: Any) { lock.lock(); all[k, default: [:]][n] = v; lock.unlock() }
}
