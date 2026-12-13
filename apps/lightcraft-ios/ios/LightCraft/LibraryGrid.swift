import Photos
import SwiftUI

/// The main page: the photo library's newest photos as a grid. Tapping one opens it for editing.
struct LibraryGrid: View {
    /// Most photos shown, newest first (enough to scroll, cheap to fetch).
    static let limit = 2000

    let onPick: (PHAsset) -> Void
    @State private var assets: [PHAsset] = []
    @State private var denied = false

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 2)]

    var body: some View {
        Group {
            if denied {
                ContentUnavailableView("No access to Photos", systemImage: "lock",
                                       description: Text("Allow access to Photos in Settings to edit photos."))
            } else if assets.isEmpty {
                ContentUnavailableView("No photos", systemImage: "photo.on.rectangle")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(assets, id: \.localIdentifier) { a in
                            Thumbnail(asset: a)
                                .onTapGesture { onPick(a) }
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard await PhotoLibrary.requestAccess() else {
            denied = true
            return
        }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = Self.limit
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var list: [PHAsset] = []
        list.reserveCapacity(result.count)
        result.enumerateObjects { a, _, _ in list.append(a) }
        assets = list
    }
}

/// One square thumbnail, loaded when it scrolls into view.
private struct Thumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: asset.localIdentifier) { await load() }
    }

    private func load() async {
        let side = 120 * scale
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        // Opportunistic delivery calls back twice (quick, then sharp): keep the latest.
        for await img in Self.images(asset, CGSize(width: side, height: side), options) {
            image = img
        }
    }

    private static func images(_ asset: PHAsset, _ size: CGSize, _ options: PHImageRequestOptions) -> AsyncStream<UIImage> {
        AsyncStream { cont in
            let id = PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { img, info in
                if let img { cont.yield(img) }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !degraded { cont.finish() }
            }
            cont.onTermination = { _ in PHImageManager.default().cancelImageRequest(id) }
        }
    }
}
