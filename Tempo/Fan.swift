import SwiftUI
import IOKit
import Darwin

// MARK: - Данные

struct FanInfo: Identifiable {
    let id: Int
    var actual: Double      // текущие обороты
    var min: Double         // минимум, который допускает Mac
    var max: Double         // максимум
    var target: Double      // цель, которую сейчас держит система
    var manual: Bool        // включён ручной режим
}

private func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }

// MARK: - SMC (контроллер вентиляторов Mac, чтение работает без прав, запись только от root)

final class SMC {
    private struct KeyInfo { let size: Int; let type: UInt32 }

    private var conn: io_connect_t = 0
    private var cache: [UInt32: KeyInfo] = [:]
    /// Последняя ошибка SMC: нужна для диагностики.
    private(set) var lastError = ""

    // Структура SMCKeyData_t занимает 80 байт. Поля читаем и пишем по смещениям,
    // чтобы не зависеть от того, как Swift раскладывает структуры.
    private enum Off {
        static let size = 80
        static let key = 0, dataSize = 28, dataType = 32, result = 40, command = 42, bytes = 48
    }

    init?() {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }
    deinit { if conn != 0 { IOServiceClose(conn) } }

    private func put32(_ b: inout [UInt8], _ off: Int, _ v: UInt32) {
        for i in 0..<4 { b[off + i] = UInt8((v >> (8 * UInt32(i))) & 0xff) }   // порядок байт процессора (little-endian)
    }
    private func get32(_ b: [UInt8], _ off: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { $0 | (UInt32(b[off + $1]) << (8 * UInt32($1))) }
    }

    private func call(_ buf: inout [UInt8]) -> Bool {
        var out = [UInt8](repeating: 0, count: Off.size)
        var outSize = Off.size
        let r = buf.withUnsafeBytes { i in
            out.withUnsafeMutableBytes { o in
                IOConnectCallStructMethod(conn, 2, i.baseAddress, Off.size, o.baseAddress, &outSize)
            }
        }
        guard r == kIOReturnSuccess else { lastError = String(format: "IOKit 0x%08x", UInt32(bitPattern: r)); return false }
        buf = out
        if out[Off.result] != 0 { lastError = String(format: "SMC 0x%02x", out[Off.result]); return false }
        return true
    }

    private func keyInfo(_ key: String) -> KeyInfo? {
        let k = fourCC(key)
        if let c = cache[k] { return c }
        var b = [UInt8](repeating: 0, count: Off.size)
        put32(&b, Off.key, k); b[Off.command] = 9          // 9 = узнать тип и размер ключа
        guard call(&b) else { return nil }
        let size = Int(get32(b, Off.dataSize))
        guard size > 0, size <= 32 else { return nil }
        let ki = KeyInfo(size: size, type: get32(b, Off.dataType))
        cache[k] = ki
        return ki
    }

    func has(_ key: String) -> Bool { keyInfo(key) != nil }

    private func read(_ key: String) -> (type: UInt32, bytes: [UInt8])? {
        guard let ki = keyInfo(key) else { return nil }
        var b = [UInt8](repeating: 0, count: Off.size)
        put32(&b, Off.key, fourCC(key)); put32(&b, Off.dataSize, UInt32(ki.size)); b[Off.command] = 5   // 5 = прочитать
        guard call(&b) else { return nil }
        return (ki.type, Array(b[Off.bytes..<(Off.bytes + ki.size)]))
    }

    func number(_ key: String) -> Double? {
        guard let r = read(key), !r.bytes.isEmpty else { return nil }
        let d = r.bytes
        switch r.type {
        case fourCC("flt ") where d.count >= 4:
            var bits: UInt32 = 0
            for i in 0..<4 { bits |= UInt32(d[i]) << (8 * UInt32(i)) }
            return Double(Float(bitPattern: bits))
        case fourCC("fpe2") where d.count >= 2: return Double((Int(d[0]) << 8) | Int(d[1])) / 4
        case fourCC("ui8 "): return Double(d[0])
        case fourCC("ui16") where d.count >= 2: return Double((Int(d[0]) << 8) | Int(d[1]))
        case fourCC("ui32") where d.count >= 4: return Double((Int(d[0]) << 24) | (Int(d[1]) << 16) | (Int(d[2]) << 8) | Int(d[3]))
        default: return nil
        }
    }

