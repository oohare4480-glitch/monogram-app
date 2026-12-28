// 試験用の、音つきの短い動画を作る(90秒。色が変わる四角と、小さな音)。使い方: swift clip.swift 出力.mp4
import AVFoundation
import CoreVideo
let url = URL(fileURLWithPath: CommandLine.arguments[1]), secs = 90, W = 320, H = 180, fps = 10, rate = 44100
try? FileManager.default.removeItem(at: url)
let w = try AVAssetWriter(outputURL: url, fileType: .mp4); w.shouldOptimizeForNetworkUse = true
let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H])
let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
let px = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
v.expectsMediaDataInRealTime = false; a.expectsMediaDataInRealTime = false; w.add(v); w.add(a); guard w.startWriting() else { fatalError("\(String(describing: w.error))") }; w.startSession(atSourceTime: .zero)
var asbd = AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
var fmt: CMAudioFormatDescription?; CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
let done = DispatchSemaphore(value: 0); var f = 0, n = 0
v.requestMediaDataWhenReady(on: DispatchQueue(label: "v")) {
    while v.isReadyForMoreMediaData {
        if f >= secs * fps { v.markAsFinished(); done.signal(); return }
        var b: CVPixelBuffer?; CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &b); let p = b!; CVPixelBufferLockBaseAddress(p, [])
        let row = CVPixelBufferGetBytesPerRow(p), q = CVPixelBufferGetBaseAddress(p)!.assumingMemoryBound(to: UInt8.self), x0 = f * 4 % W
        for y in 0..<H { for x in 0..<W { let o = y * row + x * 4, on = x >= x0 && x < x0 + 40; q[o] = on ? 255 : 90; q[o + 1] = on ? 255 : UInt8(f % 200); q[o + 2] = on ? 255 : 60; q[o + 3] = 255 } }
        CVPixelBufferUnlockBaseAddress(p, []); px.append(p, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))); f += 1
    }
}
a.requestMediaDataWhenReady(on: DispatchQueue(label: "a")) {
    while a.isReadyForMoreMediaData {
        if n >= secs * rate { a.markAsFinished(); done.signal(); return }
        let c = 4096, s = (0..<c).map { Int16(3000 * sin(Double(n + $0) * 440 * 2 * .pi / Double(rate))) }
        var bb: CMBlockBuffer?; CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: c * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: c * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &bb)
        s.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bb!, offsetIntoDestination: 0, dataLength: c * 2) }
        var sb: CMSampleBuffer?; CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: bb!, formatDescription: fmt!, sampleCount: c, presentationTimeStamp: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &sb)
        a.append(sb!); n += c
    }
}
done.wait(); done.wait(); let end = DispatchSemaphore(value: 0); w.finishWriting { end.signal() }; end.wait()
print("動画", w.status == .completed ? "できました" : "失敗 \(String(describing: w.error))"); exit(w.status == .completed ? 0 : 1)
