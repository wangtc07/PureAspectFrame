import CoreGraphics
import Foundation
import Testing
@testable import PureAspectFrame

@MainActor
struct PhotoFinishReuseTests {
    @Test func colorAndTextReuseTheFinishedPhoto() throws {
        PhotoFinish.resetReuseCache()
        var stack = LayerStack()
        let borderID = try stack.addBorder(color: .white, sizing: .equal(Percent(8)))
        var document = FrameDocument(
            layers: stack,
            output: OutputSettings(isAdded: true, size: .custom(width: 240), retainedGrain: 0)
        )
        let photo = DemoImageProvider.makeDemoImage(width: 200, height: 150)

        let first = finished(document, photo)
        let whiteSheet = try #require(PhotoFinish.slices(
            document: document,
            photo: photo,
            crop: .identity,
            exif: nil
        ).first)

        document.layers.setColor(RGBColor(red: 1, green: 0, blue: 0), on: borderID)
        #expect(PhotoFinish.reusesFinishedPhoto(document: document, photo: photo, crop: .identity, exif: nil))
        let colored = finished(document, photo)
        let redSheet = try #require(PhotoFinish.slices(
            document: document,
            photo: photo,
            crop: .identity,
            exif: nil
        ).first)
        #expect(colored === first)
        #expect(greenTotal(whiteSheet) != greenTotal(redSheet))

        document.signatureText = "改了文字"
        document.layers.setInfo(
            InfoBar(
                spacing: Percent(0),
                regions: [InfoRegion(alignment: .center, bricks: [.fixedText("標題")])]
            ),
            at: .frameBottom
        )
        #expect(PhotoFinish.reusesFinishedPhoto(document: document, photo: photo, crop: .identity, exif: nil))
        #expect(finished(document, photo) === first)

        try document.layers.setSizing(.equal(Percent(24)), on: borderID)
        #expect(!PhotoFinish.reusesFinishedPhoto(document: document, photo: photo, crop: .identity, exif: nil))
        #expect(finished(document, photo) !== first)
    }

    @Test func grainChangeRendersANewPhoto() throws {
        PhotoFinish.resetReuseCache()
        var stack = LayerStack()
        _ = try stack.addBorder(color: .white, sizing: .equal(Percent(8)))
        var document = FrameDocument(
            layers: stack,
            output: OutputSettings(isAdded: true, size: .custom(width: 180), retainedGrain: 0)
        )
        let photo = DemoImageProvider.makeDemoImage(width: 160, height: 120)
        let smooth = finished(document, photo)
        document.output.retainedGrain = 1
        #expect(finished(document, photo) !== smooth)
    }

    @Test func quickImportUsesTheSameFinishAsExport() throws {
        PhotoFinish.resetReuseCache()
        let photo = DemoImageProvider.makeDemoImage(width: 240, height: 180)
        let document = QuickImportRendering.document(for: nil)
        let slices = QuickImportRendering.slices(document: document, photo: photo, exif: nil)
        let direct = PhotoFinish.slices(document: document, photo: photo, crop: .identity, exif: nil)
        let slice = try #require(slices.first)
        let directSlice = try #require(direct.first)
        #expect(slice.width == directSlice.width)
        #expect(slice.height == directSlice.height)
        #expect(slice.width == 1080)

        var remembered = document
        remembered.output = OutputSettings(isAdded: true, size: .custom(width: 220), retainedGrain: 0)
        let template = FrameTemplate(name: "記住輸出", document: remembered)
        let loaded = QuickImportRendering.document(for: template)
        #expect(loaded.output == remembered.output)
        let custom = try #require(QuickImportRendering.slices(document: loaded, photo: photo, exif: nil).first)
        #expect(custom.width != slice.width)
    }

    @Test func filmGrainAtTheFailedSizeIsNotAMosaic() throws {
        PhotoFinish.resetReuseCache()
        let photo = flatGray(width: 96, height: 96)
        let mild = try #require(grained(photo, size: 30, strength: 80))
        let coarse = try #require(grained(photo, size: 100, strength: 80))

        #expect(longestFlatRun(mild) < 8)
        #expect(uniqueReds(coarse) > 30)
        #expect(staysNeutral(mild))
    }

    @Test func splitGapStays1080OnTheFinishPath() {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 2, gap: .custom(Percent(1))))
        let document = FrameDocument(layers: stack, output: OutputSettings(isAdded: true))
        let size = CGSize(width: 6000, height: 4000)
        let scene = FrameScene(
            document: document,
            photoPixelSize: size,
            pixels: PhotoFinish.pixels(document: document, photoPixelSize: size)
        )
        #expect(scene.slices.count == 2)
        #expect(scene.slices.allSatisfy { $0.width == 1080 })
    }

    private func finished(_ document: FrameDocument, _ photo: CGImage) -> CGImage? {
        let size = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(
            document: document,
            photoPixelSize: size,
            pixels: PhotoFinish.pixels(document: document, photoPixelSize: size)
        )
        return PhotoFinish.image(source: photo, scene: scene, settings: document.output)
    }

    private func grained(_ photo: CGImage, size: Double, strength: Double) -> CGImage? {
        let document = FrameDocument(
            output: OutputSettings(
                isAdded: true,
                size: .custom(width: photo.width),
                retainedGrain: 0,
                filmGrain: FilmGrainSettings(isOn: true, strength: strength, size: size)
            )
        )
        return finished(document, photo)
    }

    @Test func changingFilmGrainReusesTheScaledPhoto() {
        PhotoFinish.resetReuseCache()
        var document = FrameDocument(
            output: OutputSettings(
                isAdded: true,
                size: .custom(width: 80),
                retainedGrain: 0,
                filmGrain: FilmGrainSettings(isOn: true, strength: 40, size: 20)
            )
        )
        let photo = flatGray(width: 80, height: 80)
        _ = finished(document, photo)
        document.output.filmGrain.size = 90
        #expect(PhotoFinish.reusesBasePhoto(document: document, photo: photo, crop: .identity, exif: nil))
        #expect(!PhotoFinish.reusesFinishedPhoto(document: document, photo: photo, crop: .identity, exif: nil))
    }

    @Test func customExportIsTheRequestedWidthNotTheSource() throws {
        PhotoFinish.resetReuseCache()
        let photo = DemoImageProvider.makeDemoImage(width: 640, height: 480)
        let document = FrameDocument(
            output: OutputSettings(isAdded: true, size: .custom(width: 160), retainedGrain: 0)
        )
        let slice = try #require(PhotoFinish.slices(document: document, photo: photo, crop: .identity, exif: nil).first)
        #expect(slice.width == 160)
        #expect(slice.width < photo.width)
    }

    @Test func largeGrainDoesNotWarpThePhoto() throws {
        PhotoFinish.resetReuseCache()
        let photo = hardSplit(width: 80, height: 36)
        let grainedImage = try #require(grained(photo, size: 90, strength: 90))
        #expect(midtonesAwayFromSplit(grainedImage) == 0)
    }

    @Test func filmGrainIsStrongerInShadowsThanHighlights() throws {
        PhotoFinish.resetReuseCache()
        let dark = try #require(grained(flatGray(width: 72, height: 72, level: 0.16), size: 70, strength: 80))
        PhotoFinish.resetReuseCache()
        let bright = try #require(grained(flatGray(width: 72, height: 72, level: 0.9), size: 70, strength: 80))
        #expect(meanAbsoluteDeviation(dark, from: 0.16) > meanAbsoluteDeviation(bright, from: 0.9) * 2)
    }

    @Test func filmGrainIsIsotropicAndBalancedAcrossShadowsAndMidtones() throws {
        PhotoFinish.resetReuseCache()
        let flat = flatGray(width: 160, height: 160, level: 0.45)
        let grainedFlat = try #require(grained(flat, size: 54, strength: 98))

        // 1. 各向同性與無軸向條紋感（Isotropic & No Directional Streaks）：
        let corrH1 = directionalCorrelation(grainedFlat, dx: 1, dy: 0)
        let corrV1 = directionalCorrelation(grainedFlat, dx: 0, dy: 1)
        let corrH2 = directionalCorrelation(grainedFlat, dx: 2, dy: 0)
        let corrV2 = directionalCorrelation(grainedFlat, dx: 0, dy: 2)
        #expect(abs(corrH1 - corrV1) < 0.025)
        #expect(abs(corrH2 - corrV2) < 0.025)

        // 2. 充足的最黑與最白對比，同時保有豐富的中間過渡調（對標 VSCO 圖 4 的三階灰階質感，避免二值化過多深黑點）：
        // - 在 strength 81, size 30 下，整體強度貼近 16:01 版本的溫和感（MAD 介於 7.2 ~ 10.5），但具備深淺顆粒極端值對比（P99 - P1 >= 44）
        // - 中間調顆粒佔比（距離均值 ±8 階內）>= 44%，且極端深黑顆粒（低於均值 22 階以上）佔比控制在 1.2% ~ 5.5% 之間，不讓深色噪點過多泛濫
        PhotoFinish.resetReuseCache()
        let wallAt81 = try #require(grained(flatGray(width: 120, height: 120, level: 0.45), size: 30, strength: 81))
        let wallMAD = meanAbsoluteDeviation(wallAt81, from: 0.45)
        #expect(wallMAD >= 7.2 && wallMAD <= 10.5)
        #expect(percentileSpan(wallAt81, low: 0.01, high: 0.99) >= 44.0)
        #expect(midtoneGrainFraction(wallAt81, baseLevel: 0.45, within: 8.0) >= 0.44)
        let extremeDark = darkCoreFraction(wallAt81, baseLevel: 0.45, dropAtLeast: 22.0)
        #expect(extremeDark >= 0.012 && extremeDark <= 0.055)

        // 3. 高光（膚色/亮部 level 0.80）與暗部/中灰的明顯區隔：
        // 在預設高光 (highlight=15, shadow=100, strength=81) 下，亮膚色 (level 0.80) 的噪點必須明顯比中灰牆面輕柔許多（MAD <= 中灰的 0.36 倍）
        PhotoFinish.resetReuseCache()
        let brightSkin = try #require(grained(flatGray(width: 96, height: 96, level: 0.80), size: 30, strength: 81))
        let skinMAD = meanAbsoluteDeviation(brightSkin, from: 0.80)
        #expect(skinMAD <= wallMAD * 0.36)

        // 4. 深色區域與中間調區域的對比均衡：
        PhotoFinish.resetReuseCache()
        let shadowRegion = try #require(grained(flatGray(width: 96, height: 96, level: 0.16), size: 54, strength: 98))
        PhotoFinish.resetReuseCache()
        let midWall = try #require(grained(flatGray(width: 96, height: 96, level: 0.48), size: 54, strength: 98))
        let shadowDev = meanAbsoluteDeviation(shadowRegion, from: 0.16)
        let midDev = meanAbsoluteDeviation(midWall, from: 0.48)
        #expect(shadowDev <= midDev * 0.78)
        #expect(maxBrightSpike(shadowRegion, baseLevel: 0.16) < 11.5)
    }

    private func midtoneGrainFraction(_ image: CGImage, baseLevel: Double, within: Double) -> Double {
        let base = baseLevel * 255.0
        let samples = reds(image).map { Double($0) }
        guard !samples.isEmpty else { return 0 }
        let count = samples.filter { abs($0 - base) <= within }.count
        return Double(count) / Double(samples.count)
    }

    private func percentileSpan(_ image: CGImage, low: Double, high: Double) -> Double {
        let sorted = reds(image).map { Double($0) }.sorted()
        guard !sorted.isEmpty else { return 0 }
        let iLow = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * low).rounded())))
        let iHigh = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * high).rounded())))
        return sorted[iHigh] - sorted[iLow]
    }

    private func darkCoreFraction(_ image: CGImage, baseLevel: Double, dropAtLeast: Double) -> Double {
        let base = baseLevel * 255.0
        let samples = reds(image).map { Double($0) }
        guard !samples.isEmpty else { return 0 }
        let count = samples.filter { (base - $0) >= dropAtLeast }.count
        return Double(count) / Double(samples.count)
    }

    private func directionalCorrelation(_ image: CGImage, dx: Int, dy: Int) -> Double {
        let samples = reds(image).map { Double($0) }
        let width = image.width
        let height = image.height
        guard samples.count > 1 else { return 0 }
        let mean = samples.reduce(0, +) / Double(samples.count)
        var num = 0.0
        var den = 0.0
        let yStart = max(0, -dy)
        let yEnd = min(height, height - dy)
        let xStart = max(0, -dx)
        let xEnd = min(width, width - dx)
        for y in yStart..<yEnd {
            for x in xStart..<xEnd {
                let a = samples[y * width + x] - mean
                let b = samples[(y + dy) * width + (x + dx)] - mean
                num += a * b
                den += a * a
            }
        }
        return den > 0 ? num / den : 0
    }

    private func patchMeanSpread(_ image: CGImage, patchSize: Int) -> Double {
        let samples = reds(image).map { Double($0) }
        let width = image.width
        let height = image.height
        var patchMeans: [Double] = []
        var y = 0
        while y + patchSize <= height {
            var x = 0
            while x + patchSize <= width {
                var sum = 0.0
                for dy in 0..<patchSize {
                    for dx in 0..<patchSize {
                        sum += samples[(y + dy) * width + (x + dx)]
                    }
                }
                patchMeans.append(sum / Double(patchSize * patchSize))
                x += patchSize
            }
            y += patchSize
        }
        guard patchMeans.count > 1 else { return 0 }
        let mean = patchMeans.reduce(0, +) / Double(patchMeans.count)
        let variance = patchMeans.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(patchMeans.count)
        return variance.squareRoot()
    }

    private func maxBrightSpike(_ image: CGImage, baseLevel: Double) -> Double {
        let base = baseLevel * 255.0
        let samples = reds(image).map { Double($0) }
        return samples.map { $0 - base }.max() ?? 0
    }

    private func patchDeviationSpread(_ image: CGImage, patchSize: Int) -> Double {
        let samples = reds(image).map { Double($0) }
        let width = image.width
        let height = image.height
        let globalMean = samples.reduce(0, +) / Double(samples.count)
        var patchDevs: [Double] = []
        var y = 0
        while y + patchSize <= height {
            var x = 0
            while x + patchSize <= width {
                var sum = 0.0
                for dy in 0..<patchSize {
                    for dx in 0..<patchSize {
                        sum += abs(samples[(y + dy) * width + (x + dx)] - globalMean)
                    }
                }
                patchDevs.append(sum / Double(patchSize * patchSize))
                x += patchSize
            }
            y += patchSize
        }
        guard patchDevs.count > 1 else { return 0 }
        let meanDev = patchDevs.reduce(0, +) / Double(patchDevs.count)
        let variance = patchDevs.reduce(0) { $0 + ($1 - meanDev) * ($1 - meanDev) } / Double(patchDevs.count)
        return variance.squareRoot()
    }

    private func flatGray(width: Int, height: Int, level: CGFloat = 0.5) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: level, green: level, blue: level, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func hardSplit(width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setAllowsAntialiasing(false)
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    private func midtonesAwayFromSplit(_ image: CGImage) -> Int {
        let samples = reds(image)
        let mid = image.width / 2
        var count = 0
        for y in 0..<image.height {
            for x in 0..<image.width where abs(x - mid) > 2 {
                let value = samples[y * image.width + x]
                if value > 20 && value < 235 { count += 1 }
            }
        }
        return count
    }

    private func reds(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var samples: [UInt8] = []
        samples.reserveCapacity(image.width * image.height)
        for index in stride(from: 0, to: data.count, by: 4) {
            samples.append(data[index])
        }
        return samples
    }

    private func longestFlatRun(_ image: CGImage) -> Int {
        let samples = reds(image)
        var longest = 1
        var run = 1
        let width = image.width
        for index in 1..<samples.count {
            if index % width != 0, samples[index] == samples[index - 1] {
                run += 1
                longest = max(longest, run)
            } else {
                run = 1
            }
        }
        return longest
    }

    private func uniqueReds(_ image: CGImage) -> Int {
        Set(reds(image)).count
    }

    private func meanAbsoluteDeviation(_ image: CGImage, from level: Double) -> Double {
        let target = level * 255
        let samples = reds(image)
        guard !samples.isEmpty else { return 0 }
        let total = samples.reduce(0.0) { $0 + abs(Double($1) - target) }
        return total / Double(samples.count)
    }

    private func staysNeutral(_ image: CGImage) -> Bool {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for index in stride(from: 0, to: data.count, by: 4) {
            if abs(Int(data[index]) - Int(data[index + 1])) > 24 { return false }
            if abs(Int(data[index + 1]) - Int(data[index + 2])) > 24 { return false }
        }
        return true
    }

    private func greenTotal(_ image: CGImage) -> Int {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(
            data: &data,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return -1 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var total = 0
        for index in stride(from: 1, to: data.count, by: 4) {
            total += Int(data[index])
        }
        return total
    }
}
