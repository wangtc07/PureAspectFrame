import SwiftUI
import PhotosUI

/// 選項調整層 (D) 具體調整介面 (E19, E22, D4, D5)
public struct EditorOptionAdjustViews: View {
    @Bindable var session: EditSession
    var target: ToolTarget
    var option: ActiveOption
    @FocusState private var isSignatureFieldFocused: Bool

    public init(session: EditSession, target: ToolTarget, option: ActiveOption) {
        self.session = session
        self.target = target
        self.option = option
    }

    public var body: some View {
        VStack(spacing: 12) {
            switch option {
            case .photoRatio:
                photoRatioView
            case .photoCrop:
                photoCropView
            case .borderSizingType:
                borderSizingTypeView
            case .borderPerSideOrEqual:
                borderPerSideOrEqualView
            case .borderCanvasAspect:
                borderCanvasAspectView
            case .borderWidth:
                borderWidthView
            case .borderColor:
                borderColorView
            case .borderOpacity:
                borderOpacityView
            case .borderBackground:
                borderBackgroundView
            case .infoSlot:
                infoSlotView
            case .infoSpacing:
                infoSpacingView
            case .infoRegions:
                infoRegionsView
            case .infoContent:
                infoContentView
            case .infoRotation:
                infoRotationView
            case .infoLensOverride:
                infoLensOverrideView
            case .infoSignature:
                infoSignatureView
            case .infoWatermark:
                infoWatermarkView
            case .splitCount:
                splitCountView
            case .splitGap:
                splitGapView
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - 照片調整
    private var photoRatioView: some View {
        let current = session.displayedDocument.layers.photo.imageRatio
        return VStack(spacing: 8) {
            Text("圖片比例")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ImageRatio.allCases, id: \.self) { ratio in
                        let selected = (ratio == current)
                        Button {
                            session.edit { snapshot in
                                snapshot.document.layers.photo.imageRatio = ratio
                            }
                        } label: {
                            Text(ratioLabel(ratio))
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private var photoCropView: some View {
        HStack(spacing: 8) {
            Text("雙指縮放或拖曳裁切")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                session.rotateSelectedPhoto()
            } label: {
                Label("旋轉 90°", systemImage: "rotate.right")
                    .font(.footnote)
            }
            .buttonStyle(.bordered)

            Button("重設") {
                if let photoID = session.selectedPhotoID {
                    session.editCrop(for: photoID) { crop in
                        crop = .identity
                    }
                }
            }
            .font(.footnote)
            .buttonStyle(.bordered)
        }
    }

    private func ratioLabel(_ ratio: ImageRatio) -> String {
        switch ratio {
        case .original: return "原圖"
        case .r1x1: return "1:1"
        case .r4x5: return "4:5"
        case .r3x2: return "3:2"
        case .r16x9: return "16:9"
        case .r9x16: return "9:16"
        }
    }

    // MARK: - 邊框調整
    private var currentBorderID: BorderRing.ID? {
        if case .existing(.border(let id)) = target { return id }
        return session.displayedDocument.layers.borders.last?.id
    }

    private var borderSizingTypeView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let isRatio = ring.sizing.isRatio
        return AnyView(
            VStack(spacing: 8) {
                Text("邊寬方式")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("邊寬方式", selection: Binding(
                    get: { isRatio ? 0 : 1 },
                    set: { val in
                        session.edit { snapshot in
                            if val == 0 {
                                // 邊框比例
                                let aspect: CanvasAspect = .r1x1
                                let minVal = ring.sizing.convertedToPerSide()
                                let sizing = RatioSizing(aspect: aspect, minimum: minVal, role: .drives)
                                try? snapshot.document.layers.setSizing(.ratio(sizing), on: id)
                            } else {
                                // 直接設定邊寬
                                let minVal = ring.sizing.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.perSide(minVal), on: id)
                            }
                        }
                    }
                )) {
                    Text("邊框比例").tag(0)
                    Text("直接設定邊寬").tag(1)
                }
                .pickerStyle(.segmented)
            }
        )
    }

    private var borderPerSideOrEqualView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let isEqual: Bool
        if case .equal = ring.sizing { isEqual = true } else { isEqual = false }
        return AnyView(
            VStack(spacing: 8) {
                Text("留白模式")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("留白模式", selection: Binding(
                    get: { isEqual ? 0 : 1 },
                    set: { val in
                        session.edit { snapshot in
                            if val == 0 {
                                let perSide = ring.sizing.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.equal(perSide.top), on: id)
                            } else {
                                let perSide = ring.sizing.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.perSide(perSide), on: id)
                            }
                        }
                    }
                )) {
                    Text("四邊等距").tag(0)
                    Text("逐邊調整").tag(1)
                }
                .pickerStyle(.segmented)
            }
        )
    }

