import CoreGraphics
import Foundation

public nonisolated enum ScenePixels: Equatable, Sendable {
    /// 橫式長邊 1920，正方形 1080，直式寬 1080。
    case sns
    case longEdge(Int)
}

public nonisolated struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    /// 左上原點、順時針 90°：(x,y) → (H-y,x)，畫布變 (H,W)。
    fileprivate func rotated90Clockwise(oldCanvasHeight: Int) -> PixelRect {
        let c0 = (x: oldCanvasHeight - y, y: x)
        let c1 = (x: oldCanvasHeight - y, y: x + width)
        let c2 = (x: oldCanvasHeight - (y + height), y: x)
        let c3 = (x: oldCanvasHeight - (y + height), y: x + width)
        let minX = min(c0.x, c1.x, c2.x, c3.x)
        let maxX = max(c0.x, c1.x, c2.x, c3.x)
        let minY = min(c0.y, c1.y, c2.y, c3.y)
        let maxY = max(c0.y, c1.y, c2.y, c3.y)
        return PixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public nonisolated struct RingFrame: Equatable, Sendable {
    public var id: BorderRing.ID
    public var outer: PixelRect
    public var color: RGBColor
    public var opacity: Double
    /// 顯示框外緣到這一圈外緣的像素距離。
    public var top: Int
    public var bottom: Int
    public var left: Int
    public var right: Int

    fileprivate func rotated90Clockwise(oldCanvasHeight: Int) -> RingFrame {
        RingFrame(
            id: id,
            outer: outer.rotated90Clockwise(oldCanvasHeight: oldCanvasHeight),
            color: color,
            opacity: opacity,
            top: left,
            bottom: right,
            left: bottom,
            right: top
        )
    }
}

public nonisolated struct InfoFrame: Equatable, Sendable {
    public var slot: InfoSlot
    public var barTop: Int?
    public var barBottom: Int?
    public var textRect: CGRect
    public var textRects: [CGRect]
    public var unrotatedSize: CGSize
    public var placedSize: CGSize
    public var renderedTexts: [String]
    public var textColor: RGBColor
    /// 有透明簽名圖時，畫在這個矩形裡。
    public var signatureImageRect: CGRect?

    public init(
        slot: InfoSlot,
        barTop: Int?,
        barBottom: Int?,
        textRect: CGRect,
        textRects: [CGRect],
        unrotatedSize: CGSize,
        placedSize: CGSize,
        renderedTexts: [String] = [],
        textColor: RGBColor = .init(red: 0.5, green: 0.5, blue: 0.5),
        signatureImageRect: CGRect? = nil
    ) {
        self.slot = slot
        self.barTop = barTop
        self.barBottom = barBottom
        self.textRect = textRect
        self.textRects = textRects
        self.unrotatedSize = unrotatedSize
        self.placedSize = placedSize
        self.renderedTexts = renderedTexts
        self.textColor = textColor
        self.signatureImageRect = signatureImageRect
    }

    fileprivate func rotated90Clockwise(oldCanvasHeight: CGFloat) -> InfoFrame {
        InfoFrame(
            slot: slot.rotated90Clockwise,
            barTop: barTop,
            barBottom: barBottom,
            textRect: textRect.rotated90Clockwise(oldCanvasHeight: oldCanvasHeight),
            textRects: textRects.map { $0.rotated90Clockwise(oldCanvasHeight: oldCanvasHeight) },
            unrotatedSize: CGSize(width: unrotatedSize.height, height: unrotatedSize.width),
            placedSize: CGSize(width: placedSize.height, height: placedSize.width),
            renderedTexts: renderedTexts,
            textColor: textColor,
            signatureImageRect: signatureImageRect?.rotated90Clockwise(oldCanvasHeight: oldCanvasHeight)
        )
    }
}

private extension CGRect {
    func rotated90Clockwise(oldCanvasHeight: CGFloat) -> CGRect {
        let corners = [
            CGPoint(x: minX, y: minY),
            CGPoint(x: maxX, y: minY),
            CGPoint(x: minX, y: maxY),
            CGPoint(x: maxX, y: maxY)
        ].map { CGPoint(x: oldCanvasHeight - $0.y, y: $0.x) }
        let xs = corners.map(\.x)
        let ys = corners.map(\.y)
        return CGRect(
            x: xs.min() ?? 0,
            y: ys.min() ?? 0,
            width: (xs.max() ?? 0) - (xs.min() ?? 0),
            height: (ys.max() ?? 0) - (ys.min() ?? 0)
        )
    }
}

public nonisolated enum HitTarget: Equatable, Sendable {
    case background
    case photo
    case border(BorderRing.ID)
    case info(InfoSlot)
}

public nonisolated struct FrameScene: Equatable, Sendable {
    public var unitCanvas: CGRect
    public var unitDisplay: CGRect
    public var canvasSize: PixelRect
    public var display: PixelRect
    public var imageRect: CGRect
    public var ringFrames: [RingFrame]
    /// 邊寬百分比的允許範圍。上限是還能讓顯示框短邊達到畫布短邊 10% 的值。
    public var allowedRange: ClosedRange<Double>
    public var longEdgePixels: Int
    public var infoFrames: [InfoFrame]
    public var slices: [PixelRect]
    public var guideXs: [Int]
    public var guideYs: [Int]
    public var fileGap: Int
    public var frostRadiusPixels: Int
    public var backgroundColor: RGBColor
    public var signatureImagePNG: Data?
    public var exif: ExifMetadata?
    /// 裁切內容旋轉次數；顯示窗幾何仍依 imageRatio，不因內容旋轉而改。
    public var contentQuarterTurns: Int
    /// 全體構圖旋轉次數；場景幾何已轉到此朝向。
    public var compositionQuarterTurns: Int

    public init(
        document: FrameDocument,
        photoPixelSize: CGSize,
        crop: CropTransform = .identity,
        pixels: ScenePixels = .sns,
        exif: ExifMetadata? = nil
    ) {
        self.exif = exif
        self.contentQuarterTurns = crop.quarterTurns
        let compositionTurns = ((document.compositionQuarterTurns % 4) + 4) % 4
        self.compositionQuarterTurns = compositionTurns
        let pixelAspect = photoPixelSize.height > 0 ? photoPixelSize.width / photoPixelSize.height : 1
        let photoAspect = document.layers.photo.imageRatio.widthOverHeight(
            photoAspect: pixelAspect,
            rotated: document.layers.photo.ratioRotated
        )
        let coverAspect = crop.orientedPixelAspect(nativeAspect: pixelAspect)
        let requested = EdgeFractions.widest(of: document.layers.borders)
        let driving = document.layers.borders.first { $0.sizing.isDriving }?.sizing.ratioSizing
        let canvasDrive = driving.map {
            CanvasDrive(
                widthOverHeight: $0.widthOverHeight,
                fixedDisplay: $0.polaroidUnitDisplay,
                centersContent: $0.equalBorders
            )
        }
        let kMax = largestUniformScale(edges: requested, photoAspect: photoAspect, canvasDrive: canvasDrive)
        let k = min(1, kMax)
        let edges = requested.scaled(by: k)
        let unit = unitLayout(edges: edges, photoAspect: photoAspect, canvasDrive: canvasDrive)
            ?? UnitLayout(canvas: CGRect(x: 0, y: 0, width: 1, height: 1), display: CGRect(x: 0, y: 0, width: 1, height: 1))

        let splitCount = document.layers.split?.count ?? 1
        let gapPercent = splitGapPercent(in: document, unitCanvas: unit.canvas)
        let longEdge = resolvedLongEdge(unitCanvas: unit.canvas, pixels: pixels, splitCount: splitCount, gapPercent: gapPercent)
        let driven = canvasDrive != nil
        let pixel = pixelLayout(
            unit: unit,
            edges: edges,
            photoAspect: photoAspect,
            longEdge: longEdge,
            driven: driven,
            centerContent: canvasDrive?.centersContent == true
        )

        unitCanvas = unit.canvas
        unitDisplay = unit.display
        canvasSize = pixel.canvas
        display = pixel.display
        longEdgePixels = longEdge
        imageRect = imageRectCovering(
            display: pixel.display,
            pixelAspect: coverAspect,
            crop: crop
        )
        ringFrames = makeRingFrames(
            borders: document.layers.borders,
            display: pixel.display,
            canvas: pixel.canvas,
            scale: k,
            longEdge: longEdge
        )
        let maxRequest = requested.maximum * 100
        if maxRequest <= 0 {
            allowedRange = 0...50
        } else {
            allowedRange = 0...min(50, kMax * maxRequest)
        }
        infoFrames = makeInfoFrames(
            document: document,
            display: pixel.display,
            canvas: pixel.canvas,
            longEdge: longEdge,
            exif: exif
        )
        let split = splitLayout(document: document, canvas: pixel.canvas, longEdge: longEdge)
        slices = split.slices
        guideXs = split.guides
        guideYs = []
        fileGap = split.gap
        if let frost = document.background.frostRadius {
            frostRadiusPixels = roundToInt(frost.value / 100 * Double(longEdge))
        } else {
            frostRadiusPixels = 0
        }
        backgroundColor = document.background.color
        signatureImagePNG = document.signatureImagePNG

        if compositionTurns != 0 {
            applyCompositionRotationInPlace(turns: compositionTurns)
        }
    }

    /// 將像素幾何順時針轉 turns 次；unitCanvas／unitDisplay 維持作者座標供輸出解析度計算。
    private mutating func applyCompositionRotationInPlace(turns: Int) {
        let count = ((turns % 4) + 4) % 4
        guard count != 0 else { return }
        for _ in 0..<count {
            let oldSize = CGSize(width: canvasSize.width, height: canvasSize.height)
            canvasSize = PixelRect(x: 0, y: 0, width: canvasSize.height, height: canvasSize.width)
            display = display.rotated90Clockwise(oldCanvasHeight: Int(oldSize.height))
            imageRect = imageRect.rotated90Clockwise(oldCanvasHeight: oldSize.height)
            ringFrames = ringFrames.map { $0.rotated90Clockwise(oldCanvasHeight: Int(oldSize.height)) }
            infoFrames = infoFrames.map { $0.rotated90Clockwise(oldCanvasHeight: oldSize.height) }
            slices = slices.map { $0.rotated90Clockwise(oldCanvasHeight: Int(oldSize.height)) }
            let oldGuides = guideXs
            guideXs = guideYs.map { Int(oldSize.height) - $0 }
            guideYs = oldGuides
        }
    }

    public init(
        document: FrameDocument,
        photoPixelSize: CGSize,
        crop: CropTransform = .identity,
        format: ExportFormat,
        exif: ExifMetadata? = nil
    ) {
        let temp = FrameScene(document: document, photoPixelSize: photoPixelSize, crop: crop, pixels: .sns, exif: exif)
        let pixels = format.resolution(
            unitCanvas: temp.unitCanvas,
            unitDisplay: temp.unitDisplay,
            splitCount: temp.slices.count,
            gapPercent: splitGapPercent(in: document, unitCanvas: temp.unitCanvas),
            photoPixelSize: photoPixelSize
        )
        self.init(document: document, photoPixelSize: photoPixelSize, crop: crop, pixels: pixels, exif: exif)
    }

    public func hitTest(x: Int, y: Int) -> HitTarget {
        let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
        for frame in infoFrames where frame.textRects.contains(where: { $0.contains(point) }) {
            return .info(frame.slot)
        }
        guard x >= 0, y >= 0, x < canvasSize.width, y < canvasSize.height else {
            return .background
        }
        if x >= display.x, x < display.maxX, y >= display.y, y < display.maxY {
            return .photo
        }

        let side = bandSide(x: x, y: y)
        let indexed = ringFrames.enumerated().filter { covers($0.element, side: side, x: x, y: y) }
        guard let winner = indexed.min(by: { lhs, rhs in
            let left = margin(lhs.element, side)
            let right = margin(rhs.element, side)
            if left != right { return left < right }
            return lhs.offset > rhs.offset
        }) else {
            return .background
        }
        return .border(winner.element.id)
    }
}

private nonisolated struct EdgeFractions: Equatable {
    var top: Double
    var bottom: Double
    var left: Double
    var right: Double

    static let zero = EdgeFractions(top: 0, bottom: 0, left: 0, right: 0)

    var maximum: Double { max(top, bottom, left, right) }

    func scaled(by factor: Double) -> EdgeFractions {
        EdgeFractions(
            top: top * factor,
            bottom: bottom * factor,
            left: left * factor,
            right: right * factor
        )
    }

    static func widest(of borders: [BorderRing]) -> EdgeFractions {
        borders.reduce(into: EdgeFractions.zero) { edges, ring in
            let next = EdgeFractions(ring.sizing, scale: 1)
            edges.top = max(edges.top, next.top)
            edges.bottom = max(edges.bottom, next.bottom)
            edges.left = max(edges.left, next.left)
            edges.right = max(edges.right, next.right)
        }
    }

    init(top: Double, bottom: Double, left: Double, right: Double) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }

    init(_ sizing: BorderSizing, scale: Double) {
        let edges = sizing.ratioSizing?.equalBorders == true
            ? sizing.convertedToPerSide().equalizedToNearest()
            : sizing.convertedToPerSide()
        top = edges.top.value / 100 * scale
        bottom = edges.bottom.value / 100 * scale
        left = edges.left.value / 100 * scale
        right = edges.right.value / 100 * scale
    }
}

