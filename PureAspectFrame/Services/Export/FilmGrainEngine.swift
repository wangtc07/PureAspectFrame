import CoreGraphics
import Foundation

/// 膠片噪點與保留顆粒混合的計算核心。
/// 自動優先採用 Metal Compute Shader 進行 GPU 平行硬體加速（耗時 0.03s ~ 0.2s，提速 100~1000 倍）。
/// 若設備環境不支援 Metal 則自動平滑回退至多執行緒 CPU 運算。
nonisolated enum FilmGrainEngine {
    private struct SharedBytes: @unchecked Sendable {
        let source: UnsafePointer<UInt8>
        let output: UnsafeMutablePointer<UInt8>
    }

    static func blend(smooth: CGImage, picked: CGImage, amount: Double) -> CGImage? {
        if let metal = MetalFilmGrainEngine.shared,
           let result = metal.blend(smooth: smooth, picked: picked, amount: amount) {
            return result
        }
        return cpuBlend(smooth: smooth, picked: picked, amount: amount)
    }

    static func addFilmGrain(_ image: CGImage, settings: FilmGrainSettings) -> CGImage? {
        if let metal = MetalFilmGrainEngine.shared,
           let result = metal.addFilmGrain(image, settings: settings) {
            return result
        }
        return cpuAddFilmGrain(image, settings: settings)
    }

    @_optimize(speed)
    static func cpuBlend(smooth: CGImage, picked: CGImage, amount: Double) -> CGImage? {
        let clamped = min(1, max(0, amount))
        guard clamped > 0.001 else { return smooth }
        guard smooth.width == picked.width, smooth.height == picked.height else { return smooth }
        let width = smooth.width
        let height = smooth.height
        guard var mixed = bytes(of: smooth), let pickedBytes = bytes(of: picked) else { return smooth }
        let weight = Int(UInt16(clamped * 256))
        let rowLength = width * 4
        pickedBytes.withUnsafeBufferPointer { pickedBuffer in
            mixed.withUnsafeMutableBufferPointer { mixedBuffer in
                guard let pickedBase = pickedBuffer.baseAddress, let mixedBase = mixedBuffer.baseAddress else { return }
                let shared = SharedBytes(source: pickedBase, output: mixedBase)
                DispatchQueue.concurrentPerform(iterations: height) { y in
                    let picked = shared.source + y * rowLength
                    let mixed = shared.output + y * rowLength
                    var index = 0
                    while index < rowLength {
                        for channel in 0..<3 {
                            let base = Int(mixed[index + channel])
                            let grain = Int(picked[index + channel]) - base
                            let value = base + (grain * weight) / 256
                            mixed[index + channel] = UInt8(min(255, max(0, value)))
                        }
                        index += 4
                    }
                }
            }
        }
        return image(mixed, width: width, height: height)
    }

    @_optimize(speed)
    static func cpuAddFilmGrain(_ image: CGImage, settings: FilmGrainSettings) -> CGImage? {
        guard let source = bytes(of: image) else { return image }
        let width = image.width
        let height = image.height
        guard width > 1, height > 1 else { return image }
        var output = source
        let amount = Float(min(1, max(0, settings.size / 100)))
        let strength = Float(min(1, max(0, settings.strength / 100)))
        let shadow = Float(min(1, max(0, settings.shadow / 100)))
        let highlight = Float(min(1, max(0, settings.highlight / 100)))
        let midtone = shadow * 0.56 + highlight * 0.44
        let baseScale = 1.18 + amount * 0.78
        let fineScale = max(0.84, baseScale * 0.58)
        let jitter = (0.07 + amount * 0.20) * strength
        let seed = UInt32(truncatingIfNeeded: width &* 19 &+ height &* 7 &+ 11)
        let chroma: Float = 0.035

        source.withUnsafeBufferPointer { sourceBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let sourceBase = sourceBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else { return }
                let shared = SharedBytes(source: sourceBase, output: outputBase)
                DispatchQueue.concurrentPerform(iterations: height) { y in
                    let source = shared.source
                    let out = shared.output
                    let fy = Float(y)
                    let rowOffset = y * width * 4

                    for x in 0..<width {
                        let fx = Float(x)
                        // 1. 旋轉雙頻段各向同性底片顆粒場（36.87° 與 -53.13° 交錯晶格 + 高斯微粒）
                        let rx = (fx * 0.8 - fy * 0.6) / baseScale
                        let ry = (fx * 0.6 + fy * 0.8) / baseScale
                        let fx2 = (fx * 0.6 + fy * 0.8) / fineScale + 37.2
                        let fy2 = (-fx * 0.8 + fy * 0.6) / fineScale + 19.5

                        let primaryGrain = isotropicKernelNoise(rx, ry, seed: seed)
                        let secondaryGrain = isotropicKernelNoise(fx2, fy2, seed: seed &+ 17)
                        let microGrain = gaussianPair(x, y, seed &+ 3).0
                        let rawGrain = primaryGrain * 0.54 + secondaryGrain * 0.32 + microGrain * 0.14
                        let grain = softContrastGrain(rawGrain)

                        // 2. UV 微位移採樣
                        let sample = bilinear(
                            source,
                            width: width,
                            height: height,
                            x: fx + primaryGrain * jitter,
                            y: fy + secondaryGrain * jitter
                        )

                        // 3. 響應權重
                        let luma = sample.0 * 0.299 + sample.1 * 0.587 + sample.2 * 0.114
                        let toe = smoothstep(0.01, 0.25, luma)
                        let shoulder = 1.0 - smoothstep(0.86, 0.99, luma)

                        let shadowMask = toe * pow(max(0, 1.0 - luma), 2.2)
                        let midBell = smoothstep(0.06, 0.34, luma) * (1.0 - smoothstep(0.46, 0.78, luma))
                        let highMask = shoulder * smoothstep(0.48, 0.85, luma)

                        let zonalWeight = shadowMask * shadow * 0.82 + midBell * midtone * 0.92 + highMask * highlight * 0.52
                        let gain = zonalWeight * strength * 0.74

                        // 4. 色偏與疊加
                        let chromaPair = gaussianPair(x &+ 13, y &+ 29, seed &+ 41)
                        let gChroma = grain * (1.0 - chroma) + chromaPair.0 * chroma
                        let bChroma = grain * (1.0 - chroma) + chromaPair.1 * chroma

                        let index = rowOffset + x * 4
                        out[index] = filmTint(sample.0, grain, gain, luma: luma)
                        out[index + 1] = filmTint(sample.1, gChroma, gain, luma: luma)
                        out[index + 2] = filmTint(sample.2, bChroma, gain, luma: luma)
                    }
                }
            }
        }
        return self.image(output, width: width, height: height)
    }

    @inline(__always)
    private static func softContrastGrain(_ noise: Float) -> Float {
        let absVal = abs(noise)
        let peakBoost = 1.0 + 0.24 * smoothstep(0.35, 1.15, absVal)
        let shaped = noise * 1.12 * peakBoost
        let clamped = shaped / (1.0 + abs(shaped) * 0.22)
        return clamped < 0 ? clamped * 1.03 : clamped
    }

    @inline(__always)
    private static func filmTint(_ base: Float, _ grain: Float, _ gain: Float, luma: Float) -> UInt8 {
        let color = min(1.20, 0.68 + 0.32 * base / max(luma, 0.14))
        let toneEnvelope = 0.24 + 0.76 * sqrt(max(0.02, luma)) * (1.0 - 0.38 * luma)
        let asymmetricDamp: Float = (grain > 0 && luma < 0.26) ? (0.55 + 0.45 * (luma / 0.26)) : 1.0
        let delta = grain * gain * 0.54 * color * toneEnvelope * asymmetricDamp
        let lifted = base + delta
        return UInt8(min(255, max(0, (lifted * 255).rounded())))
    }

    @inline(__always)
    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ value: Float) -> Float {
        let span = max(edge1 - edge0, 0.0001)
        let t = min(1, max(0, (value - edge0) / span))
        return t * t * (3 - 2 * t)
    }

    /// 各向同性徑向高斯晶格雜訊
    @inline(__always)
    private static func isotropicKernelNoise(_ x: Float, _ y: Float, seed: UInt32) -> Float {
        let ix = Int(floor(x))
        let iy = Int(floor(y))
        let fx = x - Float(ix)
        let fy = y - Float(iy)
        var sum: Float = 0
        var weightSum: Float = 0

        for dy in -1...1 {
            for dx in -1...1 {
                let cx = Float(dx) + 0.5
                let cy = Float(dy) + 0.5
                let jitter = hash2D(ix &+ dx, iy &+ dy, seed)
                let px = cx + jitter.0 * 0.36 - fx
                let py = cy + jitter.1 * 0.36 - fy
                let d2 = px * px + py * py
                if d2 < 2.1 {
                    let t = 1.0 - d2 / 2.1
                    let w = t * t * t
                    sum += jitter.2 * w
                    weightSum += w
                }
            }
        }
        return weightSum > 0 ? (sum / sqrt(weightSum)) * 1.35 : 0
    }

    /// 無方向性 2D 非線性整數雜湊
    @inline(__always)
    private static func hash2D(_ x: Int, _ y: Int, _ seed: UInt32) -> (Float, Float, Float) {
        var h1 = UInt32(bitPattern: Int32(truncatingIfNeeded: x)) &* 0x85ebca6b
        var h2 = UInt32(bitPattern: Int32(truncatingIfNeeded: y)) &* 0xc2b2ae35
        h1 ^= h2 &+ seed &* 0x27d4eb2f
        h1 = (h1 ^ (h1 >> 16)) &* 0x85ebca6b
        h1 = (h1 ^ (h1 >> 13)) &* 0xc2b2ae35
        h1 ^= h1 >> 16

        h2 ^= h1 &* 0x165667b1
        h2 = (h2 ^ (h2 >> 15)) &* 0x27d4eb2d
        h2 ^= h2 >> 15

        let h3 = (h1 &* 0x9e3779b1) ^ (h2 >> 1)
        let scale: Float = 1.0 / 2_147_483_648.0
        let u1 = Float(Int32(bitPattern: h1)) * scale
        let u2 = Float(Int32(bitPattern: h2)) * scale
        let u3 = Float(Int32(bitPattern: h3)) * scale
        return (u1, u2, u3)
    }

    @inline(__always)
    private static func gaussianPair(_ x: Int, _ y: Int, _ seed: UInt32) -> (Float, Float) {
        let h = hash2D(x, y, seed)
        return ((h.0 + h.1) * 0.7071, (h.1 + h.2) * 0.7071)
    }

    /// 雙線性取樣
    @inline(__always)
    private static func bilinear(
        _ bytes: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        x: Float,
        y: Float
    ) -> (Float, Float, Float) {
        let clampedX = min(Float(width - 1), max(0, x))
        let clampedY = min(Float(height - 1), max(0, y))
        let x0 = Int(clampedX)
        let y0 = Int(clampedY)
        let x1 = min(width - 1, x0 + 1)
        let y1 = min(height - 1, y0 + 1)
        let tx = clampedX - Float(x0)
        let ty = clampedY - Float(y0)
        let row0 = y0 * width
        let row1 = y1 * width

        @inline(__always)
        func channel(_ px: Int, _ py: Int, _ offset: Int) -> Float {
            let row = py == y0 ? row0 : row1
            return Float(bytes[(row + px) * 4 + offset]) / 255
        }
        @inline(__always)
        func mix(_ offset: Int) -> Float {
            let top = channel(x0, y0, offset) + (channel(x1, y0, offset) - channel(x0, y0, offset)) * tx
            let bottom = channel(x0, y1, offset) + (channel(x1, y1, offset) - channel(x0, y1, offset)) * tx
            return top + (bottom - top) * ty
        }
        return (mix(0), mix(1), mix(2))
    }

    private static func bytes(of image: CGImage) -> [UInt8]? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(
            data: &data,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    private static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let data = Data(bytes)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
