import SwiftUI
import Charts
import IOKit
import Darwin

struct Proc: Identifiable { let id = UUID(); let name: String; let cpu: Double; let mb: Double }
struct Sample: Identifiable { let id: Int; let cpu: Double }
struct BatteryInfo { var percent: Int; var charging: Bool; var tempC: Double?; var cycles: Int?; var health: Int? }


enum SensorGroup: String, CaseIterable, Identifiable {
    case cpu = "Процессор", gpu = "Графика", ssd = "SSD", battery = "Аккумулятор", other = "Прочее"
    var id: String { rawValue }
    var title: String { tr(rawValue) }
    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "display"
        case .ssd: return "internaldrive"
        case .battery: return "battery.75percent"
        case .other: return "thermometer.medium"
        }
    }
    /// Пороги (жёлтый, оранжевый, красный) в °C. У батареи и SSD они ниже.
    var limits: (Double, Double, Double) {
        switch self {
        case .battery: return (35, 40, 45)
        case .ssd: return (55, 65, 75)
        default: return (60, 75, 90)
        }
    }
    func tint(_ v: Double) -> Color {
        let l = limits
        return v < l.0 ? .green : v < l.1 ? .yellow : v < l.2 ? .orange : .red
    }
}

struct TempSensor: Identifiable { let id: String; let name: String; let value: Double; let group: SensorGroup }
struct TempGroup: Identifiable {
    let group: SensorGroup; let avg: Double; let max: Double; let count: Int
    var id: SensorGroup { group }
}

// Закрытый API IOKit для датчиков Apple Silicon (им пользуются Stats, macmon и другие мониторы).
@_silgen_name("IOHIDEventSystemClientCreate")
private func _hidClientCreate(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func _hidClientSetMatching(_ client: CFTypeRef, _ match: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func _hidClientCopyServices(_ client: CFTypeRef) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func _hidServiceCopyProperty(_ service: CFTypeRef, _ key: CFString) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func _hidServiceCopyEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventGetFloatValue")
private func _hidEventGetFloat(_ event: CFTypeRef, _ field: Int32) -> Double

enum Thermal {
    private static let client: CFTypeRef? = {
        guard let c = _hidClientCreate(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        let match: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]   // температурные датчики
        _ = _hidClientSetMatching(c, match as CFDictionary)
        return c
    }()

    private static func group(_ name: String) -> SensorGroup {
        let n = name.lowercased()
        if n.contains("gpu") { return .gpu }
        if n.contains("nand") || n.contains("ssd") { return .ssd }
        if n.contains("battery") || n.contains("gas gauge") { return .battery }
        if n.contains("tdie") || n.contains("cpu") || n.contains("acc") || n.contains("soc") { return .cpu }
        return .other
    }

    /// Все доступные датчики температуры. Читаем только пока открыто окно «Система».
    static func read() -> [TempSensor] {
        var out = [TempSensor]()
        if let c = client, let list = _hidClientCopyServices(c)?.takeRetainedValue() {
            for i in 0..<CFArrayGetCount(list) {
                guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
                let svc = Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()
                guard let name = _hidServiceCopyProperty(svc, "Product" as CFString)?.takeRetainedValue() as? String,
                      let ev = _hidServiceCopyEvent(svc, 15, 0, 0)?.takeRetainedValue() else { continue }   // 15 = температура
                let v = _hidEventGetFloat(ev, Int32(15 << 16))
                if v > 0 && v < 150 { out.append(TempSensor(id: "\(i)-\(name)", name: name, value: v, group: group(name))) }
            }
        }
        if let t = Sys.battery()?.tempC, t > 0 {
            out.append(TempSensor(id: "battery-pack", name: tr("Аккумулятор (батарея)"), value: t, group: .battery))
        }
        return out.sorted { ($0.group.rawValue, $0.name) < ($1.group.rawValue, $1.name) }
    }

    static func groups(_ s: [TempSensor]) -> [TempGroup] {
        SensorGroup.allCases.compactMap { g in
            let v = s.filter { $0.group == g }.map(\.value)
            guard let mx = v.max() else { return nil }
            return TempGroup(group: g, avg: v.reduce(0, +) / Double(v.count), max: mx, count: v.count)
        }
    }
}

enum Sys {
    static func cpuTicks() -> [UInt32] {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return [0, 0, 0, 0] }
        return [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]  // user, system, idle, nice
    }
    static func cpuLoad(_ a: [UInt32], _ b: [UInt32]) -> Double {
        let d = (0..<4).map { Double(b[$0] &- a[$0]) }
        let used = d[0] + d[1] + d[3], all = used + d[2]
        return all > 0 ? used / all * 100 : 0
    }
    static func memory() -> (used: Double, total: Double) {
        var s = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        let page = Double(sysconf(_SC_PAGESIZE))
        let used = r == KERN_SUCCESS ? Double(UInt64(s.active_count) + UInt64(s.wire_count) + UInt64(s.compressor_page_count)) * page : 0
        return (used, Double(ProcessInfo.processInfo.physicalMemory))
    }
    static func disk() -> (free: Double, total: Double) {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return (Double(v?.volumeAvailableCapacityForImportantUsage ?? 0), Double(v?.volumeTotalCapacity ?? 0))
    }
    static func net() -> (rx: UInt64, tx: UInt64) {
        var ifa: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifa) == 0, let first = ifa else { return (0, 0) }
        defer { freeifaddrs(ifa) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let a = cur.pointee
            if let addr = a.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let d = a.ifa_data,
               String(cString: a.ifa_name).hasPrefix("en") {
                let data = d.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(data.ifi_ibytes); tx += UInt64(data.ifi_obytes)
            }
            p = a.ifa_next
        }
        return (rx, tx)
    }
    static func battery() -> BatteryInfo? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        func int(_ k: String) -> Int? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int }
        let cur = int("CurrentCapacity") ?? 0, mx = int("MaxCapacity") ?? 100
        let charging = (IORegistryEntryCreateCFProperty(s, "IsCharging" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool) ?? false
        var health: Int?
        if let raw = int("AppleRawMaxCapacity") ?? int("MaxCapacity"), let design = int("DesignCapacity"), design > 0, raw > 100 {
            health = min(100, raw * 100 / design)
        }
        return BatteryInfo(percent: mx > 0 ? cur * 100 / mx : cur, charging: charging,
                           tempC: int("Temperature").map { Double($0) / 100 }, cycles: int("CycleCount"), health: health)
    }
    static func top() -> [Proc] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-Aceo", "pcpu,rss,comm", "-r"]
        let pipe = Pipe(); p.standardOutput = pipe
        guard (try? p.run()) != nil else { return [] }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        return out.split(separator: "\n").dropFirst().prefix(8).compactMap { line -> Proc? in
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let c = Double(f[0].replacingOccurrences(of: ",", with: ".")), let r = Double(f[1]) else { return nil }
            return Proc(name: f[2].trimmingCharacters(in: .whitespaces), cpu: c, mb: r / 1024)
        }
    }
}

