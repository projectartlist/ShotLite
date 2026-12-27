import CoreGraphics
import Darwin
import Foundation
import Metal

/// Direct XNU kernel anonymous virtual-page buffer (`mmap(MAP_PRIVATE | MAP_ANON)` + deterministic `munmap`).
///
/// Why this exists:
/// Multi-megabyte image buffers allocated through `libmalloc` (`[UInt8]`, `Data(count:)`, `CGContext(data: nil, ...)`)
/// enter `MALLOC_LARGE_CACHE` / `xzone` death-row caches on macOS. Even after `malloc_zone_pressure_relief`,
/// `MADV_FREE` pages continue to count toward `TASK_VM_INFO.phys_footprint` until system-wide memory pressure occurs.
/// Allocating pixel buffers directly as page-aligned anonymous VM mappings:
/// 1. Faults zeroed pages lazily in hardware (`0 ms` upfront `memset`, untouched pages use `0 KB` physical RAM).
/// 2. Hands ownership straight to `CGImage`, `Data`, or Unified-Memory `MTLBuffer(bytesNoCopy:)` with **zero byte copies**
///    (`1×` peak RAM instead of `2×`).
/// 3. Calls `munmap` the exact microsecond the last reference drops, returning **100% of dirty physical pages**
///    to the XNU kernel immediately (`0 KB` residual `phys_footprint`).
public final class DirectPageBuffer: @unchecked Sendable {
    public let requestedByteCount: Int
    public let mappedByteCount: Int

    private struct ProviderSlice {
        let basePtr: UnsafePointer<UInt8>
        let byteCount: Int
        let width: Int
        let height: Int
    }

    private static let registryLock = NSLock()
    private nonisolated(unsafe) static var providerRegistry: [UInt: ProviderSlice] = [:]

    private let lock = NSLock()
    private var basePtr: UnsafeMutableRawPointer?
    private var registeredProviderKey: UInt = 0
    private var isConsumed: Bool = false

    public static let kernelPageSize: Int = {
        let sz = Int(getpagesize())
        return sz >= 4096 ? sz : 16_384
    }()

    public init?(byteCount: Int) {
        guard byteCount > 0 else { return nil }
        let page = Self.kernelPageSize
        let (sum, over1) = byteCount.addingReportingOverflow(page - 1)
        guard !over1 else { return nil }
        let aligned = (sum / page) * page
        guard aligned >= byteCount else { return nil }

        let mapped = mmap(
            nil,
            aligned,
            PROT_READ | PROT_WRITE,
            MAP_PRIVATE | MAP_ANON,
            -1,
            0
        )
        guard mapped != MAP_FAILED, let validPtr = mapped else {
            return nil
        }

        self.requestedByteCount = byteCount
        self.mappedByteCount = aligned
        self.basePtr = validPtr
    }

    /// Raw mutable pointer while the mapping is alive and unconsumed (`nil` after `unmap()` or consumption).
    public var mutableRawPointer: UnsafeMutableRawPointer? {
        lock.lock()
        defer { lock.unlock() }
        return isConsumed ? nil : basePtr
    }

    public var mutableBytePointer: UnsafeMutablePointer<UInt8>? {
        mutableRawPointer?.assumingMemoryBound(to: UInt8.self)
    }

    /// Explicitly unmaps unconsumed virtual memory pages right now, returning 100% of physical pages to XNU.
    /// Idempotent and thread-safe. If ownership has already been transferred via `consumeIntoData` or
    /// `consumeIntoCGImage`, this is a safe no-op so live `Data`/`CGImage` consumers can never hit use-after-free.
    public func unmap() {
        releaseMapping(force: false)
    }

    private func releaseMapping(force: Bool) {
        lock.lock()
        guard let ptr = basePtr, (force || !isConsumed) else {
            lock.unlock()
            return
        }
        basePtr = nil
        let key = registeredProviderKey
        registeredProviderKey = 0
        let len = mappedByteCount
        lock.unlock()

        if key != 0 {
            Self.registryLock.lock()
            Self.providerRegistry.removeValue(forKey: key)
            Self.registryLock.unlock()
        }

        _ = munmap(ptr, len)
    }

    /// Transfers one-shot zero-copy ownership of the mapped pages into a `Data` value covering `0..<validByteCount`.
    /// When the returned `Data` (and all slices) deallocate, `munmap` returns the physical pages immediately.
    /// Calling this (or `consumeIntoCGImage`) a second time safely returns `nil`.
    public func consumeIntoData(validByteCount: Int? = nil) -> Data? {
        let count = min(mappedByteCount, max(0, validByteCount ?? requestedByteCount))
        lock.lock()
        guard !isConsumed, let ptr = basePtr else {
            lock.unlock()
            return nil
        }
        isConsumed = true
        lock.unlock()

        return Data(
            bytesNoCopy: ptr,
            count: count,
            deallocator: .custom { [self] _, _ in
                self.releaseMapping(force: true)
            }
        )
    }

