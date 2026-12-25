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

    private let lock = NSLock()
    private var basePtr: UnsafeMutableRawPointer?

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

    /// Raw mutable pointer while the mapping is alive (`nil` only after explicit `unmap()` or consumption).
    public var mutableRawPointer: UnsafeMutableRawPointer? {
        basePtr
    }

    public var mutableBytePointer: UnsafeMutablePointer<UInt8>? {
        basePtr?.assumingMemoryBound(to: UInt8.self)
    }

    /// Explicitly unmaps the virtual memory pages right now, returning 100% of physical pages to XNU.
    /// Idempotent and thread-safe.
    public func unmap() {
        lock.lock()
        guard let ptr = basePtr else {
            lock.unlock()
            return
        }
        basePtr = nil
        let len = mappedByteCount
        lock.unlock()

        _ = munmap(ptr, len)
    }

    /// Transfers zero-copy ownership of the mapped pages into a `Data` value covering `0..<validByteCount`.
    /// When the returned `Data` (and all slices) deallocate, `munmap` returns the physical pages immediately.
    public func consumeIntoData(validByteCount: Int? = nil) -> Data? {
        let count = min(requestedByteCount, max(0, validByteCount ?? requestedByteCount))
        lock.lock()
        guard let ptr = basePtr else {
            lock.unlock()
            return nil
        }
        lock.unlock()

        return Data(
            bytesNoCopy: ptr,
            count: count,
            deallocator: .custom { [self] _, _ in
                self.unmap()
            }
        )
    }

    /// Transfers zero-copy ownership of the mapped pages into a `CGImage`.
    /// When the `CGImage` and any derived CoreGraphics references release, `munmap` unmaps the pages immediately.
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
        guard let ptr = basePtr else {
            lock.unlock()
            return nil
        }
        lock.unlock()

        let retained = Unmanaged.passRetained(self)
        guard let provider = CGDataProvider(
            dataInfo: retained.toOpaque(),
            data: ptr,
            size: needed,
            releaseData: { info, _, _ in
                guard let info else { return }
                let owner = Unmanaged<DirectPageBuffer>.fromOpaque(info).takeRetainedValue()
                owner.unmap()
            }
        ) else {
            retained.release()
            return nil
        }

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

    /// Creates a zero-copy Apple Silicon Unified-Memory `MTLBuffer` directly backed by these page-aligned `mmap` pages.
    /// Does NOT consume ownership automatically so the caller can call `unmap()` deterministically after releasing `MTLBuffer`.
    public func makeZeroCopyMetalBuffer(device: MTLDevice) -> MTLBuffer? {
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

    deinit {
        unmap()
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
    public let buffer: DirectPageBuffer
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