final class SystemMonitor: ObservableObject {
    @Published var history: [Sample] = []
    @Published var cpu = 0.0
    @Published var memUsed = 0.0
    @Published var memTotal = 0.0
    @Published var diskFree = 0.0
    @Published var diskTotal = 0.0
    @Published var down = 0.0
    @Published var up = 0.0
    @Published var battery: BatteryInfo?
    @Published var procs: [Proc] = []
    @Published var sensors: [TempSensor] = []
    @Published var fans: [FanInfo] = []
    @Published var sensorsAt: Date?
    private var timer: Timer?, ticks = Sys.cpuTicks(), net = Sys.net(), n = 0, last = Date()
    private var wanted = false
    private var reading = false
    private var observer: NSObjectProtocol?

    /// Работает только пока окно «Система» открыто и реально видно на экране.
    func start() {
        wanted = true
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeOcclusionStateNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.update() }
        update()
    }
    func stop() {
        wanted = false
        timer?.invalidate(); timer = nil
        if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
    }

    private func update() {
        let visible = NSApp.occlusionState.contains(.visible)
        if wanted && visible {
            guard timer == nil else { return }
            ticks = Sys.cpuTicks(); net = Sys.net(); last = Date()
            sample()
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.sample() }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate(); timer = nil
        }
    }

    private func sample() {
        let now = Date(), dt = max(now.timeIntervalSince(last), 0.5); last = now
        let t = Sys.cpuTicks(); cpu = Sys.cpuLoad(ticks, t); ticks = t
        n += 1; history.append(Sample(id: n, cpu: cpu)); if history.count > 60 { history.removeFirst() }
        let m = Sys.memory(); memUsed = m.used; memTotal = m.total
        let d = Sys.disk(); diskFree = d.free; diskTotal = d.total
        let x = Sys.net()
        down = max(0, Double(x.rx) - Double(net.rx)) / dt; up = max(0, Double(x.tx) - Double(net.tx)) / dt; net = x
        battery = Sys.battery()
        // Чтение идёт не на главном потоке; пока предыдущее не закончилось, новое не запускаем.
        guard !reading else { return }
        reading = true
        let withProcs = n % 2 == 1   // процессы тяжелее датчиков, их обновляем реже
        let fanControl = FanControl.shared
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let s = Thermal.read()
            let f = fanControl.readFans()
            let p = withProcs ? Sys.top() : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.sensors = s; self.sensorsAt = Date(); self.fans = f
                if let p { self.procs = p }
                self.reading = false
            }
        }
    }
}

private func bytes(_ v: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .memory) }

