#if os(macOS)
import SwiftUI
import AppKit

/// 比照 macOS「照片」的觸控板手勢：
/// 雙指滑動移動（已放大時）、雙指左右快速滑動切換上下一張（未放大時）、雙指點按放大 100% 與恢復。
/// 只用事件監聽，不放任何 NSView 進畫面，避免攔截點擊（長按裁切、白框拖曳、雙擊）。
@MainActor
final class MacTrackpadGestureHolder {
    var frame: CGRect = .zero
    var isZoomed: () -> Bool = { false }
    var onPan: (CGSize) -> Void = { _ in }
    var onSwipe: (TrackpadSwipeInterpreter.Direction) -> Void = { _ in }
    var onSmartZoom: (CGSize) -> Void = { _ in }
    private var monitor: Any?
    private var swipe = TrackpadSwipeInterpreter()

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .smartMagnify]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handle(event) }
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window, let contentView = window.contentView, frame.width > 0 else { return event }
        let location = CGPoint(
            x: event.locationInWindow.x,
            y: contentView.bounds.height - event.locationInWindow.y
        )
        guard frame.contains(location) else { return event }
        // 游標在清單或側邊欄等捲動區域上時不攔截
        if let hit = contentView.hitTest(event.locationInWindow), hit.enclosingScrollView != nil {
            return event
        }

        switch event.type {
        case .smartMagnify:
            onSmartZoom(CGSize(width: location.x - frame.midX, height: location.y - frame.midY))
            return nil
        case .scrollWheel:
            if isZoomed() {
                onPan(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
                return nil
            }
            let began = event.phase.contains(.began) || event.phase.contains(.mayBegin)
            let ended = event.phase.contains(.ended) || event.phase.contains(.cancelled)
            if let direction = swipe.feed(
                deltaX: event.scrollingDeltaX,
                deltaY: event.scrollingDeltaY,
                began: began,
                ended: ended,
                isMomentum: !event.momentumPhase.isEmpty
            ) {
                onSwipe(direction)
            }
            return nil
        default:
            return event
        }
    }
}

struct MacTrackpadGestureModifier: ViewModifier {
    var isZoomed: () -> Bool
    var onPan: (CGSize) -> Void
    var onSwipe: (TrackpadSwipeInterpreter.Direction) -> Void
    var onSmartZoom: (CGSize) -> Void
    @State private var holder = MacTrackpadGestureHolder()

    func body(content: Content) -> some View {
        holder.isZoomed = isZoomed
        holder.onPan = onPan
        holder.onSwipe = onSwipe
        holder.onSmartZoom = onSmartZoom
        return content.background {
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                Color.clear
                    .onAppear {
                        holder.frame = frame
                        holder.install()
                    }
                    .onChange(of: frame) { _, newFrame in holder.frame = newFrame }
                    .onDisappear { holder.remove() }
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func macTrackpadGestures(
        isZoomed: @escaping () -> Bool,
        onPan: @escaping (CGSize) -> Void,
        onSwipe: @escaping (TrackpadSwipeInterpreter.Direction) -> Void,
        onSmartZoom: @escaping (CGSize) -> Void
    ) -> some View {
        modifier(MacTrackpadGestureModifier(
            isZoomed: isZoomed,
            onPan: onPan,
            onSwipe: onSwipe,
            onSmartZoom: onSmartZoom
        ))
    }
}

/// 可抓取時顯示張開的手，按住拖動時顯示握住的手。
struct MacGrabCursorModifier: ViewModifier {
    var isGrabbable: Bool
    var isDragging: Bool
    @State private var hovering = false
    @State private var pushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                apply()
            }
            .onChange(of: isGrabbable) { _, _ in apply() }
            .onChange(of: isDragging) { _, _ in apply() }
            .onDisappear { clear() }
    }

    private func clear() {
        if pushed {
            NSCursor.pop()
            pushed = false
        }
    }

    private func apply() {
        clear()
        guard hovering, isGrabbable || isDragging else { return }
        (isDragging ? NSCursor.closedHand : NSCursor.openHand).push()
        pushed = true
    }
}

extension View {
    func macGrabCursor(isGrabbable: Bool, isDragging: Bool) -> some View {
        modifier(MacGrabCursorModifier(isGrabbable: isGrabbable, isDragging: isDragging))
    }
}