    private func encode(_ v: Double, type: UInt32) -> [UInt8]? {
        switch type {
        case fourCC("flt "):
            let u = Float(v).bitPattern
            return [UInt8(u & 0xff), UInt8((u >> 8) & 0xff), UInt8((u >> 16) & 0xff), UInt8((u >> 24) & 0xff)]
        case fourCC("fpe2"):
            let n = UInt16(Swift.max(0, Swift.min(16383, v * 4)))
            return [UInt8(n >> 8), UInt8(n & 0xff)]
        case fourCC("ui8 "): return [UInt8(Swift.max(0, Swift.min(255, v)))]
        case fourCC("ui16"):
            let n = UInt16(Swift.max(0, Swift.min(65535, v)))
            return [UInt8(n >> 8), UInt8(n & 0xff)]
        default: return nil
        }
    }

    /// Запись. Работает только от root.
    @discardableResult
    func write(_ key: String, _ v: Double) -> Bool {
        guard let ki = keyInfo(key) else { lastError = "key \(key) not found"; return false }
        guard let bytes = encode(v, type: ki.type), bytes.count == ki.size else { lastError = "key \(key): unsupported type"; return false }
        var b = [UInt8](repeating: 0, count: Off.size)
        put32(&b, Off.key, fourCC(key)); put32(&b, Off.dataSize, UInt32(ki.size)); put32(&b, Off.dataType, ki.type)
        b[Off.command] = 6                                  // 6 = записать
        for (i, x) in bytes.enumerated() { b[Off.bytes + i] = x }
        if call(&b) { return true }
        lastError = "write \(key)=\(Int(v)): " + lastError
        return false
    }

    /// Короткий отчёт о том, что этот Mac умеет (для диагностики).
    func report() -> String {
        let mode = modeKey(0) ?? "none"
        let m = number(mode).map { String(Int($0)) } ?? "?"
        return "fans=\(fanCount()), mode key=\(mode) (now \(m)), Ftst=\(has("Ftst") ? "yes" : "no"), FS!=\(has("FS! ") ? "yes" : "no")"
    }

    // MARK: Вентиляторы

    private func modeKey(_ i: Int) -> String? {
        if has("F\(i)Md") { return "F\(i)Md" }
        if has("F\(i)md") { return "F\(i)md" }
        return nil
    }

    func fanCount() -> Int { Int(number("FNum") ?? 0) }

    func isManual(_ i: Int) -> Bool {
        if let k = modeKey(i) { return (number(k) ?? 0) == 1 }
        if let m = number("FS! ") { return Int(m) & (1 << i) != 0 }     // старые Mac на Intel
        return false
    }

    func fans() -> [FanInfo] {
        (0..<fanCount()).compactMap { i -> FanInfo? in
            guard let ac = number("F\(i)Ac") else { return nil }
            return FanInfo(id: i, actual: ac, min: number("F\(i)Mn") ?? 0, max: number("F\(i)Mx") ?? 0,
                           target: number("F\(i)Tg") ?? 0, manual: isManual(i))
        }
    }

    private func setManual(_ i: Int, _ on: Bool) -> Bool {
        if let k = modeKey(i) { return write(k, on ? 1 : 0) }
        guard let m = number("FS! ") else { return false }
        var bits = Int(m)
        if on { bits |= 1 << i } else { bits &= ~(1 << i) }
        return write("FS! ", Double(bits))
    }

    /// Ручные обороты. Значение зажимается между минимумом и максимумом самого Mac.
    func engage(_ i: Int, rpm: Double) -> Bool {
        guard let mn = number("F\(i)Mn"), let mx = number("F\(i)Mx"), mx > mn else {
            lastError = "F\(i)Mn/F\(i)Mx can't be read"; return false
        }
        let target = Swift.min(Swift.max(rpm, mn), mx)
        if !setManual(i, true) {
            let first = lastError
            // Apple Silicon: вентиляторами управляет системная служба. Флаг Ftst заставляет её отпустить их.
            let hasFtst = has("Ftst")
            let ftstOK = write("Ftst", 1)
            let ftstErr = ftstOK ? "ok" : lastError
            var ok = false
            for _ in 0..<40 {
                if setManual(i, true) { ok = true; break }
                usleep(200_000)
            }
            if !ok {
                lastError = "manual mode refused (\(first)); Ftst present=\(hasFtst) write=\(ftstErr); still refused after 8 s (\(lastError))"
                return false
            }
        }
        return write("F\(i)Tg", target)
    }

