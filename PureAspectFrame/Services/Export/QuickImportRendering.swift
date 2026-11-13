import CoreGraphics
import Foundation

/// 快速導入預設項目（內建預設或使用者自訂模板）
public struct QuickImportPresetItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let document: FrameDocument?
    public let isOriginal: Bool
    public let template: FrameTemplate?

    public static let original = QuickImportPresetItem(
        id: "original",
        name: "原圖",
        document: nil,
        isOriginal: true,
        template: nil
    )

    @MainActor
    public static func defaultPreset() -> QuickImportPresetItem {
        let doc = QuickImportRendering.document(for: nil)
        return QuickImportPresetItem(
            id: "default_4x5",
            name: "預設 4:5 白邊",
            document: doc,
            isOriginal: false,
            template: nil
        )
    }

    @MainActor
    public static func fromTemplate(_ template: FrameTemplate) -> QuickImportPresetItem {
        QuickImportPresetItem(
            id: template.id.uuidString,
            name: template.name,
            document: template.document,
            isOriginal: false,
            template: template
        )
    }

    @MainActor
    public static func availablePresets(savedTemplates: [FrameTemplate]) -> [QuickImportPresetItem] {
        savedTemplates.map { .fromTemplate($0) }
    }

    public static func == (lhs: QuickImportPresetItem, rhs: QuickImportPresetItem) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 快速導入預設項目之導出設定摘要（長按檢視尺寸與噪點等參數）
public nonisolated enum QuickImportPresetSettings {
    public struct Summary: Sendable {
        public let canvasRatioTitle: String
        public let outputSizeDescription: String
        public let photoRatioDescription: String
        public let borderDescription: String
        public let hasFilmGrain: Bool
        public let filmGrainDescription: String
        public let splitDescription: String
    }

    @MainActor
    public static func summary(for item: QuickImportPresetItem) -> Summary {
        guard let doc = item.document else {
            return Summary(
                canvasRatioTitle: "原圖比例",
                outputSizeDescription: "原始解析度",
                photoRatioDescription: "原圖未裁切",
                borderDescription: "無留白邊框",
                hasFilmGrain: false,
                filmGrainDescription: "未啟用噪點",
                splitDescription: "無切割"
            )
        }

        // 畫布比例標題
        let ratioTitle: String
        if let template = item.template {
            ratioTitle = template.canvasRatio.displayTitle
        } else {
            ratioTitle = "IG 4:5"
        }

        // 輸出尺寸描述
        let outputChoice = doc.output.effectiveSize
        let outputSizeDesc: String
        switch outputChoice {
        case .snsHigh:
            outputSizeDesc = "社群最佳化 (SNS High)"
        case .custom(let w):
            outputSizeDesc = "自訂寬度 \(w)px"
        case .originalPhoto:
            outputSizeDesc = "原始相片解析度"
        }

        // 相片比例
        let photoRatio = doc.layers.photo.imageRatio
        let photoDesc = photoRatio.displayName(rotated: doc.layers.photo.ratioRotated)

        // 四邊留白
        let borderDesc: String
        if let firstBorder = doc.layers.borders.first {
            let insets = firstBorder.sizing.convertedToPerSide()
            let t = String(format: "%.1f", insets.top.value)
            let b = String(format: "%.1f", insets.bottom.value)
            let l = String(format: "%.1f", insets.left.value)
            let r = String(format: "%.1f", insets.right.value)
            borderDesc = "上 \(t)% · 下 \(b)% · 左 \(l)% · 右 \(r)%"
        } else {
            borderDesc = "無留白邊框"
        }

        // 膠片噪點
        let grain = doc.output.effectiveFilmGrain
        let hasGrain = grain.isOn && grain.strength > 0.5
        let grainDesc: String
        if hasGrain {
            grainDesc = "強度 \(Int(grain.strength))% · 暗部 \(Int(grain.shadow))% · 亮部 \(Int(grain.highlight))%"
        } else {
            grainDesc = "未啟用噪點"
        }

        // 左右切割
        let splitDesc: String
        if let split = doc.layers.split, split.count > 1 {
            splitDesc = "\(split.count) 張切片"
        } else {
            splitDesc = "無切割"
        }

        return Summary(
            canvasRatioTitle: ratioTitle,
            outputSizeDescription: outputSizeDesc,
            photoRatioDescription: photoDesc,
            borderDescription: borderDesc,
            hasFilmGrain: hasGrain,
            filmGrainDescription: grainDesc,
            splitDescription: splitDesc
        )
    }
}