/// 監聽焦點中的輸入框：支援點旁邊／按 Enter 完成並結束輸入、按 Esc 取消、按 ↑/↓ 與 Shift+↑/↓ 調整數值（保留中文輸入法選字）。
@MainActor
final class MacTextFieldMonitorHolder {
    weak var anchorView: NSView?
    var isFocused: Bool = false
    var onArrowStep: ((Int, Bool) -> Void)?
    var onEnter: () -> Void = {}
    var onEscape: () -> Void = {}
    var onOutsideClick: () -> Void = {}
    private var monitor: Any?

    func setFocused(_ focused: Bool) {
        isFocused = focused
        if focused {
            installIfNeeded()
        } else {
            remove()
        }
    }

    func resignFirstResponderIfNeeded(requireAnchorMatch: Bool = true) {
        let targetWindow = anchorView?.window ?? NSApp.keyWindow
        guard let window = targetWindow,
              let responderView = window.firstResponder as? NSTextView else {
            return
        }
        if requireAnchorMatch, let anchorView, anchorView.window === window {
            let anchorInWindow = anchorView.convert(anchorView.bounds, to: nil)
            let visible = responderView.visibleRect
            let responderInWindow = visible.isEmpty
                ? responderView.convert(responderView.bounds, to: nil)
                : responderView.convert(visible, to: nil)
            if !anchorInWindow.insetBy(dx: -2, dy: -2).intersects(responderInWindow) {
                return
            }
        }
        window.makeFirstResponder(nil)
    }

    func installIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handle(event) }
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard isFocused, let anchorView, let window = anchorView.window, event.window === window else {
            return event
        }

        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if anchorView.bounds.width > 0, anchorView.bounds.height > 0 {
                let local = anchorView.convert(event.locationInWindow, from: nil)
                if anchorView.bounds.contains(local) {
                    return event
                }
            }
            onOutsideClick()
            return event
        case .keyDown:
            if let fieldEditor = window.firstResponder as? NSTextView, fieldEditor.hasMarkedText() {
                return event
            }
            switch event.keyCode {
            case 126: // ↑
                if let onArrowStep {
                    onArrowStep(1, event.modifierFlags.contains(.shift))
                    return nil
                }
                return event
            case 125: // ↓
                if let onArrowStep {
                    onArrowStep(-1, event.modifierFlags.contains(.shift))
                    return nil
                }
                return event
            case 36, 76: // Return / Keypad Enter
                onEnter()
                return nil
            case 53: // Escape
                onEscape()
                return nil
            default:
                return event
            }
        default:
            return event
        }
    }
}

private struct MacTextFieldMonitorAnchorRepresentable: NSViewRepresentable {
    var holder: MacTextFieldMonitorHolder

    func makeNSView(context: Context) -> AnchorNSView {
        let view = AnchorNSView()
        holder.anchorView = view
        return view
    }

    func updateNSView(_ nsView: AnchorNSView, context: Context) {
        holder.anchorView = nsView
    }

    final class AnchorNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

struct MacTextFieldInteractionModifier: ViewModifier {
    var isFocused: Bool
    var onArrowStep: ((Int, Bool) -> Void)?
    var onEnter: () -> Void
    var onEscape: () -> Void
    var onOutsideClick: () -> Void
    var resignToken: Int
    @State private var holder = MacTextFieldMonitorHolder()

    func body(content: Content) -> some View {
        holder.onArrowStep = onArrowStep
        holder.onEnter = {
            onEnter()
            holder.resignFirstResponderIfNeeded()
        }
        holder.onEscape = {
            onEscape()
            holder.resignFirstResponderIfNeeded()
        }
        holder.onOutsideClick = {
            onOutsideClick()
            holder.resignFirstResponderIfNeeded()
        }

        return content
            .background {
                MacTextFieldMonitorAnchorRepresentable(holder: holder)
                    .allowsHitTesting(false)
            }
            .onAppear {
                holder.setFocused(isFocused)
            }
            .onChange(of: isFocused) { _, focused in
                holder.setFocused(focused)
            }
            .onChange(of: resignToken) { _, _ in
                holder.resignFirstResponderIfNeeded()
            }
            .onDisappear {
                holder.remove()
            }
    }
}

extension View {
    func macTextFieldInteraction(
        isFocused: Bool,
        resignToken: Int = 0,
        onArrowStep: ((Int, Bool) -> Void)? = nil,
        onEnter: @escaping () -> Void,
        onEscape: @escaping () -> Void,
        onOutsideClick: @escaping () -> Void
    ) -> some View {
        modifier(MacTextFieldInteractionModifier(
            isFocused: isFocused,
            onArrowStep: onArrowStep,
            onEnter: onEnter,
            onEscape: onEscape,
            onOutsideClick: onOutsideClick,
            resignToken: resignToken
        ))
    }
}
#endif
