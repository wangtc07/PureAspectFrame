import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 模擬區與元素庫。兩列都往左右展開；積木被拎起後跟著手指出現，放開才落位。
struct InfoBrickBoardView: View {
    static let stripHeight: CGFloat = 48
    static let spaceName = "infoBrickBoard"
    static let showsSectionTitles = false
    static let emptyActivePrompt = "拖入或點選下方元素"

    @Bindable var session: EditSession
    let slot: InfoSlot

    @State private var anchors: [InfoBrickAnchor: CGRect] = [:]
    @State private var drag: InfoBrickDragSession?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionCard(.activeCard, targeted: activeTargeted) {
                strip(.active, identity: activeEntries.map(\.id)) {
                    if activeEntries.isEmpty {
                        Text(Self.emptyActivePrompt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(activeEntries) { entry in
                            if let item = entry.item {
                                activeChip(item, hidden: entry.hidden)
                            } else {
                                insertionGap(width: entry.gapWidth ?? 72)
                            }
                        }
                    }
                }
            }

            sectionCard(.libraryCard, targeted: libraryTargeted) {
                strip(.library, identity: libraryBricks.map { dragKey($0) }) {
                    ForEach(libraryBricks, id: \.self) { brick in
                        libraryChip(brick, hidden: isLibrarySource(brick))
                    }
                }
            }
        }
        .overlay {
            if let drag, drag.showsFloating {
                floatingChip(drag.liftedBrick, fromLibrary: drag.hit.origin?.isLibrary == true)
                    .fixedSize()
                    .scaleEffect(drag.phase == .settling ? 1 : 1.05)
                    .shadow(color: Color.black.opacity(0.16), radius: 8, y: 3)
                    .position(drag.visualCenter)
                    .allowsHitTesting(false)
            }
        }
        .background(globalFrameReader())
        .onPreferenceChange(InfoBrickAnchorKey.self, perform: applyAnchors)
        .coordinateSpace(name: Self.spaceName)
        .accessibilityIdentifier("info_brick_board")
    }

    private var bar: InfoBar {
        session.displayedDocument.layers.infos[slot] ?? InfoBar(spacing: Percent(0), regions: [])
    }

    private var activeBricks: [InfoBrick] {
        bar.linearBricks
    }

    private var libraryBricks: [InfoBrick] {
        unusedBricks(active: activeBricks)
    }

    private var activeEntries: [InfoBrickRowEntry] {
        let source: [InfoBrickActiveItem]
        let hiddenID: String?
        if let drag, drag.showsFloating, drag.hit.origin?.isActive == true {
            source = drag.preview
            hiddenID = drag.liftedItemID
        } else {
            source = identify(activeBricks)
            hiddenID = nil
        }
        var entries = source.map { item in
            InfoBrickRowEntry(id: item.id, item: item, hidden: item.id == hiddenID, gapWidth: nil)
        }
        if let drag, drag.showsFloating, let gap = drag.libraryGapIndex, drag.hit.origin?.isLibrary == true {
            let index = min(max(gap, 0), entries.count)
            entries.insert(
                InfoBrickRowEntry(id: "gap", item: nil, hidden: false, gapWidth: max(drag.liftedSize.width, 44)),
                at: index
            )
        }
        return entries
    }

    private var activeTargeted: Bool {
        guard let drag, drag.phase == .lifting, drag.hit.origin?.isLibrary == true else { return false }
        return InfoBrickDragResolver.dropZone(
            finger: drag.visualCenter,
            activeZone: card(.activeCard),
            libraryZone: card(.libraryCard)
        ) == .active
    }

    private var libraryTargeted: Bool {
        guard let drag, drag.phase == .lifting, drag.hit.origin?.isActive == true else { return false }
        return InfoBrickDragResolver.dropZone(
            finger: drag.visualCenter,
            activeZone: card(.activeCard),
            libraryZone: card(.libraryCard)
        ) == .library
    }

    private func makeSession(at start: CGPoint, hit: InfoBrickHit) -> InfoBrickDragSession {
        let items = identify(activeBricks)
        let frames = items.compactMap { anchors[.activeChip($0.id)] }
        let frozen = frames.count == items.count ? frames : items.map { anchors[.activeChip($0.id)] ?? .zero }
        return InfoBrickDragSession(
            sessionID: UUID(),
            phase: .pending,
            hit: hit,
            startTime: Date(),
            startFinger: start,
            finger: start,
            originCenter: center(of: hit, fallback: start),
            liftedSize: size(of: hit),
            liftedBrick: hit.brick ?? .logo,
            liftedItemID: hit.itemID ?? "",
            originIndex: hit.originIndex,
            frozenFrames: frozen,
            frozenItems: items,
            slotShift: 0,
            scrollBaseline: 0,
            preview: items,
            libraryGapIndex: nil,
            settlePoint: nil,
            commitBricks: nil,
            commitInsert: nil
        )
    }

    private func beginLift(_ drag: inout InfoBrickDragSession) {
        guard drag.hit.isChip else { return }
        if case .lifting = drag.phase { return }
        drag.phase = .lifting
        impact(.light)
    }

    private func refreshLiftPreview() {
        guard var drag, drag.phase == .lifting else { return }
        let previousIDs = drag.preview.map(\.id)
        let previousGap = drag.libraryGapIndex
        let frames = drag.shiftedFrames()
        let center = drag.visualCenter
        switch drag.hit {
        case .activeChip(let index, _, _):
            let destination = InfoBrickDragResolver.reorderIndex(from: index, fingerX: center.x, frames: frames)
            drag.preview = InfoBrickDragResolver.moved(drag.frozenItems, from: index, to: destination)
            drag.libraryGapIndex = nil
        case .libraryChip:
            let zone = InfoBrickDragResolver.dropZone(
                finger: center,
                activeZone: card(.activeCard),
                libraryZone: card(.libraryCard)
            )
            if zone == .active {
                drag.libraryGapIndex = InfoBrickDragResolver.insertionIndex(fingerX: center.x, frames: frames)
            } else {
                drag.libraryGapIndex = nil
            }
        default:
            break
        }
        let changed = drag.preview.map(\.id) != previousIDs || drag.libraryGapIndex != previousGap
        self.drag = drag
        if changed {
            selectionTick()
        }
    }

    private func finishLift(at point: CGPoint) {
        guard var drag, drag.phase == .lifting, let origin = drag.hit.origin else {
            self.drag = nil
            return
        }
        drag.finger = point
        let frames = drag.shiftedFrames()
        let resolution = InfoBrickDragResolver.resolve(
            origin: origin,
            finger: drag.visualCenter,
            activeFrames: frames,
            activeZone: card(.activeCard),
            libraryZone: card(.libraryCard)
        )
        var landing = drag.originCenter
        switch resolution {
        case .reorder(let from, let to):
            drag.preview = InfoBrickDragResolver.moved(drag.frozenItems, from: from, to: to)
            drag.commitBricks = drag.preview.map(\.brick)
            if let frame = anchors[.activeChip(drag.liftedItemID)], frame.width > 1 {
                landing = CGPoint(x: frame.midX, y: frame.midY)
            } else if frames.indices.contains(to) {
                landing = CGPoint(x: frames[to].midX, y: frames[to].midY)
            }
        case .returnToLibrary:
            let from = drag.originIndex ?? 0
            let to = InfoBrickDragResolver.reorderIndex(from: from, fingerX: drag.visualCenter.x, frames: frames)
            let reordered = InfoBrickDragResolver.moved(drag.frozenItems, from: from, to: to)
            let remaining = reordered.filter { $0.id != drag.liftedItemID }
            drag.preview = remaining
            drag.commitBricks = remaining.map(\.brick)
            landing = libraryLanding(for: drag.liftedBrick, remaining: remaining.map(\.brick), itemSize: drag.liftedSize)
        case .insertIntoActive(let brick, let index):
            drag.libraryGapIndex = index
            drag.commitInsert = (brick: brick, index: index)
            if let frame = anchors[.gap], frame.width > 1 {
                landing = CGPoint(x: frame.midX, y: frame.midY)
            } else {
                landing = activeLanding(index: index, frames: frames, itemSize: drag.liftedSize)
            }
        case .cancel:
            drag.preview = drag.frozenItems
            drag.libraryGapIndex = nil
            landing = drag.originCenter
        }
        drag.phase = .settling
        drag.settlePoint = landing
        let token = drag.sessionID
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            self.drag = drag
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard self.drag?.sessionID == token else { return }
            commitSettledDrop()
        }
    }

    private func commitSettledDrop() {
        guard let drag else { return }
        if let bricks = drag.commitBricks {
            setLinearBricks(bricks)
            impact(drag.hit.origin?.isActive == true && bricks.count < drag.frozenItems.count ? .medium : .light)
        } else if let insert = drag.commitInsert {
            insertBrick(insert.brick, at: insert.index)
            impact(.light)
        }
        self.drag = nil
    }

    private func boardPoint(fromWindow point: CGPoint) -> CGPoint {
        let origin = anchors[.boardGlobal] ?? .zero
        return CGPoint(x: point.x - origin.minX, y: point.y - origin.minY)
    }

    private func liftBegan(_ hit: InfoBrickHit, window: CGPoint) {
        guard drag?.phase != .settling else { return }
        let point = boardPoint(fromWindow: window)
        if drag?.phase == .lifting {
            liftMoved(window)
            return
        }
        var session = makeSession(at: point, hit: hit)
        beginLift(&session)
        drag = session
        refreshLiftPreview()
    }

    private func liftMoved(_ window: CGPoint) {
        guard var drag, drag.phase == .lifting else { return }
        drag.finger = boardPoint(fromWindow: window)
        self.drag = drag
        refreshLiftPreview()
    }

    private func liftEnded(_ window: CGPoint) {
        guard drag?.phase == .lifting else {
            self.drag = nil
            return
        }
        finishLift(at: boardPoint(fromWindow: window))
    }

    private func tapActive(index: Int, localX: CGFloat, width: CGFloat) {
        guard drag?.phase != .lifting, drag?.phase != .settling else { return }
        if localX >= width - 30 {
            removeActive(at: index)
            impact(.light)
        }
    }

    private func tapLibrary(_ brick: InfoBrick) {
        guard drag?.phase != .lifting, drag?.phase != .settling else { return }
        insertBrick(brick, at: activeBricks.count)
        impact(.light)
    }

    private func activeIndex(of id: String) -> Int {
        identify(activeBricks).firstIndex(where: { $0.id == id }) ?? 0
    }

    private func touchCatcher(
        strip: InfoBrickStrip,
        hit: InfoBrickHit,
        onTap: @escaping (CGFloat, CGFloat) -> Void
    ) -> some View {
        #if canImport(UIKit)
        BrickTouchCatcher(
            claimsHorizontalPan: !overflows(strip),
            onTap: onTap,
            onLiftBegan: { self.liftBegan(hit, window: $0) },
            onLiftMoved: { self.liftMoved($0) },
            onLiftEnded: { self.liftEnded($0) }
        )
        .accessibilityHidden(true)
        #else
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let dist = (dx * dx + dy * dy).squareRoot()
                            if dist >= 6 {
                                if self.drag?.phase != .lifting {
                                    self.liftBegan(hit, window: value.startLocation)
                                }
                                self.liftMoved(value.location)
                            }
                        }
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let dist = (dx * dx + dy * dy).squareRoot()
                            if self.drag?.phase == .lifting {
                                self.liftEnded(value.location)
                            } else if dist < 6 {
                                let localX = value.location.x - geo.frame(in: .global).minX
                                onTap(localX, geo.size.width)
                            }
                        }
                )
        }
        .accessibilityHidden(true)
        #endif
    }

    private func globalFrameReader() -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: InfoBrickAnchorKey.self,
                value: [.boardGlobal: geo.frame(in: .global)]
            )
        }
    }

    private func center(of hit: InfoBrickHit, fallback: CGPoint) -> CGPoint {
        let frame: CGRect?
        switch hit {
        case .activeChip(_, let id, _):
            frame = anchors[.activeChip(id)]
        case .libraryChip(let brick):
            frame = anchors[.libraryChip(dragKey(brick))]
        default:
            frame = nil
        }
        if let frame, frame.width > 1 {
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        return fallback
    }

    private func size(of hit: InfoBrickHit) -> CGSize {
        let frame: CGRect?
        switch hit {
        case .activeChip(_, let id, _):
            frame = anchors[.activeChip(id)]
        case .libraryChip(let brick):
            frame = anchors[.libraryChip(dragKey(brick))]
        default:
            frame = nil
        }
        if let frame, frame.width > 1, frame.height > 1 {
            return frame.size
        }
        return CGSize(width: 76, height: 34)
    }

    private func overflows(_ strip: InfoBrickStrip?) -> Bool {
        guard let strip else { return false }
        let viewport = anchors[strip.viewport]?.width ?? 0
        return contentWidth(for: strip) > viewport + 1
    }

    /// 內容寬度取幾何量測與積木跨距的較大值，避免被裁切後量成視窗寬、導致無法橫滑。
    private func contentWidth(for strip: InfoBrickStrip) -> CGFloat {
        let measured = anchors[strip.content]?.width ?? 0
        return max(measured, chipSpan(strip))
    }

    private func chipSpan(_ strip: InfoBrickStrip) -> CGFloat {
        let frames: [CGRect]
        switch strip {
        case .active:
            frames = identify(activeBricks).compactMap { anchors[.activeChip($0.id)] }
        case .library:
            frames = libraryBricks.compactMap { anchors[.libraryChip(dragKey($0))] }
        }
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max() else { return 0 }
        return maxX - minX + 8
    }

    private func card(_ anchor: InfoBrickAnchor) -> CGRect {
        anchors[anchor] ?? .zero
    }

    private func libraryLanding(
        for brick: InfoBrick,
        remaining: [InfoBrick],
        itemSize: CGSize
    ) -> CGPoint {
        let future = unusedBricks(active: remaining)
        let index = future.firstIndex(of: brick) ?? future.count
        let frames = libraryBricks.compactMap { anchors[.libraryChip(dragKey($0))] }
        guard let viewport = anchors[.libraryViewport], viewport.width > 1 else {
            return InfoBrickDragResolver.landingCenter(
                insertingAt: index,
                existingFrames: frames,
                itemSize: itemSize,
                spacing: 8
            )
        }
        if frames.isEmpty {
            return CGPoint(x: viewport.minX + 4 + itemSize.width / 2, y: viewport.midY)
        }
        return InfoBrickDragResolver.landingCenter(
            insertingAt: index,
            existingFrames: frames,
            itemSize: itemSize,
            spacing: 8
        )
    }

    private func activeLanding(index: Int, frames: [CGRect], itemSize: CGSize) -> CGPoint {
        if frames.isEmpty, let viewport = anchors[.activeViewport], viewport.width > 1 {
            return CGPoint(x: viewport.minX + 4 + itemSize.width / 2, y: viewport.midY)
        }
        return InfoBrickDragResolver.landingCenter(
            insertingAt: index,
            existingFrames: frames,
            itemSize: itemSize,
            spacing: 8
        )
    }

    private func applyAnchors(_ newValue: [InfoBrickAnchor: CGRect]) {
        if anchors != newValue {
            anchors = newValue
        }
    }

    private func sectionCard<Content: View>(
        _ anchor: InfoBrickAnchor,
        targeted: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor.opacity(0.75) : Color.clear, lineWidth: 1.5)
        )
        .background(anchorReader(anchor))
    }

    private func strip<Content: View>(
        _ strip: InfoBrickStrip,
        identity: [String],
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                content()
            }
            .padding(.horizontal, 4)
            .frame(minHeight: Self.stripHeight)
            .animation(.spring(response: 0.26, dampingFraction: 0.86), value: identity)
            .background(anchorReader(strip.content))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollDisabled(drag?.showsFloating == true)
        .frame(height: Self.stripHeight)
        .background(anchorReader(strip.viewport))
        .accessibilityIdentifier(strip.identifier)
    }

    private func activeChip(_ item: InfoBrickActiveItem, hidden: Bool) -> some View {
        chipChrome(item.brick, kind: .active)
            .opacity(hidden ? 0 : 1)
            .background(anchorReader(.activeChip(item.id)))
            .overlay(touchCatcher(strip: .active, hit: .activeChip(index: activeIndex(of: item.id), id: item.id, brick: item.brick)) { localX, width in
                self.tapActive(index: self.activeIndex(of: item.id), localX: localX, width: width)
            })
            .accessibilityLabel(item.brick.title)
            .accessibilityHidden(hidden)
            .accessibilityAction(named: Text("移除")) { removeActive(id: item.id) }
            .accessibilityAction(named: Text("向左")) { nudge(id: item.id, delta: -1) }
            .accessibilityAction(named: Text("向右")) { nudge(id: item.id, delta: 1) }
    }

    private func libraryChip(_ brick: InfoBrick, hidden: Bool) -> some View {
        chipChrome(brick, kind: .library)
            .opacity(hidden ? 0 : 1)
            .background(anchorReader(.libraryChip(dragKey(brick))))
            .overlay(touchCatcher(strip: .library, hit: .libraryChip(brick)) { _, _ in
                self.tapLibrary(brick)
            })
            .accessibilityLabel(brick.title)
            .accessibilityHint("點兩下加入模擬區域")
            .accessibilityHidden(hidden)
            .accessibilityAction(named: Text("加入")) { insertBrick(brick, at: activeBricks.count) }
    }

    private func floatingChip(_ brick: InfoBrick, fromLibrary: Bool) -> some View {
        chipChrome(brick, kind: fromLibrary ? .library : .active)
            .accessibilityHidden(true)
    }

    private func insertionGap(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(width: width, height: 32)
            .background(anchorReader(.gap))
            .accessibilityHidden(true)
    }

    private enum ChipKind {
        case active
        case library
    }

    private func chipChrome(_ brick: InfoBrick, kind: ChipKind) -> some View {
        HStack(spacing: 4) {
            if brick.isSpacer {
                SpacerIconBadge()
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 4)
            } else if kind == .library {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                Text(brick.title)
                    .font(.caption.bold())
                    .lineLimit(1)
            } else {
                Text(brick.title)
                    .font(.caption.bold())
                    .lineLimit(1)
            }
            if kind == .active {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, kind == .library ? 10 : 8)
        .padding(.vertical, kind == .library ? 7 : 6)
        .background(
            brick.isSpacer ? Color.accentColor.opacity(kind == .library ? 0.12 : 0.15) : Color.primary.opacity(kind == .library ? 0.06 : 0.08),
            in: kind == .library ? AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) : AnyShape(Capsule())
        )
        .overlay(
            Group {
                if kind == .library {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.clear, lineWidth: 1)
                } else {
                    Capsule().strokeBorder(
                        brick.isSpacer ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
                }
            }
        )
    }

    private func isLibrarySource(_ brick: InfoBrick) -> Bool {
        guard let drag, drag.showsFloating, case .library(let source) = drag.hit.origin else { return false }
        return source == brick
    }

    private func identify(_ bricks: [InfoBrick]) -> [InfoBrickActiveItem] {
        var spacerCount = 0
        return bricks.map { brick in
            if brick.isSpacer {
                let item = InfoBrickActiveItem(id: "spacer-\(spacerCount)", brick: brick)
                spacerCount += 1
                return item
            }
            return InfoBrickActiveItem(id: dragKey(brick), brick: brick)
        }
    }

    private func unusedBricks(active: [InfoBrick]) -> [InfoBrick] {
        let catalog: [InfoBrick] = [
            .logo, .camera, .lens, .focalLength, .aperture, .shutter,
            .iso, .parameters, .date, .signature, .watermark
        ]
        var unused = catalog.filter { !active.contains($0) }
        if active.filter(\.isSpacer).count < 2 {
            unused.append(.spacer)
        }
        return unused
    }

    private func dragKey(_ brick: InfoBrick) -> String {
        switch brick {
        case .fixedText(let text): return "fixed:\(text)"
        case .signature: return "signature"
        case .watermark: return "watermark"
        case .logo: return "logo"
        case .camera: return "camera"
        case .lens: return "lens"
        case .focalLength: return "focalLength"
        case .aperture: return "aperture"
        case .shutter: return "shutter"
        case .iso: return "iso"
        case .parameters: return "parameters"
        case .date: return "date"
        case .spacer: return "spacer"
        }
    }

    private func setLinearBricks(_ bricks: [InfoBrick]) {
        session.edit { snapshot in
            var updated = snapshot.document.layers.infos[slot] ?? InfoBar(spacing: Percent(0), regions: [])
            updated.regions = InfoBar.makeRegions(from: bricks)
            snapshot.document.layers.setInfo(updated, at: slot)
        }
    }

    private func insertBrick(_ brick: InfoBrick, at index: Int) {
        var bricks = activeBricks
        if brick.isSpacer {
            guard bricks.filter(\.isSpacer).count < 2 else { return }
        } else if bricks.contains(brick) {
            return
        }
        bricks.insert(brick, at: min(max(index, 0), bricks.count))
        setLinearBricks(bricks)
    }

    private func removeActive(at index: Int) {
        var bricks = activeBricks
        guard bricks.indices.contains(index) else { return }
        bricks.remove(at: index)
        setLinearBricks(bricks)
    }

    private func removeActive(id: String) {
        let items = identify(activeBricks)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        removeActive(at: index)
    }

    private func nudge(id: String, delta: Int) {
        let items = identify(activeBricks)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard items.indices.contains(target) else { return }
        setLinearBricks(InfoBrickDragResolver.moved(items, from: index, to: target).map(\.brick))
        selectionTick()
    }

    private func impact(_ style: ImpactStyle) {
        #if canImport(UIKit)
        let feedback: UIImpactFeedbackGenerator.FeedbackStyle = style == .medium ? .medium : .light
        UIImpactFeedbackGenerator(style: feedback).impactOccurred()
        #endif
    }

    private func selectionTick() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    private enum ImpactStyle {
        case light
        case medium
    }

    private func anchorReader(_ anchor: InfoBrickAnchor) -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: InfoBrickAnchorKey.self,
                value: [anchor: geo.frame(in: .named(Self.spaceName))]
            )
        }
    }
}

