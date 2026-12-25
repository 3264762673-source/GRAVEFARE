// Native frame sink for the isolated Godot film camera. Transfer complete
// pixel buffers, preserving frame time. No scaling, interpolation or audio.
import AVFoundation
import Accelerate
import CoreVideo
import Foundation

enum CaptureError: Error {
    case broken(String)
}

func require(_ condition: Bool, _ detail: String) throws {
    if !condition { throw CaptureError.broken(detail) }
}

func instant(_ frame: Int) -> CMTime {
    CMTime(value: CMTimeValue(frame), timescale: 30)
}

let width = 854
let height = 480
let pixels = width * height
let bytes = pixels * 4
let count = 720
let cycle = 60

func draw(_ source: Data, _ frame: Int, _ buffer: CVPixelBuffer) throws {
    try require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess, "pixel lock")
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    var dest = vImage_Buffer(data: CVPixelBufferGetBaseAddress(buffer),
                             height: vImagePixelCount(height), width: vImagePixelCount(width),
                             rowBytes: CVPixelBufferGetBytesPerRow(buffer))
    try source.withUnsafeBytes { data in
        let p = UnsafeMutableRawPointer(mutating: data.baseAddress!.advanced(by: frame * bytes))
        var input = vImage_Buffer(data: p, height: vImagePixelCount(height),
                                  width: vImagePixelCount(width), rowBytes: 4 * width)
        let result = vImagePermuteChannels_ARGB8888(&input, &dest, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
        try require(result == kvImageNoError, "RGBA to BGRA")
    }
}

func record(_ input: [Data], _ output: URL, _ sequence: Range<Int>) throws {
    let movie = try AVAssetWriter(outputURL: output, fileType: .mp4)
    movie.movieTimeScale = 600
    movie.shouldOptimizeForNetworkUse = true
    // This small low-contrast movement can round to a duplicate P-frame
    // in the stand-alone mist study. Give each picture its own prediction.
    let single = output.lastPathComponent == "T45_tail.mp4"
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ],
        AVVideoCompressionPropertiesKey: [
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAverageBitRateKey: single ? 36_000_000 : 13_500_000,
            AVVideoExpectedSourceFrameRateKey: 30,
            AVVideoMaxKeyFrameIntervalKey: single ? 1 : cycle,
            AVVideoAllowFrameReorderingKey: false
        ]
    ]
    let track = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    track.expectsMediaDataInRealTime = false
    track.mediaTimeScale = 600
    let pipe = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track, sourcePixelBufferAttributes: [
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
    ])
    try require(movie.canAdd(track), "H264 not available")
    movie.add(track)
    try require(movie.startWriting(), "start \(String(describing: movie.error))")
    movie.startSession(atSourceTime: .zero)
    guard let pool = pipe.pixelBufferPool else { throw CaptureError.broken("pixel pool") }
    for (n, f) in sequence.enumerated() {
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while !track.isReadyForMoreMediaData && movie.status == .writing {
            try require(ProcessInfo.processInfo.systemUptime < deadline, "writer stalled at \(n)")
            Thread.sleep(forTimeInterval: 0.001)
        }
        try autoreleasepool {
            var px: CVPixelBuffer?
            let result = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &px)
            try require(result == kCVReturnSuccess && px != nil, "allocate buffer")
            try draw(input[f / 240], f % 240, px!)
            try require(pipe.append(px!, withPresentationTime: instant(n)),
                        "append \(f) \(String(describing: movie.error))")
        }
    }
    movie.endSession(atSourceTime: instant(sequence.count))
    track.markAsFinished()
    let complete = DispatchSemaphore(value: 0)
    movie.finishWriting { complete.signal() }
    try require(complete.wait(timeout: .now() + 60) == .success, "writer timeout")
    try require(movie.status == .completed, "writer finish \(String(describing: movie.error))")
}