/// 快速導入跟編輯器共用同一套成品畫法，支援雙階段漸進式渲染與極速幾何小縮圖。
public nonisolated enum QuickImportRendering {
    nonisolated(unsafe) private static var cachedDefault: FrameDocument?

    @MainActor
    public static func document(for template: FrameTemplate?) -> FrameDocument {
        if let template {
            return template.document
        }
        if let cachedDefault {
            return cachedDefault
        }
        let made = FrameTemplate(
            name: "預設",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            splitSettings: SplitSettings()
        ).document
        cachedDefault = made
        return made
    }

    /// 快速切片預覽（僅渲染幾何裁切與白框／底欄，略過耗時的膠片噪點計算，保證秒開秒換）
    public static func fastSlices(
        document: FrameDocument,
        photo: CGImage,
        exif: ExifMetadata?,
        crop: CropTransform = .identity
    ) -> [CGImage] {
        let size = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(
            document: document,
            photoPixelSize: size,
            crop: crop,
            pixels: PhotoFinish.pixels(document: document, photoPixelSize: size),
            exif: exif
        )
        return ImageRendererService.renderSlices(scene: scene, photo: photo, scale: 1.0, drawGuides: false, finishedPhoto: nil)
    }

    /// 完整成品切片（包含膠片顆粒計算）
    public static func slices(
        document: FrameDocument,
        photo: CGImage,
        exif: ExifMetadata?,
        crop: CropTransform = .identity
    ) -> [CGImage] {
        PhotoFinish.slices(document: document, photo: photo, crop: crop, exif: exif)
    }

    /// 產生用於下方膠卷列的極速幾何小縮圖（長邊限制 160px，~1ms 渲染完畢）
    public static func thumbnail(
        for item: QuickImportPresetItem,
        photo: CGImage,
        exif: ExifMetadata?,
        maxDimension: CGFloat = 160
    ) -> CGImage? {
        if item.isOriginal {
            let width = CGFloat(photo.width)
            let height = CGFloat(photo.height)
            guard width > 0, height > 0 else { return nil }
            let scale = min(1.0, maxDimension / max(width, height))
            let targetW = max(1, Int((width * scale).rounded()))
            let targetH = max(1, Int((height * scale).rounded()))
            let space = photo.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(photo, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            return ctx.makeImage()
        }

        guard let doc = item.document else { return nil }
        let size = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(
            document: doc,
            photoPixelSize: size,
            crop: .identity,
            pixels: .longEdge(Int(maxDimension)),
            exif: exif
        )
        return ImageRendererService.render(scene: scene, photo: photo, scale: 1.0, drawGuides: false, finishedPhoto: nil)
    }

    /// 計算等比例縮放後，長邊剛好等於 maxEdge 的顯示尺寸（用於緊貼外框、消除多餘留白）
    public static func fittedThumbnailSize(pixelSize: CGSize, maxEdge: CGFloat) -> CGSize {
        guard pixelSize.width > 0, pixelSize.height > 0, maxEdge > 0 else {
            let side = max(0, maxEdge)
            return CGSize(width: side, height: side)
        }
        let longEdge = max(pixelSize.width, pixelSize.height)
        let scale = maxEdge / longEdge
        return CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)
    }

    /// 取得已導入作品中的第一張真實相片（優先未加框原圖 sourceImageData，確保不套娃雙層白邊）
    @MainActor
    public static func firstImportedPhoto(from artworks: [ArtworkRecord]) -> (image: CGImage, exif: ExifMetadata)? {
        for record in artworks {
            if let sourceData = record.sourceImageData,
               let cg = ImageDecodingService.createOrientedCGImage(from: sourceData) {
                return (cg, record.exif)
            }
        }
        for record in artworks {
            if let fallbackData = record.displayPreviewData,
               let cg = ImageDecodingService.createOrientedCGImage(from: fallbackData) {
                return (cg, record.exif)
            }
        }
        return nil
    }

    /// 為模板選擇清單生成預覽圖：優先保留儲存模板時的實景預覽；若尚未有預覽（如原圖、內建模板），改用已導入的第一張實拍圖渲染
    @MainActor
    public static func pickerPreviewImage(
        for item: QuickImportPresetItem,
        artworks: [ArtworkRecord],
        maxDimension: CGFloat = 240
    ) -> CGImage? {
        if let previewData = item.template?.previewImageData,
           let cg = ImageDecodingService.createOrientedCGImage(from: previewData) {
            return cg
        }
        let imported = firstImportedPhoto(from: artworks)
        let sourcePhoto = imported?.image ?? DemoImageProvider.makeDemoImage(width: 800, height: 533)
        let exif = imported?.exif ?? DemoImageProvider.demoExif
        return thumbnail(for: item, photo: sourcePhoto, exif: exif, maxDimension: maxDimension)
    }

    /// 為畫布模板生成實際照片效果的預覽縮圖 Data（長邊 240px JPEG）
    @MainActor
    public static func generateTemplatePreviewData(
        document: FrameDocument,
        photo: CGImage? = nil,
        exif: ExifMetadata? = nil,
        maxDimension: CGFloat = 240
    ) -> Data? {
        let sourcePhoto = photo ?? DemoImageProvider.makeDemoImage(width: 800, height: 533)
        let size = CGSize(width: sourcePhoto.width, height: sourcePhoto.height)
        let scene = FrameScene(
            document: document,
            photoPixelSize: size,
            crop: .identity,
            pixels: .longEdge(Int(maxDimension)),
            exif: exif
        )
        guard let rendered = ImageRendererService.render(scene: scene, photo: sourcePhoto, scale: 1.0, drawGuides: false, finishedPhoto: nil) else {
            return nil
        }
        return ArtworkImageCacheService.makeJPEG(from: rendered, maxDimension: maxDimension, compressionQuality: 0.85)
    }
}

