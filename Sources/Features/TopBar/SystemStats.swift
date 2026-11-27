import Darwin
import Foundation

/// CPU, memory and network readings for the top bar. Sampling only runs while
/// a widget that shows them is on screen.
@MainActor
final class SystemStats: ObservableObject {
    /// 0...1
    @Published private(set) var cpu: Double = 0
    /// 0...1 of physical memory in use (app + wired + compressed).
    @Published private(set) var memory: Double = 0
    @Published private(set) var downloadRate: Double = 0
    @Published private(set) var uploadRate: Double = 0

    private var timer: Timer?
    private var subscribers = 0
    private var previousTicks: [UInt32]?
    private var previousNet: (received: UInt64, sent: UInt64, date: Date)?

    #if DEBUG
    var isPreview = false
    #endif

    func subscribe() {
        subscribers += 1
        guard timer == nil else { return }
        #if DEBUG
        if isPreview { return }
        #endif
        sample()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func unsubscribe() {
        subscribers = max(0, subscribers - 1)
        guard subscribers == 0 else { return }
        timer?.invalidate()
        timer = nil
        previousTicks = nil
        previousNet = nil
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]  // user, system, idle, nice
        defer { previousTicks = ticks }
        guard let previous = previousTicks else { return }
        let delta = zip(ticks, previous).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return }
        cpu = (total - delta[2]) / total
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        let used = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        memory = min(1, max(0, used / Double(ProcessInfo.processInfo.physicalMemory)))
    }

    private func sampleNetwork() {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            // Physical interfaces only; tunnels would count the same bytes twice.
            if name.hasPrefix("en"), let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                received += UInt64(data.pointee.ifi_ibytes)
                sent += UInt64(data.pointee.ifi_obytes)
            }
            cursor = entry.pointee.ifa_next
        }
        let now = Date()
        defer { previousNet = (received, sent, now) }
        guard let previous = previousNet else { return }
        let seconds = now.timeIntervalSince(previous.date)
        guard seconds > 0 else { return }
        // if_data counters are 32-bit and wrap; ignore a sample that went backwards.
        if received >= previous.received { downloadRate = Double(received - previous.received) / seconds }
        if sent >= previous.sent { uploadRate = Double(sent - previous.sent) / seconds }
    }

    #if DEBUG
    func setPreview(cpu: Double, memory: Double, download: Double, upload: Double) {
        self.cpu = cpu
        self.memory = memory
        downloadRate = download
        uploadRate = upload
    }
    #endif
}