func scanSource(_ data: Data) throws -> [String: Any] {
    var pairs = 0, live = 0
    var peak = 0, peakArea = 0
    var largestChange = 0
    var bounds = [width, height, -1, -1]
    data.withUnsafeBytes { raw in
        let first = raw.bindMemory(to: UInt8.self).baseAddress!.advanced(by: (240 - cycle * 2) * bytes)
        for f in 0..<cycle {
            let a = first.advanced(by: f * bytes)
            let b = a.advanced(by: cycle * bytes)
            let c = a.advanced(by: bytes)
            if memcmp(a, b, bytes) == 0 { pairs += 1 }
            if memcmp(a, c, bytes) != 0 { live += 1 }
            var area = 0
            for i in 0..<pixels {
                let p = 4 * i
                let d = max(abs(Int(a[p]) - Int(first[p])),
                            abs(Int(a[p+1]) - Int(first[p+1])),
                            abs(Int(a[p+2]) - Int(first[p+2])))
                if d > 0 {
                    peak = max(peak, d)
                    area += 1
                    let x = i % width, y = i / width
                    bounds[0] = min(x, bounds[0])
                    bounds[1] = min(y, bounds[1])
                    bounds[2] = max(x, bounds[2])
                    bounds[3] = max(y, bounds[3])
                }
                largestChange = max(largestChange, abs(Int(a[p]) - Int(b[p])),
                                    abs(Int(a[p+1]) - Int(b[p+1])),
                                    abs(Int(a[p+2]) - Int(b[p+2])))
            }
            peakArea = max(peakArea, area)
        }
    }
    let info: [String: Any] = ["equalPairs": pairs, "maxCycleDifference": largestChange,
                                "livePhases": live, "maxRGBDifference": peak,
                                "changedArea": peakArea, "motionBox": bounds]
    print("SENSOR", info)
    try require(pairs == cycle, "raw cycles differ")
    try require(live > cycle * 2 / 3, "insufficient raw motion")
    return info
}

struct Difference {
    let total: Int
    let changed: Int
    let peak: Int

    init(_ a: [UInt8], _ b: [UInt8]) {
        var s = 0, n = 0, m = 0
        for i in 0..<pixels {
            let d = abs(Int(a[i]) - Int(b[i]))
            s += d
            if d > 0 { n += 1 }
            m = max(m, d)
        }
        total = s
        changed = n
        peak = m
    }

    var mean: Double { Double(total) / Double(pixels) }
    var record: [String: Any] { ["mean": mean, "changed": changed, "peak": peak] }
}

func readLuma(_ sample: CMSampleBuffer) throws -> [UInt8] {
    guard let image = CMSampleBufferGetImageBuffer(sample) else { throw CaptureError.broken("decode") }
    try require(CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess, "decoder lock")
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    try require(CVPixelBufferGetWidthOfPlane(image, 0) == width &&
                CVPixelBufferGetHeightOfPlane(image, 0) == height, "luma plane")
    let p = CVPixelBufferGetBaseAddressOfPlane(image, 0)!
    let stride = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
    var y = [UInt8](repeating: 0, count: pixels)
    y.withUnsafeMutableBytes { dest in
        for row in 0..<height {
            memcpy(dest.baseAddress! + width * row, p + stride * row, width)
        }
    }
    return y
}

// Meter the raw sensor and the same decoded picture. Coordinates are
// inclusive at both ends in a top-left-origin 854 x 480 frame. Convert
// video-range Y' to full-range counts before comparing the two readings.
let tests: [(String, ClosedRange<Int>, ClosedRange<Int>)] = [
    ("shoulder", 615...713, 194...274),
    ("collar", 560...614, 270...363),
    ("forehead", 363...409, 155...204),
    ("helmet", 248...444, 64...370),
    ("background", 694...852, 0...127),
    ("frame", 0...853, 0...479)
]

