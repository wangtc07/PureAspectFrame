import SwiftUI

/// 成品預覽的位置與縮放。手勢是相對上一次的累加，畫面中心在工具上方的剩餘區域。
enum OutputPreviewLayout {
    static let minimumScale: CGFloat = 0.4
    static let comfortableMaximumScale: CGFloat = 6
    static let margin: CGFloat = 24

    static func viewport(container: CGSize, reservedBottom: CGFloat) -> CGSize {
        CGSize(
            width: max(1, container.width),
            height: max(1, container.height - max(0, reservedBottom))
        )
    }

    static func restingCenter(container: CGSize, reservedBottom: CGFloat) -> CGPoint {
        let view = viewport(container: container, reservedBottom: reservedBottom)
        return CGPoint(x: container.width / 2, y: view.height / 2)
    }

    static func fittedSize(pixelSize: CGSize, viewport: CGSize, margin: CGFloat = margin) -> CGSize {
        let available = CGSize(
            width: max(1, viewport.width - margin),
            height: max(1, viewport.height - margin)
        )
        guard pixelSize.width > 0, pixelSize.height > 0 else { return available }
        let fit = min(available.width / pixelSize.width, available.height / pixelSize.height)
        return CGSize(width: pixelSize.width * fit, height: pixelSize.height * fit)
    }

    /// 至少能放大到一顆畫面像素對一顆檔案像素，也至少留一段可以繼續放大的空間。
    /// 一顆檔案像素對一顆螢幕像素。
    static func pixelPerfectScale(pixelSize: CGSize, fittedSize: CGSize, displayScale: CGFloat) -> CGFloat {
        let widthRatio = pixelSize.width / max(fittedSize.width, 1)
        let heightRatio = pixelSize.height / max(fittedSize.height, 1)
        return max(widthRatio, heightRatio) / max(displayScale, 1)
    }

    static func maximumScale(pixelSize: CGSize, fittedSize: CGSize, displayScale: CGFloat) -> CGFloat {
        max(comfortableMaximumScale, pixelPerfectScale(pixelSize: pixelSize, fittedSize: fittedSize, displayScale: displayScale))
    }

    static func liveScale(base: CGFloat, magnification: CGFloat, maximum: CGFloat) -> CGFloat {
        let cap = max(maximum, minimumScale)
        return min(cap, max(minimumScale, base * magnification))
    }

    /// 手指這一次的位移加上上次停住的位置。邊界是圖片邊緣碰到預覽區邊緣。
    static func liveOffset(
        base: CGSize,
        translation: CGSize,
        scale: CGFloat,
        fitted: CGSize,
        viewport: CGSize
    ) -> CGSize {
        clampedOffset(
            proposed: CGSize(
                width: base.width + translation.width,
                height: base.height + translation.height
            ),
            scale: scale,
            fitted: fitted,
            viewport: viewport
        )
    }

    static func clampedOffset(
        proposed: CGSize,
        scale: CGFloat,
        fitted: CGSize,
        viewport: CGSize
    ) -> CGSize {
        let contentWidth = fitted.width * max(scale, 0)
        let contentHeight = fitted.height * max(scale, 0)
        let limitX = abs(contentWidth - viewport.width) / 2
        let limitY = abs(contentHeight - viewport.height) / 2
        return CGSize(
            width: min(limitX, max(-limitX, proposed.width)),
            height: min(limitY, max(-limitY, proposed.height))
        )
    }

    /// 計算中的霧玻璃。從螢幕最上方鋪到最下方，約七成，底下的成品還看得到。
    static let calculatingVeilOpacity: CGFloat = 0.7

    static func calculatingVeilRect(screen: CGSize) -> CGRect {
        CGRect(origin: .zero, size: screen)
    }

    /// 「正在計算」的中心：螢幕頂與調整區頂的正中。
    static func calculatingCenter(screen: CGSize, reservedBottom: CGFloat) -> CGPoint {
        let panelTop = max(0, screen.height - max(0, reservedBottom))
        return CGPoint(x: screen.width / 2, y: panelTop / 2)
    }
}

/// 算輸出時鋪滿整張螢幕的霧玻璃。提示放在調整區上方的正中，玻璃一直蓋到螢幕頂。
struct OutputCalculatingVeil: View {
    var screen: CGSize
    var reservedBottom: CGFloat

    var body: some View {
        let rect = OutputPreviewLayout.calculatingVeilRect(screen: screen)
        let center = OutputPreviewLayout.calculatingCenter(
            screen: screen,
            reservedBottom: reservedBottom
        )
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .opacity(OutputPreviewLayout.calculatingVeilOpacity)
            ProgressView("正在計算")
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .position(center)
        }
        .frame(width: rect.width, height: rect.height, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在計算")
    }
}

