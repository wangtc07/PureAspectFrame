import SwiftUI
#if canImport(UIKit)
import UIKit

public struct ShareActivityView: UIViewControllerRepresentable {
    public var activityItems: [Any]
    public var applicationActivities: [UIActivity]?

    public init(activityItems: [Any], applicationActivities: [UIActivity]? = nil) {
        self.activityItems = activityItems
        self.applicationActivities = applicationActivities
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#elseif canImport(AppKit)
import AppKit

public struct ShareActivityView: View {
    public var activityItems: [Any]
    public var applicationActivities: [Any]?

    public init(activityItems: [Any], applicationActivities: [Any]? = nil) {
        self.activityItems = activityItems
        self.applicationActivities = applicationActivities
    }

    public var body: some View {
        Text("分享")
    }
}
#endif
