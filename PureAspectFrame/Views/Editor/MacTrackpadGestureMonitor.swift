#if os(macOS)
import SwiftUI
import AppKit

/// 比照 macOS「照片」的觸控板手勢：
/// 雙指滑動移動（已放大時）、雙指左右快速滑動切換上下一張（未放大時）、雙指點按放大 100% 與恢復。
/// 用事件監聽而非覆蓋層，不會搶走其他手勢（裁切、白框拖曳）的點擊。
struct MacTrackpadGestureMonitor: NSViewRepresentable {
    /// 回傳 true 代表目前已放大，雙指滑動用來移動。
    var isZoomed: () -> Bool
    /// 已放大時的雙指滑動位移（已含自然捲動方向，內容跟著手指）。
    var onPan: (CGSize) -> Void
    /// 未放大時的左右快速滑動。
    var onSwipe: (TrackpadSwipeInterpreter.Direction) -> Void
    /// 雙指點按。anchor 為游標相對畫面中心的位置（y 向下）。
    var onSmartZoom: (CGSize) -> Void

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.owner = self
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.owner = self
    }

    final class MonitorView: NSView {
        var owner: MacTrackpadGestureMonitor?
        private var monitor: Any?
        private var swipe = TrackpadSwipeInterpreter()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .smartMagnify]) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        deinit { removeMonitor() }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, let owner else { return event }
            let local = convert(event.locationInWindow, from: nil)
            guard bounds.contains(local) else { return event }
            // 游標在捲動視窗（側邊欄、清單）上時不攔截：只處理本畫面範圍內、且沒有被其他 NSScrollView 命中的事件
            if let hit = window.contentView?.hitTest(event.locationInWindow),
               hit.enclosingScrollView != nil {
                return event
            }

            switch event.type {
            case .smartMagnify:
                owner.onSmartZoom(CGSize(
                    width: local.x - bounds.midX,
                    height: -(local.y - bounds.midY)
                ))
                return nil
            case .scrollWheel:
                if owner.isZoomed() {
                    owner.onPan(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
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
                    owner.onSwipe(direction)
                }
                return nil
            default:
                return event
            }
        }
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
#endif