    func release(_ i: Int) { _ = setManual(i, false) }

    func releaseAll() {
        for i in 0..<fanCount() { release(i) }
        if has("Ftst") { write("Ftst", 0) }
    }
}

/// Файл с pid помощника и pid приложения, для которого он запущен: "<помощник> <приложение>".
private func readPidFile(_ path: String) -> (daemon: Int32, app: Int32)? {
    guard let s = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    let p = s.split(separator: " ").compactMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return p.count == 2 ? (p[0], p[1]) : nil
}

// MARK: - Сторона приложения

struct FanCommand: Codable { var stamp: Double; var fans: [String: Double] }

final class FanControl: ObservableObject {
    static let shared = FanControl()

    /// Ручные обороты, которые просил пользователь: номер вентилятора -> об/мин.
    @Published var manual: [Int: Double] = [:]
    @Published var error: String?
    @Published var starting = false
    @Published var diagnostics = ""
    private(set) var requestedAt = Date.distantPast
    private var launchError: String?

    private let smc = SMC()
    private let lock = NSLock()
    private let uid = getuid()
    private let cmdURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tempo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("fan-command.json")
    }()
    private var pidPath: String { "/var/run/tempo-fan-\(uid).pid" }
    private var statusPath: String { "/var/run/tempo-fan-\(uid).status" }
    private var logPath: String { "/var/log/tempo-fan-\(uid).log" }

    init() {
        // Начинаем всегда с автоматического режима, даже если прошлый запуск закрылся аварийно.
        writeCommand([:])
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.writeCommand([:])
        }
    }

    /// Чтение оборотов (без прав администратора). Вызывается не с главного потока.
    func readFans() -> [FanInfo] {
        lock.lock()
        let f = smc?.fans() ?? []
        let report = smc?.report() ?? "SMC is not available"
        lock.unlock()
        let d = diagnosticsText(report)
        DispatchQueue.main.async { [weak self] in
            if let self, self.diagnostics != d { self.diagnostics = d }
        }
        return f
    }

    private func diagnosticsText(_ report: String) -> String {
        let alive = helperAlive()
        var l = ["Mac: " + report, "helper: " + (alive ? "running" : "not running")]
        if let s = try? String(contentsOfFile: statusPath, encoding: .utf8), !s.isEmpty { l.append(s) }
        if !alive, let t = try? String(contentsOfFile: logPath, encoding: .utf8), !t.isEmpty { l.append("log: " + String(t.suffix(600))) }
        return l.joined(separator: "\n")
    }

    private func writeCommand(_ fans: [Int: Double]) {
        let cmd = FanCommand(stamp: Date().timeIntervalSince1970, fans: Dictionary(uniqueKeysWithValues: fans.map { (String($0.key), $0.value) }))
        guard let data = try? JSONEncoder().encode(cmd) else { return }
        try? data.write(to: cmdURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cmdURL.path)
    }

    private func helperAlive() -> Bool {
        // Помощник должен быть запущен именно для этого экземпляра приложения.
        guard let r = readPidFile(pidPath), r.app == getpid(), r.daemon > 1 else { return false }
        return kill(r.daemon, 0) == 0 || errno == EPERM
    }

    private func shq(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Запускает помощника с правами администратора (macOS спросит пароль один раз за сессию).
    /// Помощник — этот же исполняемый файл с флагом --fan-daemon. Он живёт, пока жив Tempo, и сам возвращает авто-режим.
    private func ensureHelper(_ done: @escaping (Bool) -> Void) {
        if helperAlive() { done(true); return }
        guard let exe = Bundle.main.executablePath else { done(false); return }
        let sh = "\(shq(exe)) --fan-daemon \(getpid()) \(shq(cmdURL.path)) \(uid) </dev/null >\(shq(logPath)) 2>&1 &"
        let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let script = "do shell script \"\(esc(sh))\" with administrator privileges with prompt \"\(esc(tr("Tempo нужны права администратора, чтобы менять обороты вентиляторов.")))\""
        starting = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var err: NSDictionary?
            _ = NSAppleScript(source: script)?.executeAndReturnError(&err)
            var alive = false
            if err == nil {
                for _ in 0..<50 { if self?.helperAlive() == true { alive = true; break }; usleep(200_000) }
            }
            let ok = alive
            let scriptError = err.map { ($0["NSAppleScriptErrorMessage"] as? String) ?? "\($0)" }
            DispatchQueue.main.async {
                self?.starting = false
                self?.launchError = scriptError
                done(ok)
            }
        }
    }

    func set(_ fan: FanInfo, rpm: Double) {
        let v = Swift.min(Swift.max(rpm, fan.min), fan.max)
        var merged = manual; merged[fan.id] = v
        let next = merged
        ensureHelper { [weak self] ok in
            guard let self else { return }
            if ok {
                self.error = nil
                self.manual = next
                self.requestedAt = Date()
                self.writeCommand(next)
            } else {
                if let e = self.launchError {
                    self.error = tr("Не удалось получить права администратора. Обороты остаются автоматическими.") + " (" + e + ")"
                } else {
                    self.error = tr("Помощник не запустился. Подробности в диагностике ниже.")
                }
            }
        }
    }

    func auto(_ id: Int) {
        manual[id] = nil
        writeCommand(manual)
    }

    func autoAll() {
        manual = [:]
        error = nil
        writeCommand([:])
    }
}