private nonisolated struct UnitLayout {
    var canvas: CGRect
    var display: CGRect
    /// 拍立得等固定窗：像素層直接放大單位窗，不再依邊寬百分比重算。
    var locksDisplay: Bool

    init(canvas: CGRect, display: CGRect, locksDisplay: Bool = false) {
        self.canvas = canvas
        self.display = display
        self.locksDisplay = locksDisplay
    }
}

private nonisolated struct CanvasDrive {
    var widthOverHeight: Double
    var fixedDisplay: CGRect?
    /// 邊框比例的等距：四邊先取最近厚度，再把相片在剩餘區域置中。
    var centersContent: Bool
}

private nonisolated func roundToInt(_ value: Double) -> Int {
    Int(value.rounded())
}

private nonisolated func unitLayout(
    edges: EdgeFractions,
    photoAspect: Double,
    canvasDrive: CanvasDrive?
) -> UnitLayout? {
    let aspect = photoAspect > 0 ? photoAspect : 1
    if let canvasDrive {
        let ratio = canvasDrive.widthOverHeight > 0 ? canvasDrive.widthOverHeight : 1
        let canvasW = ratio >= 1 ? 1 : ratio
        let canvasH = ratio >= 1 ? 1 / ratio : 1
        let canvas = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
        if let fixed = canvasDrive.fixedDisplay, fixed.width > 0, fixed.height > 0 {
            return UnitLayout(canvas: canvas, display: fixed, locksDisplay: true)
        }
        let innerW = canvasW - edges.left - edges.right
        let innerH = canvasH - edges.top - edges.bottom
        guard innerW > 1e-9, innerH > 1e-9 else { return nil }
        let center = canvasDrive.centersContent
        let display: CGRect
        if aspect >= innerW / innerH {
            let height = innerW / aspect
            let slack = innerH - height
            display = CGRect(
                x: edges.left,
                y: edges.top + (center ? slack / 2 : 0),
                width: innerW,
                height: height
            )
        } else {
            let width = innerH * aspect
            let slack = innerW - width
            display = CGRect(x: edges.left + slack / 2, y: edges.top, width: width, height: innerH)
        }
        guard display.width > 0, display.height > 0 else { return nil }
        return UnitLayout(canvas: canvas, display: display, locksDisplay: false)
    }

    let photoW = 1 - edges.left - edges.right
    let photoH = photoW / aspect
    let canvasH = edges.top + photoH + edges.bottom
    if photoW > 1e-9, canvasH <= 1 + 1e-12 {
        return UnitLayout(
            canvas: CGRect(x: 0, y: 0, width: 1, height: canvasH),
            display: CGRect(x: edges.left, y: edges.top, width: photoW, height: photoH)
        )
    }

    let flippedH = 1 - edges.top - edges.bottom
    let flippedW = flippedH * aspect
    let canvasW = edges.left + flippedW + edges.right
    guard flippedH > 1e-9, flippedW > 1e-9, canvasW <= 1 + 1e-12 else { return nil }
    return UnitLayout(
        canvas: CGRect(x: 0, y: 0, width: canvasW, height: 1),
        display: CGRect(x: edges.left, y: edges.top, width: flippedW, height: flippedH)
    )
}

