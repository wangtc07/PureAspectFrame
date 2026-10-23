import CoreGraphics
import Foundation

public nonisolated enum ExportFormat: String, CaseIterable, Codable, Sendable {
    case original
    case sns

    /// Queries scene canvas aspect ratio and provides resolution for FrameScene.pixels
    public func resolution(
        unitCanvas: CGRect,
        unitDisplay: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        splitCount: Int = 1,
        gapPercent: Double = 0,
        photoPixelSize: CGSize = .zero
    ) -> ScenePixels {
        switch self {
        case .sns:
            if splitCount > 1 {
                // Split slices each width 1080
                let sliceWidth = 1080
                let totalSliceWidth = splitCount * sliceWidth
                let longEdge: Int
                if gapPercent > 0 {
                    let gapFrac = Double(splitCount - 1) * (gapPercent / 100.0)
                    if gapFrac < 1.0 {
                        longEdge = max(totalSliceWidth, Int(Double(totalSliceWidth) / (1.0 - gapFrac)))
                    } else {
                        longEdge = totalSliceWidth
                    }
                } else {
                    longEdge = totalSliceWidth
                }
                return .longEdge(longEdge)
            }
            let ratio = unitCanvas.height > 0 ? unitCanvas.width / unitCanvas.height : 1.0
            if abs(ratio - 1.0) < 1e-9 {
                // Square: width 1080
                return .longEdge(1080)
            } else if ratio > 1.0 {
                // Landscape: long edge 1920
                return .longEdge(1920)
            } else {
                // Portrait: width 1080 -> long edge = round(1080 / ratio)
                return .longEdge(max(1, Int((1080.0 / ratio).rounded())))
            }

        case .original:
            let photoLong = max(photoPixelSize.width, photoPixelSize.height)
            let maxAllowedPhoto = min(photoLong > 0 ? photoLong : 8192, 8192)
            
            let isLandscape = unitCanvas.width >= unitCanvas.height
            let unitDisplayLong = isLandscape ? unitDisplay.width : unitDisplay.height
            
            let canvasLong: Int
            if unitDisplayLong > 1e-6 {
                let rawCanvasLong = Int(Double(maxAllowedPhoto) / unitDisplayLong)
                canvasLong = min(rawCanvasLong, 8192)
            } else {
                canvasLong = min(Int(maxAllowedPhoto), 8192)
            }
            return .longEdge(max(1, canvasLong))
        }
    }

    public func resolution(
        for scene: FrameScene,
        photoPixelSize: CGSize = .zero
    ) -> ScenePixels {
        resolution(
            unitCanvas: scene.unitCanvas,
            unitDisplay: scene.unitDisplay,
            splitCount: scene.slices.count,
            gapPercent: Double(scene.fileGap),
            photoPixelSize: photoPixelSize
        )
    }

    public func resolution(
        for document: FrameDocument,
        photoPixelSize: CGSize
    ) -> ScenePixels {
        let tempScene = FrameScene(document: document, photoPixelSize: photoPixelSize, pixels: .sns)
        return resolution(
            unitCanvas: tempScene.unitCanvas,
            unitDisplay: tempScene.unitDisplay,
            splitCount: tempScene.slices.count,
            gapPercent: 0,
            photoPixelSize: photoPixelSize
        )
    }

    public func pixels(
        for document: FrameDocument,
        photoPixelSize: CGSize
    ) -> ScenePixels {
        resolution(for: document, photoPixelSize: photoPixelSize)
    }
}