private extension InfoBrickDragOrigin {
    var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    var isLibrary: Bool {
        if case .library = self { return true }
        return false
    }
}

private struct InfoBrickActiveItem: Equatable, Identifiable {
    let id: String
    let brick: InfoBrick
}

private struct InfoBrickRowEntry: Identifiable {
    let id: String
    let item: InfoBrickActiveItem?
    let hidden: Bool
    let gapWidth: CGFloat?
}

private enum InfoBrickStrip: Equatable {
    case active
    case library

    var viewport: InfoBrickAnchor {
        switch self {
        case .active: return .activeViewport
        case .library: return .libraryViewport
        }
    }

    var content: InfoBrickAnchor {
        switch self {
        case .active: return .activeContent
        case .library: return .libraryContent
        }
    }

    var identifier: String {
        switch self {
        case .active: return "info_brick_active_strip"
        case .library: return "info_brick_library_strip"
        }
    }
}

private enum InfoBrickHit: Equatable {
    case activeChip(index: Int, id: String, brick: InfoBrick)
    case libraryChip(InfoBrick)
    case activeBackground
    case libraryBackground
    case none

    var isChip: Bool {
        switch self {
        case .activeChip, .libraryChip: return true
        default: return false
        }
    }

    var strip: InfoBrickStrip? {
        switch self {
        case .activeChip, .activeBackground: return .active
        case .libraryChip, .libraryBackground: return .library
        case .none: return nil
        }
    }

