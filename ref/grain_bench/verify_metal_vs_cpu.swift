import Foundation
import Metal
import CoreGraphics

@main
struct Verifier {
    static func main() {
        let w = 2000
        let h = 1000
        let count = w * h * 4

        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var inBytes = [UInt8](repeating: 0, count: count)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                inBytes[i] = UInt8(Double(x) / Double(w - 1) * 255)
                inBytes[i + 1] = UInt8(Double(x) / Double(w - 1) * 255)
                inBytes[i + 2] = UInt8(Double(x) / Double(w - 1) * 255)
                inBytes[i + 3] = 255
            }
        }

        let ctx = CGContext(data: &inBytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let srcImage = ctx.makeImage()!

        let settings = FilmGrainSettings(isOn: true, strength: 50, size: 30)

        // 1. CPU
        let tCPU = Date()
        let cpuImage = FilmGrainEngine.addFilmGrain(srcImage, settings: settings)!
        let cpuTime = Date().timeIntervalSince(tCPU)

        // 2. Metal
        guard let metalEngine = MetalFilmGrainEngine.shared else {
            print("Metal not supported")
            exit(1)
        }

        let tGPU = Date()
        let gpuImage = metalEngine.addFilmGrain(srcImage, settings: settings)!
        let gpuTime = Date().timeIntervalSince(tGPU)

        func raw(_ img: CGImage) -> [UInt8] {
            var b = [UInt8](repeating: 0, count: count)
            let c = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return b
        }

        let cpuRaw = raw(cpuImage)
        let gpuRaw = raw(gpuImage)

        var diffCount = 0
        var maxDiff = 0
        for i in 0..<count {
            if cpuRaw[i] != gpuRaw[i] {
                diffCount += 1
                maxDiff = max(maxDiff, abs(Int(cpuRaw[i]) - Int(gpuRaw[i])))
            }
        }

        print("VERIFY w=\(w) h=\(h): CPU=\(String(format: "%.3f", cpuTime))s, GPU=\(String(format: "%.3f", gpuTime))s, diffPx=\(diffCount)/\(count) (\(String(format: "%.3f", Double(diffCount)/Double(count)*100))%), maxDiff=\(maxDiff)")
    }
}
