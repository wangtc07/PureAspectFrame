import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// MARK: - 尺寸常數（全 App 遵照 Apple HIG 與 ChekiLens 設計風格）

public enum ChromeMetrics {
    public static let circle: CGFloat = 44
    public static let capsuleHeight: CGFloat = 44
    public static let iconPointSize: CGFloat = 17
    public static let capsuleHPadding: CGFloat = 16
    public static let edgeHorizontal: CGFloat = 16
    public static let edgeBottom: CGFloat = 12
    public static let groupSpacing: CGFloat = 12
    public static let materialStrokeWidth: CGFloat = 0.6
}

public enum ChromeInk {
    case primary
    case white
    case secondary

    public var color: Color {
        switch self {
        case .primary: return .primary
        case .white: return .white
        case .secondary: return .secondary
        }
    }
}

public enum ChromeFallbackStroke {
    case primary
    case white

    public var color: Color {
        switch self {
        case .primary: return .primary.opacity(0.14)
        case .white: return .white.opacity(0.16)
        }
    }
}

public struct ChromeMorphID: Hashable {
    let id: String
    let namespace: Namespace.ID

    public init(_ id: String, in namespace: Namespace.ID) {
        self.id = id
        self.namespace = namespace
    }
}

struct ChromeMaterialBackground<S: InsettableShape>: ViewModifier {
    var shape: S
    var stroke: ChromeFallbackStroke

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(stroke.color, lineWidth: ChromeMetrics.materialStrokeWidth))
    }
}

// MARK: - iOS 26 原生透明液態玻璃修飾器 (Liquid Glass)

private struct ChromeInkModifier: ViewModifier {
    var ink: ChromeInk?

    func body(content: Content) -> some View {
        if let ink {
            content.foregroundStyle(ink.color)
        } else {
            content
        }
    }
}

private struct OptionalHorizontalPadding: ViewModifier {
    var padding: CGFloat?

    func body(content: Content) -> some View {
        if let padding {
            content.padding(.horizontal, padding)
        } else {
            content
        }
    }
}

private struct OptionalFixedHeight: ViewModifier {
    var height: CGFloat?

    func body(content: Content) -> some View {
        if let height {
            content.frame(height: height)
        } else {
            content
        }
    }
}

private struct LiquidGlassCircleModifier: ViewModifier {
    var size: CGFloat
    var ink: ChromeInk?
    var fallbackStroke: ChromeFallbackStroke
    var morphID: ChromeMorphID?

    func body(content: Content) -> some View {
        let framed = content
            .modifier(ChromeInkModifier(ink: ink))
            .frame(width: size, height: size)
            .contentShape(Circle())
        if #available(iOS 26.0, *) {
            framed
                .glassEffect(.regular.interactive(), in: .circle)
                .chromeGlassID(morphID)
        } else {
            framed.modifier(ChromeMaterialBackground(shape: Circle(), stroke: fallbackStroke))
        }
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    var height: CGFloat?
    var horizontalPadding: CGFloat?
    var ink: ChromeInk?
    var interactive: Bool
    var fallbackStroke: ChromeFallbackStroke
    var morphID: ChromeMorphID?

    func body(content: Content) -> some View {
        let framed = content
            .modifier(ChromeInkModifier(ink: ink))
            .modifier(OptionalHorizontalPadding(padding: horizontalPadding))
            .modifier(OptionalFixedHeight(height: height))
        if #available(iOS 26.0, *) {
            if interactive {
                framed
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .chromeGlassID(morphID)
            } else {
                framed
                    .glassEffect(.regular, in: .capsule)
                    .chromeGlassID(morphID)
            }
        } else {
            framed.modifier(ChromeMaterialBackground(shape: Capsule(), stroke: fallbackStroke))
        }
    }
}

private struct LiquidGlassRoundedRectModifier: ViewModifier {
    var cornerRadius: CGFloat
    var interactive: Bool
    var fallbackStroke: ChromeFallbackStroke

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content
                    .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
            } else {
                content.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            content.modifier(
                ChromeMaterialBackground(
                    shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                    stroke: fallbackStroke
                )
            )
        }
    }
}

@available(iOS 26.0, *)
private extension View {
    @ViewBuilder
    func chromeGlassID(_ morphID: ChromeMorphID?) -> some View {
        if let morphID {
            glassEffectID(morphID.id, in: morphID.namespace)
        } else {
            self
        }
    }
}