private nonisolated func largestUniformScale(
    edges: EdgeFractions,
    photoAspect: Double,
    canvasDrive: CanvasDrive?
) -> Double {
    if canvasDrive?.fixedDisplay != nil { return 1 }
    let maxEdge = edges.maximum
    let upper = maxEdge > 0 ? 0.5 / maxEdge : 1
    func fits(_ scale: Double) -> Bool {
        guard let layout = unitLayout(
            edges: edges.scaled(by: scale),
            photoAspect: photoAspect,
            canvasDrive: canvasDrive
        ) else { return false }
        let displayShort = min(layout.display.width, layout.display.height)
        let canvasShort = min(layout.canvas.width, layout.canvas.height)
        return displayShort > 0 && displayShort + 1e-9 >= 0.1 * canvasShort
    }
    guard fits(0) else { return 0 }
    if fits(upper) { return upper }
    var lo = 0.0
    var hi = upper
    for _ in 0..<52 {
        let mid = (lo + hi) / 2
        if fits(mid) {
            lo = mid
        } else {
            hi = mid
        }
    }
    return lo
}

private nonisolated func splitGapPercent(in document: FrameDocument, unitCanvas: CGRect) -> Double {
    guard let split = document.layers.split else { return 0 }
    switch split.gap {
    case .custom(let percent):
        return percent.value
    case .platform(let platform):
        let spec = SNSDisplaySpec.spec(for: platform)
        guard spec.sourceSeamGapToMediaHeight > 0 else { return 0 }
        let longEdge = max(unitCanvas.width, unitCanvas.height)
        guard longEdge > 0 else { return 0 }
        let mediaHeightPerLongEdge = unitCanvas.height / longEdge
        return Double(spec.sourceSeamGapToMediaHeight * mediaHeightPerLongEdge * 100)
    case .xCalibrated(let calibration):
        let ratio = SNSDisplaySpec.xSourceSeamGapToMediaHeight(for: calibration)
        let longEdge = max(unitCanvas.width, unitCanvas.height)
        guard longEdge > 0 else { return 0 }
        let mediaHeightPerLongEdge = unitCanvas.height / longEdge
        return Double(ratio * mediaHeightPerLongEdge * 100)
    }
}