// MARK: - Помощник с правами root

enum FanDaemon {
    private static let maxSafeTemp = 95.0

    /// Аргументы: --fan-daemon <pid приложения> <файл команд> <uid пользователя>
    static func run(_ args: [String]) -> Never {
        guard getuid() == 0, args.count >= 5, let appPid = Int32(args[2]), let uid = UInt32(args[4]), let smc = SMC() else { exit(1) }
        let cmdPath = args[3]
        let pidPath = "/var/run/tempo-fan-\(uid).pid"
        let statusPath = "/var/run/tempo-fan-\(uid).status"

        var lines: [String] = []
        let stamp = DateFormatter(); stamp.dateFormat = "HH:mm:ss"
        func note(_ s: String) {
            lines.append(stamp.string(from: Date()) + " " + s)
            if lines.count > 8 { lines.removeFirst() }
            try? lines.joined(separator: "\n").write(toFile: statusPath, atomically: true, encoding: .utf8)
        }
        func exePath(_ pid: Int32) -> String? {
            var buf = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
        }

        // Остался помощник от прошлого запуска Tempo: просим его выйти (он вернёт авто-режим) и берём управление на себя.
        if let old = readPidFile(pidPath), old.daemon > 1, old.daemon != getpid(), kill(old.daemon, 0) == 0,
           exePath(old.daemon) == exePath(getpid()) {
            if old.app == appPid { exit(0) }          // уже работает для этого приложения
            kill(old.daemon, SIGTERM)
            for _ in 0..<30 { if kill(old.daemon, 0) != 0 { break }; usleep(100_000) }
        }
        try? "\(getpid()) \(appPid)".write(toFile: pidPath, atomically: true, encoding: .utf8)
        note("started: " + smc.report())

        var applied: [Int: Double] = [:]
        var trippedStamp: Double?
        var retryAt = Date.distantPast
        var tick = 0

        func shutdown() -> Never {
            smc.releaseAll()
            note("stopped, fans returned to auto")
            unlink(pidPath)
            exit(0)
        }
        signal(SIGHUP, SIG_IGN)   // запущены без терминала, но на всякий случай не завершаемся по SIGHUP
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { shutdown() }
            src.resume()
            signalSources.append(src)
        }

