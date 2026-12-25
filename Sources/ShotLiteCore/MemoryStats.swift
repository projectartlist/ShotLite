import Darwin
import Foundation

public enum MemoryStats {
    private static let reclaimQueue = DispatchQueue(label: "com.shotlite.memory.reclaim", qos: .utility)
    private static let reclaimLock = NSLock()
    private nonisolated(unsafe) static var pendingWaves: [DispatchWorkItem] = []
    private nonisolated(unsafe) static var pressureSource: DispatchSourceMemoryPressure?

    /// Installs an OS kernel memory-pressure listener (`DISPATCH_MEMORYPRESSURE_WARN` / `.CRITICAL`)
    /// so ShotLite proactively sheds transient caches and returns unused malloc zones to XNU.
    public static func installMemoryPressureShield(onPressure: (@Sendable () -> Void)? = nil) {
        reclaimLock.lock()
        guard pressureSource == nil else {
            reclaimLock.unlock()
            return
        }
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: reclaimQueue
        )
        source.setEventHandler {
            onPressure?()
            AnnotationRenderer.clearTransientCaches()
            _ = malloc_zone_pressure_relief(nil, 0)
        }
        pressureSource = source
        reclaimLock.unlock()
        source.resume()
    }

    /// Returns the process's real physical memory footprint (`phys_footprint`, matching Activity Monitor) in bytes.
    public static func physicalFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return 0
        }
        return UInt64(info.phys_footprint)
    }

    public static func formattedFootprint() -> String {
        let mb = Double(physicalFootprintBytes()) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    /// Immediately asks libmalloc to return free/fragmented dirty pages across all zones back to macOS (`MADV_FREE`)
    /// and invokes three coalesced background relief waves (`+60ms`, `+420ms`, `+1.6s`) so deferred AppKit
    /// `CATransaction`, `CoreSVG`, and WindowServer Mach-port teardowns release their pages too.
    public static func reclaimUnusedMemory() {
        _ = malloc_zone_pressure_relief(nil, 0)
        scheduleDeepReclaim()
    }

    /// Schedules coalesced multi-stage `malloc_zone_pressure_relief` passes after runloop & CoreAnimation drains.
    public static func scheduleDeepReclaim() {
        reclaimLock.lock()
        for item in pendingWaves {
            item.cancel()
        }
        pendingWaves.removeAll(keepingCapacity: true)

        let delays: [Double] = [0.06, 0.42, 1.60]
        for delay in delays {
            let work = DispatchWorkItem {
                _ = malloc_zone_pressure_relief(nil, 0)
            }
            pendingWaves.append(work)
            reclaimQueue.asyncAfter(deadline: .now() + delay, execute: work)
        }
        reclaimLock.unlock()
    }
}
