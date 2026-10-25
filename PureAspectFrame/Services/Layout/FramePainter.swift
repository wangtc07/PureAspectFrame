import CoreGraphics
import CoreText
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public nonisolated enum FramePainter {
    /// 舞台與輸出共用這一個入口。毛玻璃半徑記在場景上，這裡仍鋪實心底色。
    public static func paint(
        scene: FrameScene,
        photo: CGImage?,
        into context: CGContext,
        scale: CGFloat = 1,
        drawGuides: Bool = false,
        dimmedOverflow: Bool = false,
        finishedPhoto: CGImage? = nil
    ) {
        context.saveGState()
        context.setAllowsAntialiasing(false)
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        // 點陣 context 原點在左下，要翻成場景的左上原點。
        // SwiftUI Canvas 的 context 可能已經是左上原點（height 為 0，或 y 軸已朝下）。
        let yIncreasesDown = context.ctm.d < 0
        if context.height > 0, !yIncreasesDown {
            context.translateBy(x: 0, y: CGFloat(context.height))
            context.scaleBy(x: scale, y: -scale)
        } else {
            context.scaleBy(x: scale, y: scale)
        }

        context.setFillColor(fill(scene.backgroundColor, alpha: 1))
        context.fill(scene.canvasSize.cgRect)

        if let finishedPhoto {
            context.saveGState()
            context.interpolationQuality = .none
            context.clip(to: scene.display.cgRect)
            drawPhoto(finishedPhoto, in: scene.display.cgRect, into: context)
            context.restoreGState()
        } else if let photo {
            if dimmedOverflow {
                // 1. 照片調整時：超出的部分呈現半透明 (0.35 透明度)
                context.saveGState()
                context.setAlpha(0.35)
                drawPhoto(photo, in: scene.imageRect, into: context)
                context.restoreGState()
            }

            // 2. 內部畫框裁切範圍內之相片主體 (100% 透明度)
            context.saveGState()
            context.clip(to: scene.display.cgRect)
            drawPhoto(photo, in: scene.imageRect, into: context)
            context.restoreGState()

            if dimmedOverflow {
                // 3. 裁切指示線：內部畫框細灰黑虛線
                context.saveGState()
                context.setStrokeColor(CGColor(srgbRed: 0.35, green: 0.35, blue: 0.35, alpha: 0.85))
                context.setLineWidth(1.0)
                let dash: [CGFloat] = [4.0, 3.0]
                context.setLineDash(phase: 0, lengths: dash)
                context.stroke(scene.display.cgRect)
                context.restoreGState()
            }
        }

        for side in Band.allCases {
            let ordered = scene.ringFrames.enumerated().sorted { lhs, rhs in
                let left = margin(lhs.element, side)
                let right = margin(rhs.element, side)
                if left != right { return left > right }
                return lhs.offset < rhs.offset
            }
            for (_, ring) in ordered {
                let band = bandRect(ring, side, display: scene.display)
                guard band.width > 0, band.height > 0 else { continue }
                context.setFillColor(fill(ring.color, alpha: ring.opacity))
                context.fill(band)
            }
        }

        for frame in scene.infoFrames {
            for (index, rect) in frame.textRects.enumerated() where rect.width > 0 && rect.height > 0 {
                let text = index < frame.renderedTexts.count ? frame.renderedTexts[index] : ""
                guard !text.isEmpty else { continue }
                drawInfoText(
                    text: text,
                    in: rect,
                    slot: frame.slot,
                    color: frame.textColor,
                    into: context
                )
            }
            if let rect = frame.signatureImageRect,
               rect.width > 0, rect.height > 0,
               let data = scene.signatureImagePNG,
               let image = SignatureImage.image(from: data) {
                drawImageAspectFit(image, in: rect, into: context)
            }
        }

        if drawGuides {
            context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 1, alpha: 1))
            for guide in scene.guideXs where guide > 0 {
                context.fill(CGRect(x: guide - 1, y: 0, width: 1, height: scene.canvasSize.height))
            }
        }
        context.restoreGState()
    }

    private static func fill(_ color: RGBColor, alpha: Double) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }

    private static func margin(_ ring: RingFrame, _ side: Band) -> Int {
        switch side {
        case .top: return ring.top
        case .bottom: return ring.bottom
        case .left: return ring.left
        case .right: return ring.right
        }
    }

    private static func bandRect(_ ring: RingFrame, _ side: Band, display: PixelRect) -> CGRect {
        switch side {
        case .top:
            return CGRect(x: ring.outer.x, y: ring.outer.y, width: ring.outer.width, height: ring.top)
        case .bottom:
            return CGRect(x: ring.outer.x, y: display.maxY, width: ring.outer.width, height: ring.bottom)
        case .left:
            return CGRect(x: ring.outer.x, y: display.y, width: ring.left, height: display.height)
        case .right:
            return CGRect(x: display.maxX, y: display.y, width: ring.right, height: display.height)
        }
    }

    private static func vertical(_ slot: InfoSlot) -> Bool {
        switch slot {
        case .photoLeft, .photoRight, .frameLeft, .frameRight:
            return true
        case .photoTop, .photoBottom, .frameTop, .frameBottom:
            return false
        }
    }

    /// 繪製底欄與邊框資訊文字（正向清晰 CoreText 向量字型，不阻塞主執行緒）
    private static func drawInfoText(
        text: String,
        in rect: CGRect,
        slot: InfoSlot,
        color: RGBColor,
        into context: CGContext
    ) {
        context.saveGState()
        let isVert = vertical(slot)
        let fontSize = max(9.0, isVert ? rect.width * 0.8 : rect.height * 0.8)

        #if canImport(UIKit)
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let ctFont = font as CTFont
        #else
        let ctFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, fontSize, nil)
        #endif

        let textColor = CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1.0)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: ctFont,
            .foregroundColor: textColor
        ]
        let attrString = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attrString)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        if isVert {
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: -.pi / 2)
            let drawX = -bounds.width / 2.0
            let drawY = -bounds.height / 2.0
            context.translateBy(x: drawX, y: drawY + bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
        } else {
            let drawX = rect.origin.x + max(0, (rect.width - bounds.width) / 2.0)
            let drawY = rect.origin.y + (rect.height - bounds.height) / 2.0
            context.translateBy(x: drawX, y: drawY + bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
        }
        context.restoreGState()
    }

    private static func drawImageAspectFit(_ image: CGImage, in rect: CGRect, into context: CGContext) {
        guard image.width > 0, image.height > 0, rect.width > 0, rect.height > 0 else { return }
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        let rectAspect = rect.width / rect.height
        var fitted = rect
        if aspect > rectAspect {
            fitted.size.height = rect.width / aspect
            fitted.origin.y += (rect.height - fitted.size.height) / 2
        } else {
            fitted.size.width = rect.height * aspect
            fitted.origin.x += (rect.width - fitted.size.width) / 2
        }
        drawPhoto(image, in: fitted, into: context)
    }

    /// 場景座標是左上原點。CGImage 在這個座標系裡會上下顛倒，畫進矩形前先翻回來。
    private static func drawPhoto(_ photo: CGImage, in rect: CGRect, into context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.origin.x, y: rect.origin.y + rect.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(photo, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        context.restoreGState()
    }
}

public struct FrameCanvas: View {
    public var scene: FrameScene
    public var photo: CGImage?
    public var drawGuides: Bool

    public init(scene: FrameScene, photo: CGImage? = nil, drawGuides: Bool = true) {
        self.scene = scene
        self.photo = photo
        self.drawGuides = drawGuides
    }

    public var body: some View {
        Canvas { context, _ in
            context.withCGContext { cgContext in
                FramePainter.paint(scene: scene, photo: photo, into: cgContext, drawGuides: drawGuides)
            }
        }
        .frame(width: CGFloat(scene.canvasSize.width), height: CGFloat(scene.canvasSize.height))
    }
}

private nonisolated enum Band: CaseIterable {
    case top
    case bottom
    case left
    case right
}
