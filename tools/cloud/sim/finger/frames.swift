// 録画から、見たいところを1コマずつ取り出し、時刻を付けて1枚に並べる。
// 使い方: swiftc -O frames.swift -o frames; frames 録画.mp4 出す場所 合図の時刻 "名前|始まりの時刻|長さ|間隔" …
// 合図は、アプリが画面いっぱいに一瞬だけ出す桃色(App/Deck.swift の stamp)。録画の時計と本物の時計を、これで合わせる
import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
// 1コマは、画面の上のほう(引いて動くところ)と、いちばん下(動いてはいけないメニュー)だけを、大きめに切り取る
let a = CommandLine.arguments, W = 302, H = 656, upper = 290, lower = 76, sync = Double(a[3])!
struct Want { let name: String, from, len, step: Double; var shots: [(Double, CGImage)] = [] }
var wants = a.dropFirst(4).map { s -> Want in let p = s.split(separator: "|").map(String.init); return Want(name: p[0], from: Double(p[1])!, len: Double(p[2])!, step: Double(p[3])!) }
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1])); let gate = DispatchSemaphore(value: 0); var track: AVAssetTrack?
Task { track = try? await asset.loadTracks(withMediaType: .video).first; gate.signal() }; gate.wait(); guard let track else { print("録画を読めません"); exit(1) }
let reader = try AVAssetReader(asset: asset), out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
out.alwaysCopiesSampleData = false; reader.add(out); reader.startReading()
let rgb = CGColorSpaceCreateDeviceRGB(), info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
var zero: Double?, count = 0, last: (Double, CGImage)?
func image(_ b: CVPixelBuffer) -> CGImage? {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    return CGContext(data: CVPixelBufferGetBaseAddress(b), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: rgb, bitmapInfo: info)?.makeImage()
}
func pink(_ b: CVPixelBuffer) -> Bool {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let q = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), r = CVPixelBufferGetBytesPerRow(b)
    return [(0.5, 0.3), (0.3, 0.5), (0.7, 0.7)].allSatisfy { x, y in let o = Int(Double(H) * y) * r + Int(Double(W) * x) * 4; return q[o] > 200 && q[o + 1] < 70 && q[o + 2] > 200 }
}
while let s = out.copyNextSampleBuffer() {
    guard let b = CMSampleBufferGetImageBuffer(s) else { continue }; let t = CMSampleBufferGetPresentationTimeStamp(s).seconds; count += 1
    if zero == nil { if pink(b) { zero = t; print(String(format: "合図は録画の%.2f秒", t)) } else { continue } }
    let now = sync + t - zero!; var img: CGImage?
    for i in wants.indices where now >= wants[i].from - 0.02 && now <= wants[i].from + wants[i].len {
        if let l = wants[i].shots.last, now - l.0 < wants[i].step - 0.004 { continue }
        if wants[i].shots.isEmpty, let l = last { wants[i].shots.append(l) }   // 動きがない間はコマが来ないので、直前の絵も入れる
        if img == nil { img = image(b) }; if let img { wants[i].shots.append((now, img)) }
    }
    if wants.contains(where: { now < $0.from && now > $0.from - 3 }), let i = image(b) { last = (now, i) } else { last = nil }
}
print("コマ \(count)"); if zero == nil { print("合図が見つかりません"); exit(1) }
for w in wants {
    guard !w.shots.isEmpty else { print("コマなし", w.name); continue }; let n = min(w.shots.count, 60), cols = min(10, n), rows = (n + cols - 1) / cols, g = 4, top = 18, tall = upper + g + lower
    let c = CGContext(data: nil, width: cols * (W + g), height: rows * (tall + top + g), bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: info)!; c.setFillColor(CGColor(gray: 0.15, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
    for (i, s) in w.shots.prefix(n).enumerated() {
        let x = i % cols * (W + g), y = c.height - (i / cols + 1) * (tall + top + g)
        if let u = s.1.cropping(to: CGRect(x: 0, y: 0, width: W, height: upper)), let d = s.1.cropping(to: CGRect(x: 0, y: H - lower, width: W, height: lower)) { c.draw(u, in: CGRect(x: x, y: y + lower + g, width: W, height: upper)); c.draw(d, in: CGRect(x: x, y: y, width: W, height: lower)) }
        let f = CTFontCreateWithName("Menlo" as CFString, 14, nil), l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, String(format: "%.0fms", (s.0 - w.from) * 1000) as CFString, [kCTFontAttributeName: f, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1)] as CFDictionary)!)
        c.textPosition = CGPoint(x: x + 4, y: y + tall + 4); CTLineDraw(l, c)
    }
    let u = URL(fileURLWithPath: a[2]).appendingPathComponent(w.name + ".jpg"); if let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.jpeg.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary); CGImageDestinationFinalize(d) }
    print("\(w.name) \(n)コマ")
}