public extension View {
    func detailLiquidGlassCircle(size: CGFloat = ChromeMetrics.circle) -> some View {
        liquidGlassCircle(size: size, fallbackStroke: .white)
    }

    func detailLiquidGlassCapsule(
        height: CGFloat? = ChromeMetrics.capsuleHeight,
        horizontalPadding: CGFloat? = ChromeMetrics.capsuleHPadding,
        interactive: Bool = true
    ) -> some View {
        liquidGlassCapsule(height: height, horizontalPadding: horizontalPadding, interactive: interactive, fallbackStroke: .white)
    }

    func liquidGlassCircle(
        size: CGFloat = ChromeMetrics.circle,
        ink: ChromeInk? = nil,
        fallbackStroke: ChromeFallbackStroke = .primary,
        morphID: ChromeMorphID? = nil
    ) -> some View {
        modifier(LiquidGlassCircleModifier(size: size, ink: ink, fallbackStroke: fallbackStroke, morphID: morphID))
    }

    func liquidGlassCapsule(
        height: CGFloat? = ChromeMetrics.capsuleHeight,
        horizontalPadding: CGFloat? = ChromeMetrics.capsuleHPadding,
        ink: ChromeInk? = nil,
        interactive: Bool = true,
        fallbackStroke: ChromeFallbackStroke = .primary,
        morphID: ChromeMorphID? = nil
    ) -> some View {
        modifier(
            LiquidGlassCapsuleModifier(
                height: height,
                horizontalPadding: horizontalPadding,
                ink: ink,
                interactive: interactive,
                fallbackStroke: fallbackStroke,
                morphID: morphID
            )
        )
    }

    func liquidGlass(
        cornerRadius: CGFloat = 16,
        interactive: Bool = true,
        fallbackStroke: ChromeFallbackStroke = .primary
    ) -> some View {
        modifier(
            LiquidGlassRoundedRectModifier(
                cornerRadius: cornerRadius,
                interactive: interactive,
                fallbackStroke: fallbackStroke
            )
        )
    }
}

public struct ChromeGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let morphToken: Bool?
    private let animation: Animation?
    private let content: Content

    public init(
        spacing: CGFloat = ChromeMetrics.groupSpacing,
        morphToken: Bool? = nil,
        animation: Animation? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.morphToken = morphToken
        self.animation = animation
        self.content = content()
    }

    public var body: some View {
        if #available(iOS 26.0, *) {
            glass
        } else {
            content.transaction { $0.disablesAnimations = true }
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var glass: some View {
        let grouped = GlassEffectContainer(spacing: spacing) {
            content
        }
        if let morphToken, let animation {
            grouped.animation(animation, value: morphToken)
        } else {
            grouped
        }
    }
}

// MARK: - 精緻按下與 Hover 反饋按鈕樣式 (平滑微縮放與懸停高亮，避免觸發全列重新繪製與閃爍)

private struct ChromePressableWrapper: View {
    let configuration: ButtonStyle.Configuration
    var hoverScale: CGFloat
    @State private var isHovered: Bool = false

    var body: some View {
        configuration.label
            .brightness(isHovered && !configuration.isPressed ? 0.06 : 0.0)
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.94 : (isHovered ? hoverScale : 1.0))
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.16), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

public struct ChromePressableButtonStyle: ButtonStyle {
    public var hoverScale: CGFloat

    public init(hoverScale: CGFloat = 1.04) {
        self.hoverScale = hoverScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        ChromePressableWrapper(configuration: configuration, hoverScale: hoverScale)
    }
}

public extension ButtonStyle where Self == ChromePressableButtonStyle {
    static var chromePressable: ChromePressableButtonStyle { ChromePressableButtonStyle() }
}

// MARK: - 共用透明玻璃按鈕元件

public struct ChromeCircleButton: View {
    public let systemName: String
    public var ink: ChromeInk = .primary
    public var accessibilityLabel: String
    public let action: () -> Void

    public init(
        systemName: String,
        ink: ChromeInk = .primary,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.ink = ink
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                .liquidGlassCircle(size: ChromeMetrics.circle, ink: ink)
        }
        .buttonStyle(.chromePressable)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - 統一彈窗關閉按鈕（左上角圓形 X 按鈕＋Hover 效果）

public struct ChromeSheetCloseButton: View {
    public var size: CGFloat = 32
    public var accessibilityLabel: String = "關閉"
    public let action: () -> Void
    @State private var isHovered: Bool = false

