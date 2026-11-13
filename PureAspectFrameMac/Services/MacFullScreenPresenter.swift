#if os(macOS)
import AppKit
import SwiftUI
import SwiftData

/// 專為 macOS 打造之無邊框、無圓角、真正全螢幕滿屏視窗
final class MacBorderlessFullScreenWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 全螢幕滿版管理器：徹底繞過 macOS Sheet 圓角、邊框與頂部 ToolBar 限制，覆蓋整個實體螢幕
@MainActor
public final class MacFullScreenPresenter {
    public static let shared = MacFullScreenPresenter()

    private var fullScreenWindow: MacBorderlessFullScreenWindow?
    private var dismissHandler: (() -> Void)?

    public var isPresented: Bool {
        fullScreenWindow != nil
    }

    public func present<Content: View>(
        screen: NSScreen? = nil,
        modelContainer: ModelContainer? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        dismiss()

        self.dismissHandler = onDismiss
        let targetScreen = screen ?? NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first

        guard let screen = targetScreen else { return }

        let window = MacBorderlessFullScreenWindow(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.level = .floating
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]

        var root = AnyView(
            content()
                .environment(\.colorScheme, .dark)
        )
        if let modelContainer {
            root = AnyView(root.modelContainer(modelContainer))
        }

        let hosting = NSHostingController(rootView: root)
        window.contentViewController = hosting
        self.fullScreenWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func dismiss() {
        if let window = fullScreenWindow {
            window.orderOut(nil)
            fullScreenWindow = nil
            let handler = dismissHandler
            dismissHandler = nil
            handler?()
        }
    }
}
#endif
