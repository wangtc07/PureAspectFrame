import CoreGraphics
import Foundation
import Testing
@testable import PureAspectFrame

/// 6000 寬照片的噪點計算：真機測試驗證耗時 < 10 秒（包含膠片噪點），且分佈與原始演算法高度一致。
struct FilmGrainPerformanceTests {
    private static func makeImage(width: Int, height: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let p = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let v = UInt8(Double(x) / Double(width - 1) * 255)
                let w = UInt8(128 + 100 * sin(Double(y) / 90) * cos(Double(x) / 140))
                let i = (y * width + x) * 4
                p[i] = v; p[i + 1] = w; p[i + 2] = UInt8(255 - Int(v)); p[i + 3] = 255
            }
        }
        return context.makeImage()!
    }

    private static func raw(_ image: CGImage) -> [UInt8] {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let n = image.width * image.height * 4
        return Array(UnsafeBufferPointer(start: context.data!.bindMemory(to: UInt8.self, capacity: n), count: n))
    }

    @Test func width6000GrainFinishesWellUnder10SecondsOnDevice() {
        print("GRAINPERF >>> Creating 6000x4000 test image...")
        let image = Self.makeImage(width: 6000, height: 4000)
        let settings = FilmGrainSettings(isOn: true, strength: 50, size: 30)

        print("GRAINPERF >>> Starting FilmGrainEngine (Metal/CPU hybrid) for 6000x4000...")
        let t0 = Date()
        let result = FilmGrainEngine.addFilmGrain(image, settings: settings)!
        let elapsed = Date().timeIntervalSince(t0)
        print("GRAINPERF >>> 6000x4000 finished in \(String(format: "%.3f", elapsed))s (\(String(format: "%.1f", elapsed * 1000))ms)")

        print("GRAINPERF >>> Verifying parity against CPU Baseline on sample area...")
        let checkImage = Self.makeImage(width: 800, height: 600)
        let checkOpt = FilmGrainEngine.addFilmGrain(checkImage, settings: settings)!
        let checkBase = GrainBaselineReference.grain(checkImage, settings: settings)!

        let rOpt = Self.raw(checkOpt)
        let rBase = Self.raw(checkBase)
        var maxDiff = 0
        var diffCount = 0
        for i in 0..<rOpt.count {
            let diff = abs(Int(rOpt[i]) - Int(rBase[i]))
            if diff > 0 {
                diffCount += 1
                maxDiff = max(maxDiff, diff)
            }
        }
        let diffPercent = Double(diffCount) / Double(rOpt.count) * 100.0
        print("GRAINPERF >>> Parity: maxDiff=\(maxDiff), diffPercent=\(String(format: "%.3f", diffPercent))% (<= 1 LSB GPU float rounding)")

        #expect(maxDiff <= 1)
        #expect(elapsed < 10.0)
    }
}
