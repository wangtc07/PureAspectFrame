#if os(iOS)
import SwiftUI

public struct EditorFilmstripView: View {
    @Bindable var session: EditSession

    public init(session: EditSession) {
        self.session = session
    }

    public var body: some View {
        if session.entries.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(session.entries) { entry in
                        let isSelected = (entry.id == session.selectedPhotoID)
                        Button {
                            session.selectedPhotoID = entry.id
                        } label: {
                            ZStack {
                                if let image = entry.cgImage {
                                    Image(decorative: image, scale: 1.0)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    Color.secondary.opacity(0.2)
                                }
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.accentColor : Color.primary.opacity(0.15),
                                        lineWidth: isSelected ? 2.0 : 0.8
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
        }
    }
}

#endif
