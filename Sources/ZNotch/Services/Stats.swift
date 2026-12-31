import AppKit
import IOKit.ps
import ZNotchCore

struct Battery: Equatable { var percent = 0, charging = false, health: Double?, cycles: Int?, minutes: Int? }
struct BusyApp: Identifiable, Equatable { var name: String, cpu: Double; var id: String { name } }

@MainActor final class Stats: ObservableObject {
    @Published var cpu = 0.0
    @Published var history: [Double] = []
    @Published var memoryUsed = 0.0
    @Published var memoryHistory: [Double] = []
    /// App, wired and compressed memory in bytes.
    @Published var memoryParts = [0.0, 0.0, 0.0]
    @Published var down = 0.0
    @Published var up = 0.0
    @Published var diskFree = 0.0
    @Published var diskTotal = 1.0
    @Published var battery: Battery?
    @Published var busy: [BusyApp] = []
    /// "yyyy-MM-dd-HH" -> [sum of cpu samples, count]
    @Published private(set) var hours: [String: [Double]]
    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    var watching = false { didSet { if watching != oldValue { schedule() } } }

    private var tick: Timer?, lastCPU: [UInt32]?, lastNet: (Date, [String: (UInt32, UInt32)])?
    private var listing = false, diskRead = Date.distantPast

    init() { hours = Disk.load("cpu-hours", [:]); sample(); schedule() }

