import UIKit
import ImageIO

enum ImageError: LocalizedError {
    case unreadable
    case needsNetwork
    var errorDescription: String? {
        switch self {
        case .unreadable: return "The picture couldn't be opened."
        case .needsNetwork: return "This picture needs an internet connection. Download it to play offline."
        }
    }
}

/// Loads puzzle pictures from the app bundle, downloads, gen:// generators or
/// HTTPS. Each picture is centre-cropped square and decoded once at a bounded
/// size; pieces reuse it rather than getting bitmaps of their own.
final class ImageStore: @unchecked Sendable {
    private let store: Store
    private let thumbs = NSCache<NSString, UIImage>()
    let downloadsDir: URL
    private let remoteCache: URL

    init(store: Store) {
        self.store = store
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        downloadsDir = support.appendingPathComponent("Downloads", isDirectory: true)
        remoteCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Remote", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: remoteCache, withIntermediateDirectories: true)
        // Downloads are user content: keep them out of iCloud backup (they can be fetched again).
        var dir = downloadsDir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        thumbs.totalCostLimit = 48 * 1024 * 1024
    }

    static func safeName(_ id: String) -> String {
        String(id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." ? $0 : "_" })
    }

    func downloadURL(_ id: String) -> URL { downloadsDir.appendingPathComponent(Self.safeName(id) + ".jpg") }

    private func downloadedFile(_ id: String) -> URL? {
        guard let d = store.download(id), d.status == .done else { return nil }
        let url = downloadURL(id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func cachedThumbnail(_ id: String) -> UIImage? { thumbs.object(forKey: id as NSString) }

    func thumbnail(_ p: Puzzle, pixels: Int = 360) async -> UIImage? {
        if let t = cachedThumbnail(p.id) { return t }
        let image: UIImage? = await Task.detached(priority: .userInitiated) { [self] in
            if let file = downloadedFile(p.id), let data = try? Data(contentsOf: file) {
                return Self.decodeSquare(data, maxPixels: pixels).map { UIImage(cgImage: $0) }
            }
            if ProceduralImages.isProcedural(p.thumbnailURL) {
                return ProceduralImages.render(p.thumbnailURL, size: pixels).map { UIImage(cgImage: $0) }
            }
            guard let data = try? readBytes(p.thumbnailURL, cache: true) else { return nil }
            return Self.decodeSquare(data, maxPixels: pixels).map { UIImage(cgImage: $0) }
        }.value
        if let image { thumbs.setObject(image, forKey: p.id as NSString, cost: pixels * pixels * 4) }
        return image
    }

    /// The full picture for the board, at most `maxPixels` square.
    func puzzleImage(_ p: Puzzle, maxPixels: Int = 2048) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) { [self] in
            if let file = downloadedFile(p.id) {
                guard let img = Self.decodeSquare(try Data(contentsOf: file), maxPixels: maxPixels) else { throw ImageError.unreadable }
                return img
            }
            if ProceduralImages.isProcedural(p.imageURL) {
                guard let img = ProceduralImages.render(p.imageURL, size: min(1600, maxPixels)) else { throw ImageError.unreadable }
                return img
            }
            guard let img = Self.decodeSquare(try readBytes(p.imageURL, cache: true), maxPixels: maxPixels) else { throw ImageError.unreadable }
            return img
        }.value
    }

    /// Bytes to save for an offline download.
    func bytesForDownload(_ p: Puzzle) throws -> Data {
        if ProceduralImages.isProcedural(p.imageURL) {
            guard let cg = ProceduralImages.render(p.imageURL, size: 1600),
                  let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.9) else { throw ImageError.unreadable }
            return data
        }
        return try readBytes(p.imageURL, cache: false)
    }

    private func readBytes(_ url: String, cache: Bool) throws -> Data {
        if url.hasPrefix("asset:///") {
            let rel = String(url.dropFirst("asset:///".count))
            guard let base = Bundle.main.resourceURL else { throw ImageError.unreadable }
            return try Data(contentsOf: base.appendingPathComponent(rel))
        }
        guard url.hasPrefix("https://") || url.hasPrefix("http://"), let remote = URL(string: url) else { throw ImageError.unreadable }
        let cached = remoteCache.appendingPathComponent(Self.stableHash(url))
        if cache, let data = try? Data(contentsOf: cached), !data.isEmpty { return data }
        // Synchronous fetch on a background task; keeps this helper simple.
        var result: Result<Data, Error> = .failure(ImageError.needsNetwork)
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: remote, timeoutInterval: 30)
        req.setValue("GentleFitJigsaw/1 (iOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let data, let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) { result = .success(data) }
            sem.signal()
        }.resume()
        sem.wait()
        let data = try result.get()
        if cache { try? data.write(to: cached) }
        return data
    }

    /// FNV-1a: stable across launches (unlike `hashValue`), good enough for cache file names.
    static func stableHash(_ s: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01B3 }
        return String(h, radix: 16)
    }

    /// Decode with downsampling, centre-crop to square, cap at maxPixels.
    static func decodeSquare(_ data: Data, maxPixels: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            // Long side bound so the short side stays >= maxPixels where possible.
            kCGImageSourceThumbnailMaxPixelSize: maxPixels * 2,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let side = min(img.width, img.height)
        let crop = CGRect(x: (img.width - side) / 2, y: (img.height - side) / 2, width: side, height: side)
        guard let square = img.cropping(to: crop) else { return nil }
        let target = min(side, maxPixels)
        if target == side { return redraw(square, size: side) }
        return redraw(square, size: target)
    }

    /// Redraws into a fresh RGBA bitmap (also detaches it from the source buffer).
    private static func redraw(_ img: CGImage, size: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: size, height: size))
        return ctx.makeImage()
    }
}