struct OutputPreviewView: View {
    var session: EditSession
    var reservedBottom: CGFloat = 0
    @Binding var showsCalculatingVeil: Bool
    @Environment(\.displayScale) private var displayScale
    /// 算好的成品放在共用狀態裡，重新打開成品預覽時先直接顯示上一張，不會空白閃一下。
    private var images: [CGImage] {
        get { transform.outputImages }
        nonmutating set { transform.outputImages = newValue }
    }
    /// 與畫布舞台共用時（macOS）切換成品預覽不會重置位置與縮放；沒有傳入就用自己的。
    var sharedTransform: StageTransform?
    @State private var ownTransform = StageTransform()
    @State private var isRenderingQuietly = false
    private var transform: StageTransform { sharedTransform ?? ownTransform }
    private var scale: CGFloat {
        get { transform.scale }
        nonmutating set { transform.scale = newValue }
    }
    private var baseScale: CGFloat {
        get { transform.baseScale }
        nonmutating set { transform.baseScale = newValue }
    }
    private var offset: CGSize {
        get { transform.offset }
        nonmutating set { transform.offset = newValue }
    }
    private var baseOffset: CGSize {
        get { transform.baseOffset }
        nonmutating set { transform.baseOffset = newValue }
    }
    /// 這次拖移開始時的位置。放大結束時不改它，避免兩指一起動把畫面拉回原點。
    @State private var dragOrigin: CGSize?
    @State private var renderTask: Task<Void, Never>?
    @State private var tapCount = 0
    @State private var tapTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let viewport = OutputPreviewLayout.viewport(
                container: geo.size,
                reservedBottom: reservedBottom
            )
            Group {
                if images.isEmpty {
                    ProgressView("正在算輸出")
                        .position(
                            x: geo.size.width / 2,
                            y: viewport.height / 2
                        )
                } else if images.count == 1, let image = images.first {
                    zoomable(image, container: geo.size, viewport: viewport)
                } else {
                    TabView {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                            zoomable(image, container: viewport, viewport: viewport)
                        }
                    }
                    #if os(iOS)
                    .tabViewStyle(.page)
                    #endif
                    .frame(width: geo.size.width, height: viewport.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .onAppear(perform: schedule)
        .onDisappear {
            showsCalculatingVeil = false
        }
        .onChange(of: session.displayedDocument) { _, _ in schedule() }
        .onChange(of: session.selectedPhotoID) { _, _ in schedule() }
        .onChange(of: cropToken) { _, _ in schedule() }
    }

    private var cropToken: String {
        let id = session.selectedPhotoID ?? session.entries.first?.id ?? UUID()
        let crop = session.crop(for: id)
        return "\(crop.scale)-\(crop.offsetX)-\(crop.offsetY)"
    }

    private func zoomable(_ image: CGImage, container: CGSize, viewport: CGSize) -> some View {
        let pixel = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        let fitted = OutputPreviewLayout.fittedSize(pixelSize: pixel, viewport: viewport)
        let actualScale = OutputPreviewLayout.pixelPerfectScale(
            pixelSize: pixel,
            fittedSize: fitted,
            displayScale: displayScale
        )
        let maxScale = max(OutputPreviewLayout.comfortableMaximumScale, actualScale)
        #if os(macOS)
        // 與畫布舞台完全同一套：內容置於工具上方剩餘區域中心，縮放以整個舞台中心為錨點，切換時不位移。
        let shownOffset = offset
        let restingShift = viewport.height - container.height
        #else
        let shownOffset = OutputPreviewLayout.clampedOffset(
            proposed: offset,
            scale: scale,
            fitted: fitted,
            viewport: viewport
        )
        let restingShift: CGFloat = 0
        #endif
        return ZStack {
            Color.clear
                .contentShape(Rectangle())
                .highPriorityGesture(transformGesture(maxScale: maxScale, fitted: fitted, viewport: viewport))
                .onTapGesture {
                    registerTap(actualScale: actualScale, fitted: fitted, viewport: viewport)
                }

            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.none)
                .frame(width: fitted.width, height: fitted.height)
                #if os(macOS)
                .offset(y: restingShift / 2)
                .scaleEffect(scale, anchor: .center)
                .offset(shownOffset)
                #else
                .scaleEffect(scale, anchor: .center)
                .offset(shownOffset)
                .position(x: container.width / 2, y: viewport.height / 2)
                #endif
                .allowsHitTesting(false)
        }
        .frame(width: container.width, height: container.height)
        #if os(macOS)
        .macTrackpadGestures(
                isZoomed: { transform.isZoomed },
                onPan: { delta in
                    let settled = OutputPreviewLayout.clampedOffset(
                        proposed: CGSize(
                            width: offset.width + delta.width,
                            height: offset.height + delta.height
                        ),
                        scale: scale,
                        fitted: fitted,
                        viewport: viewport
                    )
                    offset = settled
                    baseOffset = settled
                },
                onSwipe: { direction in
                    session.selectAdjacentPhoto(direction == .previous ? -1 : 1)
                },
                onSmartZoom: { anchor in
                    smartZoom(
                        anchor: anchor,
                        actualScale: actualScale,
                        maxScale: maxScale,
                        fitted: fitted,
                        viewport: viewport
                    )
                }
        )
        .macGrabCursor(isGrabbable: transform.isZoomed, isDragging: dragOrigin != nil)
        .overlay(alignment: .topTrailing) {
            if isRenderingQuietly {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
                    .background(.ultraThinMaterial, in: Circle())
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        #endif
    }

    #if os(macOS)
    private func smartZoom(
        anchor: CGSize,
        actualScale: CGFloat,
        maxScale: CGFloat,
        fitted: CGSize,
        viewport: CGSize
    ) {
        let target = min(maxScale, StageTransform.smartZoomTarget(current: scale, actual: actualScale))
        let proposed = target <= 1.0001
            ? CGSize.zero
            : StageTransform.offsetKeepingAnchor(
                anchor: anchor,
                oldScale: scale,
                newScale: target,
                offset: offset
            )
        let settled = OutputPreviewLayout.clampedOffset(
            proposed: proposed,
            scale: target,
            fitted: fitted,
            viewport: viewport
        )
        withAnimation(.easeOut(duration: 0.2)) {
            scale = target
            baseScale = target
            offset = settled
            baseOffset = settled
        }
        dragOrigin = nil
    }
    #endif

    private func transformGesture(maxScale: CGFloat, fitted: CGSize, viewport: CGSize) -> some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    scale = OutputPreviewLayout.liveScale(
                        base: baseScale,
                        magnification: value,
                        maximum: maxScale
                    )
                }
                .onEnded { value in
                    let next = OutputPreviewLayout.liveScale(
                        base: baseScale,
                        magnification: value,
                        maximum: maxScale
                    )
                    scale = next
                    baseScale = next
                    guard dragOrigin == nil else { return }
                    let settled = OutputPreviewLayout.clampedOffset(
                        proposed: baseOffset,
                        scale: next,
                        fitted: fitted,
                        viewport: viewport
                    )
                    offset = settled
                    baseOffset = settled
                },
            DragGesture()
                .onChanged { value in
                    if dragOrigin == nil {
                        dragOrigin = baseOffset
                        transform.isPanning = true
                    }
                    offset = OutputPreviewLayout.liveOffset(
                        base: dragOrigin ?? baseOffset,
                        translation: value.translation,
                        scale: scale,
                        fitted: fitted,
                        viewport: viewport
                    )
                }
                .onEnded { value in
                    let settled = OutputPreviewLayout.liveOffset(
                        base: dragOrigin ?? baseOffset,
                        translation: value.translation,
                        scale: scale,
                        fitted: fitted,
                        viewport: viewport
                    )
                    offset = settled
                    baseOffset = settled
                    dragOrigin = nil
                    transform.isPanning = false
                }
        )
    }

    private func registerTap(actualScale: CGFloat, fitted: CGSize, viewport: CGSize) {
        tapCount += 1
        tapTask?.cancel()
        let count = tapCount
        tapTask = Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            if count >= 3 {
                zoomToActualPixels(actualScale, fitted: fitted, viewport: viewport)
            } else if count == 2 {
                resetTransform()
            }
            tapCount = 0
        }
    }

    private func zoomToActualPixels(_ actualScale: CGFloat, fitted: CGSize, viewport: CGSize) {
        let next = max(actualScale, OutputPreviewLayout.minimumScale)
        scale = next
        baseScale = next
        let settled = OutputPreviewLayout.clampedOffset(
            proposed: offset,
            scale: next,
            fitted: fitted,
            viewport: viewport
        )
        offset = settled
        baseOffset = settled
        dragOrigin = nil
    }

    private func resetTransform() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
        dragOrigin = nil
    }

    private func schedule() {
        renderTask?.cancel()
        let document = session.displayedDocument
        let photoID = session.selectedPhotoID
        let entry = session.entries.first { $0.id == photoID } ?? session.entries.first
        guard let entry, let photo = entry.cgImage else { return }
        let crop = session.crop(for: entry.id)
        let exif = entry.exif
        let unchanged = PhotoFinish.reusesFinishedPhoto(
            document: document,
            photo: photo,
            crop: crop,
            exif: exif
        )
        #if os(macOS)
        // macOS：不蓋霧玻璃、不整面變暗；舊成品留在畫面上，算好再無縫換新，右上角只放小轉圈。
        showsCalculatingVeil = false
        isRenderingQuietly = !unchanged && !images.isEmpty
        let debounce: UInt64 = 120_000_000
        #else
        showsCalculatingVeil = !unchanged && !images.isEmpty
        let debounce: UInt64 = 350_000_000
        #endif
        renderTask = Task {
            if !unchanged {
                try? await Task.sleep(nanoseconds: debounce)
            }
            guard !Task.isCancelled else { return }
            let slices = await Self.renderInBackground(
                document: document,
                photo: photo,
                crop: crop,
                exif: exif
            )
            guard !Task.isCancelled else { return }
            images = slices
            showsCalculatingVeil = false
            #if os(macOS)
            isRenderingQuietly = false
            #endif
        }
    }

    private static func renderInBackground(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform,
        exif: ExifMetadata?
    ) async -> [CGImage] {
        await Task.detached(priority: .userInitiated) {
            PhotoFinish.slices(document: document, photo: photo, crop: crop, exif: exif)
        }.value
    }
}
