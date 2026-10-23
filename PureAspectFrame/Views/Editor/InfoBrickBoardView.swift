import SwiftUI

/// 模擬區與元素庫。兩列都往左右展開；積木被拎起後跟著手指出現，放開才落位。
struct InfoBrickBoardView: View {
    static let stripHeight: CGFloat = 48
    static let spaceName = "infoBrickBoard"

    @Bindable var session: EditSession
    let slot: InfoSlot

    @State private var anchors: [InfoBrickAnchor: CGRect] = [:]
    @State private var activeScroll: CGFloat = 0
    @State private var libraryScroll: CGFloat = 0
    @State private var drag: InfoBrickDragSession?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionCard(.activeCard, targeted: activeTargeted) {
                header("模擬區域", hint: "左右滑動瀏覽・按住拖曳排序・下拉移回")
                strip(.active, scroll: activeScroll, identity: activeEntries.map(\.id)) {
                    if activeEntries.isEmpty {
                        Text("拖入或點選下方元素")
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
                header("元素庫", hint: "左右滑動瀏覽・點選或往上拖加入")
                strip(.library, scroll: libraryScroll, identity: libraryBricks.map { dragKey($0) }) {
                    if libraryBricks.isEmpty {
                        Text("都已放入模擬區域")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(libraryBricks, id: \.self) { brick in
                            libraryChip(brick, hidden: isLibrarySource(brick))
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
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
        .contentShape(Rectangle())
        .gesture(boardDrag)
        .onPreferenceChange(InfoBrickAnchorKey.self, perform: applyAnchors)
        .task(id: drag?.sessionID) { await trackDrag() }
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

    private var boardDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.spaceName))
            .onChanged { value in
                guard drag?.phase != .settling else { return }
                if drag == nil {
                    drag = makeSession(at: value.startLocation)
                }
                guard var drag else { return }
                drag.finger = value.location
                if drag.phase == .pending {
                    let intent = InfoBrickDragResolver.pointerIntent(
                        translation: value.translation,
                        elapsed: Date().timeIntervalSince(drag.startTime),
                        contentOverflows: overflows(drag.hit.strip),
                        hit: drag.hit.pointerHit
                    )
                    switch intent {
                    case .pending:
                        break
                    case .scroll:
                        if let strip = drag.hit.strip, overflows(strip) {
                            drag.phase = .scrolling(strip)
                        } else if drag.hit.isChip {
                            beginLift(&drag)
                        }
                    case .lift:
                        if drag.hit.isChip {
                            beginLift(&drag)
                        }
                    }
                }
                switch drag.phase {
                case .scrolling(let strip):
                    self.drag = drag
                    applyScroll(drag.scrollBaseline + value.translation.width, strip: strip, animated: false)
                case .lifting:
                    self.drag = drag
                    refreshLiftPreview()
                default:
                    self.drag = drag
                }
            }
            .onEnded { value in
                guard drag?.phase != .settling else { return }
                guard let drag else { return }
                let distance = pointerDistance(value.translation)
                if distance < 8 {
                    handleTap(drag)
                    self.drag = nil
                    return
                }
                switch drag.phase {
                case .lifting:
                    finishLift(at: value.location)
                default:
                    self.drag = nil
                }
            }
    }

    private func makeSession(at start: CGPoint) -> InfoBrickDragSession {
        let hit = hitTest(start)
        let items = identify(activeBricks)
        let frames = items.compactMap { anchors[.activeChip($0.id)] }
        let frozen = frames.count == items.count ? frames : items.map { anchors[.activeChip($0.id)] ?? .zero }
        let strip = hit.strip ?? .active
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
            scrollBaseline: strip == .active ? activeScroll : libraryScroll,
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
        var nextLibraryScroll = libraryScroll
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
            let reveal = libraryLanding(for: drag.liftedBrick, remaining: remaining.map(\.brick), itemSize: drag.liftedSize)
            landing = reveal.point
            nextLibraryScroll = reveal.scroll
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
            libraryScroll = nextLibraryScroll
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

    private func trackDrag() async {
        guard drag?.sessionID != nil else { return }
        try? await Task.sleep(nanoseconds: 180_000_000)
        if Task.isCancelled { return }
        promoteHoldIfNeeded()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 16_000_000)
            if Task.isCancelled { return }
            if !stepAutoScroll() { return }
        }
    }

    private func promoteHoldIfNeeded() {
        guard var drag, drag.phase == .pending, drag.hit.isChip else { return }
        beginLift(&drag)
        self.drag = drag
    }

    private func stepAutoScroll() -> Bool {
        guard var drag, drag.phase == .lifting else { return false }
        guard let viewport = anchors[.activeViewport], viewport.width > 1 else { return true }
        let boundary = (card(.activeCard).maxY + card(.libraryCard).minY) / 2
        guard drag.visualCenter.y < boundary + 8 else { return true }
        let step = InfoBrickDragResolver.autoScrollStep(fingerX: drag.visualCenter.x, viewport: viewport)
        guard step != 0 else { return true }
        let before = activeScroll
        let after = clampedOffset(before + step, strip: .active)
        let applied = after - before
        guard abs(applied) > 0.1 else { return true }
        drag.slotShift += applied
        self.drag = drag
        applyScroll(after, strip: .active, animated: false)
        refreshLiftPreview()
        return true
    }

    private func handleTap(_ drag: InfoBrickDragSession) {
        switch drag.hit {
        case .activeChip(let index, let id, _):
            if let frame = anchors[.activeChip(id)], drag.startFinger.x >= frame.maxX - 28 {
                removeActive(at: index)
                impact(.light)
            }
        case .libraryChip(let brick):
            insertBrick(brick, at: activeBricks.count)
            impact(.light)
        default:
            break
        }
    }

    private func hitTest(_ point: CGPoint) -> InfoBrickHit {
        for (index, item) in identify(activeBricks).enumerated() {
            if let frame = anchors[.activeChip(item.id)], frame.insetBy(dx: -4, dy: -8).contains(point) {
                return .activeChip(index: index, id: item.id, brick: item.brick)
            }
        }
        for brick in libraryBricks {
            if let frame = anchors[.libraryChip(dragKey(brick))], frame.insetBy(dx: -4, dy: -8).contains(point) {
                return .libraryChip(brick)
            }
        }
        if card(.activeCard).contains(point) { return .activeBackground }
        if card(.libraryCard).contains(point) { return .libraryBackground }
        return .none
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
    ) -> (point: CGPoint, scroll: CGFloat) {
        let future = unusedBricks(active: remaining)
        let index = future.firstIndex(of: brick) ?? future.count
        let frames = libraryBricks.compactMap { anchors[.libraryChip(dragKey($0))] }
        guard let viewport = anchors[.libraryViewport], viewport.width > 1 else {
            let point = InfoBrickDragResolver.landingCenter(
                insertingAt: index,
                existingFrames: frames,
                itemSize: itemSize,
                spacing: 8
            )
            return (point, libraryScroll)
        }
        var landing: CGPoint
        if frames.isEmpty {
            landing = CGPoint(x: viewport.minX + 4 + itemSize.width / 2, y: viewport.midY)
        } else {
            landing = InfoBrickDragResolver.landingCenter(
                insertingAt: index,
                existingFrames: frames,
                itemSize: itemSize,
                spacing: 8
            )
        }
        let reveal = InfoBrickDragResolver.scrollDeltaToReveal(targetX: landing.x, viewport: viewport)
        let next = clampedOffset(libraryScroll + reveal, strip: .library)
        landing.x += next - libraryScroll
        return (landing, next)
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

    private func applyScroll(_ proposed: CGFloat, strip: InfoBrickStrip, animated: Bool) {
        let next = clampedOffset(proposed, strip: strip)
        let write = {
            if strip == .active {
                activeScroll = next
            } else {
                libraryScroll = next
            }
        }
        if animated {
            write()
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction, write)
        }
    }

    private func clampedOffset(_ proposed: CGFloat, strip: InfoBrickStrip) -> CGFloat {
        let contentWidth = contentWidth(for: strip)
        let viewportWidth = anchors[strip.viewport]?.width ?? 0
        guard contentWidth > 1, viewportWidth > 1 else { return min(0, proposed) }
        return InfoBrickDragResolver.clampedScrollOffset(
            proposed: proposed,
            contentWidth: contentWidth,
            viewportWidth: viewportWidth
        )
    }

    private func applyAnchors(_ newValue: [InfoBrickAnchor: CGRect]) {
        if anchors != newValue {
            anchors = newValue
        }
        let nextActive = clampedOffset(activeScroll, strip: .active)
        if abs(nextActive - activeScroll) > 0.5 {
            activeScroll = nextActive
        }
        let nextLibrary = clampedOffset(libraryScroll, strip: .library)
        if abs(nextLibrary - libraryScroll) > 0.5 {
            libraryScroll = nextLibrary
        }
    }

    private func header(_ title: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.bold())
            Text(hint)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        scroll: CGFloat,
        identity: [String],
        @ViewBuilder content: () -> Content
    ) -> some View {
        Color.clear
            .frame(height: Self.stripHeight)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                HStack(spacing: 8) {
                    content()
                }
                .padding(.horizontal, 4)
                .animation(.spring(response: 0.26, dampingFraction: 0.86), value: identity)
                .fixedSize()
                .background(anchorReader(strip.content))
                .offset(x: scroll)
            }
            .clipped()
            .contentShape(Rectangle())
            .background(anchorReader(strip.viewport))
            .accessibilityIdentifier(strip.identifier)
    }

    private func activeChip(_ item: InfoBrickActiveItem, hidden: Bool) -> some View {
        chipChrome(item.brick, kind: .active)
            .opacity(hidden ? 0 : 1)
            .background(anchorReader(.activeChip(item.id)))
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

    private func pointerDistance(_ translation: CGSize) -> CGFloat {
        (translation.width * translation.width + translation.height * translation.height).squareRoot()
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
