// removed with legacy editor
import Foundation
import CoreGraphics
import CoreImage
#if canImport(UIKit)
import UIKit
#endif

extension ImageRendererService {
    private static let legacyCIContext = CIContext(options: [.useSoftwareRenderer: false])
    
    /// 渲染單張完整畫布 (CGImage) - 舊版相容介面
    public static func render(
        image: CGImage,
        canvasRatio: CanvasRatio,
        internalRatio: InternalCropRatio = .square1x1,
        isZeroCrop: Bool = false,
        isLandscape: Bool = false,
        borderSettings: BorderSettings,
        backgroundMode: BackgroundMode,
        footerSettings: FooterSettings,
        exif: ExifMetadata,
        baseWidth: CGFloat = 1080,
        imageOffset: CGPoint = .zero,
        imageScale: CGFloat = 1.0
    ) -> CGImage? {
        let photoAspect = CGFloat(image.width) / max(1, CGFloat(image.height))
        let canvasSize = canvasRatio.targetPixelSize(baseWidth: baseWidth, isLandscape: isLandscape, photoAspectRatio: photoAspect)
        let canvasWidth = Int(canvasSize.width)
        let canvasHeight = Int(canvasSize.height)
        
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: canvasWidth,
            height: canvasHeight,
            bitsPerComponent: 8,
            bytesPerRow: 4 * canvasWidth,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        
        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(canvasWidth), height: CGFloat(canvasHeight))
        
        drawLegacyBackground(
            context: context,
            canvasRect: canvasRect,
            mode: backgroundMode,
            sourceImage: image
        )
        
        let footerHeight: CGFloat = footerSettings.resolvedFooterHeight(
            canvasWidth: canvasRect.width,
            canvasHeight: canvasRect.height
        )
        
        let padTop: CGFloat
        let padBottom: CGFloat
        let padLeft: CGFloat
        let padRight: CGFloat
        
        if borderSettings.unit == .percent {
            padTop = canvasRect.height * (borderSettings.paddingTop / 100.0)
            padBottom = canvasRect.height * (borderSettings.paddingBottom / 100.0)
            padLeft = canvasRect.width * (borderSettings.paddingLeft / 100.0)
            padRight = canvasRect.width * (borderSettings.paddingRight / 100.0)
        } else {
            padTop = borderSettings.paddingTop
            padBottom = borderSettings.paddingBottom
            padLeft = borderSettings.paddingLeft
            padRight = borderSettings.paddingRight
        }
        
        let photoAreaX = padLeft
        let photoAreaY = padBottom + footerHeight
        let photoAreaWidth = max(10, canvasRect.width - padLeft - padRight)
        let photoAreaHeight = max(10, canvasRect.height - padTop - padBottom - footerHeight)
        let photoAreaRect = CGRect(x: photoAreaX, y: photoAreaY, width: photoAreaWidth, height: photoAreaHeight)
        
        let cornerRadius: CGFloat
        if borderSettings.cornerRadiusUnit == .percent {
            cornerRadius = min(photoAreaWidth, photoAreaHeight) * (borderSettings.cornerRadius / 100.0)
        } else {
            cornerRadius = borderSettings.cornerRadius
        }
        
        context.saveGState()
        if cornerRadius > 0 {
            let path = CGPath(
                roundedRect: photoAreaRect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
            context.addPath(path)
            context.clip()
        } else {
            context.clip(to: photoAreaRect)
        }
        
        drawLegacyPhotoContent(
            context: context,
            sourceImage: image,
            targetRect: photoAreaRect,
            internalRatio: internalRatio,
            isZeroCrop: isZeroCrop,
            offset: imageOffset,
            scale: imageScale
        )
        context.restoreGState()
        
        if footerSettings.isEnabled && footerHeight > 0 {
            let footerRect = CGRect(x: padLeft, y: padBottom, width: photoAreaWidth, height: footerHeight)
            drawLegacyFooter(
                context: context,
                footerRect: footerRect,
                settings: footerSettings,
                backgroundMode: backgroundMode,
                exif: exif,
                canvasWidth: canvasRect.width,
                canvasHeight: canvasRect.height
            )
        }
        
        return context.makeImage()
    }