func measure(_ source: Data, _ y: [UInt8], _ frame: Int) -> String {
    let results: [String] = source.withUnsafeBytes { memory in
        let samples = memory.bindMemory(to: UInt8.self)
        var row = [String(frame)]
        for (_, xs, ys) in tests {
            var red = 0, green = 0, blue = 0, video = 0
            for py in ys {
                for px in xs {
                    let p = py * width + px
                    let n = frame * bytes + 4 * p
                    red += Int(samples[n])
                    green += Int(samples[n + 1])
                    blue += Int(samples[n + 2])
                    video += Int(y[p])
                }
            }
            let area = Double(xs.count * ys.count)
            let raw = (0.2126 * Double(red) + 0.7152 * Double(green) + 0.0722 * Double(blue)) / area
            let recovered = (Double(video) / area - 16.0) * 255.0 / 219.0
            row.append(String(format: "%.4f", raw))
            row.append(String(format: "%.4f", recovered))
        }
        return row
    }
    return results.joined(separator: ",") + "\n"
}

func verify(_ url: URL, frames: Int, watched: Data? = nil) async throws -> [String: Any] {
    let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    let (tracks, duration) = try await asset.load(.tracks, .duration)
    try require(tracks.count == 1 && tracks[0].mediaType == .video, "one silent video track")
    try require(duration == instant(frames), "file duration")
    let video = tracks[0]
    let (size, rate, range, formats) = try await video.load(.naturalSize, .nominalFrameRate, .timeRange, .formatDescriptions)
    try require(size == CGSize(width: width, height: height), "raster")
    try require(rate == 30, "rate")
    try require(range.duration == instant(frames), "track duration")
    guard let format = formats.first else { throw CaptureError.broken("sample description") }
    try require(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264, "codec")
    let reader = try AVAssetReader(asset: asset)
    // The decoded images have PTS but no duration. Read duration directly
    // on the compressed track, ignoring only zero-sample edit markers.
    let packets = AVAssetReaderTrackOutput(track: video, outputSettings: nil)
    packets.alwaysCopiesSampleData = false
    try require(reader.canAdd(packets), "compressed track")
    reader.add(packets)
    let output = AVAssetReaderTrackOutput(track: video, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    ])
    output.alwaysCopiesSampleData = false
    try require(reader.canAdd(output), "reader track")
    reader.add(output)
    try require(reader.startReading(), "open for decode")
    var f = 0, moving = 0
    var exposure = "f" + tests.map { ",\($0.0)_raw,\($0.0)_decoded" }.joined() + "\n"
    var markers = 0
    func packetSample() throws -> CMSampleBuffer? {
        while let packet = packets.copyNextSampleBuffer() {
            if packet.numSamples == 1 { return packet }
            try require(packet.numSamples == 0 && packet.totalSampleSize == 0 &&
                        packet.imageBuffer == nil && packet.duration == .zero, "unexpected control packet")
            markers += 1
        }
        return nil
    }
    var lastPTS = instant(-1)
    var cuts = [String: Any]()
    var previous = [UInt8]()
    var cycleLuma = [[UInt8]]()
    var levels = [Double]()
    var lastTwo = [Double]()
    while let sample = output.copyNextSampleBuffer() {
        try require(CMSampleBufferGetPresentationTimeStamp(sample) == instant(f), "PTS \(f)")
        guard let packet = try packetSample() else { throw CaptureError.broken("short stream") }
        let pts = CMSampleBufferGetPresentationTimeStamp(packet)
        try require(pts == instant(f), "packet PTS \(f): \(pts)")
        try require(CMTimeSubtract(pts, lastPTS) == instant(1), "packet interval \(f)")
        lastPTS = pts
        let packetDuration = CMSampleBufferGetDuration(packet)
        try require(packetDuration == instant(1), "packet duration \(f): \(packetDuration)")
        let y = try readLuma(sample)
        if let original = watched, f < 240 {
            exposure += measure(original, y, f)
        }
        let mean = Double(y.reduce(0) { $0 + Int($1) }) / Double(pixels)
        levels.append(mean)
        if f > 0 {
            let diff = Difference(previous, y)
            if [240, 480, 600, 660].contains(f) { cuts["\(f-1)-\(f)"] = diff.record }
            if f >= frames - cycle { lastTwo.append(diff.mean) }
        }
        if f >= frames - cycle { cycleLuma.append(y) }
        previous = y
        f += 1
    }
    try require(try packetSample() == nil, "excess packets")
    try require(CMTimeSubtract(range.end, lastPTS) == instant(1), "last interval")
    try require(reader.status == .completed && f == frames, "decode count \(f)")
    if watched != nil {
        let path = url.deletingLastPathComponent().appendingPathComponent("exposure.csv")
        try exposure.write(to: path, atomically: true, encoding: .utf8)
    }
    var last = cycleLuma[cycle - 1]
    var wraps = [[String: Any]]()
    var diffPeak = 0
    for pass in 0..<3 {
        for offset in 0..<cycle {
            let now = cycleLuma[offset]
            let diff = Difference(last, now)
            if offset == 0 { wraps.append(diff.record) }
            if pass == 0 && diff.changed > 0 { moving += 1 }
            diffPeak = max(diffPeak, Difference(cycleLuma[0], now).peak)
            last = now
        }
    }
    let report: [String: Any] = [
        "file": url.lastPathComponent, "samples": f, "raster": [width, height],
        "rate": 30, "timeSeconds": duration.seconds, "tracks": tracks.count,
        "exactPresentationTimes": f, "exactDurations": f,
        "durationSource": "compressed packet duration and PTS plus track end", "emptyControlBuffers": markers,
        "minMeanY": levels.min()!, "maxMeanY": levels.max()!, "cuts": cuts,
        "movingDecodedPhases": moving, "wraps": wraps, "maxLoopMeanStep": lastTwo.max()!,
        "peakCycleYChange": diffPeak
    ]
    print("PLAYBACK", report)
    try require(moving == cycle && diffPeak > 1, "encoded cycle has a stationary phase")
    return report
}

