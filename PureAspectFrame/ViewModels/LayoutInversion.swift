import CoreGraphics
import Foundation

/// display box drag writes back ring margins (W6).
/// For `.perSide`, writes margins. For `.equal`, ignores pure translation and only applies symmetric resize. For `.ratio`, writes effective margins into `minimum`.
public nonisolated func invertDisplayDrag(
    currentScene: FrameScene,
    ringID: BorderRing.ID,
    in document: inout FrameDocument,
    translation: CGPoint = .zero,
    targetDisplay: PixelRect? = nil
) {
    guard let ring = document.layers.border(ringID) else { return }
    guard let ringFrame = currentScene.ringFrames.first(where: { $0.id == ringID }) else { return }

    let target: PixelRect
    if let targetDisplay {
        target = targetDisplay
    } else {
        target = PixelRect(
            x: currentScene.display.x + Int(round(translation.x)),
            y: currentScene.display.y + Int(round(translation.y)),
            width: currentScene.display.width,
            height: currentScene.display.height
        )
    }

    let longEdge = Double(currentScene.longEdgePixels)
    guard longEdge > 0 else { return }

    let newLeft = max(0, target.x - ringFrame.outer.x)
    let newRight = max(0, ringFrame.outer.maxX - target.maxX)
    let newTop = max(0, target.y - ringFrame.outer.y)
    let newBottom = max(0, ringFrame.outer.maxY - target.maxY)

    let leftPct = Double(newLeft) / longEdge * 100.0
    let rightPct = Double(newRight) / longEdge * 100.0
    let topPct = Double(newTop) / longEdge * 100.0
    let bottomPct = Double(newBottom) / longEdge * 100.0

    let currentSizing = ring.sizing
    switch currentSizing {
    case .perSide:
        let newSizing = BorderSizing.perSide(EdgeValues(
            top: Percent(topPct),
            bottom: Percent(bottomPct),
            left: Percent(leftPct),
            right: Percent(rightPct)
        ))
        try? document.layers.setSizing(newSizing, on: ringID)
    case .equal:
        let isPureTranslation = target.width == currentScene.display.width && target.height == currentScene.display.height
        if !isPureTranslation {
            let avgMarginPx = Double(newTop + newBottom + newLeft + newRight) / 4.0
            let newPercent = avgMarginPx / longEdge * 100.0
            let newSizing = BorderSizing.equal(Percent(newPercent))
            try? document.layers.setSizing(newSizing, on: ringID)
        }
    case .ratio(var ratioSizing):
        ratioSizing.minimum = EdgeValues(
            top: Percent(topPct),
            bottom: Percent(bottomPct),
            left: Percent(leftPct),
            right: Percent(rightPct)
        )
        let newSizing = BorderSizing.ratio(ratioSizing)
        try? document.layers.setSizing(newSizing, on: ringID)
    }
}

/// info spacing drag modifies only spacing on the target InfoBar.
public nonisolated func invertInfoSpacingDrag(
    slot: InfoSlot,
    currentScene: FrameScene,
    in document: inout FrameDocument,
    translation: CGPoint
) {
    guard let currentBar = document.layers.infos[slot] else { return }
    let longEdge = Double(currentScene.longEdgePixels)
    guard longEdge > 0 else { return }

    let deltaPixels: CGFloat
    switch slot {
    case .frameBottom, .photoTop:
        deltaPixels = translation.y
    case .frameTop, .photoBottom:
        deltaPixels = -translation.y
    case .frameRight, .photoLeft:
        deltaPixels = translation.x
    case .frameLeft, .photoRight:
        deltaPixels = -translation.x
    }

    let currentSpacingPx = currentBar.spacing.value / 100.0 * longEdge
    let newSpacingPx = max(0, currentSpacingPx + Double(deltaPixels))
    let newPercent = newSpacingPx / longEdge * 100.0
    var updated = currentBar
    updated.spacing = Percent(newPercent)
    document.layers.setInfo(updated, at: slot)
}

/// 構圖旋轉後，畫面拖曳要先轉回作者座標。裁切位移是相對旋轉前的顯示窗。
public nonisolated func authoringCropAdjustment(
    display: PixelRect,
    panInScenePixels: CGPoint,
    compositionQuarterTurns: Int
) -> (display: PixelRect, pan: CGPoint) {
    let turns = ((compositionQuarterTurns % 4) + 4) % 4
    let authoring = PixelRect(
        x: 0,
        y: 0,
        width: turns % 2 == 0 ? display.width : display.height,
        height: turns % 2 == 0 ? display.height : display.width
    )
    let pan: CGPoint
    switch turns {
    case 1:
        pan = CGPoint(x: panInScenePixels.y, y: -panInScenePixels.x)
    case 2:
        pan = CGPoint(x: -panInScenePixels.x, y: -panInScenePixels.y)
    case 3:
        pan = CGPoint(x: -panInScenePixels.y, y: panInScenePixels.x)
    default:
        pan = panInScenePixels
    }
    return (authoring, pan)
}

/// photo pinch/pan modifies only that photo's crop (clamped so image covers display).
public nonisolated func invertCropTransform(
    currentCrop: CropTransform,
    display: PixelRect,
    pixelAspect: Double,
    panTranslation: CGPoint = .zero,
    pinchFactor: CGFloat = 1.0
) -> CropTransform {
    let box = display.cgRect
    guard box.width > 0, box.height > 0 else { return currentCrop }

    let newScale = max(1.0, currentCrop.scale * Double(pinchFactor))
    let aspect = pixelAspect > 0 ? pixelAspect : 1.0
    let boxAspect = box.width / box.height

    var fill = box.size
    if aspect > boxAspect {
        fill.height = box.height
        fill.width = box.height * aspect
    } else {
        fill.width = box.width
        fill.height = box.width / aspect
    }
    fill.width = max(box.width, fill.width * newScale)
    fill.height = max(box.height, fill.height * newScale)

    let rawOffsetX = currentCrop.offsetX + Double(panTranslation.x / box.width)
    let rawOffsetY = currentCrop.offsetY + Double(panTranslation.y / box.height)

    let maxOffsetX = max(0.0, (fill.width - box.width) / (2.0 * box.width))
    let maxOffsetY = max(0.0, (fill.height - box.height) / (2.0 * box.height))

    let clampedOffsetX = min(maxOffsetX, max(-maxOffsetX, rawOffsetX))
    let clampedOffsetY = min(maxOffsetY, max(-maxOffsetY, rawOffsetY))

    return CropTransform(
        scale: newScale,
        offsetX: clampedOffsetX,
        offsetY: clampedOffsetY,
        quarterTurns: currentCrop.quarterTurns
    )
}