    /// 切割為多張圖片切片 (Slices) - 舊版相容介面
    public static func renderSlices(
        image: CGImage,
        canvasRatio: CanvasRatio,
        internalRatio: InternalCropRatio = .square1x1,
        isZeroCrop: Bool = false,
        isLandscape: Bool = false,
        borderSettings: BorderSettings,
        backgroundMode: BackgroundMode,
        footerSettings: FooterSettings,
        splitSettings: SplitSettings,
        exif: ExifMetadata,
        baseWidth: CGFloat = 1080
    ) -> [CGImage] {
        guard let fullCanvas = render(
            image: image,
            canvasRatio: canvasRatio,
            internalRatio: internalRatio,
            isZeroCrop: isZeroCrop,
            isLandscape: isLandscape,
            borderSettings: borderSettings,
            backgroundMode: backgroundMode,
            footerSettings: footerSettings,
            exif: exif,
            baseWidth: baseWidth
        ) else {
            return []
        }
        
        if !splitSettings.isEnabled || splitSettings.splitCount <= 1 {
            return [fullCanvas]
        }
        
        let totalW = CGFloat(fullCanvas.width)
        let totalH = CGFloat(fullCanvas.height)
        let sliceRects = splitSettings.calculateSlices(totalWidth: totalW, totalHeight: totalH)
        
        var slices: [CGImage] = []
        for rect in sliceRects {
            if let slice = fullCanvas.cropping(to: rect) {
                slices.append(slice)
            }
        }
        
        return slices
    }
    
    private static func drawLegacyBackground(
        context: CGContext,
        canvasRect: CGRect,
        mode: BackgroundMode,
        sourceImage: CGImage
    ) {
        switch mode {
        case .white:
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(canvasRect)
        case .black:
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(canvasRect)
        case let .customHSB(h, s, b):
            #if canImport(UIKit)
            let uiColor = UIColor(hue: h, saturation: s, brightness: b, alpha: 1.0)
            context.setFillColor(uiColor.cgColor)
            #else
            context.setFillColor(CGColor(red: CGFloat(b), green: CGFloat(b), blue: CGFloat(b), alpha: 1))
            #endif
            context.fill(canvasRect)
        case let .frostedGlass(blurRadius):
            let ciImage = CIImage(cgImage: sourceImage)
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(ciImage.clampedToExtent(), forKey: kCIInputImageKey)
            filter?.setValue(blurRadius, forKey: kCIInputRadiusKey)
            
            if let outputCI = filter?.outputImage?.cropped(to: ciImage.extent),
               let blurredCG = legacyCIContext.createCGImage(outputCI, from: ciImage.extent) {
                let imgRatio = CGFloat(sourceImage.width) / CGFloat(sourceImage.height)
                let canvasRatio = canvasRect.width / canvasRect.height
                var drawRect = canvasRect
                if imgRatio > canvasRatio {
                    let w = canvasRect.height * imgRatio
                    drawRect = CGRect(x: (canvasRect.width - w) / 2.0, y: 0, width: w, height: canvasRect.height)
                } else {
                    let h = canvasRect.width / imgRatio
                    drawRect = CGRect(x: 0, y: (canvasRect.height - h) / 2.0, width: canvasRect.width, height: h)
                }
                context.draw(blurredCG, in: drawRect)
            } else {
                context.setFillColor(CGColor(gray: 0.2, alpha: 1))
                context.fill(canvasRect)
            }
        }
    }
    