private nonisolated func resolvedLongEdge(
    unitCanvas: CGRect,
    pixels: ScenePixels,
    splitCount: Int = 1,
    gapPercent: Double = 0
) -> Int {
    switch pixels {
    case .longEdge(let value):
        return max(1, value)
    case .sns:
        if splitCount > 1 {
            let totalSliceWidth = splitCount * 1080
            if gapPercent > 0 {
                let gapFrac = Double(splitCount - 1) * (gapPercent / 100.0)
                if gapFrac < 1.0 {
                    return max(totalSliceWidth, Int((Double(totalSliceWidth) / (1.0 - gapFrac)).rounded()))
                }
            }
            return totalSliceWidth
        }
        let ratio = unitCanvas.height > 0 ? unitCanvas.width / unitCanvas.height : 1
        if abs(ratio - 1) < 1e-9 { return 1080 }
        if ratio > 1 { return 1920 }
        return max(1, roundToInt(1080 / ratio))
    }
}

private nonisolated struct PixelLayout {
    var canvas: PixelRect
    var display: PixelRect
}

private nonisolated func pixelLayout(
    unit: UnitLayout,
    edges: EdgeFractions,
    photoAspect: Double,
    longEdge: Int,
    driven: Bool,
    centerContent: Bool
) -> PixelLayout {
    let aspect = photoAspect > 0 ? photoAspect : 1
    if driven {
        let ratio = unit.canvas.height > 0 ? unit.canvas.width / unit.canvas.height : 1
        let canvasW: Int
        let canvasH: Int
        if abs(ratio - 1) < 1e-9 {
            canvasW = longEdge
            canvasH = longEdge
        } else if ratio > 1 {
            canvasW = longEdge
            canvasH = max(1, roundToInt(Double(longEdge) / ratio))
        } else {
            canvasH = longEdge
            canvasW = max(1, roundToInt(Double(longEdge) * ratio))
        }
        let canvas = PixelRect(x: 0, y: 0, width: canvasW, height: canvasH)
        if unit.locksDisplay {
            let locked = PixelRect(
                x: roundToInt(unit.display.origin.x * Double(longEdge)),
                y: roundToInt(unit.display.origin.y * Double(longEdge)),
                width: max(0, roundToInt(unit.display.width * Double(longEdge))),
                height: max(0, roundToInt(unit.display.height * Double(longEdge)))
            )
            return PixelLayout(canvas: canvas, display: clampDisplay(locked, to: canvas))
        }
        let left = roundToInt(edges.left * Double(longEdge))
        let right = roundToInt(edges.right * Double(longEdge))
        let top = roundToInt(edges.top * Double(longEdge))
        let bottom = roundToInt(edges.bottom * Double(longEdge))
        let inner = PixelRect(
            x: left,
            y: top,
            width: max(0, canvasW - left - right),
            height: max(0, canvasH - top - bottom)
        )
        return PixelLayout(
            canvas: canvas,
            display: fit(photoAspect: aspect, in: inner, centered: centerContent)
        )
    }

    let landscape = unit.canvas.width + 1e-9 >= unit.canvas.height
    if landscape {
        let left = roundToInt(edges.left * Double(longEdge))
        let right = roundToInt(edges.right * Double(longEdge))
        let top = roundToInt(edges.top * Double(longEdge))
        let bottom = roundToInt(edges.bottom * Double(longEdge))
        let displayW = max(0, longEdge - left - right)
        let displayH = max(0, roundToInt(Double(displayW) / aspect))
        return PixelLayout(
            canvas: PixelRect(x: 0, y: 0, width: longEdge, height: top + displayH + bottom),
            display: PixelRect(x: left, y: top, width: displayW, height: displayH)
        )
    }

    let left = roundToInt(edges.left * Double(longEdge))
    let right = roundToInt(edges.right * Double(longEdge))
    let top = roundToInt(edges.top * Double(longEdge))
    let bottom = roundToInt(edges.bottom * Double(longEdge))
    let displayH = max(0, longEdge - top - bottom)
    let displayW = max(0, roundToInt(Double(displayH) * aspect))
    return PixelLayout(
        canvas: PixelRect(x: 0, y: 0, width: left + displayW + right, height: longEdge),
        display: PixelRect(x: left, y: top, width: displayW, height: displayH)
    )
}