        func command() -> FanCommand? {
            let url = URL(fileURLWithPath: cmdPath)
            // Файл должен принадлежать пользователю, который запустил Tempo.
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: cmdPath),
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == uid,
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(FanCommand.self, from: data)
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.5, repeating: 2, leeway: .milliseconds(500))
        timer.setEventHandler {
            tick += 1
            // Tempo закрыт или упал: вернуть авто-режим и выйти.
            if kill(appPid, 0) != 0 && errno == ESRCH { shutdown() }

            let cmd = command()
            var wanted: [Int: Double] = [:]
            if let cmd, cmd.stamp != trippedStamp {
                for (k, v) in cmd.fans { if let i = Int(k) { wanted[i] = v } }
            }

            // Защита от перегрева: при 95 °C и выше возвращаем авто-режим и ждём новой команды.
            if !applied.isEmpty, tick % 3 == 0 {
                let hot = Thermal.read().filter { $0.group == .cpu || $0.group == .gpu }.map(\.value).max() ?? 0
                if hot >= maxSafeTemp {
                    smc.releaseAll()
                    applied = [:]
                    trippedStamp = cmd?.stamp
                    note(String(format: "safety: %.0f °C, fans returned to auto", hot))
                    return
                }
            }

            // Вернуть авто там, где ручной режим больше не просят.
            let hadManual = !applied.isEmpty
            for i in Array(applied.keys) where wanted[i] == nil { smc.release(i); applied[i] = nil }
            if hadManual && applied.isEmpty && smc.has("Ftst") { smc.write("Ftst", 0) }

            // Применить или подтвердить ручные обороты (система может сама вернуть авто).
            if Date() >= retryAt {
                for (i, rpm) in wanted where applied[i] != rpm || !smc.isManual(i) {
                    if smc.engage(i, rpm: rpm) {
                        applied[i] = rpm
                        note("fan \(i) set to \(Int(rpm)) rpm: ok")
                    } else {
                        retryAt = Date().addingTimeInterval(20)
                        note("fan \(i) \(Int(rpm)) rpm FAILED: " + smc.lastError)
                    }
                }
            }
        }
        timer.resume()
        dispatchMain()
    }

    private static var signalSources: [DispatchSourceSignal] = []
}

// MARK: - Интерфейс

struct FanRow: View {
    let f: FanInfo
    @ObservedObject private var fc = FanControl.shared
    @State private var value = 0.0

    private var isManual: Bool { fc.manual[f.id] != nil }
    private var canControl: Bool { f.max > f.min }

    var body: some View {
        let lost = isManual && !f.manual && Date().timeIntervalSince(fc.requestedAt) > 10
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "fan").font(.title3).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Вентилятор %ld", f.id + 1)).font(.callout.weight(.medium))
                    Text(String(format: tr("от %.0f до %.0f об/мин"), f.min, f.max)).font(.caption).foregroundStyle(.tertiary)
                }
                Spacer()
                Text(String(format: tr("%.0f об/мин"), f.actual)).font(.title3.weight(.semibold)).monospacedDigit()
                if canControl {
                    Picker("", selection: Binding(get: { isManual }, set: { on in
                        if on { fc.set(f, rpm: value) } else { fc.auto(f.id) }
                    })) {
                        Text(tr("Авто")).tag(false)
                        Text(tr("Вручную")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 160).disabled(fc.starting)
                }
            }
            if isManual && canControl {
                HStack(spacing: 10) {
                    Text(String(format: "%.0f", f.min)).font(.caption2).foregroundStyle(.tertiary)
                    Slider(value: $value, in: f.min...f.max, step: 50, onEditingChanged: { editing in
                        if !editing { fc.set(f, rpm: value) }
                    })
                    Text(String(format: "%.0f", f.max)).font(.caption2).foregroundStyle(.tertiary)
                    Text(String(format: tr("%.0f об/мин"), value)).font(.callout).monospacedDigit().frame(width: 100, alignment: .trailing)
                }
            }
            if lost {
                Text(tr("Mac вернул автоматический режим. Это защита от перегрева или решение системы.")).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear { value = Swift.min(Swift.max(fc.manual[f.id] ?? f.actual, f.min), f.max) }
    }
}

struct FansCard: View {
    let fans: [FanInfo]
    @ObservedObject private var fc = FanControl.shared

    var body: some View {
        Card(tr("Вентиляторы")) {
            if fans.isEmpty {
                Text(tr("Вентиляторов нет или этот Mac не отдаёт их данные.")).foregroundStyle(.secondary)
            } else {
                ForEach(fans) { FanRow(f: $0) }
                if let e = fc.error { Text(e).font(.caption).foregroundStyle(.red) }
                DisclosureGroup(tr("Диагностика")) {
                    Text(fc.diagnostics).font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }.font(.caption)
                HStack {
                    Text(tr("Ручные обороты ниже тех, что выбирает macOS, могут перегреть Mac. Tempo вернёт автоматический режим при 95 °C и при выходе из приложения."))
                        .font(.caption).foregroundStyle(.tertiary)
                    Spacer(minLength: 12)
                    if !fc.manual.isEmpty {
                        Button(tr("Всё в авто")) { fc.autoAll() }
                    }
                }
            }
        }
    }
}
