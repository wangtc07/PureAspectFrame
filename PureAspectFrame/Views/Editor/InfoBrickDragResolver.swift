#if os(iOS)
import CoreGraphics
import Foundation

enum InfoBrickPointerHit: Equatable {
    case chip
    case background
}

enum InfoBrickPointerIntent: Equatable {
    case pending
    case scroll
    case lift
}

enum InfoBrickDropZone: Equatable {
    case active
    case library
    case outside
}

enum InfoBrickDragOrigin: Equatable {
    case active(index: Int)
    case library(InfoBrick)
}

enum InfoBrickDragResolution: Equatable {
    case reorder(from: Int, to: Int)
    case returnToLibrary(index: Int)
    case insertIntoActive(InfoBrick, index: Int)
    case cancel
}

/// 模擬區與元素庫共用的拖曳決策。畫面只負責跟手，排序與落點都走這裡。
enum InfoBrickDragResolver {
    static func pointerIntent(
        translation: CGSize,
        elapsed: TimeInterval,
        contentOverflows: Bool,
        hit: InfoBrickPointerHit
    ) -> InfoBrickPointerIntent {
        let dx = translation.width
        let dy = translation.height
        let distance = (dx * dx + dy * dy).squareRoot()
        if distance < 8 {
            return .pending
        }

        let vertical = abs(dy) >= 8 && abs(dy) > abs(dx) * 0.85
        let horizontal = abs(dx) >= 8 && abs(dx) > abs(dy) * 1.05

        if hit == .chip && vertical {
            return .lift
        }
        if horizontal {
            if hit == .chip && (!contentOverflows || elapsed >= 0.22) {
                return .lift
            }
            if contentOverflows {
                return .scroll
            }
            return .pending
        }
        if hit == .chip && elapsed >= 0.22 {
            return .lift
        }
        return .pending
    }

    /// 以各槽中線判斷手指要把第 `from` 顆積木放到哪個索引。
    static func reorderIndex(from: Int, fingerX: CGFloat, frames: [CGRect]) -> Int {
        guard frames.indices.contains(from) else {
            return min(max(from, 0), max(frames.count - 1, 0))
        }
        var target = from
        if fingerX >= frames[from].midX {
            if from + 1 < frames.count {
                for index in (from + 1)..<frames.count {
                    if fingerX > frames[index].midX {
                        target = index
                    } else {
                        break
                    }
                }
            }
        } else if from > 0 {
            for index in stride(from: from - 1, through: 0, by: -1) {
                if fingerX < frames[index].midX {
                    target = index
                } else {
                    break
                }
            }
        }
        return target
    }

    static func moved<T>(_ items: [T], from: Int, to: Int) -> [T] {
        guard items.indices.contains(from) else { return items }
        var copy = items
        let item = copy.remove(at: from)
        let destination = min(max(to, 0), copy.count)
        copy.insert(item, at: destination)
        return copy
    }

    static func insertionIndex(fingerX: CGFloat, frames: [CGRect]) -> Int {
        for (index, frame) in frames.enumerated() where fingerX < frame.midX {
            return index
        }
        return frames.count
    }

    static func dropZone(finger: CGPoint, activeZone: CGRect, libraryZone: CGRect) -> InfoBrickDropZone {
        guard activeZone.width > 1, activeZone.height > 1, libraryZone.width > 1, libraryZone.height > 1 else {
            return .outside
        }
        let boundary = (activeZone.maxY + libraryZone.minY) / 2
        let minX = min(activeZone.minX, libraryZone.minX) - 24
        let maxX = max(activeZone.maxX, libraryZone.maxX) + 24
        guard finger.x >= minX, finger.x <= maxX else { return .outside }
        if finger.y >= boundary { return .library }
        if finger.y >= activeZone.minY - 24 { return .active }
        return .outside
    }

    static func resolve(
        origin: InfoBrickDragOrigin,
        finger: CGPoint,
        activeFrames: [CGRect],
        activeZone: CGRect,
        libraryZone: CGRect
    ) -> InfoBrickDragResolution {
        let zone = dropZone(finger: finger, activeZone: activeZone, libraryZone: libraryZone)
        switch origin {
        case .active(let index):
            switch zone {
            case .library:
                return .returnToLibrary(index: index)
            case .active:
                let destination = reorderIndex(from: index, fingerX: finger.x, frames: activeFrames)
                if destination == index { return .cancel }
                return .reorder(from: index, to: destination)
            case .outside:
                return .cancel
            }
        case .library(let brick):
            switch zone {
            case .active:
                return .insertIntoActive(brick, index: insertionIndex(fingerX: finger.x, frames: activeFrames))
            case .library, .outside:
                return .cancel
            }
        }
    }

    static func clampedScrollOffset(proposed: CGFloat, contentWidth: CGFloat, viewportWidth: CGFloat) -> CGFloat {
        let minOffset = min(0, viewportWidth - contentWidth)
        return min(0, max(minOffset, proposed))
    }

    /// 手指靠近列的左右緣時，每幀要推多少捲動。負值露出右側，正值露出左側。
    static func autoScrollStep(
        fingerX: CGFloat,
        viewport: CGRect,
        edge: CGFloat = 32,
        minStep: CGFloat = 6,
        maxExtra: CGFloat = 12
    ) -> CGFloat {
        guard viewport.width > 1, edge > 0 else { return 0 }
        if fingerX > viewport.maxX - edge {
            let t = min(1, (fingerX - (viewport.maxX - edge)) / edge)
            return -(minStep + maxExtra * t)
        }
        if fingerX < viewport.minX + edge {
            let t = min(1, ((viewport.minX + edge) - fingerX) / edge)
            return minStep + maxExtra * t
        }
        return 0
    }

    /// 把目標點收進視窗所需的捲動增量。
    static func scrollDeltaToReveal(targetX: CGFloat, viewport: CGRect, inset: CGFloat = 16) -> CGFloat {
        guard viewport.width > 1 else { return 0 }
        if targetX < viewport.minX + inset {
            return (viewport.minX + inset) - targetX
        }
        if targetX > viewport.maxX - inset {
            return (viewport.maxX - inset) - targetX
        }
        return 0
    }

    static func landingCenter(
        insertingAt index: Int,
        existingFrames: [CGRect],
        itemSize: CGSize,
        spacing: CGFloat
    ) -> CGPoint {
        let fallbackY = existingFrames.first?.midY ?? itemSize.height / 2
        guard let first = existingFrames.first else {
            return CGPoint(x: itemSize.width / 2, y: fallbackY)
        }
        if index <= 0 {
            return CGPoint(x: first.minX + itemSize.width / 2, y: first.midY)
        }
        if index >= existingFrames.count, let last = existingFrames.last {
            return CGPoint(x: last.maxX + spacing + itemSize.width / 2, y: last.midY)
        }
        let next = existingFrames[index]
        return CGPoint(x: next.minX + itemSize.width / 2, y: next.midY)
    }
}

#endif