    private static func drawLegacyPhotoContent(
        context: CGContext,
        sourceImage: CGImage,
        targetRect: CGRect,
        internalRatio: InternalCropRatio,
        isZeroCrop: Bool,
        offset: CGPoint,
        scale: CGFloat
    ) {
        let imgWidth = CGFloat(sourceImage.width)
        let imgHeight = CGFloat(sourceImage.height)
        let imgAspect = imgWidth / imgHeight
        
        let drawWidth: CGFloat
        let drawHeight: CGFloat
        
        if isZeroCrop {
            let rectAspect = targetRect.width / targetRect.height
            if imgAspect > rectAspect {
                drawWidth = targetRect.width * scale
                drawHeight = (targetRect.width / imgAspect) * scale
            } else {
                drawHeight = targetRect.height * scale
                drawWidth = (targetRect.height * imgAspect) * scale
            }
        } else {
            let rectAspect = targetRect.width / targetRect.height
            if imgAspect > rectAspect {
                drawHeight = targetRect.height * scale
                drawWidth = (targetRect.height * imgAspect) * scale
            } else {
                drawWidth = targetRect.width * scale
                drawHeight = (targetRect.width / imgAspect) * scale
            }
        }
        
        let drawX = targetRect.midX - (drawWidth / 2.0) + offset.x
        let drawY = targetRect.midY - (drawHeight / 2.0) + offset.y
        let drawRect = CGRect(x: drawX, y: drawY, width: drawWidth, height: drawHeight)
        
        context.draw(sourceImage, in: drawRect)
    }
    
