import Darwin
import Foundation

public enum MemoryStats {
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

    /// Asks libmalloc to immediately return free/fragmented dirty pages across all zones back to macOS (`MADV_FREE`).
    public static func reclaimUnusedMemory() {
        _ = malloc_zone_pressure_relief(nil, 0)
    }
}