    private func schedule() {
        tick?.invalidate()
        if watching { sample() }
        tick = Timer.scheduledTimer(withTimeInterval: watching ? 2 : 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        tick?.tolerance = watching ? 0.2 : 10
    }

    func sample() {
        if Demo.on { invent(); return }
        if let c = readCPU() {
            cpu = c
            if watching { history = (history + [c]).suffix(40) }
            let k = Days.key(Date()) + String(format: "-%02d", Calendar.current.component(.hour, from: Date()))
            if !watching {
                let old = hours[k] ?? [0, 0]
                hours[k] = [old[0] + c, old[1] + 1]
                let keep = Set(Days.trailing(7, ending: Date()).map { Days.key($0) })
                hours = hours.filter { keep.contains(String($0.key.prefix(10))) }
                Disk.save("cpu-hours", hours)
            }
        }
        guard watching else { return }
        readMemory(); readNetwork(); readBattery(); listBusy()
        readDisk()
    }
    /// macOS takes a moment to work out the free space, so it is asked in the background and at most every 20 seconds.
    private func readDisk() {
        guard Date().timeIntervalSince(diskRead) > 20 else { return }
        diskRead = Date()
        Task {
            let v = await Task.detached(priority: .utility) { try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) }.value
            if let v { diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0); diskTotal = Double(v.volumeTotalCapacity ?? 1) }
        }
    }

    /// Average load for each hour of the day over the last week.
    var byHour: [Double] {
        var sum = [Double](repeating: 0, count: 24), n = sum
        for (k, v) in hours { if let h = Int(k.suffix(2)), h < 24, v.count == 2 { sum[h] += v[0]; n[h] += v[1] } }
        return zip(sum, n).map { $1 > 0 ? $0 / $1 : 0 }
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) } }
        guard ok == KERN_SUCCESS else { return nil }
        let now = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3] // user, system, idle, nice
        defer { lastCPU = now }
        guard let last = lastCPU else { return nil }
        let d = zip(now, last).map { Double($0 &- $1) }, total = d.reduce(0, +)
        return total > 0 ? (total - d[2]) / total : nil
    }
    private func readMemory() {
        var s = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) } }
        guard ok == KERN_SUCCESS else { return }
        // App memory + wired + compressed, the same sum Activity Monitor calls "Memory Used".
        let pages = Double(s.internal_page_count) - Double(s.purgeable_count) + Double(s.wire_count) + Double(s.compressor_page_count)
        let size = Double(getpagesize())
        memoryUsed = max(0, pages) * size
        memoryParts = [max(0, Double(s.internal_page_count) - Double(s.purgeable_count)) * size, Double(s.wire_count) * size, Double(s.compressor_page_count) * size]
        memoryHistory = (memoryHistory + [memoryUsed / memoryTotal]).suffix(40)
    }
    private func readNetwork() {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return }
        defer { freeifaddrs(head) }
        var now: [String: (UInt32, UInt32)] = [:], p = head
        while let i = p {
            let name = String(cString: i.pointee.ifa_name)
            if name.hasPrefix("en"), i.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let d = i.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                now[name] = (d.ifi_ibytes, d.ifi_obytes)
            }
            p = i.pointee.ifa_next
        }
        let t = Date()
        if let (t0, old) = lastNet, t.timeIntervalSince(t0) < 10 {
            var a = 0.0, b = 0.0
            // The counters are 32-bit and wrap, hence &-.
            for (n, v) in now { if let o = old[n] { a += Double(v.0 &- o.0); b += Double(v.1 &- o.1) } }
            let dt = max(0.1, t.timeIntervalSince(t0)); down = a / dt; up = b / dt
        }
        lastNet = (t, now)
    }
    /// Average load per weekday column and four-hour row over the last week, oldest day first.
    func heat() -> [[Double]] {
        Days.trailing(7, ending: Date()).map { d in
            let k = Days.key(d)
            return (0..<6).map { row in
                let v = (0..<4).compactMap { hours[k + String(format: "-%02d", row * 4 + $0)] }.filter { $0.count == 2 && $0[1] > 0 }.map { $0[0] / $0[1] }
                return v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count)
            }
        }
    }
    static var uptime: TimeInterval {
        var t = timeval(), size = MemoryLayout<timeval>.stride
        return sysctlbyname("kern.boottime", &t, &size, nil, 0) == 0 ? Date().timeIntervalSince1970 - Double(t.tv_sec) : ProcessInfo.processInfo.systemUptime
    }
    /// Made-up readings for recordings, so nothing about this Mac shows.
    private func invent() {
        let t = Double(history.count)
        func wave(_ x: Double) -> Double { 0.34 + 0.14 * sin(x / 3) + 0.08 * sin(x * 1.7) }
        if history.isEmpty { history = (0..<36).map { wave(Double($0)) }; memoryHistory = (0..<36).map { 0.55 + 0.05 * sin(Double($0) / 5) }
            hours = Dictionary(uniqueKeysWithValues: Days.trailing(7, ending: Date()).enumerated().flatMap { d, day in (8..<23).map { (Days.key(day) + String(format: "-%02d", $0), [[0.2, 0.5, 0.35, 0.8, 0.6][($0 + d) % 5], 1.0]) } }) }
        cpu = wave(t + Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)); history = (history + [cpu]).suffix(40); memoryUsed = memoryTotal * 0.57; memoryHistory = (memoryHistory + [0.57]).suffix(40)
        memoryParts = [memoryTotal * 0.34, memoryTotal * 0.13, memoryTotal * 0.10]; down = 1_840_000 + 900_000 * cpu; up = 212_000; diskTotal = 994e9; diskFree = 412e9
        battery = Battery(percent: 82, charging: false, health: 0.97, cycles: 64, minutes: 512); busy = [.init(name: "Xcode", cpu: 92 + 30 * cpu), .init(name: "Terminal", cpu: 41), .init(name: "Safari", cpu: 27), .init(name: "Music", cpu: 6)]
    }
    func readBattery() {
        if Demo.on { if battery == nil { invent() }; return }
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let d = list.compactMap({ IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] })
                .first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }) else { battery = nil; return }
        var b = Battery(percent: d[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        if let m = d[kIOPSTimeToEmptyKey] as? Int, m > 0, !b.charging { b.minutes = m }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            func read(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(service, k as CFString, nil, 0)?.takeRetainedValue() }
            // Newer macOS versions keep the capacities in a nested BatteryData record.
            let nested = read("BatteryData") as? [String: Any] ?? [:]
            func n(_ k: String) -> Int? { read(k) as? Int ?? nested[k] as? Int }
            b.cycles = n("CycleCount")
            // Apple Silicon reports raw mAh separately; Intel's MaxCapacity is already mAh.
            if let design = n("DesignCapacity"), design > 0, let full = n("AppleRawMaxCapacity") ?? n("MaxCapacity"), full > 100 { b.health = min(1, Double(full) / Double(design)) }
            IOObjectRelease(service)
        }
        battery = b
    }
    private func listBusy() {
        guard !listing else { return }
        listing = true
        Task.detached(priority: .utility) {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-Aceo", "pcpu=,comm="]
            p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            p.environment = ["LC_ALL": "C"] // decimal point, whatever the user's locale
            var sums: [String: Double] = [:]
            if (try? p.run()) != nil {
                let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
                for line in out.split(separator: "\n") {
                    let f = line.split(separator: " ", maxSplits: 1)
                    guard f.count == 2, let v = Double(f[0]) else { continue }
                    var name = f[1].trimmingCharacters(in: .whitespaces)
                    if let r = name.range(of: " Helper") { name = String(name[..<r.lowerBound]) }
                    sums[name, default: 0] += v
                }
            }
            let top = sums.map { BusyApp(name: $0.key, cpu: $0.value) }.sorted { $0.cpu > $1.cpu }.prefix(5)
            await MainActor.run { [weak self] in self?.busy = Array(top); self?.listing = false }
        }
    }
}