    private static func drawLegacyFooter(
        context: CGContext,
        footerRect: CGRect,
        settings: FooterSettings,
        backgroundMode: BackgroundMode,
        exif: ExifMetadata,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat
    ) {
        let sections = settings.layoutSections
        
        func textForItems(_ items: [FooterItemType]) -> String {
            var parts: [String] = []
            for item in items {
                switch item {
                case .logo:
                    let brandStr = exif.detectedBrand != .unknown ? exif.detectedBrand.rawValue : (exif.make ?? "")
                    if !brandStr.isEmpty { parts.append(brandStr) }
                case .camera:
                    if !exif.cameraDisplayString.isEmpty { parts.append(exif.cameraDisplayString) }
                case .lens:
                    if !exif.lensDisplayString.isEmpty { parts.append(exif.lensDisplayString) }
                case .parameters:
                    if !exif.parametersDisplayString.isEmpty { parts.append(exif.parametersDisplayString) }
                case .date:
                    if let date = exif.dateTimeOriginal {
                        let df = DateFormatter()
                        df.dateFormat = "yyyy.MM.dd"
                        parts.append(df.string(from: date))
                    }
                case .customText:
                    if !settings.customText.isEmpty { parts.append(settings.customText) }
                case .spacer:
                    break
                }
            }
            return parts.filter { !$0.isEmpty }.joined(separator: "  |  ")
        }
        
        #if canImport(UIKit)
        var currentFontSize = settings.resolvedFontPointSize(canvasWidth: canvasWidth, canvasHeight: canvasHeight)
        guard currentFontSize > 0.5 else { return }
        var font = UIFont.systemFont(ofSize: currentFontSize, weight: .medium)
        let textColor: UIColor
        if let rgb = ColorSpaceService.hexToRgb(settings.textColorHex) {
            textColor = UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
        } else {
            switch backgroundMode {
            case .black:
                textColor = .white
            case .white:
                textColor = UIColor(white: 0.55, alpha: 1.0)
            case let .customHSB(_, _, b):
                textColor = b > 0.5 ? UIColor(white: 0.35, alpha: 1.0) : .white
            case .frostedGlass:
                textColor = .white
            }
        }
        
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        
        if sections.count <= 1 {
            let centerText = sections.first.map(textForItems) ?? ""
            guard !centerText.isEmpty else { return }
            
            var centerSize = (centerText as NSString).size(withAttributes: attributes)
            while centerSize.width > footerRect.width && currentFontSize > 7 {
                currentFontSize -= 1
                font = UIFont.systemFont(ofSize: currentFontSize, weight: .medium)
                attributes[.font] = font
                centerSize = (centerText as NSString).size(withAttributes: attributes)
            }
            
            context.saveGState()
            context.translateBy(x: 0, y: footerRect.maxY)
            context.scaleBy(x: 1.0, y: -1.0)
            UIGraphicsPushContext(context)
            let point = CGPoint(
                x: footerRect.minX + max(0, (footerRect.width - centerSize.width) / 2.0),
                y: (footerRect.height - centerSize.height) / 2.0
            )
            (centerText as NSString).draw(at: point, withAttributes: attributes)
            UIGraphicsPopContext()
            context.restoreGState()
            
        } else if sections.count == 2 {
            let leftText = textForItems(sections[0])
            let rightText = textForItems(sections[1])
            
            var leftSize = (leftText as NSString).size(withAttributes: attributes)
            var rightSize = (rightText as NSString).size(withAttributes: attributes)
            
            while (leftSize.width + rightSize.width + 16 > footerRect.width) && currentFontSize > 7 {
                currentFontSize -= 1
                font = UIFont.systemFont(ofSize: currentFontSize, weight: .medium)
                attributes[.font] = font
                leftSize = (leftText as NSString).size(withAttributes: attributes)
                rightSize = (rightText as NSString).size(withAttributes: attributes)
            }
            
            context.saveGState()
            context.translateBy(x: 0, y: footerRect.maxY)
            context.scaleBy(x: 1.0, y: -1.0)
            UIGraphicsPushContext(context)
            if !leftText.isEmpty {
                let leftPoint = CGPoint(x: footerRect.minX, y: (footerRect.height - leftSize.height) / 2.0)
                (leftText as NSString).draw(at: leftPoint, withAttributes: attributes)
            }
            if !rightText.isEmpty {
                let rightPoint = CGPoint(x: footerRect.maxX - rightSize.width, y: (footerRect.height - rightSize.height) / 2.0)
                (rightText as NSString).draw(at: rightPoint, withAttributes: attributes)
            }
            UIGraphicsPopContext()
            context.restoreGState()
            
        } else {
            let leftText = textForItems(sections[0])
            let centerText = textForItems(sections[1])
            let rightText = textForItems(sections[2])
            
            var leftSize = (leftText as NSString).size(withAttributes: attributes)
            var centerSize = (centerText as NSString).size(withAttributes: attributes)
            var rightSize = (rightText as NSString).size(withAttributes: attributes)
            
            var totalContentW = [leftSize.width, centerSize.width, rightSize.width].filter { $0 > 0 }.reduce(0, +)
            while (totalContentW + 24 > footerRect.width) && currentFontSize > 7 {
                currentFontSize -= 1
                font = UIFont.systemFont(ofSize: currentFontSize, weight: .medium)
                attributes[.font] = font
                leftSize = (leftText as NSString).size(withAttributes: attributes)
                centerSize = (centerText as NSString).size(withAttributes: attributes)
                rightSize = (rightText as NSString).size(withAttributes: attributes)
                totalContentW = [leftSize.width, centerSize.width, rightSize.width].filter { $0 > 0 }.reduce(0, +)
            }
            
            context.saveGState()
            context.translateBy(x: 0, y: footerRect.maxY)
            context.scaleBy(x: 1.0, y: -1.0)
            UIGraphicsPushContext(context)
            if !leftText.isEmpty {
                let leftPoint = CGPoint(x: footerRect.minX, y: (footerRect.height - leftSize.height) / 2.0)
                (leftText as NSString).draw(at: leftPoint, withAttributes: attributes)
            }
            if !centerText.isEmpty {
                let centerPoint = CGPoint(
                    x: footerRect.minX + max(0, (footerRect.width - centerSize.width) / 2.0),
                    y: (footerRect.height - centerSize.height) / 2.0
                )
                (centerText as NSString).draw(at: centerPoint, withAttributes: attributes)
            }
            if !rightText.isEmpty {
                let rightPoint = CGPoint(x: footerRect.maxX - rightSize.width, y: (footerRect.height - rightSize.height) / 2.0)
                (rightText as NSString).draw(at: rightPoint, withAttributes: attributes)
            }
            UIGraphicsPopContext()
            context.restoreGState()
        }
        #endif
    }
}