    /// Transfers one-shot zero-copy ownership of the mapped pages into a `CGImage`.
    /// When the `CGImage` and any derived CoreGraphics references release, `munmap` unmaps the pages immediately.
    /// Calling this (or `consumeIntoData`) a second time safely returns `nil`.
    public func consumeIntoCGImage(
        width: Int,
        height: Int,
        bytesPerRow: Int,
        colorSpace: CGColorSpace,
        bitmapInfo: CGBitmapInfo,
        shouldInterpolate: Bool = true,
        intent: CGColorRenderingIntent = .defaultIntent
    ) -> CGImage? {
        guard width > 0, height > 0, bytesPerRow >= width * 4 else { return nil }
        let (needed, overflow) = height.multipliedReportingOverflow(by: bytesPerRow)
        guard !overflow, needed <= mappedByteCount else { return nil }

        lock.lock()
        guard !isConsumed, let ptr = basePtr else {
            lock.unlock()
            return nil
        }
        isConsumed = true
        lock.unlock()

        let retained = Unmanaged.passRetained(self)
        guard let provider = CGDataProvider(
            dataInfo: retained.toOpaque(),
            data: ptr,
            size: needed,
            releaseData: { info, _, _ in
                guard let info else { return }
                let owner = Unmanaged<DirectPageBuffer>.fromOpaque(info).takeRetainedValue()
                owner.releaseMapping(force: true)
            }
        ) else {
            lock.lock()
            isConsumed = false
            lock.unlock()
            retained.release()
            return nil
        }

        let providerKey = UInt(bitPattern: Unmanaged.passUnretained(provider).toOpaque())
        lock.lock()
        registeredProviderKey = providerKey
        lock.unlock()

        Self.registryLock.lock()
        Self.providerRegistry[providerKey] = ProviderSlice(
            basePtr: ptr.assumingMemoryBound(to: UInt8.self),
            byteCount: needed,
            width: width,
            height: height
        )
        Self.registryLock.unlock()

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: shouldInterpolate,
            intent: intent
        )
    }

    /// Creates a zero-copy Unified-Memory `MTLBuffer` directly backed by these page-aligned `mmap` pages.
    /// Does NOT consume ownership automatically so the caller can call `unmap()` deterministically after releasing `MTLBuffer`.
    /// Returns `nil` on discrete-GPU / non-unified devices where `storageModeShared` `bytesNoCopy` is unsupported.
    public func makeZeroCopyMetalBuffer(device: MTLDevice) -> MTLBuffer? {
        guard device.hasUnifiedMemory else { return nil }
        lock.lock()
        guard let ptr = basePtr else {
            lock.unlock()
            return nil
        }
        let len = mappedByteCount
        lock.unlock()

        return device.makeBuffer(
            bytesNoCopy: ptr,
            length: len,
            options: .storageModeShared,
            deallocator: nil
        )
    }

    /// Invokes `body` with a true zero-copy pointer into `image`'s underlying `DirectPageBuffer` `mmap` pages
    /// whenever `image` is an uncropped `DirectPageBuffer` / `DirectPageCanvas` `CGImage`.
    /// Completely avoids `CGDataProviderCopyData` (`image.dataProvider?.data`), which would otherwise `malloc`
    /// a multi-megabyte `CFData` copy into `libmalloc`'s `MALLOC_LARGE_CACHE`!
    public static func withZeroCopyBytes<R>(
        of image: CGImage,
        _ body: (UnsafePointer<UInt8>, Int) -> R
    ) -> R? {
        guard let provider = image.dataProvider else { return nil }
        let key = UInt(bitPattern: Unmanaged.passUnretained(provider).toOpaque())
        registryLock.lock()
        guard let slice = providerRegistry[key],
              slice.width == image.width,
              slice.height == image.height else {
            registryLock.unlock()
            return nil
        }
        registryLock.unlock()
        return withExtendedLifetime(image) {
            body(slice.basePtr, slice.byteCount)
        }
    }

    deinit {
        releaseMapping(force: true)
    }
}

/// Zero-copy `CGContext` backed by `DirectPageBuffer` (`1×` peak RAM instead of `ctx.makeImage()`'s `2×` copy,
/// plus instant `0 KB` post-release `phys_footprint` via `munmap`).
public final class DirectPageCanvas {
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let colorSpace: CGColorSpace
    public let bitmapInfo: CGBitmapInfo
    private let buffer: DirectPageBuffer
    public private(set) var context: CGContext?

    public init?(
        width: Int,
        height: Int,
        colorSpace: CGColorSpace,
        bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) {
        guard width > 0, height > 0 else { return nil }
        let (bpr, over1) = width.multipliedReportingOverflow(by: 4)
        guard !over1 else { return nil }
        // 64-byte cacheline row alignment for optimal CoreGraphics & vImage SIMD throughput
        let alignedBPR = (bpr + 63) & ~63
        let (totalBytes, over2) = alignedBPR.multipliedReportingOverflow(by: height)
        guard !over2, let buf = DirectPageBuffer(byteCount: totalBytes),
              let ptr = buf.mutableRawPointer else {
            return nil
        }

        guard let ctx = CGContext(
            data: ptr,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: alignedBPR,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            buf.unmap()
            return nil
        }

        self.width = width
        self.height = height
        self.bytesPerRow = alignedBPR
        self.colorSpace = colorSpace
        self.bitmapInfo = CGBitmapInfo(rawValue: bitmapInfo)
        self.buffer = buf
        self.context = ctx
    }

    public var mutableBytePointer: UnsafeMutablePointer<UInt8>? {
        buffer.mutableBytePointer
    }

    /// Releases the `CGContext` wrapper and transfers the underlying `DirectPageBuffer` straight into a `CGImage`
    /// without copying a single pixel byte.
    public func makeCGImage(
        shouldInterpolate: Bool = true,
        intent: CGColorRenderingIntent = .defaultIntent
    ) -> CGImage? {
        context?.flush()
        context = nil
        return buffer.consumeIntoCGImage(
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            colorSpace: colorSpace,
            bitmapInfo: bitmapInfo,
            shouldInterpolate: shouldInterpolate,
            intent: intent
        )
    }
}
