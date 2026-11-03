import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// 用法: grain_bench <outDir> [baseline|optimized|both]
// 產生 6000 寬測試圖（真實照片 + 灰階漸變），跑膠片噪點與保留顆粒混合，記錄時間並輸出 PNG。

let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "ref/grain_bench/out"
let mode = args.count > 2 ? args[2] : "both"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func ctx(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func resized(_ src: CGImage, width: Int, quality: CGInterpolationQuality) -> CGImage {
    let h = Int((Double(src.height) * Double(width) / Double(src.width)).rounded())
    let c = ctx(width, h)
    c.interpolationQuality = quality
    c.draw(src, in: CGRect(x: 0, y: 0, width: width, height: h))
    return c.makeImage()!
}

/// 水平 0→255 灰階漸變，疊上 11 條階梯色帶（直觀看各亮度噪點分佈）
func gradient(width: Int, height: Int) -> CGImage {
    let c = ctx(width, height)
    let p = c.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
    let bandH = height / 2
    for y in 0..<height {
        for x in 0..<width {
            let v: UInt8
            if y < bandH {
                v = UInt8(Double(x) / Double(width - 1) * 255)
            } else {
                let step = min(10, x * 11 / width)
                v = UInt8(Double(step) / 10 * 255)
            }
            let i = (y * width + x) * 4
            p[i] = v; p[i + 1] = v; p[i + 2] = v; p[i + 3] = 255
        }
    }
    return c.makeImage()!
}

func save(_ image: CGImage, _ name: String) {
    let url = URL(fileURLWithPath: "\(outDir)/\(name).png") as CFURL
    let d = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, image, nil)
    CGImageDestinationFinalize(d)
}

func raw(_ image: CGImage) -> [UInt8] {
    let c = ctx(image.width, image.height)
    c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let n = image.width * image.height * 4
    return Array(UnsafeBufferPointer(start: c.data!.bindMemory(to: UInt8.self, capacity: n), count: n))
}

func time<T>(_ f: () -> T) -> (T, Double) {
    let t = Date(); let r = f(); return (r, Date().timeIntervalSince(t))
}

let photoSrc = CGImageSourceCreateWithURL(URL(fileURLWithPath: "TestData/DSCF0100.jpg") as CFURL, nil)!
let photoFull = CGImageSourceCreateThumbnailAtIndex(photoSrc, 0, [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: 8000,
] as CFDictionary)!
let photo = resized(photoFull, width: 6000, quality: .high)
let grad = gradient(width: 6000, height: 1200)
print("photo \(photo.width)x\(photo.height), gradient \(grad.width)x\(grad.height)")

let presets: [(String, FilmGrainSettings)] = [
    ("default", FilmGrainSettings(isOn: true, strength: 50, size: 30)),
    ("strong", FilmGrainSettings(isOn: true, strength: 100, size: 80, shadow: 100, highlight: 100)),
]
let images: [(String, CGImage)] = [("photo", photo), ("gradient", grad)]

var report = "| case | stage | baseline(s) | optimized(s) | identical |\n|---|---|---|---|---|\n"

for (iname, img) in images {
    for (pname, s) in presets {
        let tag = "\(iname)_\(pname)"
        var baseOut: CGImage?; var tb = 0.0
        if mode != "optimized" { (baseOut, tb) = time { BaselineGrain.grain(img, settings: s) } ; save(baseOut!, "\(tag)_baseline") }
        var optOut: CGImage?; var to = 0.0
        #if OPTIMIZED
        if mode != "baseline" { (optOut, to) = time { FilmGrainEngine.addFilmGrain(img, settings: s) }; save(optOut!, "\(tag)_optimized") }
        #endif
        var same = "n/a"
        if let a = baseOut, let b = optOut {
            let ra = raw(a), rb = raw(b)
            var maxDiff = 0, diffCount = 0
            for i in 0..<ra.count where ra[i] != rb[i] { diffCount += 1; maxDiff = max(maxDiff, abs(Int(ra[i]) - Int(rb[i]))) }
            same = diffCount == 0 ? "yes" : "diff px=\(diffCount) max=\(maxDiff)"
        }
        report += "| \(tag) | grain | \(String(format: "%.2f", tb)) | \(String(format: "%.2f", to)) | \(same) |\n"
        print(report.split(separator: "\n").last!)
    }
}

// 保留顆粒混合（原圖輸出 6000+）
let smooth = photo
let picked = resized(photoFull, width: 6000, quality: .none)
var baseB: CGImage?; var tb = 0.0
if mode != "optimized" { (baseB, tb) = time { BaselineGrain.blend(smooth: smooth, picked: picked, amount: 0.5) }; save(baseB!, "blend_baseline") }
var optB: CGImage?; var to = 0.0
#if OPTIMIZED
if mode != "baseline" { (optB, to) = time { FilmGrainEngine.blend(smooth: smooth, picked: picked, amount: 0.5) }; save(optB!, "blend_optimized") }
#endif
var same = "n/a"
if let a = baseB, let b = optB { same = raw(a) == raw(b) ? "yes" : "NO" }
report += "| photo_blend0.5 | blend | \(String(format: "%.2f", tb)) | \(String(format: "%.2f", to)) | \(same) |\n"
print(report.split(separator: "\n").last!)
try? report.write(toFile: "\(outDir)/report_\(mode).md", atomically: true, encoding: .utf8)
