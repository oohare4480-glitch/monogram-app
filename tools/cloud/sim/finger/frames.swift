// 録画から、見たいところを1コマずつ取り出し、時刻を付けて1枚に並べる。一覧が何pt下がって見えているかも、絵そのものから測る
// (アプリの申告した数字だけでは、頼んだとおりに描かれたか分からない。#63では、数字は合格なのに、一覧が元の位置へ戻されていた)。
// 使い方: swiftc -O frames.swift -o frames; frames 録画.mp4 出す場所 録画中のどこかの時刻 "名前|始まりの時刻|長さ|間隔|比べる絵の時刻|一覧の上の端(pt)" …
// 測った結果は、1コマ1行で「見た目 名前 時刻 下がり ずれの大きさ 下の段の変わり方 上の段の変わり方」。judge.py が読む
// コマの時刻は、アプリが画面の上の端に1コマごとに出している白黒24マス(App/Deck.swift の ticked)を読んで決める。録画の時計は、忙しいMacでは0.3秒ほどずれることがあった(#87)
import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
// 1コマは、画面の上のほう(引いて動くところ)と、いちばん下(動いてはいけないメニュー)だけを、大きめに切り取る
let a = CommandLine.arguments, sync = Double(a[3])!
var W = 432, H = 940   // 録画を読む大きさ。GitHubのMacでは、大きさによっては2コマ目から読めないことがある(試験 #66の302×656)。読めなければ、下で小さくして読み直す
var pt: Double { 402.0 / Double(W) }   // 1画素が何ptか
let dw = 302, upper = 290, lower = 76, g = 4, tall = upper + g + lower   // 写真に並べるときの、1コマの幅・上の部分・下の部分・すき間・高さ
struct Want { let name: String, from, len, step, still, top, before: Double; var shots: [(Double, CGImage)] = [], rows: [(Double, [Float])] = [], base: [Float] = [], old: [Float] = [] }   // before・old: 引く前の絵(下のメニューのまわりに見える投稿は、読み直すと替わるので、前と後のどちらかと同じならよい)
let asked = a.dropFirst(4).map { s -> Want in let p = s.split(separator: "|").map(String.init); return Want(name: p[0], from: Double(p[1])!, len: Double(p[2])!, step: Double(p[3])!, still: p.count > 4 ? Double(p[4])! : 0, top: p.count > 5 ? Double(p[5])! : 115, before: p.count > 6 ? Double(p[6])! : 0) }
var wants = asked
/// 横1行ごとの明るさ。左の端から75%まで(右上は動く印があることがあるので見ない)
func rows(_ b: CVPixelBuffer) -> [Float] {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let q = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), r = CVPixelBufferGetBytesPerRow(b), n = W * 3 / 4
    return (0..<H).map { y in var s = 0; let o = y * r; for x in stride(from: 6, to: n, by: 2) { s += Int(q[o + x * 4 + 1]) }; return Float(s) / Float((n - 6) / 2) }
}
/// base とくらべて、top(pt)より下が何pt下がっているか。いちばん合う所を探し、両どなりの合い方から、1画素より細かく出す
func drop(_ now: [Float], _ base: [Float], _ from: Double) -> (Double, Float) {
    let top = Int(from / pt) + 1, end = H - Int(130 / pt); func gap(_ d: Int) -> Float { var s: Float = 0, k = 0; for y in top..<(end - max(0, d)) where y + d >= top { s += abs(now[y + d] - base[y]); k += 1 }; return s / Float(max(1, k)) }
    var best = 0, low = Float.infinity, all: [Int: Float] = [:]; for d in Int(-40 / pt)...Int(260 / pt) { let g = gap(d); all[d] = g; if g < low { low = g; best = d } }
    let l = all[best - 1] ?? low, r = all[best + 1] ?? low, w = l + r - 2 * low; return ((Double(best) + (w > 0.001 ? Double((l - r) / (2 * w)) : 0)) * pt, low)
}
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1])); let gate = DispatchSemaphore(value: 0); var track: AVAssetTrack?
Task { track = try? await asset.loadTracks(withMediaType: .video).first; gate.signal() }; gate.wait(); guard let track else { print("録画を読めません"); exit(1) }
let rgb = CGColorSpaceCreateDeviceRGB(), info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
var count = 0, last: (Double, CGImage)?, prior: (Double, [Float])?
/// 1コマのうち、上の部分と下の部分だけを、並べる大きさの1枚にする(全部のコマを大きいまま持つと、メモリが足りなくなる)
func image(_ b: CVPixelBuffer) -> CGImage? {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    guard let all = CGContext(data: CVPixelBufferGetBaseAddress(b), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: rgb, bitmapInfo: info)?.makeImage() else { return nil }
    guard let c = CGContext(data: nil, width: dw, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: info) else { return nil }
    let w = Double(W), h = Double(H), k = w / Double(dw), up = Double(upper) * k, lo = Double(lower) * k; c.setFillColor(CGColor(gray: 0.15, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: dw, height: tall))
    if let u = all.cropping(to: CGRect(x: 0, y: 0, width: w, height: up)) { c.draw(u, in: CGRect(x: 0, y: lower + g, width: dw, height: upper)) }
    if let d = all.cropping(to: CGRect(x: 0, y: h - lo, width: w, height: lo)) { c.draw(d, in: CGRect(x: 0, y: 0, width: dw, height: lower)) }
    return c.makeImage()
}
/// 白黒24マスの時計を読む。1マス10pt、左の端は120pt、上の端は2pt
func clock(_ b: CVPixelBuffer) -> Double? {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let q = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), r = CVPixelBufferGetBytesPerRow(b), y = Int(7 / pt); var v: [Int] = []
    for i in 0..<24 { let x = Int((125 + Double(i) * 10) / pt); var s = 0; for dy in -1...1 { for dx in -1...1 { s += Int(q[(y + dy) * r + (x + dx) * 4 + 1]) } }; s /= 9; if s >= 100, s <= 155 { return nil }; v.append(s) }
    guard v[0] > 155, v[1] < 100, v[23] > 155 else { return nil }; var c = 0; for i in 2..<22 { c = c << 1 | (v[i] > 128 ? 1 : 0) }
    guard (c.nonzeroBitCount & 1 == 1) == (v[22] > 128) else { return nil }; let s = Int(sync * 1000); var d = (c - (s & 0xFFFFF)) & 0xFFFFF; if d > 0x80000 { d -= 0x100000 }; return Double(s + d) / 1000
}
/// 1回目: コマごとの時刻だけを読む。アプリが忙しくて時計が止まっているコマは、録画の時計で進める
var times: [Double] = []
func tell(_ track: AVAssetTrack) -> Bool {
guard let reader = try? AVAssetReader(asset: asset) else { return false }; let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
out.alwaysCopiesSampleData = false; reader.add(out); reader.startReading(); times = []; var had = 0.0, at = 0.0, read = 0, far = 0.0
while let s = out.copyNextSampleBuffer() {
    guard let b = CMSampleBufferGetImageBuffer(s) else { continue }; let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
    if let c = clock(b) { read += 1; if c != had, had == 0 || abs(c - (had + t - at)) < 3 { if had > 0 { far = max(far, abs(c - (had + t - at))) }; had = c; at = t } }
    times.append(had > 0 ? had + t - at : 0)
}
print("\(W)×\(H) 時計が読めたコマ \(read)/\(times.count)", String(format: "録画の時計のずれ 最大%.2f秒", far)); return reader.status == .completed && times.count > 100 && read > times.count / 5
}
/// 2回目: 見たいコマを取り出す。読み切れたら true
func scan(_ track: AVAssetTrack) -> Bool {
guard let reader = try? AVAssetReader(asset: asset) else { return false }; let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
out.alwaysCopiesSampleData = false; reader.add(out); reader.startReading(); wants = asked; count = 0; last = nil; prior = nil
while let s = out.copyNextSampleBuffer() {
    guard let b = CMSampleBufferGetImageBuffer(s) else { continue }; count += 1
    guard count <= times.count, times[count - 1] > 0 else { continue }; let now = times[count - 1]; var img: CGImage?
    if wants.contains(where: { $0.still > 0 && now > min($0.still, $0.from, $0.before > 0 ? $0.before : $0.from) - 4 && now < max($0.still, $0.from + $0.len) + 4 }) {
        let r = rows(b)
        for i in wants.indices where wants[i].still > 0 {
            if wants[i].base.isEmpty, now > wants[i].still { wants[i].base = prior?.1 ?? r }   // 動きがない間はコマが来ないので、その時刻より前の、いちばん新しい絵を使う
            if wants[i].old.isEmpty, wants[i].before > 0, now > wants[i].before { wants[i].old = prior?.1 ?? r }
            if now >= wants[i].from - 0.02, now <= wants[i].from + wants[i].len { wants[i].rows.append((now, r)) }
        }
        prior = (now, r)
    }
    for i in wants.indices where now >= wants[i].from - 0.02 && now <= wants[i].from + wants[i].len {
        if let l = wants[i].shots.last, now - l.0 < wants[i].step - 0.004 { continue }
        if wants[i].shots.isEmpty, let l = last { wants[i].shots.append(l) }   // 動きがない間はコマが来ないので、直前の絵も入れる
        if img == nil { img = image(b) }; if let img { wants[i].shots.append((now, img)) }
    }
    if wants.contains(where: { now < $0.from && now > $0.from - 3 }), let i = image(b) { last = (now, i) } else { last = nil }
}
print("\(W)×\(H) コマ \(count) \(reader.status == .completed ? "読み切れた" : "途中で止まった \(reader.error?.localizedDescription ?? "")")"); return reader.status == .completed && count > 100
}
for (w, h) in [(432, 940), (216, 470), (402, 874)] { W = w; H = h; if tell(track), scan(track) { break }; count = 0 }
if count == 0 { print("録画の時計を読めません"); exit(1) }
for i in wants.indices where wants[i].still > 0 {
    if wants[i].base.isEmpty { wants[i].base = prior?.1 ?? [] }; guard !wants[i].base.isEmpty else { print("比べる絵なし", wants[i].name); continue }; let b = wants[i].base
    // 動いてはいけない所: いちばん下のメニューと、一覧のすぐ上の段(Xでは「おすすめ・フォロー中」、ほかはアプリの帯)
    // Xのメニューは浮いていて、すぐ下にも投稿が見える。読み直すと投稿は替わるので、メニューの内側だけを見る(試験 #300 は、メニューは動いていないのに、下に見える投稿の文字で不合格になった)
    let low = wants[i].name.contains("-x-") ? (94.0, 46.0) : (74.0, 30.0), foot = Int(Double(H) - low.0 / pt)..<Int(Double(H) - low.1 / pt), head = Int((wants[i].top - 48) / pt)..<Int((wants[i].top - 3) / pt)
    for (t, r) in wants[i].rows { let (d, g) = drop(r, b, wants[i].top); func off(_ k: Range<Int>, _ b: [Float]) -> Float { var s: Float = 0; for y in k { s += abs(r[y] - b[y]) }; return s / Float(max(1, k.count)) }; let o = wants[i].old; print(String(format: "見た目 %@ %.4f %.1f %.1f %.1f %.1f", wants[i].name, t, d, g, min(off(foot, b), o.isEmpty ? .infinity : off(foot, o)), off(head, b))) }
}
for w in wants {
    guard !w.shots.isEmpty else { print("コマなし", w.name); continue }; let n = min(w.shots.count, 60), cols = min(10, n), rows = (n + cols - 1) / cols, top = 18
    let c = CGContext(data: nil, width: cols * (dw + g), height: rows * (tall + top + g), bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: info)!; c.setFillColor(CGColor(gray: 0.15, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
    for (i, s) in w.shots.prefix(n).enumerated() {
        let x = i % cols * (dw + g), y = c.height - (i / cols + 1) * (tall + top + g); c.draw(s.1, in: CGRect(x: x, y: y, width: dw, height: tall))
        let f = CTFontCreateWithName("Menlo" as CFString, 14, nil), l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, String(format: "%.0fms", (s.0 - w.from) * 1000) as CFString, [kCTFontAttributeName: f, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1)] as CFDictionary)!)
        c.textPosition = CGPoint(x: x + 4, y: y + tall + 4); CTLineDraw(l, c)
    }
    let u = URL(fileURLWithPath: a[2]).appendingPathComponent(w.name + ".jpg"); if let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.jpeg.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary); CGImageDestinationFinalize(d) }
    print("\(w.name) \(n)コマ")
}