    var pointerHit: InfoBrickPointerHit {
        isChip ? .chip : .background
    }

    var origin: InfoBrickDragOrigin? {
        switch self {
        case .activeChip(let index, _, _): return .active(index: index)
        case .libraryChip(let brick): return .library(brick)
        default: return nil
        }
    }

    var brick: InfoBrick? {
        switch self {
        case .activeChip(_, _, let brick): return brick
        case .libraryChip(let brick): return brick
        default: return nil
        }
    }

    var itemID: String? {
        switch self {
        case .activeChip(_, let id, _): return id
        case .libraryChip(let brick): return brick.dragKeyForBoard
        default: return nil
        }
    }

    var originIndex: Int? {
        if case .activeChip(let index, _, _) = self { return index }
        return nil
    }
}

private extension InfoBrick {
    var dragKeyForBoard: String {
        switch self {
        case .fixedText(let text): return "fixed:\(text)"
        case .signature: return "signature"
        case .watermark: return "watermark"
        case .logo: return "logo"
        case .camera: return "camera"
        case .lens: return "lens"
        case .focalLength: return "focalLength"
        case .aperture: return "aperture"
        case .shutter: return "shutter"
        case .iso: return "iso"
        case .parameters: return "parameters"
        case .date: return "date"
        case .spacer: return "spacer"
        }
    }
}