private nonisolated func fit(photoAspect: Double, in inner: PixelRect, centered: Bool) -> PixelRect {
    guard inner.width > 0, inner.height > 0 else {
        return PixelRect(x: inner.x, y: inner.y, width: 0, height: 0)
    }
    let innerAspect = Double(inner.width) / Double(inner.height)
    var displayW: Int
    var displayH: Int
    if photoAspect >= innerAspect {
        displayW = inner.width
        displayH = min(inner.height, max(1, roundToInt(Double(inner.width) / photoAspect)))
    } else {
        displayH = inner.height
        displayW = min(inner.width, max(1, roundToInt(Double(inner.height) * photoAspect)))
    }
    var slackX = inner.width - displayW
    if slackX % 2 != 0, displayW > 1 {
        displayW -= 1
        slackX += 1
    }
    var slackY = inner.height - displayH
    if centered, slackY % 2 != 0, displayH > 1 {
        displayH -= 1
        slackY += 1
    }
    return PixelRect(
        x: inner.x + slackX / 2,
        y: inner.y + (centered ? slackY / 2 : 0),
        width: displayW,
        height: displayH
    )
}

private nonisolated func clampDisplay(_ display: PixelRect, to canvas: PixelRect) -> PixelRect {
    let x0 = max(canvas.x, display.x)
    let y0 = max(canvas.y, display.y)
    let x1 = min(canvas.maxX, display.maxX)
    let y1 = min(canvas.maxY, display.maxY)
    return PixelRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
}