// MARK: - 快速導出多模板選擇管理器
public enum QuickImportMultiPresetSelection {
    public struct State: Equatable, Sendable {
        public var primaryPresetID: String
        public var selectedPresetIDs: [String]

        public init(primaryPresetID: String, selectedPresetIDs: [String]? = nil) {
            self.primaryPresetID = primaryPresetID
            self.selectedPresetIDs = selectedPresetIDs ?? [primaryPresetID]
        }
    }

    /// 處理模板點選事件：支援普通點選（單選且切換預覽）與 Shift+點選（多選至多 2 個，預覽維持原狀）
    public static func handleSelection(
        current: State,
        clickedID: String,
        isShiftPressed: Bool
    ) -> State {
        if isShiftPressed {
            var selected = current.selectedPresetIDs
            if selected.contains(clickedID) {
                if selected.count > 1 {
                    selected.removeAll { $0 == clickedID }
                    let primary = (current.primaryPresetID == clickedID) ? (selected.first ?? clickedID) : current.primaryPresetID
                    return State(primaryPresetID: primary, selectedPresetIDs: selected)
                } else {
                    return current
                }
            } else {
                if selected.count >= 2 {
                    selected = [selected[0], clickedID]
                } else {
                    selected.append(clickedID)
                }
                return State(primaryPresetID: current.primaryPresetID, selectedPresetIDs: selected)
            }
        } else {
            return State(primaryPresetID: clickedID, selectedPresetIDs: [clickedID])
        }
    }
}

// MARK: - 快速導出檔名格式化器
public enum QuickImportExportNaming {
    /// 依模板名稱產生附加後綴之檔名（用於多模板同時導出時區隔檔案）
    public static func appendPresetName(
        sourceFilename: String?,
        fallbackBaseFilename: String,
        presetName: String
    ) -> (sourceFilename: String?, fallbackBaseFilename: String) {
        let safePresetName = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        guard !safePresetName.isEmpty else {
            return (sourceFilename, fallbackBaseFilename)
        }
        if let raw = sourceFilename?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let lastComponent = (raw as NSString).lastPathComponent
            let ext = (lastComponent as NSString).pathExtension
            let stem = (lastComponent as NSString).deletingPathExtension
            let newFilename = ext.isEmpty ? "\(stem)_\(safePresetName)" : "\(stem)_\(safePresetName).\(ext)"
            return (newFilename, "\(fallbackBaseFilename)_\(safePresetName)")
        } else {
            return (nil, "\(fallbackBaseFilename)_\(safePresetName)")
        }
    }
}