private struct InfoBrickDragSession {
    enum Phase: Equatable {
        case pending
        case scrolling(InfoBrickStrip)
        case lifting
        case settling
    }

    let sessionID: UUID
    var phase: Phase
    let hit: InfoBrickHit
    let startTime: Date
    let startFinger: CGPoint
    var finger: CGPoint
    let originCenter: CGPoint
    let liftedSize: CGSize
    let liftedBrick: InfoBrick
    let liftedItemID: String
    let originIndex: Int?
    let frozenFrames: [CGRect]
    let frozenItems: [InfoBrickActiveItem]
    var slotShift: CGFloat
    var scrollBaseline: CGFloat
    var preview: [InfoBrickActiveItem]
    var libraryGapIndex: Int?
    var settlePoint: CGPoint?
    var commitBricks: [InfoBrick]?
    var commitInsert: (brick: InfoBrick, index: Int)?

    var showsFloating: Bool {
        switch phase {
        case .lifting, .settling: return true
        default: return false
        }
    }

    var visualCenter: CGPoint {
        if let settlePoint { return settlePoint }
        return CGPoint(
            x: originCenter.x + finger.x - startFinger.x,
            y: originCenter.y + finger.y - startFinger.y
        )
    }

    func shiftedFrames() -> [CGRect] {
        frozenFrames.map { $0.offsetBy(dx: slotShift, dy: 0) }
    }
}

