// サムネの絵の文字を、本物の文字認識(Vision)がどう読むかを書き出す(GitHubのMacで動かす試験)。
// 使い方: swift read.swift 番号の一覧.txt 出力.json   絵の大きさごとに、行・場所・自信・候補3つを残す
import Foundation
import Vision
import ImageIO
import CoreGraphics

let ids = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
func get(_ id: String, _ n: String) -> Data? {
    var r: Data?; let s = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URL(string: "https://i.ytimg.com/vi/\(id)/\(n).jpg")!) { d, q, _ in if (q as? HTTPURLResponse)?.statusCode == 200 { r = d }; s.signal() }.resume(); s.wait(); return r
}
func box(_ b: CGRect) -> [Double] { [b.minX, 1 - b.maxY, b.width, b.height].map { (Double($0) * 1000).rounded() / 1000 } }   // 左・上・幅・高さ
func read(_ d: Data) -> [String: Any] {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return [:] }
    let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["ja-JP", "en-US"]; q.usesLanguageCorrection = true
    let t = Date(); try? VNImageRequestHandler(cgImage: img).perform([q]); let ms = Int(Date().timeIntervalSince(t) * 1000)
    let c = VNDetectTextRectanglesRequest(); c.reportCharacterBoxes = true; try? VNImageRequestHandler(cgImage: img).perform([c])
    let lines: [[String: Any]] = (q.results ?? []).map { l in ["b": box(l.boundingBox), "c": l.topCandidates(3).map { [$0.string, (Double($0.confidence) * 100).rounded() / 100] as [Any] }] }
    let rects: [[String: Any]] = (c.results ?? []).map { l in ["b": box(l.boundingBox), "n": l.characterBoxes?.count ?? 0] }
    return ["w": img.width, "h": img.height, "ms": ms, "lines": lines, "rects": rects]
}
var out: [String: Any] = [:]; let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: ids.count) { i in autoreleasepool {
    var o: [String: Any] = [:]; let id = ids[i]
    if let d = get(id, "mqdefault") { o["mq"] = read(d) }
    if let d = get(id, "hq720") ?? get(id, "sddefault") ?? get(id, "hqdefault") { o["hq"] = read(d) }
    lock.lock(); out[id] = o; lock.unlock()
} }
try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2])); print("読んだ絵 \(out.count)本")
