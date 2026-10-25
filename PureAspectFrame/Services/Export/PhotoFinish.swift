import CoreGraphics
import CoreImage
import Foundation

enum PhotoFinish {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    static func image(source: CGImage, scene: FrameScene, settings: OutputSettings) -> CGImage? {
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
        var mixed = blend(smooth: smooth, picked: picked, amount: settings.effectiveRetainedGrain) ?? smooth
        if settings.effectiveFilmGrain.isOn {
            mixed = addFilmGrain(mixed, settings: settings.effectiveFilmGrain) ?? mixed
        }
        return mixed
    }

    static func slices(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) -> [CGImage] {
        let pixels = pixels(document: document, photoPixelSize: CGSize(width: photo.width, height: photo.height))
        let scene = FrameScene(
            document: document,
            photoPixelSize: CGSize(width: photo.width, height: photo.height),
            crop: crop,
            pixels: pixels,
            exif: exif
        )
        let finished = image(source: photo, scene: scene, settings: document.output)
        return ImageRendererService.renderSlices(scene: scene, photo: photo, finishedPhoto: finished)
    }

    static func pixels(document: FrameDocument, photoPixelSize: CGSize) -> ScenePixels {
        switch document.output.effectiveSize {
        case .snsHigh:
            return ExportFormat.sns.pixels(for: document, photoPixelSize: photoPixelSize)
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
        let placed: CGImage
        if lanczos, let scaled = lanczosImage(source, width: max(1, Int(rect.width.rounded()))) {
            placed = scaled
            context.interpolationQuality = .none
            context.draw(placed, in: CGRect(x: rect.minX, y: canvas.height - rect.maxY, width: rect.width, height: rect.height))
        } else {
            context.interpolationQuality = .none
            context.draw(source, in: CGRect(x: rect.minX, y: canvas.height - rect.maxY, width: rect.width, height: rect.height))
        }
        return context.makeImage()
    }

    private static func lanczosImage(_ source: CGImage, width: Int) -> CGImage? {
        let scale = CGFloat(width) / CGFloat(max(source.width, 1))
        let input = CIImage(cgImage: source)
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: kCIInputScaleKey)
        filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent)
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

    private static func addFilmGrain(_ image: CGImage, settings: FilmGrainSettings) -> CGImage? {
        guard var bytes = bytes(of: image) else { return image }
        let cell = max(1, Int((settings.size / 100 * 28).rounded()))
        let amplitude = settings.strength / 100 * 42
        var noise = SplitMix64(seed: UInt64(image.width * 19 + image.height * 7 + cell * 13))
        let columns = (image.width / cell) + 2
        let rows = (image.height / cell) + 2
        var field = [Double](repeating: 0, count: columns * rows)
        for index in field.indices {
            field[index] = noise.nextUnit() * 2 - 1
        }
        for y in 0..<image.height {
            for x in 0..<image.width {
                let sample = field[(y / cell) * columns + (x / cell)]
                let offset = (y * image.width + x) * 4
                let luma = (Double(bytes[offset]) * 0.299 + Double(bytes[offset + 1]) * 0.587 + Double(bytes[offset + 2]) * 0.114) / 255
                let midtone = 1 - abs(luma - 0.5) * 2
                let delta = sample * amplitude * midtone
                for channel in 0..<3 {
                    let value = Double(bytes[offset + channel]) + delta
                    bytes[offset + channel] = UInt8(min(255, max(0, value.rounded())))
                }
            }
        }
        return self.image(bytes, width: image.width, height: image.height)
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

private struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func nextUnit() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z % 10_000) / 10_000
    }
}
