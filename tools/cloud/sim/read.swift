// サムネの絵の文字を、本物の文字認識(Vision)がどう読むかを書き出す(GitHubのMacで動かす試験)。
// 使い方: swiftc -parse-as-library read.swift ../../../App/TextReader.swift -o read; ./read 番号の一覧.txt 出力.json   絵の大きさごとに、行・場所・自信・候補3つを残す
//         ./read 絵のフォルダ 出力.json   フォルダの中の絵(img/tate。縦書きの絵を自分で作ったもの)を、インスタやXの絵と同じ通り道で読む。結果の採点は read.js
import Foundation
import Vision
import VisionKit
import ImageIO
import CoreGraphics

@main struct Read {
static var folder: Bool { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: CommandLine.arguments[1], isDirectory: &d) && d.boolValue }
static let ids: [String] = folder ? [] : (try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)).split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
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
/// 「テキスト認識表示」(写真の中の文字を選べる機能)で読む。縦書きが読めるかを見る
@MainActor static func live(_ d: Data, _ a: ImageAnalyzer) async -> [String: Any] {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return ["err": "絵なし"] }
    var c = ImageAnalyzer.Configuration([.text]); c.locales = ["ja-JP", "en-US"]; let t = Date()
    do { let r = try await a.analyze(img, orientation: .up, configuration: c); return ["text": r.transcript, "ms": Int(Date().timeIntervalSince(t) * 1000)] } catch { return ["err": "\(error)"] }
}
@MainActor static func main() async {
    let an = ImageAnalyzer(); print("テキスト認識表示: 使える=\(ImageAnalyzer.isSupported) 言葉=\(ImageAnalyzer.supportedTextRecognitionLanguages)")
    // 1枚ずつ順に読む(まとめて読ませると、文字認識が互いを待って止まることがあった)。途中で止まっても、そこまでの結果が残る
    var out: [String: Any] = [:]; let t0 = Date()
    func keep() { try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2])) }
    if folder {
        TextReader.log = { print($0); fflush(stdout) }; TextReader.shared.warmUp(); let d = CommandLine.arguments[1]
        for f in try! FileManager.default.contentsOfDirectory(atPath: d).sorted() where f.hasSuffix(".jpg") {
            let b = try! Data(contentsOf: URL(fileURLWithPath: d + "/" + f)); var o: [String: Any] = [:]; autoreleasepool { o["hq"] = read(b) }; o["live"] = await live(b, an)
            let t = Date(), r = (try? await TextReader.shared.read(URL(string: "data:image/jpeg;base64," + b.base64EncodedString())!)) ?? [["text": "(読めず)", "confidence": 0.0]]
            o["app"] = ["lines": r, "ms": Int(Date().timeIntervalSince(t) * 1000)]; out[f] = o; keep()
        }
    }
    for id in ids {
        var o: [String: Any] = [:]
        autoreleasepool { if let d = get(id, "mqdefault") { o["mq"] = read(d) }; if let d = get(id, "hq720") ?? get(id, "hqdefault") { o["hq"] = read(d) } }
        if let d = get(id, "hq720") ?? get(id, "hqdefault") { o["live"] = await live(d, an) }
        // アプリの読み取り(App/TextReader.swift)を、拡張機能から頼まれるのと同じ形で通す
        let t = Date(), r = (try? await TextReader.shared.read(URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")!)) ?? [["text": "(読めず)", "confidence": 0.0]]
        o["app"] = ["lines": r, "ms": Int(Date().timeIntervalSince(t) * 1000)]; out[id] = o
        keep(); print("\(out.count)/\(ids.count) \(Int(Date().timeIntervalSince(t0)))秒"); fflush(stdout)
        if Date().timeIntervalSince(t0) > 420 { print("時間切れ"); break }
    }
}
}
