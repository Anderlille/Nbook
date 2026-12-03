import NodeSeekCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

public actor ForumImageLoader {
    public static let shared = ForumImageLoader()
    private static let byteLimit = 24_000_000

    public enum Size: Hashable, Sendable {
        case full
        case thumbnail

        fileprivate var maxPixels: Int {
            // The 76-point NodeImage row needs at most 228 pixels at 3× scale.
            self == .thumbnail ? 240 : 1600
        }
    }

    private struct Key: Hashable {
        let url: URL
        let size: Size
    }

    private struct Download {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<CGImage, Error>]
    }

    private let session: URLSession
    private var cache: [Key: CGImage] = [:]
    private var recent: [Key] = []
    private var cachedBytes = 0
    private var pending: [Key: Download] = [:]

    init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.default
            configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 64_000_000,
                directory: URL.cachesDirectory.appending(path: "ForumImagesHTTP", directoryHint: .isDirectory))
            self.session = URLSession(configuration: configuration)
        }
    }

    public func load(_ url: URL, size: Size = .full, prioritized: Bool = false) async throws -> CGImage {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw SiteError.invalidResponse }
        try Task.checkCancellation()
        let key = Key(url: url, size: size)
        if let image = cache[key] {
            recent.removeAll { $0 == key }
            recent.append(key)
            return image
        }

        let waiterID = UUID()
        let image: CGImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if pending[key] != nil {
                    pending[key]?.waiters[waiterID] = continuation
                } else {
                    let id = UUID()
                    let task = Task(priority: prioritized ? .userInitiated : .utility) {
                        let result: Result<CGImage, Error>
                        do { result = .success(try await download(key, prioritized: prioritized)) }
                        catch { result = .failure(error) }
                        finish(key, id: id, result: result)
                    }
                    pending[key] = Download(id: id, task: task, waiters: [waiterID: continuation])
                }
            }
        } onCancel: {
            Task { await self.cancel(key, waiterID: waiterID) }
        }
        try Task.checkCancellation()
        return image
    }

    private func cancel(_ key: Key, waiterID: UUID) {
        guard let waiter = pending[key]?.waiters.removeValue(forKey: waiterID) else { return }
        if pending[key]?.waiters.isEmpty == true {
            pending.removeValue(forKey: key)?.task.cancel()
        }
        waiter.resume(throwing: CancellationError())
    }

    private func finish(_ key: Key, id: UUID, result: Result<CGImage, Error>) {
        guard pending[key]?.id == id, let download = pending.removeValue(forKey: key) else { return }
        if case .success(let image) = result {
            let cost = image.bytesPerRow * image.height
            if cost <= Self.byteLimit {
                while recent.count >= 12 || cachedBytes + cost > Self.byteLimit {
                    if let removed = cache.removeValue(forKey: recent.removeFirst()) {
                        cachedBytes -= removed.bytesPerRow * removed.height
                    }
                }
                cache[key] = image
                recent.append(key)
                cachedBytes += cost
            }
        }
        for waiter in download.waiters.values { waiter.resume(with: result) }
    }

    public struct OriginalImage: Sendable {
        public let data: Data
        public let type: UTType
    }

    public func originalImage(for url: URL) async throws -> OriginalImage {
        try await ImageWorkLimiter.load(prioritized: true) { [session] in
            try await Self.imageData(for: url, session: session, cachePolicy: .returnCacheDataElseLoad)
        } decode: { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
                  let type = UTType(identifier as String), type.conforms(to: .image) else {
                throw SiteError.message("无法读取图片文件。")
            }
            return OriginalImage(data: data, type: type)
        }
    }

    private static func imageData(for url: URL, session: URLSession,
                                  cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) async throws -> Data {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw SiteError.invalidResponse }
        #if DEBUG
        if let data = try UITestNetwork.media(for: url) { return data }
        #endif
        var request = ForumImageRequest.make(url: url)
        request.cachePolicy = cachePolicy
        do {
            return try await fetch(request, session: session)
        } catch {
            // Hotlink protection rejects a foreign referer. Try without one, then posing as the
            // image's own host, which most such rules allow.
            var bare = URLRequest(url: url)
            bare.cachePolicy = cachePolicy
            bare.timeoutInterval = 25
            do {
                return try await fetch(bare, session: session)
            } catch {
                var sameHost = URLRequest(url: url)
                sameHost.cachePolicy = cachePolicy
                sameHost.timeoutInterval = 25
                if let host = url.host() {
                    sameHost.setValue("https://\(host)/", forHTTPHeaderField: "Referer")
                }
                sameHost.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
                return try await fetch(sameHost, session: session)
            }
        }
    }

    static let browserUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static func fetch(_ request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 20_000_000 else {
            throw SiteError.message("图片暂时无法加载，请重试。")
        }
        // A vector picture often has no extension at all, so the content type is the only tell.
        if let mime = response.mimeType?.lowercased(), mime.contains("svg") {
            throw ImageFormatError.vector
        }
        return data
    }

    private func download(_ key: Key, prioritized: Bool) async throws -> CGImage {
        try await ImageWorkLimiter.load(prioritized: prioritized) { [session] in
            try await Self.imageData(for: key.url, session: session)
        } decode: { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixelSize(for: source, size: key.size),
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { throw SiteError.message("图片暂时无法加载，请重试。") }
            return image
        }
    }

    /// Caps the width and the height separately instead of the longest side.
    ///
    /// A NodeQuality-style screenshot can be 1200 × 9000; capping its longest side at 1600 left it
    /// 213 pixels wide, which then had to be blown back up to fill the column. Keeping the width
    /// at up to 1200 and letting the height run to 6000 keeps the text in it readable.
    private static func thumbnailMaxPixelSize(for source: CGImageSource, size: Size) -> Int {
        guard size == .full else { return size.maxPixels }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return size.maxPixels }
        let scale = min(1, 1200 / width, 6000 / height)
        return max(1, Int((max(width, height) * scale).rounded()))
    }
}