    public init(
        size: CGFloat = 32,
        accessibilityLabel: String = "關閉",
        action: @escaping () -> Void
    ) {
        self.size = size
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(isHovered ? 0.14 : 0.08))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(isHovered ? 0.18 : 0.08), lineWidth: 0.6)
                )
                .contentShape(Circle())
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - 統一彈窗頂部導覽列（左上固定 X 關閉按鈕 + 標題 + 選填右側動作）

public struct ChromeSheetHeader<Trailing: View>: View {
    public let title: String
    public var subtitle: String? = nil
    public let onClose: () -> Void
    private let trailing: Trailing

    public init(
        title: String,
        subtitle: String? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onClose = onClose
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 12) {
            ChromeSheetCloseButton(action: onClose)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - 統一列表操作圖示按鈕（修改 / 刪除 / 最愛等：32pt 標準好按熱區＋霧面底色＋Hover 回饋）

public struct RowIconActionButton: View {
    public let systemName: String
    public var isDestructive: Bool = false
    public var tint: Color? = nil
    public var size: CGFloat = 32
    public var helpText: String
    public let action: () -> Void
    @State private var isHovered: Bool = false

    public init(
        systemName: String,
        isDestructive: Bool = false,
        tint: Color? = nil,
        size: CGFloat = 32,
        helpText: String,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.isDestructive = isDestructive
        self.tint = tint
        self.size = size
        self.helpText = helpText
        self.action = action
    }

    private var iconColor: Color {
        if let tint { return tint }
        if isDestructive { return .red }
        return isHovered ? .primary : .secondary
    }

    private var fillColor: Color {
        if isDestructive {
            return Color.red.opacity(isHovered ? 0.22 : 0.10)
        }
        return Color.primary.opacity(isHovered ? 0.14 : 0.07)
    }

    private var borderColor: Color {
        if isDestructive {
            return Color.red.opacity(isHovered ? 0.35 : 0.16)
        }
        return Color.primary.opacity(isHovered ? 0.18 : 0.08)
    }

    public var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(fillColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 0.6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}

// MARK: - 統一膠囊/圓角主動作按鈕（高度 32pt 與圖示鈕齊高＋Hover 質感）

public struct CapsuleActionButton: View {
    public enum RoleStyle {
        case prominent
        case secondary
        case destructive
    }

    public let title: String
    public var systemImage: String? = nil
    public var style: RoleStyle = .prominent
    public var height: CGFloat = 32
    public var isDisabled: Bool = false
    public let action: () -> Void
    @State private var isHovered: Bool = false

    public init(
        _ title: String,
        systemImage: String? = nil,
        style: RoleStyle = .prominent,
        height: CGFloat = 32,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.height = height
        self.isDisabled = isDisabled
        self.action = action
    }

    private var foregroundColor: Color {
        switch style {
        case .prominent: return .white
        case .secondary: return .primary
        case .destructive: return .red
        }
    }

    private var backgroundColor: Color {
        switch style {
        case .prominent:
            return Color.accentColor.opacity(isHovered ? 0.88 : 1.0)
        case .secondary:
            return Color.primary.opacity(isHovered ? 0.14 : 0.08)
        case .destructive:
            return Color.red.opacity(isHovered ? 0.22 : 0.10)
        }
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        style == .prominent ? Color.clear : (style == .destructive ? Color.red.opacity(0.22) : Color.primary.opacity(0.12)),
                        lineWidth: 0.6
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .scaleEffect(isHovered && !isDisabled ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { isHovered = $0 }
    }
}

// MARK: - 工具列標準圖示按鈕 (比照 ChekiLens: xmark 與 checkmark，由系統工具列原生渲染玻璃底與邊緣，避免雙重邊框)

public struct CloseToolbarButton: View {
    public var accessibilityLabel: String = "取消"
    public let action: () -> Void
    #if os(macOS)
    @State private var isHovered: Bool = false
    #endif

    public init(accessibilityLabel: String = "取消", action: @escaping () -> Void) {
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        #if os(macOS)
        Button(action: action) {
            Image(systemName: "xmark")
                .scaleEffect(isHovered ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibilityLabel)
        #else
        Button(action: action) {
            Image(systemName: "xmark")
        }
        .accessibilityLabel(accessibilityLabel)
        #endif
    }
}

public struct ConfirmToolbarButton: View {
    public var accessibilityLabel: String = "完成"
    public let action: () -> Void
    #if os(macOS)
    @State private var isHovered: Bool = false
    #endif

    public init(accessibilityLabel: String = "完成", action: @escaping () -> Void) {
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        #if os(macOS)
        Button(action: action) {
            Image(systemName: "checkmark")
                .scaleEffect(isHovered ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibilityLabel)
        #else
        Button(action: action) {
            Image(systemName: "checkmark")
        }
        .accessibilityLabel(accessibilityLabel)
        #endif
    }
}

// MARK: - iOS 系統設定行標籤 (彩色圓角方塊圖示 + 標題與副標題)

public struct SettingsRowLabel: View {
    public let title: String
    public let subtitle: String?
    public let systemImage: String
    public let iconColor: Color

    public init(title: String, subtitle: String? = nil, systemImage: String, iconColor: Color) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.iconColor = iconColor
    }

    public var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(iconColor.gradient)
                    .frame(width: 28, height: 28)
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - 畫布模板列表縮圖（無固定底盒留白，圖片長邊剛好吻合外框）

public struct TemplateListThumbnailView: View {
    public let template: FrameTemplate
    public var maxEdge: CGFloat = 44
    public var fallbackPhoto: CGImage? = nil
    public var fallbackExif: ExifMetadata? = nil
    public var artworks: [ArtworkRecord] = []

    @State private var renderedCGImage: CGImage? = nil

    public init(
        template: FrameTemplate,
        maxEdge: CGFloat = 44,
        fallbackPhoto: CGImage? = nil,
        fallbackExif: ExifMetadata? = nil,
        artworks: [ArtworkRecord] = []
    ) {
        self.template = template
        self.maxEdge = maxEdge
        self.fallbackPhoto = fallbackPhoto
        self.fallbackExif = fallbackExif
        self.artworks = artworks
    }

    private var renderToken: String {
        let previewHash = template.previewImageData?.count ?? 0
        let photoID = fallbackPhoto.map { "\(ObjectIdentifier($0).hashValue)" }
            ?? "\(artworks.first?.id.uuidString ?? "none")|\(artworks.count)"
        return "\(template.id.uuidString)|\(previewHash)|\(photoID)|\(Int(maxEdge))"
    }

    public var body: some View {
        let cornerRadius = min(6.0, max(3.5, (maxEdge * 0.12).rounded()))
        ZStack {
            if let cg = immediateOrRenderedCGImage {
                let fitted = QuickImportRendering.fittedThumbnailSize(
                    pixelSize: CGSize(width: cg.width, height: cg.height),
                    maxEdge: maxEdge
                )
                Image(decorative: cg, scale: 1.0)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                    }
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: maxEdge * 0.8, height: maxEdge)
            }
        }
        .frame(width: maxEdge, height: maxEdge)
        .task(id: renderToken) {
            if let data = template.previewImageData,
               let cg = ImageDecodingService.createOrientedCGImage(from: data) {
                renderedCGImage = cg
            } else if let fallbackPhoto {
                renderedCGImage = QuickImportRendering.thumbnail(
                    for: .fromTemplate(template),
                    photo: fallbackPhoto,
                    exif: fallbackExif,
                    maxDimension: max(120, maxEdge * 2.5)
                )
            } else {
                renderedCGImage = QuickImportRendering.pickerPreviewImage(
                    for: .fromTemplate(template),
                    artworks: artworks,
                    maxDimension: max(120, maxEdge * 2.5)
                )
            }
        }
    }

    private var immediateOrRenderedCGImage: CGImage? {
        if let renderedCGImage {
            return renderedCGImage
        }
        if let data = template.previewImageData {
            return ImageDecodingService.createOrientedCGImage(from: data)
        }
        return nil
    }
}

// MARK: - macOS 懸浮視窗點選視窗外自動退出判定與監聽

public enum MacSheetOutsideClickPolicy: Sendable {
    public static func shouldDismiss(
        isWindowVisible: Bool,
        hasSheetParent: Bool,
        hasAttachedChildSheet: Bool,
        hasOtherAppModalWindow: Bool,
        hasVisiblePopover: Bool,
        isClickInSameWindow: Bool,
        isClickInAncestorSheetChain: Bool,
        screenClickPoint: CGPoint,
        targetWindowFrame: CGRect
    ) -> Bool {
        guard isWindowVisible else { return false }
        guard hasSheetParent else { return false }
        guard !hasAttachedChildSheet else { return false }
        guard !hasOtherAppModalWindow else { return false }
        guard !hasVisiblePopover else { return false }
        guard !isClickInSameWindow else { return false }
        guard isClickInAncestorSheetChain else { return false }
        guard !targetWindowFrame.contains(screenClickPoint) else { return false }
        return true
    }
}

public enum MacFloatingSheetLayoutPolicy: Sendable {
    /// 計算 macOS 懸浮視窗自適應尺寸：確保即使父視窗較窄（如半螢幕分割視窗）時，懸浮視窗仍可完整容納於父視窗內並於四周保留可點擊的外部退出區域。
    public static func size(
        for windowSize: CGSize,
        idealSize: CGSize,
        minSize: CGSize,
        margin: CGFloat = 72
    ) -> CGSize {
        guard windowSize.width > 0, windowSize.height > 0 else {
            return idealSize
        }
        let capW = max(360, windowSize.width - 32)
        let capH = max(320, windowSize.height - 32)
        let targetW = min(idealSize.width, max(minSize.width, windowSize.width - margin))
        let targetH = min(idealSize.height, max(minSize.height, windowSize.height - margin))
        return CGSize(
            width: min(targetW, capW),
            height: min(targetH, capH)
        )
    }
}

#if os(macOS)
private final class MacOutsideClickMonitorHostView: NSView {
    var onWindowChange: ((NSWindow?) -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }
}

private struct MacSheetOutsideClickRepresentable: NSViewRepresentable {
    var onOutsideClick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onOutsideClick: onOutsideClick)
    }

    func makeNSView(context: Context) -> MacOutsideClickMonitorHostView {
        let view = MacOutsideClickMonitorHostView()
        let coordinator = context.coordinator
        coordinator.onOutsideClick = onOutsideClick
        view.onWindowChange = { [weak coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: MacOutsideClickMonitorHostView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onOutsideClick = onOutsideClick
        nsView.onWindowChange = { [weak coordinator] window in
            coordinator?.attach(to: window)
        }
        if coordinator.attachedWindow !== nsView.window {
            coordinator.attach(to: nsView.window)
        }
    }

    static func dismantleNSView(_ nsView: MacOutsideClickMonitorHostView, coordinator: Coordinator) {
        nsView.onWindowChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        var onOutsideClick: () -> Void
        weak var attachedWindow: NSWindow?
        nonisolated(unsafe) private var monitor: Any?

        init(onOutsideClick: @escaping () -> Void) {
            self.onOutsideClick = onOutsideClick
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func attach(to window: NSWindow?) {
            if let window, window === attachedWindow, monitor != nil {
                return
            }
            detach()
            // Note: viewDidMoveToWindow() fires BEFORE AppKit beginSheet sets window.sheetParent;
            // sheetParent != nil is checked dynamically on every mouseDown in handleMouseDown(_:).
            guard let window else { return }
            attachedWindow = window
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                return self.handleMouseDown(event)
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            attachedWindow = nil
        }

        private func handleMouseDown(_ event: NSEvent) -> NSEvent? {
            guard let targetWindow = attachedWindow else { return event }
            let clickedWindow = event.window

            var isAncestor = false
            if let clickedWindow, clickedWindow !== targetWindow {
                var cursor = targetWindow.sheetParent
                while let parent = cursor {
                    if parent === clickedWindow || clickedWindow.parent === parent {
                        isAncestor = true
                        break
                    }
                    cursor = parent.sheetParent
                }
            }

            let clickScreenPoint = clickedWindow?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
            let modalWin = NSApp.modalWindow
            let hasOtherModal = (modalWin != nil && modalWin !== targetWindow)
            let hasPopover = (targetWindow.childWindows ?? []).contains { child in
                child.isVisible && String(describing: type(of: child)).localizedCaseInsensitiveContains("Popover")
            }

            let shouldDismiss = MacSheetOutsideClickPolicy.shouldDismiss(
                isWindowVisible: targetWindow.isVisible,
                hasSheetParent: targetWindow.sheetParent != nil,
                hasAttachedChildSheet: targetWindow.attachedSheet != nil,
                hasOtherAppModalWindow: hasOtherModal,
                hasVisiblePopover: hasPopover,
                isClickInSameWindow: clickedWindow === targetWindow,
                isClickInAncestorSheetChain: isAncestor,
                screenClickPoint: clickScreenPoint,
                targetWindowFrame: targetWindow.frame
            )

            guard shouldDismiss else { return event }
            DispatchQueue.main.async { [weak self] in
                self?.onOutsideClick()
            }
            return nil
        }
    }
}

private struct MacSheetOutsideClickDismissModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var customAction: (() -> Void)?

    func body(content: Content) -> some View {
        content.background(
            MacSheetOutsideClickRepresentable {
                if let customAction {
                    customAction()
                } else {
                    dismiss()
                }
            }
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        )
    }
}
#endif

public extension View {
    @ViewBuilder
    func macDismissOnOutsideClick(perform action: (() -> Void)? = nil) -> some View {
        #if os(macOS)
        modifier(MacSheetOutsideClickDismissModifier(customAction: action))
        #else
        self
        #endif
    }
}

#if os(macOS)
private struct MacTemplateRowFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// macOS 專用模板列表：長按列表項目約 0.22 秒浮起後，即可上下拖曳調整排序並即時讓位預覽。
public struct MacTemplateReorderableList<RowContent: View>: View {
    public let templates: [FrameTemplate]
    public var rowSpacing: CGFloat = 6
    public var holdDuration: Double = 0.22
    public var cornerRadius: CGFloat = 8
    public var canReorderRow: (FrameTemplate) -> Bool = { _ in true }
    public var onCommitReorder: (_ sourceIndex: Int, _ destinationIndex: Int) -> Void
    @ViewBuilder public var rowContent: (_ template: FrameTemplate, _ isDragging: Bool) -> RowContent

    @State private var rowFrames: [UUID: CGRect] = [:]
    @State private var draggingID: UUID? = nil
    @State private var dragStartIndex: Int = 0
    @State private var dragStartFrames: [CGRect] = []
    @State private var dragListBounds: CGRect = .zero
    @State private var translationY: CGFloat = 0
    @State private var targetIndex: Int? = nil
    @State private var hasPushedDragCursor: Bool = false
    @GestureState private var isGestureLive: Bool = false

    private static var listSpaceName: String { "MacTemplateReorderableListSpace" }

    public init(
        templates: [FrameTemplate],
        rowSpacing: CGFloat = 6,
        holdDuration: Double = 0.22,
        cornerRadius: CGFloat = 8,
        canReorderRow: @escaping (FrameTemplate) -> Bool = { _ in true },
        onCommitReorder: @escaping (_ sourceIndex: Int, _ destinationIndex: Int) -> Void,
        @ViewBuilder rowContent: @escaping (_ template: FrameTemplate, _ isDragging: Bool) -> RowContent
    ) {
        self.templates = templates
        self.rowSpacing = rowSpacing
        self.holdDuration = holdDuration
        self.cornerRadius = cornerRadius
        self.canReorderRow = canReorderRow
        self.onCommitReorder = onCommitReorder
        self.rowContent = rowContent
    }

    public var body: some View {
        VStack(spacing: rowSpacing) {
            ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
                let isDragging = (draggingID == template.id)
                let displacement = rowDisplacement(for: index, isDragging: isDragging)
                let canDrag = templates.count > 1 && canReorderRow(template)

                rowContent(template, isDragging)
                    .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        if isDragging {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1.2)
                        }
                    }
                    .shadow(
                        color: .black.opacity(isDragging ? 0.22 : 0),
                        radius: isDragging ? 10 : 0,
                        x: 0,
                        y: isDragging ? 4 : 0
                    )
                    .scaleEffect(isDragging ? 1.015 : 1.0)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: MacTemplateRowFramePreferenceKey.self,
                                value: [template.id: proxy.frame(in: .named(Self.listSpaceName))]
                            )
                        }
                    }
                    .offset(y: isDragging ? translationY : displacement)
                    .zIndex(isDragging ? 100 : 0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.86), value: targetIndex)
                    .animation(.easeOut(duration: 0.14), value: isDragging)
                    .gesture(
                        reorderGesture(for: template, index: index),
                        including: canDrag ? .all : .subviews
                    )
                    .help(canDrag ? "長按並上下拖動可修改順序" : "")
            }
        }
        .coordinateSpace(name: Self.listSpaceName)
        .onPreferenceChange(MacTemplateRowFramePreferenceKey.self) { frames in
            if draggingID == nil {
                rowFrames = frames
            }
        }
        .onChange(of: isGestureLive) { _, live in
            if !live, draggingID != nil {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.86)) {
                    resetDragState()
                }
            }
        }
        .onDisappear {
            popDragCursorIfNeeded()
        }
    }

    private func rowDisplacement(for index: Int, isDragging: Bool) -> CGFloat {
        guard !isDragging,
              draggingID != nil,
              let activeTarget = targetIndex,
              dragStartFrames.indices.contains(dragStartIndex) else {
            return 0
        }
        let stride: CGFloat = {
            if dragStartIndex + 1 < dragStartFrames.count {
                return max(1, dragStartFrames[dragStartIndex + 1].minY - dragStartFrames[dragStartIndex].minY)
            }
            if dragStartIndex > 0 {
                return max(1, dragStartFrames[dragStartIndex].minY - dragStartFrames[dragStartIndex - 1].minY)
            }
            return dragStartFrames[dragStartIndex].height + rowSpacing
        }()
        return TemplateReorderResolver.displacementY(
            for: index,
            from: dragStartIndex,
            to: activeTarget,
            rowStride: stride
        )
    }

    private func reorderGesture(for template: FrameTemplate, index: Int) -> some Gesture {
        LongPressGesture(minimumDuration: holdDuration, maximumDistance: 8)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.listSpaceName)))
            .updating($isGestureLive) { value, state, _ in
                switch value {
                case .first(true), .second(true, _):
                    state = true
                default:
                    state = false
                }
            }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                beginDragIfNeeded(for: template, index: index)
                guard draggingID == template.id,
                      dragStartFrames.indices.contains(dragStartIndex) else { return }
                let raw = drag?.translation.height ?? 0
                let clamped = TemplateReorderResolver.clampedTranslationY(
                    proposed: raw,
                    rowFrame: dragStartFrames[dragStartIndex],
                    listBounds: dragListBounds
                )
                translationY = clamped
                let draggedMidY = dragStartFrames[dragStartIndex].midY + clamped
                let nextTarget = TemplateReorderResolver.targetIndex(
                    from: dragStartIndex,
                    draggedMidY: draggedMidY,
                    frames: dragStartFrames
                )
                if targetIndex != nextTarget {
                    targetIndex = nextTarget
                }
            }
            .onEnded { value in
                guard case .second(true, _) = value, draggingID == template.id else {
                    resetDragState()
                    return
                }
                let finalTarget = targetIndex ?? dragStartIndex
                let source = dragStartIndex
                if finalTarget != source {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        onCommitReorder(source, finalTarget)
                        resetDragState()
                    }
                } else {
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.86)) {
                        resetDragState()
                    }
                }
            }
    }

    private func beginDragIfNeeded(for template: FrameTemplate, index: Int) {
        guard draggingID == nil,
              templates.count > 1,
              canReorderRow(template) else { return }
        let capturedFrames = templates.compactMap { rowFrames[$0.id] }
        guard capturedFrames.count == templates.count,
              capturedFrames.indices.contains(index) else { return }
        let unionRect = capturedFrames.dropFirst().reduce(capturedFrames[0]) { $0.union($1) }
        draggingID = template.id
        dragStartIndex = index
        dragStartFrames = capturedFrames
        dragListBounds = unionRect
        targetIndex = index
        translationY = 0
        if !hasPushedDragCursor {
            NSCursor.closedHand.push()
            hasPushedDragCursor = true
        }
    }

    private func resetDragState() {
        draggingID = nil
        dragStartIndex = 0
        dragStartFrames = []
        dragListBounds = .zero
        translationY = 0
        targetIndex = nil
        popDragCursorIfNeeded()
    }

    private func popDragCursorIfNeeded() {
        if hasPushedDragCursor {
            NSCursor.pop()
            hasPushedDragCursor = false
        }
    }
}
#endif

