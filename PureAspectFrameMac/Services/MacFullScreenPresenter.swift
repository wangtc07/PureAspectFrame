#if os(macOS)
import AppKit
import SwiftUI
import SwiftData

/// 專為 macOS 打造之無邊框、無圓角、真正全螢幕滿屏視窗（物理鎖定全螢幕解析度，嚴禁縮回原點或 FittingSize）
final class MacBorderlessFullScreenWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var lockedFrame: NSRect?

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if let locked = lockedFrame {
            return locked
        }
        return super.constrainFrameRect(frameRect, to: screen)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        if let locked = lockedFrame {
            super.setFrame(locked, display: flag)
        } else {
            super.setFrame(frameRect, display: flag)
        }
    }
}

/// 全螢幕滿版管理器：徹底繞過 macOS Sheet 圓角、邊框與頂部 ToolBar 限制，覆蓋整個實體螢幕
@MainActor
public final class MacFullScreenPresenter {
    public static let shared = MacFullScreenPresenter()

    private var fullScreenWindow: MacBorderlessFullScreenWindow?
    private var dismissHandler: (() -> Void)?
    private var screenChangeObserver: NSObjectProtocol?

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

        let activeWindow = NSApp.keyWindow 
            ?? NSApp.mainWindow 
            ?? NSApp.windows.first(where: { $0.isVisible && !$0.isMiniaturized && !($0 is MacBorderlessFullScreenWindow) })
        let targetScreen = screen ?? activeWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first

        guard let screen = targetScreen else { return }

        let window = MacBorderlessFullScreenWindow(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.lockedFrame = screen.frame
        window.minSize = screen.frame.size
        window.maxSize = screen.frame.size
        window.level = .floating
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]

        var root = AnyView(
            content()
                .frame(minWidth: screen.frame.width, maxWidth: .infinity, minHeight: screen.frame.height, maxHeight: .infinity)
                .ignoresSafeArea()
                .environment(\.colorScheme, .dark)
        )
        if let modelContainer {
            root = AnyView(root.modelContainer(modelContainer))
        }

        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setFrame(screen.frame, display: true)
        hosting.view.frame = window.contentView?.bounds ?? screen.frame
        hosting.view.autoresizingMask = [.width, .height]
        self.fullScreenWindow = window

        let initialFrame = screen.frame
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak window] _ in
            guard let window = window else { return }
            let currentScreen = window.screen ?? NSScreen.main
            let targetFrame = currentScreen?.frame ?? initialFrame
            window.lockedFrame = targetFrame
            window.minSize = targetFrame.size
            window.maxSize = targetFrame.size
            window.setFrame(targetFrame, display: true)
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func dismiss() {
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            screenChangeObserver = nil
        }
        if let window = fullScreenWindow {
            window.lockedFrame = nil
            window.orderOut(nil)
            fullScreenWindow = nil
            let handler = dismissHandler
            dismissHandler = nil
            handler?()
        }
    }
}
#endif