func operate(_ args: [String]) async throws {
    let tailOnly = args.count == 4 && args[3] == "--tail-only"
    try require(args.count == 3 || tailOnly, "shutter JOB T12 [--tail-only]")
    let take = URL(fileURLWithPath: args[1], isDirectory: true)
    let label = args[2]
    try require(["T12", "T23", "T34", "T45"].contains(label), "film ID")
    try require(take.lastPathComponent.hasPrefix("engine-\(label)-"), "capture directory")
    let marker = try String(contentsOf: take.appendingPathComponent(".native-camera"), encoding: .utf8)
    try require(marker == take.path, "camera marker")
    let input = try (0...2).map { part -> Data in
        let url = take.appendingPathComponent("frames/film--1/shot\(part).rgba")
        let source = try Data(contentsOf: url, options: [.alwaysMapped, .uncached])
        try require(source.count == bytes * 240, "plate length \(part)")
        return source
    }
    let scan = try scanSource(input[2])
    var reports = [[String: Any]]()
    for n in [count, cycle] {
        let url = take.appendingPathComponent(label + (n == count ? "" : "_tail") + ".mp4")
        if !tailOnly || n == cycle {
            try require(!FileManager.default.fileExists(atPath: url.path), "refuse to overwrite recording")
            try record(input, url, (count - n)..<count)
        }
        let watched = (n == count && label == "T45") ? input[0] : nil
        reports.append(try await verify(url, frames: n, watched: watched))
    }
    let receipt: [String: Any] = ["id": label, "raw": scan, "decoded": reports]
    let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: take.appendingPathComponent(label + ".json"), options: [.atomic])
    print("TRANSIT_NATIVE_RESULT \(label) shots=3 frames=\(count) tail=\(cycle) failures=0")
}

do {
    try await operate(CommandLine.arguments)
} catch {
    print("TRANSIT_NATIVE_ERROR", error)
    exit(1)
}
