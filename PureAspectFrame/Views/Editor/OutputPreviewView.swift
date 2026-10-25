import SwiftUI

struct OutputPreviewView: View {
    var session: EditSession
    @State private var images: [CGImage] = []
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var renderTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            Group {
                if images.isEmpty {
                    ProgressView("正在算輸出")
                } else if images.count == 1, let image = images.first {
                    zoomable(image, in: geo.size)
                } else {
                    TabView {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                            zoomable(image, in: geo.size)
                        }
                    }
                    .tabViewStyle(.page)
                }
            }
        }
        .onAppear(perform: schedule)
        .onChange(of: session.displayedDocument) { _, _ in schedule() }
        .onChange(of: session.selectedPhotoID) { _, _ in schedule() }
        .onChange(of: cropToken) { _, _ in schedule() }
    }

    private var cropToken: String {
        let id = session.selectedPhotoID ?? session.entries.first?.id ?? UUID()
        let crop = session.crop(for: id)
        return "\(crop.scale)-\(crop.offsetX)-\(crop.offsetY)"
    }

    private func zoomable(_ image: CGImage, in size: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.none)
            .aspectRatio(contentMode: .fit)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .offset(offset)
            .gesture(
                MagnificationGesture()
                    .onChanged { scale = min(6, max(0.5, $0)) }
                    .onEnded { _ in
                        if scale < 1 { scale = 1; offset = .zero }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .onChanged { offset = $0.translation }
            )
            .onTapGesture(count: 2) {
                scale = 1
                offset = .zero
            }
    }

    private func schedule() {
        renderTask?.cancel()
        let document = session.displayedDocument
        let photoID = session.selectedPhotoID
        let entry = session.entries.first { $0.id == photoID } ?? session.entries.first
        guard let entry, let photo = entry.cgImage else { return }
        let crop = session.crop(for: entry.id)
        let exif = entry.exif
        renderTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let slices = PhotoFinish.slices(document: document, photo: photo, crop: crop, exif: exif)
            guard !Task.isCancelled else { return }
            images = slices
            scale = 1
            offset = .zero
        }
    }
}