struct TempTile: View {
    @EnvironmentObject var t: Tracker
    let g: TempGroup
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: g.group.symbol).font(.title3).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(g.group.tint(g.max).gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(g.group.title).font(.caption).foregroundStyle(.secondary)
                Text(String(format: "%.1f °C", g.max)).font(.title3.weight(.semibold)).monospacedDigit()
                Text(String(format: tr("средн. %.1f · датчиков %ld"), g.avg, g.count)).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SystemView: View {
    @EnvironmentObject var t: Tracker
    @StateObject private var m = SystemMonitor()

    var body: some View {
        let today = t.cpuToday
        let thermal = ProcessInfo.processInfo.thermalState
        let (heat, heatColor): (String, Color) = {
            switch thermal {
            case .nominal: return (tr("Норма"), .green)
            case .fair: return (tr("Тёплый"), .yellow)
            case .serious: return (tr("Горячий"), .orange)
            default: return (tr("Критический"), .red)
            }
        }()
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                Card(tr("Процессор")) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int(m.cpu))%").font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(tr("Сегодня в среднем %ld%%", Int(today.avg))); Text(tr("Пик за сегодня %ld%%", Int(today.peak)))
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    Chart(m.history) { s in
                        AreaMark(x: .value("t", s.id), y: .value("CPU", s.cpu))
                            .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("t", s.id), y: .value("CPU", s.cpu)).foregroundStyle(.blue)
                    }
                    .chartYScale(domain: 0...100).chartXAxis(.hidden).frame(height: 120)
                }
                Card(tr("Нагрев Mac")) {
                    HStack(spacing: 10) {
                        Circle().fill(heatColor.gradient).frame(width: 14, height: 14)
                        Text(heat).font(.title2.weight(.semibold))
                    }
                    Text(tr("Включён: %@", fmt(ProcessInfo.processInfo.systemUptime))).font(.callout).foregroundStyle(.secondary)
                    if m.fans.isEmpty {
                        Text(tr("Вентиляторов нет или этот Mac не отдаёт их данные.")).font(.caption).foregroundStyle(.tertiary)
                    } else {
                        Text(m.fans.map { String(format: tr("%.0f об/мин"), $0.actual) }.joined(separator: " · "))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }.frame(width: 250)
            }
            Card(tr("Температуры")) {
                if m.sensors.isEmpty {
                    Text(tr("Датчики загружаются или недоступны на этом Mac.")).foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                        ForEach(Thermal.groups(m.sensors)) { TempTile(g: $0) }
                    }
                    if let at = m.sensorsAt {
                        HStack(spacing: 4) { Text(tr("Обновлено в")); Text(at, style: .time) }
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    DisclosureGroup(tr("Все датчики (%ld)", m.sensors.count)) {
                        VStack(spacing: 4) {
                            ForEach(m.sensors) { s in
                                HStack {
                                    Circle().fill(s.group.tint(s.value)).frame(width: 7, height: 7)
                                    Text(s.name).lineLimit(1); Spacer()
                                    Text(String(format: "%.1f °C", s.value)).foregroundStyle(.secondary)
                                }.font(.caption).monospacedDigit()
                            }
                        }.padding(.top, 6)
                    }
                }
            }
            FansCard(fans: m.fans)
            HStack(alignment: .top, spacing: 16) {
                Card(tr("Память")) {
                    Text(bytes(m.memUsed)).font(.title2.weight(.semibold))
                    ProgressView(value: m.memUsed, total: max(m.memTotal, 1)).tint(.purple)
                    Text(tr("из %@", bytes(m.memTotal))).font(.caption).foregroundStyle(.secondary)
                }
                Card(tr("Диск")) {
                    Text("\(bytes(m.diskTotal - m.diskFree))").font(.title2.weight(.semibold))
                    ProgressView(value: m.diskTotal - m.diskFree, total: max(m.diskTotal, 1)).tint(.orange)
                    Text(tr("свободно %@", bytes(m.diskFree))).font(.caption).foregroundStyle(.secondary)
                }
                Card(tr("Сеть")) {
                    Label(tr("%@/с", bytes(m.down)), systemImage: "arrow.down.circle.fill").foregroundStyle(.green)
                    Label(tr("%@/с", bytes(m.up)), systemImage: "arrow.up.circle.fill").foregroundStyle(.blue)
                }
            }
            Card(tr("Батарея")) {
                if let b = m.battery {
                    HStack(spacing: 16) {
                        Image(systemName: b.charging ? "battery.100percent.bolt" : "battery.75percent").font(.title)
                        Text("\(b.percent)%").font(.title2.weight(.semibold))
                        Spacer()
                        if let c = b.tempC { Text(String(format: "%.1f °C", c)) }
                        if let c = b.cycles { Text(tr("%ld циклов", c)) }
                        if let h = b.health { Text(tr("Здоровье %ld%%", h)) }
                    }.foregroundStyle(.secondary)
                } else { Text(tr("Батареи нет")).foregroundStyle(.secondary) }
            }
            Card(tr("Процессы по нагрузке")) {
                ForEach(m.procs) { p in
                    HStack {
                        Text(p.name).lineLimit(1); Spacer()
                        Text(String(format: "%.1f%%", p.cpu)).frame(width: 70, alignment: .trailing)
                        Text(String(format: tr("%.0f МБ"), p.mb)).frame(width: 90, alignment: .trailing).foregroundStyle(.secondary)
                    }.font(.callout).monospacedDigit()
                }
                if m.procs.isEmpty { Text(tr("Загрузка…")).foregroundStyle(.secondary) }
            }
        }
        .onAppear { m.start() }
        .onDisappear { m.stop() }
    }
}