enum InfoBrickAnchor: Hashable {
    case activeChip(String)
    case libraryChip(String)
    case gap
    case activeViewport
    case libraryViewport
    case activeContent
    case libraryContent
    case activeCard
    case libraryCard
    case boardGlobal
}

struct InfoBrickAnchorKey: PreferenceKey {
    static var defaultValue: [InfoBrickAnchor: CGRect] = [:]
    static func reduce(value: inout [InfoBrickAnchor: CGRect], nextValue: () -> [InfoBrickAnchor: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// 讓膠囊與圓角矩形能放進同一個 background。
private struct AnyShape: Shape {
    private let pathBuilder: (CGRect) -> Path

    init<S: Shape>(_ shape: S) {
        pathBuilder = { rect in shape.path(in: rect) }
    }

    func path(in rect: CGRect) -> Path {
        pathBuilder(rect)
    }
}

#if canImport(UIKit)
/// 直向拖曳與按住拖曳由這裡接手；橫向快速滑動交給 ScrollView。
struct BrickTouchCatcher: UIViewRepresentable {
    var claimsHorizontalPan: Bool
    var onTap: (CGFloat, CGFloat) -> Void
    var onLiftBegan: (CGPoint) -> Void
    var onLiftMoved: (CGPoint) -> Void
    var onLiftEnded: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> BrickTouchView {
        let view = BrickTouchView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: BrickTouchView, context: Context) {
        context.coordinator.claimsHorizontalPan = claimsHorizontalPan
        context.coordinator.onTap = onTap
        context.coordinator.onLiftBegan = onLiftBegan
        context.coordinator.onLiftMoved = onLiftMoved
        context.coordinator.onLiftEnded = onLiftEnded
        uiView.coordinator = context.coordinator
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var claimsHorizontalPan = false
        var onTap: ((CGFloat, CGFloat) -> Void)?
        var onLiftBegan: ((CGPoint) -> Void)?
        var onLiftMoved: ((CGPoint) -> Void)?
        var onLiftEnded: ((CGPoint) -> Void)?
        weak var owner: UIGestureRecognizer?

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            deliver(pan)
        }

        @objc func handleLongPress(_ press: UILongPressGestureRecognizer) {
            deliver(press)
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view, tap.state == .ended else { return }
            let local = tap.location(in: view)
            onTap?(local.x, view.bounds.width)
        }

        private func deliver(_ gesture: UIGestureRecognizer) {
            let point = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                guard owner == nil else { return }
                owner = gesture
                onLiftBegan?(point)
            case .changed:
                guard owner === gesture else { return }
                onLiftMoved?(point)
            case .ended, .cancelled, .failed:
                guard owner === gesture else { return }
                onLiftEnded?(point)
                owner = nil
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            if abs(velocity.y) > abs(velocity.x) * 0.85 && abs(velocity.y) > 40 {
                return true
            }
            if claimsHorizontalPan && abs(velocity.x) > abs(velocity.y) && abs(velocity.x) > 40 {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            other.view is UIScrollView
        }
    }
}

final class BrickTouchView: UIView {
    var coordinator: BrickTouchCatcher.Coordinator? {
        didSet { bind() }
    }

    private let pan = UIPanGestureRecognizer()
    private let longPress = UILongPressGestureRecognizer()
    private let tap = UITapGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        pan.addTarget(self, action: #selector(forwardPan))
        longPress.addTarget(self, action: #selector(forwardLongPress))
        tap.addTarget(self, action: #selector(forwardTap))
        longPress.minimumPressDuration = 0.18
        longPress.allowableMovement = 10
        pan.cancelsTouchesInView = false
        tap.require(toFail: longPress)
        addGestureRecognizer(pan)
        addGestureRecognizer(longPress)
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func bind() {
        pan.delegate = coordinator
        longPress.delegate = coordinator
    }

    @objc private func forwardPan() {
        coordinator?.handlePan(pan)
    }

    @objc private func forwardLongPress() {
        coordinator?.handleLongPress(longPress)
    }

    @objc private func forwardTap() {
        coordinator?.handleTap(tap)
    }
}
#endif