private nonisolated func imageRectCovering(display: PixelRect, pixelAspect: Double, crop: CropTransform) -> CGRect {
    let box = display.cgRect
    guard box.width > 0, box.height > 0 else { return box }
    let aspect = pixelAspect > 0 ? pixelAspect : 1
    let boxAspect = box.width / box.height
    var fill = box.size
    if aspect > boxAspect {
        fill.height = box.height
        fill.width = box.height * aspect
    } else {
        fill.width = box.width
        fill.height = box.width / aspect
    }
    fill.width = max(box.width, fill.width * crop.scale)
    fill.height = max(box.height, fill.height * crop.scale)
    var originX = box.midX - fill.width / 2 + crop.offsetX * box.width
    var originY = box.midY - fill.height / 2 + crop.offsetY * box.height
    originX = min(box.minX, max(box.maxX - fill.width, originX))
    originY = min(box.minY, max(box.maxY - fill.height, originY))
    return CGRect(origin: CGPoint(x: originX, y: originY), size: fill)
}

private nonisolated func makeRingFrames(
    borders: [BorderRing],
    display: PixelRect,
    canvas: PixelRect,
    scale: Double,
    longEdge: Int
) -> [RingFrame] {
    borders.map { ring in
        let fractions = EdgeFractions(ring.sizing, scale: scale)
        let minimum = PixelRect(
            x: roundToInt(fractions.left * Double(longEdge)),
            y: roundToInt(fractions.top * Double(longEdge)),
            width: roundToInt(fractions.right * Double(longEdge)),
            height: roundToInt(fractions.bottom * Double(longEdge))
        )
        let outer = outerRect(ring: ring, display: display, canvas: canvas, minimum: minimum)
        return RingFrame(
            id: ring.id,
            outer: outer,
            color: ring.color,
            opacity: ring.opacity,
            top: max(0, display.y - outer.y),
            bottom: max(0, outer.maxY - display.maxY),
            left: max(0, display.x - outer.x),
            right: max(0, outer.maxX - display.maxX)
        )
    }
}

/// `minimum` 借用欄位：x 左、y 上、width 右、height 下。
private nonisolated func outerRect(
    ring: BorderRing,
    display: PixelRect,
    canvas: PixelRect,
    minimum: PixelRect
) -> PixelRect {
    let left = minimum.x
    let top = minimum.y
    let right = minimum.width
    let bottom = minimum.height
    let expanded: PixelRect
    if let sizing = ring.sizing.ratioSizing, sizing.role != .detached {
        if sizing.aspect.isPolaroid {
            // 拍立得白邊由實體片幅決定，整張畫布都是這一圈的外框。
            return canvas
        }
        let minW = display.width + left + right
        let minH = display.height + top + bottom
        let aspect = sizing.widthOverHeight
        var width = max(Double(minW), Double(minH) * aspect)
        var height = width / aspect
        if height < Double(minH) {
            height = Double(minH)
            width = height * aspect
        }
        var pixelW = max(minW, roundToInt(width))
        var pixelH = max(minH, roundToInt(height))
        if aspect > 0, Double(pixelW) / Double(pixelH) + 1e-9 < aspect {
            pixelW = max(pixelW, roundToInt(Double(pixelH) * aspect))
        }
        if pixelH > 0, Double(pixelW) / Double(max(pixelH, 1)) > aspect + 1e-9 {
            pixelH = max(minH, roundToInt(Double(pixelW) / aspect))
        }
        let extraW = max(0, pixelW - minW)
        let extraH = sizing.equalBorders ? max(0, pixelH - minH) : 0
        expanded = PixelRect(
            x: display.x - left - extraW / 2,
            y: display.y - top - extraH / 2,
            width: pixelW,
            height: pixelH
        )
    } else {
        expanded = PixelRect(
            x: display.x - left,
            y: display.y - top,
            width: display.width + left + right,
            height: display.height + top + bottom
        )
    }
    return clip(expanded, to: canvas)
}

private nonisolated func clip(_ rect: PixelRect, to canvas: PixelRect) -> PixelRect {
    let x0 = max(canvas.x, rect.x)
    let y0 = max(canvas.y, rect.y)
    let x1 = min(canvas.maxX, rect.maxX)
    let y1 = min(canvas.maxY, rect.maxY)
    return PixelRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
}

private nonisolated enum BandSide {
    case top
    case bottom
    case left
    case right
}

private nonisolated func margin(_ ring: RingFrame, _ side: BandSide) -> Int {
    switch side {
    case .top: return ring.top
    case .bottom: return ring.bottom
    case .left: return ring.left
    case .right: return ring.right
    }
}

