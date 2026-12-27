import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
public typealias PrismPlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias PrismPlatformImage = NSImage
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif

@MainActor
public final class ImageCacheManager {
    public static let shared = ImageCacheManager()
    public static let maxDiskBytes: Int64 = 250 * 1024 * 1024

    private let memoryCache = NSCache<NSString, PrismPlatformImage>()
    private let diskDirectory: URL
    private let session: URLSession
    private let ioQueue = DispatchQueue(label: "com.prismtv.imagecache.io", qos: .utility)
    private var diskWriteCount: Int = 0

    public init(session: URLSession? = nil) {
        memoryCache.countLimit = 400
        memoryCache.totalCostLimit = 80 * 1024 * 1024

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dir = caches.appendingPathComponent("PrismImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        self.diskDirectory = dir

        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.requestCachePolicy = .returnCacheDataElseLoad
            config.timeoutIntervalForRequest = 18
            config.urlCache = nil
            self.session = URLSession(configuration: config)
        }
    }

    public func synchronousPreviewImage(for url: URL?) -> PrismPlatformImage? {
        #if DEBUG
        guard let url, url.scheme == "prismpreview" else { return nil }
        let key = url.absoluteString as NSString
        if let hit = memoryCache.object(forKey: key) {
            return hit
        }
        let filename = url.host ?? url.lastPathComponent
        let nsName = filename as NSString
        let stem = nsName.deletingPathExtension
        let ext = nsName.pathExtension.isEmpty ? "jpg" : nsName.pathExtension
        guard !stem.isEmpty,
              let fileURL = Bundle.main.url(forResource: stem, withExtension: ext),
              let img = PrismPlatformImage(contentsOfFile: fileURL.path) else {
            return nil
        }
        memoryCache.setObject(img, forKey: key, cost: imageCost(img))
        return img
        #else
        _ = url
        return nil
        #endif
    }

    public func image(for url: URL) async -> PrismPlatformImage? {
        if let previewImage = synchronousPreviewImage(for: url) {
            return previewImage
        }
        let key = url.absoluteString as NSString
        if let memHit = memoryCache.object(forKey: key) {
            return memHit
        }

        let fileURL = diskFileURL(for: url)
        if let diskData = await readDiskData(at: fileURL),
           let diskImage = PrismPlatformImage(data: diskData) {
            memoryCache.setObject(diskImage, forKey: key, cost: imageCost(diskImage))
            return diskImage
        }

        var request = URLRequest(url: url)
        request.setValue(NetworkConfig.userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  let image = PrismPlatformImage(data: data) else {
                return nil
            }
            memoryCache.setObject(image, forKey: key, cost: imageCost(image))
            writeImageDataToDisk(data, at: fileURL)
            return image
        } catch {
            return nil
        }
    }

    public func diskCacheSizeBytes() async -> Int64 {
        let dir = diskDirectory
        return await withCheckedContinuation { continuation in
            ioQueue.async {
                let bytes = Self.calculateDirectoryBytes(at: dir)
                continuation.resume(returning: bytes)
            }
        }
    }

    public func clearCache() async {
        memoryCache.removeAllObjects()
        let dir = diskDirectory
        await withCheckedContinuation { continuation in
            ioQueue.async {
                try? FileManager.default.removeItem(at: dir)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var mutableDir = dir
                try? mutableDir.setResourceValues(values)
                continuation.resume()
            }
        }
    }

    private func diskFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let filename = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appendingPathComponent(filename)
    }

    private func readDiskData(at fileURL: URL) async -> Data? {
        await withCheckedContinuation { continuation in
            ioQueue.async {
                guard let data = try? Data(contentsOf: fileURL) else {
                    continuation.resume(returning: nil)
                    return
                }
                // Update modification date for LRU ordering
                try? FileManager.default.setAttributes(
                    [.modificationDate: Date()],
                    ofItemAtPath: fileURL.path
                )
                continuation.resume(returning: data)
            }
        }
    }

    private func writeImageDataToDisk(_ data: Data, at fileURL: URL) {
        diskWriteCount += 1
        let shouldTrim = (diskWriteCount % 30 == 0)
        let dir = diskDirectory
        let limitBytes = Self.maxDiskBytes
        ioQueue.async {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
            if shouldTrim {
                Self.trimDirectoryIfNeeded(at: dir, limitBytes: limitBytes)
            }
        }
    }

    private func imageCost(_ image: PrismPlatformImage) -> Int {
        #if canImport(UIKit)
        let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
        return max(1024, pixels * 4)
        #else
        let pixels = Int(image.size.width * image.size.height)
        return max(1024, pixels * 4)
        #endif
    }

    private nonisolated static func calculateDirectoryBytes(at directory: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: Set(keys)),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private nonisolated static func trimDirectoryIfNeeded(at directory: URL, limitBytes: Int64) {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var entries: [(url: URL, size: Int64, modifiedAt: Date)] = []
        var totalBytes: Int64 = 0

        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: Set(keys)),
               values.isRegularFile == true,
               let size = values.fileSize {
                let s = Int64(size)
                let date = values.contentModificationDate ?? .distantPast
                entries.append((fileURL, s, date))
                totalBytes += s
            }
        }

        guard totalBytes > limitBytes else { return }
        let targetBytes = Int64(Double(limitBytes) * 0.85)
        let sortedOldestFirst = entries.sorted { $0.modifiedAt < $1.modifiedAt }

        for entry in sortedOldestFirst {
            if totalBytes <= targetBytes { break }
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                totalBytes -= entry.size
            }
        }
    }
}

#if canImport(SwiftUI)
public struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    private let url: URL?
    private let content: (Image) -> Content
    private let placeholder: () -> Placeholder

    @State private var loadedImage: PrismPlatformImage?

    public init(
        url: URL?,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.content = content
        self.placeholder = placeholder
    }

    public var body: some View {
        let resolvedImage = loadedImage ?? ImageCacheManager.shared.synchronousPreviewImage(for: url)
        Group {
            if let resolvedImage {
                #if canImport(UIKit)
                content(Image(uiImage: resolvedImage))
                #else
                content(Image(nsImage: resolvedImage))
                #endif
            } else {
                placeholder()
            }
        }
        .animation(.easeOut(duration: 0.2), value: resolvedImage != nil)
        .task(id: url) {
            guard let url else {
                loadedImage = nil
                return
            }
            loadedImage = nil
            let fetched = await ImageCacheManager.shared.image(for: url)
            guard !Task.isCancelled else { return }
            loadedImage = fetched
        }
    }
}
#endif
