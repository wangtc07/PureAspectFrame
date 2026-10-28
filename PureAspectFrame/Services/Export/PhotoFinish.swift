import CoreGraphics
import CoreImage
import Foundation

nonisolated enum PhotoFinish {
    nonisolated(unsafe) private static let context = CIContext(options: [.workingColorSpace: NSNull()])
    nonisolated(unsafe) private static let reuseCache = FinishedPhotoCache()

    /// 白邊顏色、文字、簽名不變這張照片。只改膠片顆粒時，沿用已經縮小好的照片。
    static func image(source: CGImage, scene: FrameScene, settings: OutputSettings) -> CGImage? {
        let key = PhotoSlotKey(source: source, scene: scene, settings: settings)
        let film = settings.effectiveFilmGrain
        if let cached = reuseCache.finishedImage(for: key, film: film) {
            return cached
        }
        let base: CGImage
        if let cached = reuseCache.baseImage(for: key) {
            base = cached
        } else if let made = makeImage(source: source, scene: scene, settings: settings) {
            reuseCache.storeBase(made, for: key)
            base = made
        } else {
            return nil
        }
        let finished: CGImage
        if film.isOn, film.strength > 0.5, let grained = addFilmGrain(base, settings: film) {
            finished = grained
        } else {
            finished = base
        }
        reuseCache.storeFinished(finished, film: film, for: key)
        return finished
    }

    static func reusesBasePhoto(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) -> Bool {
        let scene = scene(document: document, photo: photo, crop: crop, exif: exif)
        return reuseCache.matchesBase(PhotoSlotKey(source: photo, scene: scene, settings: document.output))
    }

    static func reusesFinishedPhoto(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) -> Bool {
        let scene = scene(document: document, photo: photo, crop: crop, exif: exif)
        return reuseCache.matchesFinished(
            PhotoSlotKey(source: photo, scene: scene, settings: document.output),
            film: document.output.effectiveFilmGrain
        )
    }

    static func resetReuseCache() {
        reuseCache.reset()
    }

    private static func makeImage(source: CGImage, scene: FrameScene, settings: OutputSettings) -> CGImage? {
        let width = scene.display.width
        let height = scene.display.height
        guard width > 1, height > 1 else { return nil }
        let destination = CGRect(
            x: scene.imageRect.minX - CGFloat(scene.display.x),
            y: scene.imageRect.minY - CGFloat(scene.display.y),
            width: scene.imageRect.width,
            height: scene.imageRect.height
        )
        guard let smooth = draw(source, canvas: CGSize(width: width, height: height), rect: destination, lanczos: true),
              let picked = draw(source, canvas: CGSize(width: width, height: height), rect: destination, lanczos: false)
        else { return nil }
        return blend(smooth: smooth, picked: picked, amount: settings.effectiveRetainedGrain) ?? smooth
    }

    static func slices(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) -> [CGImage] {
        let scene = scene(document: document, photo: photo, crop: crop, exif: exif)
        let finished = image(source: photo, scene: scene, settings: document.output)
        return ImageRendererService.renderSlices(scene: scene, photo: photo, finishedPhoto: finished)
    }

    private static func scene(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) -> FrameScene {
        let size = CGSize(width: photo.width, height: photo.height)
        return FrameScene(
            document: document,
            photoPixelSize: size,
            crop: crop,
            pixels: pixels(document: document, photoPixelSize: size),
            exif: exif
        )
    }

    static func pixels(document: FrameDocument, photoPixelSize: CGSize) -> ScenePixels {
        switch document.output.effectiveSize {
        case .snsHigh:
            let probe = FrameScene(document: document, photoPixelSize: photoPixelSize, pixels: .longEdge(1000))
            return ExportFormat.sns.resolution(
                unitCanvas: probe.unitCanvas,
                unitDisplay: probe.unitDisplay,
                splitCount: max(1, document.layers.split?.count ?? 1),
                gapPercent: gapPercent(in: document),
                photoPixelSize: photoPixelSize
            )
        case .originalPhoto:
            return ExportFormat.original.pixels(for: document, photoPixelSize: photoPixelSize)
        case .custom(let width):
            let probe = FrameScene(document: document, photoPixelSize: photoPixelSize, pixels: .longEdge(1000))
            let aspect = probe.unitCanvas.height > 0 ? probe.unitCanvas.width / probe.unitCanvas.height : 1
            let longEdge: Int
            if aspect >= 1 {
                longEdge = max(1, width)
            } else {
                longEdge = max(1, Int((Double(max(1, width)) / aspect).rounded()))
            }
            let fitted = fittedLongEdge(document: document, photoPixelSize: photoPixelSize, longEdge: longEdge)
            return .longEdge(fitted)
        }
    }

    private static func gapPercent(in document: FrameDocument) -> Double {
        guard case .custom(let percent) = document.layers.split?.gap else { return 0 }
        return percent.value
    }

    private static func fittedLongEdge(document: FrameDocument, photoPixelSize: CGSize, longEdge: Int) -> Int {
        let scene = FrameScene(document: document, photoPixelSize: photoPixelSize, pixels: .longEdge(longEdge))
        let displayW = CGFloat(max(scene.display.width, 1))
        let displayH = CGFloat(max(scene.display.height, 1))
        let scale = min(1, photoPixelSize.width / displayW, photoPixelSize.height / displayH)
        guard scale < 0.999 else { return scene.longEdgePixels }
        return max(1, Int((Double(scene.longEdgePixels) * Double(scale)).rounded()))
    }

    private static func draw(
        _ source: CGImage,
        canvas: CGSize,
        rect: CGRect,
        lanczos: Bool
    ) -> CGImage? {
        let width = Int(canvas.width)
        let height = Int(canvas.height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let destW = max(1, Int(rect.width.rounded()))
        let destH = max(1, Int(rect.height.rounded()))
        let placed = lanczos
            ? lanczosImage(source, width: destW, height: destH)
            : nearestImage(source, width: destW, height: destH)
        guard let placed else { return nil }
        context.interpolationQuality = .none
        context.draw(
            placed,
            in: CGRect(
                x: rect.minX,
                y: CGFloat(height) - rect.maxY,
                width: CGFloat(placed.width),
                height: CGFloat(placed.height)
            )
        )
        return context.makeImage()
    }

    /// 先縮到照片槽的像素大小，再 1:1 貼上，避免最近鄰把原圖銳度留在小圖裡。
    private static func lanczosImage(_ source: CGImage, width: Int, height: Int) -> CGImage? {
        let scale = CGFloat(width) / CGFloat(max(source.width, 1))
        let aspect = CGFloat(height) / max(CGFloat(source.height) * scale, 0.0001)
        let input = CIImage(cgImage: source)
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: kCIInputScaleKey)
        filter.setValue(aspect, forKey: kCIInputAspectRatioKey)
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent.integral)
    }

    private static func nearestImage(_ source: CGImage, width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .none
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func blend(smooth: CGImage, picked: CGImage, amount: Double) -> CGImage? {
        let clamped = min(1, max(0, amount))
        guard clamped > 0.001 else { return smooth }
        guard let smoothBytes = bytes(of: smooth), let pickedBytes = bytes(of: picked) else { return smooth }
        guard smoothBytes.count == pickedBytes.count, smooth.width == picked.width, smooth.height == picked.height else {
            return smooth
        }
        var mixed = smoothBytes
        let weight = UInt16(clamped * 256)
        for index in stride(from: 0, to: mixed.count, by: 4) {
            for channel in 0..<3 {
                let base = Int(smoothBytes[index + channel])
                let grain = Int(pickedBytes[index + channel]) - base
                let value = base + (grain * Int(weight)) / 256
                mixed[index + channel] = UInt8(min(255, max(0, value)))
            }
        }
        return image(mixed, width: smooth.width, height: smooth.height)
    }

    /// 參考 VSCO Film X 乳劑顆粒結構：
    /// 1. 雙層 36.87° 旋轉各向同性高斯晶格雜訊（Isotropic Rotated Gaussian Kernel Noise），徹底消除 Perlin 軸向垂直/水平條紋痕跡與低頻斑塊
    /// 2. 感知均衡的暗部/中間調響應曲線：柔和提升深暗部 toe roll-off 並讓中間調灰牆自然過渡，避免暗部出現突兀刺眼的亮白噪點
    /// 3. 微小座標擾動（Domain Warping）在邊緣處產生自然顆粒感，同時保持最大位移受控不扭歪照片
    private static func addFilmGrain(_ image: CGImage, settings: FilmGrainSettings) -> CGImage? {
        guard let source = bytes(of: image) else { return image }
        let width = image.width
        let height = image.height
        guard width > 1, height > 1 else { return image }
        var output = source
        let amount = Float(min(1, max(0, settings.size / 100)))
        let strength = Float(min(1, max(0, settings.strength / 100)))
        let shadow = Float(min(1, max(0, settings.shadow / 100)))
        let highlight = Float(min(1, max(0, settings.highlight / 100)))
        let midtone = shadow * 0.78 + highlight * 0.22

        // 顆粒基礎尺寸：使用雙層旋轉各向同性核，在平坦區域呈現如 VSCO 般均勻細膩且無方向性條紋的底片粒子
        let baseScale = 1.15 + amount * 0.75
        let fineScale = max(0.82, baseScale * 0.58)
        let jitter = (0.08 + amount * 0.22) * strength
        let seed = UInt32(truncatingIfNeeded: width &* 19 &+ height &* 7 &+ 11)
        let chroma: Float = 0.04

        for y in 0..<height {
            let fy = Float(y)
            for x in 0..<width {
                let fx = Float(x)

                // 1. 旋轉雙頻段各向同性底片顆粒場（36.87° 與 -53.13° 交錯晶格，消除垂直與水平共線痕跡）
                let rx = (fx * 0.8 - fy * 0.6) / baseScale
                let ry = (fx * 0.6 + fy * 0.8) / baseScale
                let fx2 = (fx * 0.6 + fy * 0.8) / fineScale + 37.2
                let fy2 = (-fx * 0.8 + fy * 0.6) / fineScale + 19.5

                let primaryGrain = isotropicKernelNoise(rx, ry, seed: seed)
                let secondaryGrain = isotropicKernelNoise(fx2, fy2, seed: seed &+ 17)
                let microGrain = gaussianPair(x, y, seed &+ 3).0
                let rawGrain = primaryGrain * 0.60 + secondaryGrain * 0.28 + microGrain * 0.12
                let grain = softContrastGrain(rawGrain)

                // 2. UV 微位移採樣：讓銳利邊緣微微融入顆粒，不產生波浪扭曲
                let sample = bilinear(
                    source,
                    width: width,
                    height: height,
                    x: fx + primaryGrain * jitter,
                    y: fy + secondaryGrain * jitter
                )

                // 3. 感知均衡的暗部 / 中間調 / 高光響應權重（兼具深邃暗核、強微對比與柔和深色邊界）
                let luma = sample.0 * 0.299 + sample.1 * 0.587 + sample.2 * 0.114
                // 放寬暗部 toe 曲線（0.01 ~ 0.26 平滑漸入），避免深黑背景爆出刺眼白點，同時在中間調灰牆完全釋放顆粒微對比
                let toe = smoothstep(0.01, 0.26, luma)
                let shoulder = 1.0 - smoothstep(0.88, 1.0, luma)
                let shadowMask = toe * pow(max(0, 1.0 - luma), 1.45)
                let highMask = shoulder * pow(luma, 2.0)
                let midMask = max(0, 1.0 - pow(max(0, 1.0 - luma), 1.8) - highMask) * smoothstep(0.05, 0.22, luma)

                let zonalWeight = (shadowMask * shadow * 0.78 + midMask * midtone * 1.18 + highMask * highlight * 0.58)
                let gain = zonalWeight * strength * 0.92

                // 4. 極低色偏與銀鹽光學密度軟疊加（強化深色顆粒暗核層次與最黑/最白對比）
                let chromaPair = gaussianPair(x &+ 13, y &+ 29, seed &+ 41)
                let gChroma = grain * (1.0 - chroma) + chromaPair.0 * chroma
                let bChroma = grain * (1.0 - chroma) + chromaPair.1 * chroma

                let index = (y * width + x) * 4
                output[index] = filmTint(sample.0, grain, gain, luma: luma)
                output[index + 1] = filmTint(sample.1, gChroma, gain, luma: luma)
                output[index + 2] = filmTint(sample.2, bChroma, gain, luma: luma)
            }
        }
        return self.image(output, width: width, height: height)
    }

    private static func softContrastGrain(_ noise: Float) -> Float {
        // S 型微對比展開並賦予銀鹽吸光暗核偏重：使負向暗點更紮實深邃、正向亮點清晰，重現 VSCO 豐富的深淺顆粒層次
        let scaled = noise * 1.48
        let sCurve = scaled / sqrt(1.0 + scaled * scaled * 0.38)
        return sCurve < 0 ? sCurve * 1.18 : sCurve * 1.02
    }

    private static func filmTint(_ base: Float, _ grain: Float, _ gain: Float, luma: Float) -> UInt8 {
        // 保持深色區正向亮點阻尼（不突兀），同時拉開中灰與明暗顆粒的對比跨度（P99 - P1 達 VSCO 同級 ~70 階）
        let color = min(1.24, 0.66 + 0.34 * base / max(luma, 0.14))
        let toneEnvelope = 0.22 + 0.88 * sqrt(max(0.02, luma)) * (1.0 - 0.30 * luma)
        let asymmetricDamp: Float
        if luma < 0.26 {
            let t = luma / 0.26
            asymmetricDamp = grain > 0 ? (0.48 + 0.52 * t) : (0.76 + 0.24 * t)
        } else {
            // 中間調與亮部賦予深色銀鹽暗點更立體的下沉力道，解決「只有淺色噪點、缺乏深色層次」的問題
            asymmetricDamp = grain < 0 ? 1.12 : 1.0
        }
        let delta = grain * gain * 0.64 * color * toneEnvelope * asymmetricDamp
        let lifted = base + delta
        return UInt8(min(255, max(0, (lifted * 255).rounded())))
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ value: Float) -> Float {
        let span = max(edge1 - edge0, 0.0001)
        let t = min(1, max(0, (value - edge0) / span))
        return t * t * (3 - 2 * t)
    }

    /// 各向同性徑向高斯晶格雜訊（Isotropic Radial Kernel Noise），在 3x3 鄰域以圓對稱權重合成，無軸向條紋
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

    /// 無方向性 2D 非線性整數雜湊（PCG / Murmur 混合），徹底消除軸向共線與模數截斷偏置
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

    private static func gaussianPair(_ x: Int, _ y: Int, _ seed: UInt32) -> (Float, Float) {
        let h = hash2D(x, y, seed)
        // 近似高斯分布（Irwin-Hall 零均值對稱合成），消除均勻分布的尖銳邊界
        return ((h.0 + h.1) * 0.7071, (h.1 + h.2) * 0.7071)
    }

    private static func bilinear(
        _ bytes: [UInt8],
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
        func channel(_ px: Int, _ py: Int, _ offset: Int) -> Float {
            Float(bytes[(py * width + px) * 4 + offset]) / 255
        }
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

/// 只描述中間那張算好的照片。白邊顏色、文字、簽名不在這裡。
private nonisolated struct PhotoSlotKey: Equatable, Sendable {
    var source: ObjectIdentifier
    var pixelWidth: Int
    var pixelHeight: Int
    var displayWidth: Int
    var displayHeight: Int
    var placeX: CGFloat
    var placeY: CGFloat
    var placeWidth: CGFloat
    var placeHeight: CGFloat
    var retainedGrain: Double

    init(source: CGImage, scene: FrameScene, settings: OutputSettings) {
        self.source = ObjectIdentifier(source)
        pixelWidth = source.width
        pixelHeight = source.height
        displayWidth = scene.display.width
        displayHeight = scene.display.height
        placeX = scene.imageRect.minX - CGFloat(scene.display.x)
        placeY = scene.imageRect.minY - CGFloat(scene.display.y)
        placeWidth = scene.imageRect.width
        placeHeight = scene.imageRect.height
        retainedGrain = settings.effectiveRetainedGrain
    }
}

private nonisolated final class FinishedPhotoCache: @unchecked Sendable {
    private let lock = NSLock()
    private var key: PhotoSlotKey?
    private var base: CGImage?
    private var film: FilmGrainSettings?
    private var finished: CGImage?

    func matchesBase(_ key: PhotoSlotKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self.key == key && base != nil
    }

    func matchesFinished(_ key: PhotoSlotKey, film: FilmGrainSettings) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self.key == key && self.film == film && finished != nil
    }

    func baseImage(for key: PhotoSlotKey) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard self.key == key else { return nil }
        return base
    }

    func finishedImage(for key: PhotoSlotKey, film: FilmGrainSettings) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard self.key == key, self.film == film else { return nil }
        return finished
    }

    func storeBase(_ image: CGImage, for key: PhotoSlotKey) {
        lock.lock()
        defer { lock.unlock() }
        self.key = key
        base = image
        film = nil
        finished = nil
    }

    func storeFinished(_ image: CGImage, film: FilmGrainSettings, for key: PhotoSlotKey) {
        lock.lock()
        defer { lock.unlock() }
        guard self.key == key else { return }
        self.film = film
        finished = image
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        key = nil
        base = nil
        film = nil
        finished = nil
    }
}