extension FrameScene {
    fileprivate nonisolated func bandSide(x: Int, y: Int) -> BandSide {
        if y < display.y { return .top }
        if y >= display.maxY { return .bottom }
        if x < display.x { return .left }
        return .right
    }

    fileprivate nonisolated func covers(_ ring: RingFrame, side: BandSide, x: Int, y: Int) -> Bool {
        switch side {
        case .top:
            return y >= ring.outer.y && y < display.y && x >= ring.outer.x && x < ring.outer.maxX
        case .bottom:
            return y >= display.maxY && y < ring.outer.maxY && x >= ring.outer.x && x < ring.outer.maxX
        case .left:
            return x >= ring.outer.x && x < display.x && y >= display.y && y < display.maxY
        case .right:
            return x >= display.maxX && x < ring.outer.maxX && y >= display.y && y < display.maxY
        }
    }
}

private nonisolated func makeInfoFrames(
    document: FrameDocument,
    display: PixelRect,
    canvas: PixelRect,
    longEdge: Int,
    exif: ExifMetadata? = nil
) -> [InfoFrame] {
    let shortEdge = Double(min(canvas.width, canvas.height))
    let bg = document.background.color
    let bgBrightness = bg.red * 0.299 + bg.green * 0.587 + bg.blue * 0.114
    let frameTextColor: RGBColor = bgBrightness < 0.5
        ? RGBColor(red: 0.95, green: 0.95, blue: 0.95)
        : RGBColor(red: 0.35, green: 0.35, blue: 0.37)
    let photoTextColor = RGBColor(red: 1, green: 1, blue: 1)

    return InfoSlot.allCases.compactMap { slot in
        guard let bar = document.layers.infos[slot] else { return nil }
        let spacing = roundToInt(bar.spacing.value / 100 * Double(longEdge))
        let vertical = isVertical(slot)
        let spanStart: Double
        let spanLength: Double
        switch slot {
        case .photoTop, .photoBottom:
            spanStart = Double(display.x)
            spanLength = Double(display.width)
        case .photoLeft, .photoRight:
            spanStart = Double(display.y)
            spanLength = Double(display.height)
        case .frameTop, .frameBottom:
            spanStart = 0
            spanLength = Double(canvas.width)
        case .frameLeft, .frameRight:
            spanStart = 0
            spanLength = Double(canvas.height)
        }
        let font = bar.fontScale * shortEdge
        var renderedStrings: [String] = []
        for region in bar.regions {
            let parts = region.bricks.compactMap { brick -> String? in
                let t = brick.resolvedText(exif: exif, document: document).trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : t
            }
            renderedStrings.append(parts.joined(separator: "  |  "))
        }
        let lengths = bar.regions.map {
            textLength($0, signature: document.signatureText, signatureImage: document.signatureImagePNG != nil)
        }

        let natural = Double(lengths.reduce(0, +)) * 0.5 * font
        let shrink = natural > spanLength && natural > 0 ? max(0.35, spanLength / natural) : 1
        let textHeight = font * shrink
        var rects: [CGRect] = []
        var signatureImageRect: CGRect?
        for (region, length) in zip(bar.regions, lengths) where length > 0 {
            let along = Double(length) * 0.5 * font * shrink
            let start = aligned(region.alignment, spanStart: spanStart, spanLength: spanLength, item: along)
            let rect = textRect(
                slot: slot,
                start: start,
                along: along,
                thickness: textHeight,
                spacing: spacing,
                display: display,
                canvas: canvas
            )
            rects.append(rect)
            if document.signatureImagePNG != nil,
               region.bricks.contains(where: { if case .signature = $0 { return true }; return false }) {
                signatureImageRect = rect
            }
        }
        let unrotated = CGSize(width: natural * shrink, height: textHeight)
        let placed = vertical ? CGSize(width: textHeight, height: unrotated.width) : unrotated
        let union = rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }
        return InfoFrame(
            slot: slot,
            barTop: barEdgeTop(slot, spacing: spacing, display: display, canvas: canvas),
            barBottom: barEdgeBottom(slot, spacing: spacing, display: display, canvas: canvas),
            textRect: rects.isEmpty ? .zero : union,
            textRects: rects,
            unrotatedSize: unrotated,
            placedSize: placed,
            renderedTexts: renderedStrings,
            textColor: slot.placementAnchor == .photo ? photoTextColor : frameTextColor,
            signatureImageRect: signatureImageRect
        )
    }
}

private nonisolated func isVertical(_ slot: InfoSlot) -> Bool {
    switch slot {
    case .photoLeft, .photoRight, .frameLeft, .frameRight:
        return true
    case .photoTop, .photoBottom, .frameTop, .frameBottom:
        return false
    }
}

