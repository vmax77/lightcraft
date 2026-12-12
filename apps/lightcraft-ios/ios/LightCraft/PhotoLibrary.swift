import Photos
import UniformTypeIdentifiers

/// Reads originals from, and saves edits to, the photo library through PhotoKit.
enum PhotoLibrary {
    static let adjustmentFormat = "dev.lightcraft.ios.poc"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Asks for read and write access. True when granted (full or limited).
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static func asset(id: String) throws -> PHAsset {
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw Failure(message: "That photo is no longer in the library.")
        }
        return a
    }

    /// Copies the asset's original file (the raw file when there is one) to a temporary file.
    static func copyOriginal(of asset: PHAsset) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        let isRaw = { (r: PHAssetResource) in UTType(r.uniformTypeIdentifier)?.conforms(to: .rawImage) ?? false }
        guard let resource = resources.first(where: isRaw)
            ?? resources.first(where: { $0.type == .photo })
            ?? resources.first(where: { $0.type == .alternatePhoto }) else {
            throw Failure(message: "That item has no photo to edit.")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(resource.originalFilename)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true // the original may be in iCloud only
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
        return url
    }

    /// Saves `jpeg` as the photo's edited version. Photos keeps the original, so Revert works.
    static func saveEdit(to asset: PHAsset, jpeg: Data, exposure: Double) async throws {
        let input = try await contentEditingInput(of: asset)
        let output = PHContentEditingOutput(contentEditingInput: input)
        let settings = try JSONEncoder().encode(["exposure": exposure])
        output.adjustmentData = PHAdjustmentData(formatIdentifier: adjustmentFormat, formatVersion: "1", data: settings)
        try jpeg.write(to: output.renderedContentURL)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).contentEditingOutput = output
        }
    }

    private static func contentEditingInput(of asset: PHAsset) async throws -> PHContentEditingInput {
        try await withCheckedThrowingContinuation { cont in
            let options = PHContentEditingInputRequestOptions()
            options.isNetworkAccessAllowed = true
            asset.requestContentEditingInput(with: options) { input, info in
                if let input {
                    cont.resume(returning: input)
                } else {
                    let err = info[PHContentEditingInputErrorKey] as? Error
                    cont.resume(throwing: err ?? Failure(message: "Photos would not let this photo be edited."))
                }
            }
        }
    }
}