    private var borderCanvasAspectView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id),
              case .ratio(let ratioSizing) = ring.sizing else {
            return AnyView(EmptyView())
        }
        let isFollowing = (ratioSizing.role != .drives && ratioSizing.role != .detached)
        return AnyView(
            VStack(spacing: 8) {
                Text(isFollowing ? "已連結至驅動圈 (鎖定比例)" : "畫布比例")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([CanvasAspect.r1x1, .r4x5, .r3x2, .r9x16, .r3x4, .polaroidMini, .polaroidSquare, .polaroidWide], id: \.self) { aspect in
                            let selected = (aspect == ratioSizing.aspect)
                            Button {
                                guard !isFollowing else { return }
                                session.edit { snapshot in
                                    try? snapshot.document.layers.setRatioAspect(aspect, on: id)
                                }
                            } label: {
                                Text(aspect.displayName)
                                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06), in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(isFollowing)
                        }
                    }
                }
            }
        )
    }

    private var borderWidthView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let perSide = ring.sizing.convertedToPerSide()
        return AnyView(
            VStack(spacing: 6) {
                HStack {
                    Text("邊框寬度")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(perSide.top.value))%")
                        .font(.footnote.monospacedDigit())
                }
                Slider(
                    value: Binding(
                        get: { perSide.top.value },
                        set: { newVal in
                            session.edit { snapshot in
                                let p = Percent(newVal)
                                switch ring.sizing {
                                case .equal:
                                    try? snapshot.document.layers.setSizing(.equal(p), on: id)
                                case .perSide:
                                    try? snapshot.document.layers.setSizing(.perSide(EdgeValues(top: p, bottom: p, left: p, right: p)), on: id)
                                case .ratio(var r):
                                    r.minimum = EdgeValues(top: p, bottom: p, left: p, right: p)
                                    try? snapshot.document.layers.setSizing(.ratio(r), on: id)
                                }
                            }
                        }
                    ),
                    in: 0...40,
                    step: 1
                )
            }
        )
    }

    private var borderColorView: some View {
        guard let id = currentBorderID else { return AnyView(EmptyView()) }
        return AnyView(
            HStack(spacing: 16) {
                Text("顏色")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(.white, on: id)
                    }
                } label: {
                    Circle().fill(Color.white).frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(.black, on: id)
                    }
                } label: {
                    Circle().fill(Color.black).frame(width: 28, height: 28)
                }
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(RGBColor(red: 0.95, green: 0.92, blue: 0.88), on: id)
                    }
                } label: {
                    Circle().fill(Color(red: 0.95, green: 0.92, blue: 0.88)).frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
            }
        )
    }

    private var borderOpacityView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        return AnyView(
            VStack(spacing: 6) {
                HStack {
                    Text("不透明度")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(ring.opacity * 100))%")
                        .font(.footnote.monospacedDigit())
                }
                Slider(
                    value: Binding(
                        get: { ring.opacity },
                        set: { val in
                            session.edit { snapshot in
                                snapshot.document.layers.setOpacity(val, on: id)
                            }
                        }
                    ),
                    in: 0.05...1.0,
                    step: 0.05
                )
            }
        )
    }

    private var borderBackgroundView: some View {
        let bg = session.displayedDocument.background
        return VStack(spacing: 10) {
            HStack {
                Text("底色")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    session.edit { snapshot in
                        snapshot.document.background.color = .white
                    }
                } label: {
                    Circle().fill(Color.white).frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
                Button {
                    session.edit { snapshot in
                        snapshot.document.background.color = .black
                    }
                } label: {
                    Circle().fill(Color.black).frame(width: 24, height: 24)
                }
            }

            HStack {
                Text("毛玻璃半徑")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(bg.frostRadius?.value ?? 0))%")
                    .font(.footnote.monospacedDigit())
            }
            Slider(
                value: Binding(
                    get: { bg.frostRadius?.value ?? 0 },
                    set: { val in
                        session.edit { snapshot in
                            snapshot.document.background.frostRadius = val > 0 ? Percent(val) : nil
                        }
                    }
                ),
                in: 0...30,
                step: 1
            )
        }
    }

    // MARK: - 資訊調整 (E22, D4, D5)
    private var currentInfoSlot: InfoSlot? {
        if case .existing(.info(let slot)) = target { return slot }
        return session.displayedDocument.layers.infos.keys.first
    }

    private var infoSlotView: some View {
        guard let slot = currentInfoSlot else { return AnyView(EmptyView()) }
        return AnyView(
            VStack(spacing: 8) {
                Text("位置：\(slotDisplayName(slot))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(InfoSlot.allCases, id: \.self) { s in
                            let selected = (s == slot)
                            Button {
                                session.edit { snapshot in
                                    if let bar = snapshot.document.layers.infos[slot] {
                                        snapshot.document.layers.removeInfo(slot)
                                        snapshot.document.layers.setInfo(bar, at: s)
                                    }
                                }
                            } label: {
                                Text(slotDisplayName(s))
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        )
    }

    private func slotDisplayName(_ slot: InfoSlot) -> String {
        switch slot {
        case .photoTop: return "照片上"
        case .photoBottom: return "照片下"
        case .photoLeft: return "照片左"
        case .photoRight: return "照片右"
        case .frameTop: return "外框上"
        case .frameBottom: return "外框下"
        case .frameLeft: return "外框左"
        case .frameRight: return "外框右"
        }
    }

    private var infoSpacingView: some View {
        guard let slot = currentInfoSlot, let bar = session.displayedDocument.layers.infos[slot] else {
            return AnyView(EmptyView())
        }
        return AnyView(
            VStack(spacing: 6) {
                HStack {
                    Text("與邊界間距")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(bar.spacing.value))%")
                        .font(.footnote.monospacedDigit())
                }
                Slider(
                    value: Binding(
                        get: { bar.spacing.value },
                        set: { val in
                            session.edit { snapshot in
                                var updated = bar
                                updated.spacing = Percent(val)
                                snapshot.document.layers.setInfo(updated, at: slot)
                            }
                        }
                    ),
                    in: 0...20,
                    step: 1
                )
            }
        )
    }

    private var infoRegionsView: some View {
        guard let slot = currentInfoSlot, let bar = session.displayedDocument.layers.infos[slot] else {
            return AnyView(EmptyView())
        }
        let isVertical = (slot == .photoLeft || slot == .photoRight || slot == .frameLeft || slot == .frameRight)
        return AnyView(
            VStack(spacing: 8) {
                Text(isVertical ? "區塊對齊 (上／中／下)" : "區塊對齊 (前／中／後)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    ForEach(0..<min(3, bar.regions.count), id: \.self) { idx in
                        let r = bar.regions[idx]
                        Text("區塊 \(idx + 1): \(r.bricks.count) 項")
                            .font(.caption)
                            .padding(6)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        )
    }

    // MARK: - 內容元素雙區模擬編輯器 (上方模擬區域 + 下方元素倉庫)
    private var infoContentView: some View {
        guard let slot = currentInfoSlot, let bar = session.displayedDocument.layers.infos[slot] else {
            return AnyView(EmptyView())
        }
        let activeBricks = bar.linearBricks
        let unusedBricks = availableUnusedBricks(active: activeBricks)
        let exif = session.entries.first(where: { $0.id == session.selectedPhotoID })?.exif

        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                // 1. 上方：模擬區域
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("模擬區域")
                            .font(.subheadline.bold())
                        Spacer()
                        Text("左右排序・下拉或點擊移除")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if activeBricks.isEmpty {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(
                                Text("尚未加入任何元素（請點選下方倉庫加入）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            )
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(activeBricks.enumerated()), id: \.offset) { index, brick in
                                    activeBrickPill(brick: brick, index: index, count: activeBricks.count, slot: slot, bar: bar, exif: exif)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))

                Divider().opacity(0.3)

                // 2. 下方：元素倉庫
                VStack(alignment: .leading, spacing: 6) {
                    Text("元素庫 (點選加入)")
                        .font(.subheadline.bold())

                    if unusedBricks.isEmpty {
                        Text("所有資訊積木皆已加入上方模擬區")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 8) {
                            ForEach(unusedBricks, id: \.self) { brick in
                                Button {
                                    addLinearBrick(brick, to: slot, bar: bar)
                                } label: {
                                    HStack(spacing: 4) {
                                        if brick == .spacer {
                                            SpacerIconBadge()
                                                .foregroundStyle(Color.accentColor)
                                        } else {
                                            Image(systemName: "plus")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(Color.accentColor)
                                            Text(brick.title)
                                                .font(.caption.bold())
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(
                                        brick == .spacer
                                            ? Color.accentColor.opacity(0.12)
                                            : Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            }
        )
    }

    @ViewBuilder
    private func activeBrickPill(
        brick: InfoBrick,
        index: Int,
        count: Int,
        slot: InfoSlot,
        bar: InfoBar,
        exif: ExifMetadata?
    ) -> some View {
        HStack(spacing: 4) {
            // 向左移動按鈕
            if index > 0 {
                Button {
                    swapLinearBricks(from: index, to: index - 1, slot: slot, bar: bar)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // 積木本體圖示與標籤
            if brick == .spacer {
                SpacerIconBadge()
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 4)
            } else {
                Text(brick.title)
                    .font(.caption.bold())
            }

            // 向右移動按鈕
            if index < count - 1 {
                Button {
                    swapLinearBricks(from: index, to: index + 1, slot: slot, bar: bar)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // 刪除按鈕
            Button {
                removeLinearBrick(at: index, slot: slot, bar: bar)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            brick == .spacer ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.08),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(
                brick == .spacer ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.12),
                lineWidth: 1
            )
        )
        .gesture(
            DragGesture(minimumDistance: 10)
                .onEnded { value in
                    if value.translation.height > 20 {
                        // 下拉移除
                        removeLinearBrick(at: index, slot: slot, bar: bar)
                        #if canImport(UIKit)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        #endif
                    } else if value.translation.width > 30 && index < count - 1 {
                        swapLinearBricks(from: index, to: index + 1, slot: slot, bar: bar)
                    } else if value.translation.width < -30 && index > 0 {
                        swapLinearBricks(from: index, to: index - 1, slot: slot, bar: bar)
                    }
                }
        )
    }

    private func availableUnusedBricks(active: [InfoBrick]) -> [InfoBrick] {
        let all: [InfoBrick] = [
            .logo,
            .camera,
            .lens,
            .focalLength,
            .aperture,
            .shutter,
            .iso,
            .parameters,
            .date,
            .signature,
            .spacer,
            .watermark
        ]
        var unused = all.filter { brick in
            if brick == .spacer { return false }
            return !active.contains(brick)
        }
        let spacerCount = active.filter { $0 == .spacer }.count
        if spacerCount < 2 {
            unused.append(.spacer)
        }
        return unused
    }

    private func addLinearBrick(_ brick: InfoBrick, to slot: InfoSlot, bar: InfoBar) {
        session.edit { snapshot in
            var bricks = bar.linearBricks
            if brick == .spacer {
                guard bricks.filter({ $0 == .spacer }).count < 2 else { return }
            } else {
                guard !bricks.contains(brick) else { return }
            }
            bricks.append(brick)
            var updated = bar
            updated.regions = InfoBar.makeRegions(from: bricks)
            snapshot.document.layers.setInfo(updated, at: slot)
        }
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    private func removeLinearBrick(at index: Int, slot: InfoSlot, bar: InfoBar) {
        session.edit { snapshot in
            var bricks = bar.linearBricks
            guard bricks.indices.contains(index) else { return }
            bricks.remove(at: index)
            var updated = bar
            updated.regions = InfoBar.makeRegions(from: bricks)
            snapshot.document.layers.setInfo(updated, at: slot)
        }
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    private func swapLinearBricks(from i: Int, to j: Int, slot: InfoSlot, bar: InfoBar) {
        session.edit { snapshot in
            var bricks = bar.linearBricks
            guard bricks.indices.contains(i), bricks.indices.contains(j), i != j else { return }
            bricks.swapAt(i, j)
            var updated = bar
            updated.regions = InfoBar.makeRegions(from: bricks)
            snapshot.document.layers.setInfo(updated, at: slot)
        }
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    private var infoRotationView: some View {
        Text("直排文字將以整塊旋轉 90° 呈現")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var infoLensOverrideView: some View {
        // D4: 只覆寫鏡頭名與焦距，不改光圈
        let override = session.displayedDocument.lensOverride
        return VStack(spacing: 10) {
            Text("手動老鏡覆寫 (不改光圈)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(
                "鏡頭名稱 (如 Noct-Nikkor 58mm f/1.2)",
                text: Binding(
                    get: { override?.lensName ?? "" },
                    set: { name in
                        session.edit { snapshot in
                            let fl = snapshot.document.lensOverride?.focalLengthMillimeters ?? 50.0
                            snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: fl)
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)

            HStack {
                Text("焦距 (mm)")
                    .font(.footnote)
                Spacer()
                TextField(
                    "50",
                    value: Binding(
                        get: { override?.focalLengthMillimeters ?? 50.0 },
                        set: { val in
                            session.edit { snapshot in
                                let name = snapshot.document.lensOverride?.lensName ?? "Manual Lens"
                                snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: val)
                            }
                        }
                    ),
                    format: .number
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
                .keyboardType(.decimalPad)
            }
        }
    }

    private var infoSignatureView: some View {
        // D5: 鍵盤上方收起按鈕，不擋視野
        VStack(spacing: 8) {
            Text("個性簽名")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(
                "簽名文字",
                text: Binding(
                    get: { session.displayedDocument.signatureText },
                    set: { txt in
                        session.edit { snapshot in
                            snapshot.document.signatureText = txt
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)
            .focused($isSignatureFieldFocused)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        isSignatureFieldFocused = false
                    }
                }
            }
        }
    }

    private var infoWatermarkView: some View {
        Text("浮水印支援含透明度 (Alpha) 的 PNG 圖像")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: - 切割調整
    private var splitCountView: some View {
        let count = session.displayedDocument.layers.split?.count ?? 2
        return VStack(spacing: 8) {
            HStack {
                Text("切割張數")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(count) 張")
                    .font(.footnote.monospacedDigit())
            }
            Stepper("張數", value: Binding(
                get: { count },
                set: { val in
                    session.edit { snapshot in
                        let gap = snapshot.document.layers.split?.gap ?? .custom(Percent(0))
                        snapshot.document.layers.setSplit(SplitLayer(count: val, gap: gap))
                    }
                }
            ), in: 2...10)
        }
    }

    private var splitGapView: some View {
        VStack(spacing: 8) {
            Text("切片間隙")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("IG 無縫") {
                    setSplitGap(.custom(Percent(0)))
                }
                .buttonStyle(.bordered)
                .font(.caption)

                Button("Threads (6pt)") {
                    setSplitGap(.platform(.threads))
                }
                .buttonStyle(.bordered)
                .font(.caption)

                Button("X / Twitter (2pt)") {
                    setSplitGap(.platform(.x))
                }
                .buttonStyle(.bordered)
                .font(.caption)
            }
        }
    }

    private func setSplitGap(_ gap: SplitGap) {
        session.edit { snapshot in
            let count = snapshot.document.layers.split?.count ?? 2
            snapshot.document.layers.setSplit(SplitLayer(count: count, gap: gap))
        }
    }
}

/// 彈性間距專屬圖示元件 (|←→|)
public struct SpacerIconBadge: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 2.5) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.85))
                .frame(width: 2, height: 11)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 8, weight: .bold))
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.85))
                .frame(width: 2, height: 11)
        }
    }
}
