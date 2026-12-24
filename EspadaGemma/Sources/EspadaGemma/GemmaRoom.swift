import Foundation
import os

/// What iOS leaves an app: memory of its own, and addresses to read files at where they lie.
public struct GemmaRoom: Sendable, Equatable {
    /// Bytes the app may still take before iOS closes it. 0: no limit (the simulator, the Mac).
    public var memory: Int
    /// Bytes of addresses still free, and the longest stretch of them.
    public var addresses: Int
    public var longest: Int
    /// Bytes free on the device.
    public var space: Int64

    public init(memory: Int, addresses: Int, longest: Int, space: Int64 = .max) {
        self.memory = memory
        self.addresses = addresses
        self.longest = longest
        self.space = space
    }

    /// Measured with the model open and writing: 1.3 GB of memory at most the first time, 1.1 GB
    /// later; and 5.3 GB of files read where they lie, the longest stretch 1.9 GB, besides that memory.
    static let memoryNeeded = 1_600_000_000
    static let addressesNeeded = 6_700_000_000
    static let longestNeeded = 2_100_000_000
    static let spaceNeeded = GemmaModel.prepared + 300_000_000

    var hasMemory: Bool { memory == 0 || memory > Self.memoryNeeded }

    func check(isPrepared: Bool) throws {
        guard hasMemory else { throw GemmaError.tooLittleMemory }
        guard addresses > Self.addressesNeeded, longest > Self.longestNeeded else { throw GemmaError.tooLittleRoom }
        guard isPrepared || space > Self.spaceNeeded else { throw GemmaError.tooLittleSpace }
    }

    public static func now() -> GemmaRoom {
        let (addresses, longest) = freeAddresses()
        #if os(iOS)
        let memory = os_proc_available_memory()
        #else
        let memory = 0
        #endif
        return GemmaRoom(memory: memory, addresses: addresses, longest: longest, space: freeSpace)
    }

    /// (With what iOS would clear for something the reader asked for.)
    public static var freeSpace: Int64 {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    /// The gaps between what the app has at its addresses.
    private static func freeAddresses() -> (all: Int, longest: Int) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        // (Not to be known: nothing speaks against trying.)
        guard status == KERN_SUCCESS, info.max_address > info.min_address else { return (.max, .max) }

        var all = 0, longest = 0
        var free = vm_address_t(info.min_address)
        let end = vm_address_t(info.max_address)
        var address = free
        while address < end {
            var size: vm_size_t = 0
            var region = vm_region_basic_info_data_64_t()
            var regionCount = mach_msg_type_number_t(MemoryLayout<vm_region_basic_info_data_64_t>.size / MemoryLayout<integer_t>.size)
            var object: mach_port_t = 0
            let found = withUnsafeMutablePointer(to: &region) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(regionCount)) {
                    vm_region_64(mach_task_self_, &address, &size, VM_REGION_BASIC_INFO_64, $0, &regionCount, &object)
                }
            }
            let next = found == KERN_SUCCESS ? min(address, end) : end
            if next > free {
                all += Int(next - free)
                longest = max(longest, Int(next - free))
            }
            guard found == KERN_SUCCESS else { break }
            address += size
            free = max(free, address)
        }
        return (all, longest)
    }

    /// What the app takes of its share now.
    public static var taken: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}