private nonisolated func textLength(_ region: InfoRegion, signature: String, signatureImage: Bool) -> Int {
    region.bricks.reduce(0) { total, brick in
        switch brick {
        case .fixedText(let text):
            return total + text.count
        case .signature:
            return total + (signatureImage ? 8 : signature.count)
        case .watermark:
            return total + 1
        case .logo:
            return total + 4
        case .camera:
            return total + 8
        case .lens:
            return total + 12
        case .focalLength:
            return total + 5
        case .aperture:
            return total + 5
        case .shutter:
            return total + 6
        case .iso:
            return total + 7
        case .parameters:
            return total + 24
        case .date:
            return total + 10
        case .spacer:
            return total
        }
    }
}

private nonisolated func aligned(
    _ alignment: InfoAlignment,
    spanStart: Double,
    spanLength: Double,
    item: Double
) -> Double {
    switch alignment {
    case .leading:
        return spanStart
    case .trailing:
        return spanStart + spanLength - item
    case .center:
        return spanStart + (spanLength - item) / 2
    }
}

private nonisolated func barEdgeTop(_ slot: InfoSlot, spacing: Int, display: PixelRect, canvas: PixelRect) -> Int? {
    switch slot {
    case .photoBottom:
        return display.maxY + spacing
    case .frameTop:
        return spacing
    default:
        _ = canvas
        return nil
    }
}

private nonisolated func barEdgeBottom(_ slot: InfoSlot, spacing: Int, display: PixelRect, canvas: PixelRect) -> Int? {
    switch slot {
    case .photoTop:
        return display.y - spacing
    case .frameBottom:
        return canvas.height - spacing
    default:
        return nil
    }
}

private nonisolated func textRect(
    slot: InfoSlot,
    start: Double,
    along: Double,
    thickness: Double,
    spacing: Int,
    display: PixelRect,
    canvas: PixelRect
) -> CGRect {
    switch slot {
    case .photoBottom:
        return CGRect(x: start, y: Double(display.maxY - spacing) - thickness, width: along, height: thickness)
    case .photoTop:
        return CGRect(x: start, y: Double(display.y + spacing), width: along, height: thickness)
    case .frameTop:
        return CGRect(x: start, y: Double(spacing), width: along, height: thickness)
    case .frameBottom:
        return CGRect(x: start, y: Double(canvas.height - spacing) - thickness, width: along, height: thickness)
    case .photoLeft:
        return CGRect(x: Double(display.x + spacing), y: start, width: thickness, height: along)
    case .photoRight:
        return CGRect(x: Double(display.maxX - spacing) - thickness, y: start, width: thickness, height: along)
    case .frameLeft:
        return CGRect(x: Double(spacing), y: start, width: thickness, height: along)
    case .frameRight:
        return CGRect(x: Double(canvas.width - spacing) - thickness, y: start, width: thickness, height: along)
    }
}

private nonisolated struct SplitLayout {
    var slices: [PixelRect]
    var guides: [Int]
    var gap: Int
}

private nonisolated func splitLayout(document: FrameDocument, canvas: PixelRect, longEdge: Int) -> SplitLayout {
    guard let split = document.layers.split else {
        return SplitLayout(
            slices: [PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height)],
            guides: [],
            gap: 0
        )
    }
    let gap: Int
    switch split.gap {
    case .custom(let percent):
        gap = roundToInt(percent.value / 100 * Double(longEdge))
    case .platform(let platform):
        gap = SNSDisplaySpec.spec(for: platform).sourceSeamGap(mediaHeight: CGFloat(canvas.height))
    case .xCalibrated(let calibration):
        gap = SNSDisplaySpec.xSourceSeamGap(
            mediaHeight: CGFloat(canvas.height),
            calibration: calibration
        )
    }
    let count = split.count
    let content = max(0, canvas.width - gap * (count - 1))
    let base = count > 0 ? content / count : 0

    let usesXCalibration: Bool = {
        switch split.gap {
        case .platform(.x), .xCalibrated:
            return true
        case .custom, .platform:
            return false
        }
    }()
    if usesXCalibration {
        guard base > 0 else {
            return SplitLayout(slices: [], guides: [], gap: gap)
        }
        // X 對每張附件使用相同顯示框。輸出檔若差 1px，X 會分別縮放，
        // 使後段接縫逐步錯位。因此每張必須完全同寬；除不盡的像素由外圍平均裁掉。
        let usedWidth = base * count + gap * (count - 1)
        var x = max(0, (canvas.width - usedWidth) / 2)
        var slices: [PixelRect] = []
        slices.reserveCapacity(count)
        for _ in 0..<count {
            slices.append(PixelRect(x: x, y: 0, width: base, height: canvas.height))
            x += base + gap
        }
        return SplitLayout(slices: slices, guides: slices.dropFirst().map(\.x), gap: gap)
    }

    let remainder = count > 0 ? content % count : 0
    var slices: [PixelRect] = []
    var x = 0
    for index in 0..<count {
        let width = base + (index < remainder ? 1 : 0)
        slices.append(PixelRect(x: x, y: 0, width: width, height: canvas.height))
        x += width + gap
    }
    return SplitLayout(slices: slices, guides: slices.dropFirst().map(\.x), gap: gap)
}
