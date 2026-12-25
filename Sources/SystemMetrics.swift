import Foundation
import AppKit
import Darwin
import IOKit.ps

final class SystemMetricsSampler {
    private var prevCPU: [Int32] = []
    private var corePeaks: [Double] = []
    private var cpuHistory: [Double] = []
    private var netDownHistory: [Double] = []
    private var netUpHistory: [Double] = []
    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTime: TimeInterval = 0
    private var procTick: Int = 0
    private var cachedByCPU: [TopProcess] = []
    private var cachedByMem: [TopProcess] = []
    private var iconCache: [String: NSImage] = [:]

    func sample() -> SystemStats {
        var s = SystemStats()
        let cpu = sampleCPU()
        s.cpuPercent = cpu.total
        s.coreLoads = cpu.cores
        if corePeaks.count != cpu.cores.count {
            corePeaks = cpu.cores
        } else {
            for i in 0..<cpu.cores.count {
                corePeaks[i] = max(cpu.cores[i], corePeaks[i] - 4.5)
            }
        }
        s.corePeaks = corePeaks

        cpuHistory.append(cpu.total)
        if cpuHistory.count > 28 { cpuHistory.removeFirst() }
        s.cpuHistory = cpuHistory

        let mem = sampleMemory()
        s.memUsedGB = mem.usedGB
        s.memTotalGB = mem.totalGB
        s.memPercent = mem.percent

        let disk = sampleDisk()
        s.diskUsedGB = disk.usedGB
        s.diskTotalGB = disk.totalGB
        s.diskPercent = disk.percent

        let net = sampleNetwork()
        s.netDownKBps = net.downKBps
        s.netUpKBps = net.upKBps
        netDownHistory.append(net.downKBps)
        netUpHistory.append(net.upKBps)
        if netDownHistory.count > 24 { netDownHistory.removeFirst() }
        if netUpHistory.count > 24 { netUpHistory.removeFirst() }
        s.netDownHistory = netDownHistory
        s.netUpHistory = netUpHistory

        let bat = sampleBattery()
        s.batteryPercent = bat.percent
        s.batteryCharging = bat.charging

        procTick += 1
        if procTick % 2 == 1 || cachedByCPU.isEmpty {
            let procs = sampleProcesses()
            cachedByCPU = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(7))
            cachedByMem = Array(procs.sorted { $0.memMB > $1.memMB }.prefix(7))
        }
        s.topProcessesByCPU = cachedByCPU
        s.topProcessesByMem = cachedByMem
        return s
    }

    private func sampleCPU() -> (total: Double, cores: [Double]) {
        var numCPUsU: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUsU, &cpuInfo, &numCPUInfo)
        guard result == KERN_SUCCESS, let info = cpuInfo else { return (0, []) }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let count = Int(numCPUInfo)
        let cpus = Int(numCPUsU)
        var current = [Int32](repeating: 0, count: count)
        for i in 0..<count { current[i] = info[i] }

        defer { prevCPU = current }
        guard prevCPU.count == count else {
            return (0, [Double](repeating: 0, count: cpus))
        }

        var totalUsed: Double = 0
        var totalAll: Double = 0
        var cores: [Double] = []
        cores.reserveCapacity(cpus)
        for i in 0..<cpus {
            let base = i * Int(CPU_STATE_MAX)
            let user = max(0.0, Double(current[base + Int(CPU_STATE_USER)] &- prevCPU[base + Int(CPU_STATE_USER)]))
            let sys = max(0.0, Double(current[base + Int(CPU_STATE_SYSTEM)] &- prevCPU[base + Int(CPU_STATE_SYSTEM)]))
            let nice = max(0.0, Double(current[base + Int(CPU_STATE_NICE)] &- prevCPU[base + Int(CPU_STATE_NICE)]))
            let idle = max(0.0, Double(current[base + Int(CPU_STATE_IDLE)] &- prevCPU[base + Int(CPU_STATE_IDLE)]))
            let cUsed = user + sys + nice
            let cAll = cUsed + idle
            cores.append(cAll > 0 ? min(100, (cUsed / cAll) * 100.0) : 0)
            totalUsed += cUsed
            totalAll += cAll
        }
        let totalPct = totalAll > 0 ? min(100, max(0, (totalUsed / totalAll) * 100.0)) : 0
        return (totalPct, cores)
    }

    private func sampleMemory() -> (usedGB: Double, totalGB: Double, percent: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / 1_073_741_824.0
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, totalGB, 0) }
        let pageSize = Double(vm_kernel_page_size)
        let active = Double(stats.active_count) * pageSize
        let wired = Double(stats.wire_count) * pageSize
        let compressed = Double(stats.compressor_page_count) * pageSize
        let usedGB = min(totalGB, (active + wired + compressed) / 1_073_741_824.0)
        let pct = totalGB > 0 ? (usedGB / totalGB) * 100.0 : 0
        return (usedGB, totalGB, min(100, max(0, pct)))
    }

    private func sampleDisk() -> (usedGB: Double, totalGB: Double, percent: Double) {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity,
              let avail = values.volumeAvailableCapacityForImportantUsage else {
            return (0, 0, 0)
        }
        let totalGB = Double(total) / 1_000_000_000.0
        let freeGB = Double(avail) / 1_000_000_000.0
        let usedGB = max(0, totalGB - freeGB)
        let pct = totalGB > 0 ? (usedGB / totalGB) * 100.0 : 0
        return (usedGB, totalGB, min(100, max(0, pct)))
    }

    private func sampleNetwork() -> (downKBps: Double, upKBps: Double) {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(addrs) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let name = String(cString: p.pointee.ifa_name)
            if p.pointee.ifa_addr != nil,
               p.pointee.ifa_addr.pointee.sa_family == UInt8(AF_LINK),
               !name.hasPrefix("lo"),
               let data = p.pointee.ifa_data {
                let netData = data.assumingMemoryBound(to: if_data.self).pointee
                totalIn &+= UInt64(netData.ifi_ibytes)
                totalOut &+= UInt64(netData.ifi_obytes)
            }
            ptr = p.pointee.ifa_next
        }

        let now = Date().timeIntervalSince1970
        defer {
            prevNetIn = totalIn
            prevNetOut = totalOut
            prevNetTime = now
        }
        guard prevNetTime > 0, now > prevNetTime else { return (0, 0) }
        let dt = now - prevNetTime
        let dIn = totalIn >= prevNetIn ? Double(totalIn - prevNetIn) : 0
        let dOut = totalOut >= prevNetOut ? Double(totalOut - prevNetOut) : 0
        return (dIn / 1024.0 / dt, dOut / 1024.0 / dt)
    }

    private func sampleBattery() -> (percent: Int?, charging: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil, false)
        }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType else { continue }
            let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCap = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let pct = maxCap > 0 ? Int(round(Double(cur) / Double(maxCap) * 100.0)) : cur
            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            return (min(100, max(0, pct)), charging)
        }
        return (nil, false)
    }

    private func resolveAppIcon(for fullPath: String) -> NSImage? {
        if let appIdx = fullPath.range(of: ".app") {
            let bundlePath = String(fullPath[..<appIdx.upperBound])
            if let cached = iconCache[bundlePath] { return cached }
            if FileManager.default.fileExists(atPath: bundlePath) {
                let icon = NSWorkspace.shared.icon(forFile: bundlePath)
                icon.size = NSSize(width: 16, height: 16)
                iconCache[bundlePath] = icon
                return icon
            }
        }
        return nil
    }

    private func sampleProcesses() -> [TopProcess] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axc", "-o", "pid,pcpu,rss,comm"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()

        // Also map pid -> full command for .app icon resolution
        var runningAppsByPid: [Int32: NSImage] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let icon = app.icon {
                runningAppsByPid[app.processIdentifier] = icon
            }
        }

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return [] }
            var result: [TopProcess] = []
            for line in text.split(separator: "\n").dropFirst() {
                let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard parts.count >= 4,
                      let pid = Int(parts[0]),
                      let cpu = Double(parts[1]),
                      let rssKB = Double(parts[2]) else { continue }
                let raw = String(parts[3])
                if raw == "ps" || raw == "kernel_task" { continue }
                let name = URL(fileURLWithPath: raw).lastPathComponent
                let icon = runningAppsByPid[Int32(pid)] ?? resolveAppIcon(for: raw)
                result.append(TopProcess(id: pid, name: name, cpu: cpu, memMB: rssKB / 1024.0, icon: icon))
            }
            return result
        } catch {
            return []
        }
    }
}
