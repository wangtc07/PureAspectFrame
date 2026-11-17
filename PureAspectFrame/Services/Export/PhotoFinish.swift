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
        if film.isOn, film.strength > 0.5, let grained = FilmGrainEngine.addFilmGrain(base, settings: film) {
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
        return FilmGrainEngine.blend(smooth: smooth, picked: picked, amount: settings.effectiveRetainedGrain) ?? smooth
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
                gapPercent: gapPercent(in: document, unitCanvas: probe.unitCanvas),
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

    private static func gapPercent(in document: FrameDocument, unitCanvas: CGRect) -> Double {
        guard let gap = document.layers.split?.gap else { return 0 }
        switch gap {
        case .custom(let percent):
            return percent.value
        case .platform(let platform):
            let ratio = SNSDisplaySpec.spec(for: platform).sourceSeamGapToMediaHeight
            let longEdge = max(unitCanvas.width, unitCanvas.height)
            guard ratio > 0, longEdge > 0 else { return 0 }
            return Double(ratio * unitCanvas.height / longEdge * 100)
        case .xCalibrated(let calibration):
            let ratio = SNSDisplaySpec.xSourceSeamGapToMediaHeight(for: calibration)
            let longEdge = max(unitCanvas.width, unitCanvas.height)
            guard longEdge > 0 else { return 0 }
            return Double(ratio * unitCanvas.height / longEdge * 100)
        }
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
