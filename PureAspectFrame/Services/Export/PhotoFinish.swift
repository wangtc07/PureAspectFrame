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
    /// 1. 雙頻段梯度雜訊（Organic Gradient Noise）加上局部乳劑團塊包絡（Clumping Envelope），解決造點過度均勻的數位感
    /// 2. 微小座標擾動（Domain Warping）在邊緣處產生有機顆粒破碎，同時保持最大位移受控不扭歪照片
    /// 3. 暗部/中間調/高光平滑三區段響應曲線與 S-Curve 軟截斷疊加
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
        let midtone = shadow * 0.62 + highlight * 0.38

        // 顆粒基礎尺寸與高低頻比例（模擬底片鹵化銀成團結構，而非單一像素白雜訊）
        let baseScale = 1.35 + amount * 1.15
        let fineScale = max(0.85, baseScale * 0.48)
        let clumpScale = baseScale * 2.65
        let jitter = (0.12 + amount * 0.32) * strength
        let seed = UInt32(truncatingIfNeeded: width &* 19 &+ height &* 7 &+ 11)
        let chroma: Float = 0.08

        for y in 0..<height {
            let fy = Float(y)
            for x in 0..<width {
                let fx = Float(x)

                // 1. 局部團塊包絡（Clumping Envelope）：讓底片顆粒在不同微小區域有疏密與強弱變化，消除均勻磨砂感
                let clumpNoise = organicNoise(fx / clumpScale + 13.7, fy / clumpScale + 29.3, seed: seed &+ 5)
                let clumpEnvelope = 0.28 + 1.32 * smoothstep(-0.55, 0.55, clumpNoise)

                // 2. 多頻段有機底片顆粒場（粗團塊 + 細顆粒 + 微量隨機晶體）
                let coarseGrain = organicNoise(fx / baseScale, fy / baseScale, seed: seed)
                let fineGrain = organicNoise(fx / fineScale + 31.4, fy / fineScale + 17.8, seed: seed &+ 13)
                let microSpeck = hashUnit(x, y, seed &+ 3)
                let fineMix = 0.28 - amount * 0.10
                let rawGrain = coarseGrain * (1.0 - fineMix - 0.06) + fineGrain * fineMix + microSpeck * 0.06
                let grain = softContrastGrain(rawGrain) * clumpEnvelope + clumpNoise * 0.16

                // 3. UV 微位移採樣：讓高反差邊緣被顆粒自然打散，同時限制位移半徑不產生波浪扭曲
                let sample = bilinear(
                    source,
                    width: width,
                    height: height,
                    x: fx + coarseGrain * jitter,
                    y: fy + fineGrain * jitter
                )

                // 4. 感知亮度與三區段（暗部 / 中間調 / 高光）有機響應權重
                let luma = sample.0 * 0.299 + sample.1 * 0.587 + sample.2 * 0.114
                let toe = smoothstep(0.0, 0.045, luma)
                let shoulder = 1.0 - smoothstep(0.92, 1.0, luma)
                let shadowMask = pow(max(0, 1.0 - luma), 2.1)
                let highMask = pow(luma, 2.1)
                let midMask = max(0, 1.0 - shadowMask - highMask)

                let zonalWeight = (shadowMask * shadow + midMask * midtone + highMask * highlight) * toe * shoulder
                let gain = zonalWeight * strength * 0.78

                // 5. 微量染料層色偏與光學密度軟疊加（Soft-Clipping Blend）
                let greenGrain = organicNoise(fx / baseScale + 17.3, fy / baseScale + 29.1, seed: seed &+ 19) * clumpEnvelope
                let blueGrain = organicNoise(fx / baseScale + 43.7, fy / baseScale + 11.8, seed: seed &+ 29) * clumpEnvelope
                let gChroma = grain * (1.0 - chroma) + greenGrain * chroma
                let bChroma = grain * (1.0 - chroma) + blueGrain * chroma

                let index = (y * width + x) * 4
                output[index] = filmTint(sample.0, grain, gain, luma: luma)
                output[index + 1] = filmTint(sample.1, gChroma, gain, luma: luma)
                output[index + 2] = filmTint(sample.2, bChroma, gain, luma: luma)
            }
        }
        return self.image(output, width: width, height: height)
    }

    private static func softContrastGrain(_ noise: Float) -> Float {
        // 增強乳劑顆粒核心存在感，同時在極端值平滑收斂
        let scaled = noise * 1.35
        return scaled / (1.0 + abs(scaled) * 0.35)
    }

    private static func filmTint(_ base: Float, _ grain: Float, _ gain: Float, luma: Float) -> UInt8 {
        let color = min(1.65, 0.42 + 0.58 * base / max(luma, 0.06))
        let softLightCurve = base * (1.0 - base) * 1.85 + 0.38
        let lifted = base + grain * gain * 0.58 * color * softLightCurve
        return UInt8(min(255, max(0, (lifted * 255).rounded())))
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ value: Float) -> Float {
        let span = max(edge1 - edge0, 0.0001)
        let t = min(1, max(0, (value - edge0) / span))
        return t * t * (3 - 2 * t)
    }

    /// 2D 梯度雜訊（Gradient / Perlin-style Organic Noise），消除方格感並產生自然鹵化銀團塊
    private static func organicNoise(_ x: Float, _ y: Float, seed: UInt32) -> Float {
        let x0 = Int(floor(x))
        let y0 = Int(floor(y))
        let fx = x - Float(x0)
        let fy = y - Float(y0)
        // Quintic 平滑插值曲線 6t^5 - 15t^4 + 10t^3，消除晶格邊界折線
        let ux = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
        let uy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)

        let a = gradDot(x0, y0, fx, fy, seed)
        let b = gradDot(x0 + 1, y0, fx - 1, fy, seed)
        let c = gradDot(x0, y0 + 1, fx, fy - 1, seed)
        let d = gradDot(x0 + 1, y0 + 1, fx - 1, fy - 1, seed)

        let top = a + (b - a) * ux
        let bottom = c + (d - c) * ux
        return (top + (bottom - top) * uy) * 1.414
    }

    private static func gradDot(_ ix: Int, _ iy: Int, _ dx: Float, _ dy: Float, _ seed: UInt32) -> Float {
        let gx = hashUnit(ix, iy, seed)
        let gy = hashUnit(ix &+ 59, iy &+ 37, seed &+ 97)
        let len = max(0.001, (gx * gx + gy * gy).squareRoot())
        return (gx / len) * dx + (gy / len) * dy
    }

    private static func hashUnit(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
        var n = UInt32(bitPattern: Int32(truncatingIfNeeded: x)) &* 374761393
        n &+= UInt32(bitPattern: Int32(truncatingIfNeeded: y)) &* 668265263
        n &+= seed
        n = (n ^ (n >> 13)) &* 1274126177
        return Float(n % 10_000) / 5_000 - 1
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
