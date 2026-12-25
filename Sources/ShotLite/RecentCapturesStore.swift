import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ShotLiteCore

/// Ephemeral ring buffer of the last 3 captures for the Menu Bar Control Hub.
/// Keeps ONLY tiny downscaled thumbnails (~40–70 KB each) in RAM while offloading full files
/// to an ephemeral temporary folder that is cleaned automatically on eviction and app quit.
@MainActor
final class RecentCapturesStore {
    static let shared = RecentCapturesStore()

    nonisolated static let tempDirectoryURL: URL = {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ShotLiteRecent-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    }()

    nonisolated static func makeTempFileURL(fileExtension: String = "png") -> URL {
        let dir = tempDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
    }

    struct Item: Identifiable {
        let id: UUID
        let timestamp: Date
        let pixelSize: CGSize
        let thumbnail: CGImage
        let tempPNGURL: URL
        let savedURL: URL?
        let title: String
        let mediaBadge: String?

        var dimensionText: String {
            "\(Int(pixelSize.width))×\(Int(pixelSize.height))"
        }

        var isVideoOrGIF: Bool {
            let ext = tempPNGURL.pathExtension.lowercased()
            return ext == "mp4" || ext == "gif"
        }
    }

    private let maxItems = 3
    private(set) var items: [Item] = []

    private init() {}

    @discardableResult
    func recordPrepared(
        thumbnail: CGImage,
        pixelSize: CGSize,
        tempFileURL: URL,
        savedURL: URL?,
        title: String,
        mediaBadge: String? = nil
    ) -> Item {
        let item = Item(
            id: UUID(),
            timestamp: Date(),
            pixelSize: pixelSize,
            thumbnail: thumbnail,
            tempPNGURL: tempFileURL,
            savedURL: savedURL,
            title: title,
            mediaBadge: mediaBadge
        )

        items.insert(item, at: 0)
        let fm = FileManager.default
        while items.count > maxItems {
            let evicted = items.removeLast()
            try? fm.removeItem(at: evicted.tempPNGURL)
        }
        return item
    }

    func replaceThumbnail(forTempURL url: URL, with thumbnail: CGImage) {
        guard let idx = items.firstIndex(where: { $0.tempPNGURL == url }) else { return }
        let old = items[idx]
        items[idx] = Item(
            id: old.id,
            timestamp: old.timestamp,
            pixelSize: old.pixelSize,
            thumbnail: thumbnail,
            tempPNGURL: old.tempPNGURL,
            savedURL: old.savedURL,
            title: old.title,
            mediaBadge: old.mediaBadge
        )
    }

    func record(
        sourceImage: CGImage,
        pngData: Data,
        savedURL: URL?,
        title: String
    ) {
        guard let thumb = ImageEncoder.makeThumbnail(
            from: sourceImage,
            maxPixelWidth: 220,
            maxPixelHeight: 136,
            interpolation: .high
        ) else {
            return
        }

        let fileURL = Self.makeTempFileURL(fileExtension: "png")
        do {
            try pngData.write(to: fileURL, options: .atomic)
        } catch {
            return
        }

        recordPrepared(
            thumbnail: thumb,
            pixelSize: CGSize(width: sourceImage.width, height: sourceImage.height),
            tempFileURL: fileURL,
            savedURL: savedURL,
            title: title
        )
    }

    func loadPNGData(for item: Item) -> Data? {
        Self.loadPNGData(from: item.tempPNGURL)
    }

    func loadCGImage(for item: Item) -> CGImage? {
        Self.loadCGImage(from: item.tempPNGURL)
    }

    nonisolated static func loadPNGData(from url: URL) -> Data? {
        if url.pathExtension.lowercased() == "png" {
            return try? Data(contentsOf: url)
        }
        guard let img = loadCGImage(from: url) else { return nil }
        return ImageEncoder.encode(img, format: .png)
    }

    nonisolated static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func clearAll() {
        let fm = FileManager.default
        for item in items {
            try? fm.removeItem(at: item.tempPNGURL)
        }
        items.removeAll(keepingCapacity: false)
        try? fm.removeItem(at: Self.tempDirectoryURL)
    }
}
