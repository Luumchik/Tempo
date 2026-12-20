import AppKit
import Combine
import SwiftUI

struct AppStat: Identifiable { let id: String; let secs: Double }
struct AppRef: Identifiable { let id: String; let name: String }
struct CatSlice: Identifiable { let cat: Category; let secs: Double; var id: Category { cat } }
struct HourPoint: Identifiable { let hour: Int; let kind: Productivity; let minutes: Double
    var id: String { "\(hour)-\(kind.rawValue)" } }
struct DayPoint: Identifiable { let day: Date; let kind: Productivity; let hours: Double
    var id: String { "\(day.timeIntervalSince1970)-\(kind.rawValue)" } }

final class Tracker: ObservableObject {
    struct Store: Codable {
        var days: [String: [String: Double]] = [:]   // день -> bundleID -> секунды
        var hourly: [String: [Double]] = [:]          // день -> 24 часа × 3 типа
        var names: [String: String] = [:]
        var overrides: [String: Category] = [:]
        var goalMinutes = 360
        var idleMinutes = 2
        var cpu: [String: [Double]]? = nil            // день -> [сумма, замеров, пик]

        // Автоопределение категорий
        var lang = "ru"                               // ru, en или system
        var autoClassify = true
        var auto: [String: Category] = [:]            // bundleID -> категория, выбранная автоматически
        var kinds: [String: String] = [:]             // bundleID -> категория App Store из Info.plist
        var votes: [String: [String: Int]] = [:]      // категория App Store -> твои исправления

        // Блокировка
        var blocked: [String] = []
        var blockAlways = false
        var blockDistracting = false
        var blockQuit = false                         // false — прятать, true — закрывать
        var focusEnd = 0.0                            // unix-время конца фокус-сессии, 0 — нет сессии
        var blockedCount: [String: Int] = [:]         // день -> сколько раз остановили

        init() {}

        enum CodingKeys: String, CodingKey {
            case days, hourly, names, overrides, goalMinutes, idleMinutes, cpu
            case lang, autoClassify, auto, kinds, votes
            case blocked, blockAlways, blockDistracting, blockQuit, focusEnd, blockedCount
        }

        // Все поля читаем через decodeIfPresent: файл от старой версии открывается без потерь.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            days = try c.decodeIfPresent([String: [String: Double]].self, forKey: .days) ?? [:]
            hourly = try c.decodeIfPresent([String: [Double]].self, forKey: .hourly) ?? [:]
            names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
            overrides = try c.decodeIfPresent([String: Category].self, forKey: .overrides) ?? [:]
            goalMinutes = try c.decodeIfPresent(Int.self, forKey: .goalMinutes) ?? 360
            idleMinutes = try c.decodeIfPresent(Int.self, forKey: .idleMinutes) ?? 2
            cpu = try c.decodeIfPresent([String: [Double]].self, forKey: .cpu)
            lang = try c.decodeIfPresent(String.self, forKey: .lang) ?? "ru"
            autoClassify = try c.decodeIfPresent(Bool.self, forKey: .autoClassify) ?? true
            auto = try c.decodeIfPresent([String: Category].self, forKey: .auto) ?? [:]
            kinds = try c.decodeIfPresent([String: String].self, forKey: .kinds) ?? [:]
            votes = try c.decodeIfPresent([String: [String: Int]].self, forKey: .votes) ?? [:]
            blocked = try c.decodeIfPresent([String].self, forKey: .blocked) ?? []
            blockAlways = try c.decodeIfPresent(Bool.self, forKey: .blockAlways) ?? false
            blockDistracting = try c.decodeIfPresent(Bool.self, forKey: .blockDistracting) ?? false
            blockQuit = try c.decodeIfPresent(Bool.self, forKey: .blockQuit) ?? false
            focusEnd = try c.decodeIfPresent(Double.self, forKey: .focusEnd) ?? 0
            blockedCount = try c.decodeIfPresent([String: Int].self, forKey: .blockedCount) ?? [:]
        }
    }

    @Published private(set) var store = Store()
    private var currentID: String?
    private var lastTick = Date()
    private var paused = false
    private var lastTicks = Sys.cpuTicks()
    private var lastCPUSample = Date()
    private var timer: Timer?
    private var focusTimer: Timer?
    private var dirty = false

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func key(_ d: Date) -> String { dayFmt.string(from: d) }
    static func date(_ k: String) -> Date { dayFmt.date(from: k) ?? Date() }

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tempo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data-v2.json")
    }()

    // MARK: - Запуск

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(Store.self, from: data) { store = saved }
        Lang.apply(store.lang)
        refreshAuto()
        resumeFocus()
        remember(NSWorkspace.shared.frontmostApplication)

        // Всё построено на событиях системы: между ними приложение спит.
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self else { return }
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self.account(Date())
            if self.enforce(app) { return }
            self.remember(app)
        }
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, self.store.blockQuit else { return }
            _ = self.enforce(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.pause() }
        }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.resume() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.account(Date()); self?.flush()
        }
        scheduleTimer()
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        currentID = id
        if store.names[id] == nil { store.names[id] = app?.localizedName ?? id }
        if store.autoClassify { learnApp(id) }
    }

    // MARK: - Экономный учёт времени

    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Раз в минуту (при низком заряде или простое — реже) с большим допуском, чтобы система объединяла пробуждения.
    private func scheduleTimer() {
        timer?.invalidate()
        let pi = ProcessInfo.processInfo
        let away = idleSeconds() > Double(store.idleMinutes * 60)
        let slow = pi.isLowPowerModeEnabled || pi.thermalState == .serious || pi.thermalState == .critical
        let interval: TimeInterval = (slow || away) ? 180 : 60
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in self?.periodic() }
        t.tolerance = interval * 0.5
        timer = t
    }

    private func periodic() {
        let now = Date()
        account(now); sampleCPU(now); flush()
        scheduleTimer()
    }

    private func pause() {
        account(Date())
        paused = true
        timer?.invalidate(); timer = nil
        flush()
    }

    private func resume() {
        paused = false
        lastTick = Date(); lastCPUSample = Date(); lastTicks = Sys.cpuTicks()
        scheduleTimer()
    }

    /// Записывает активное время с прошлой отметки на текущее приложение.
    private func account(_ now: Date) {
        let raw = now.timeIntervalSince(lastTick)
        lastTick = now
        guard !paused, raw > 0, let id = currentID else { return }
        let dt = min(raw, 240)
        let limit = Double(store.idleMinutes * 60)
        // Если пользователь ушёл, засчитываем только время до порога простоя.
        let active = max(0, min(dt, dt - idleSeconds() + limit))
        guard active > 0 else { return }
        let k = Self.key(now), h = Calendar.current.component(.hour, from: now)
        store.days[k, default: [:]][id, default: 0] += active
        var arr = store.hourly[k] ?? Array(repeating: 0, count: 72)
        arr[h * 3 + category(id).kind.rawValue] += active
        store.hourly[k] = arr
        dirty = true
    }

    private func sampleCPU(_ now: Date) {
        let ticks = Sys.cpuTicks(), load = Sys.cpuLoad(lastTicks, ticks)
        let gap = now.timeIntervalSince(lastCPUSample)
        lastTicks = ticks; lastCPUSample = now
        guard gap < 600 else { return }
        var c = store.cpu?[Self.key(now)] ?? [0, 0, 0]
        c[0] += load; c[1] += 1; c[2] = max(c[2], load)
        if store.cpu == nil { store.cpu = [:] }
        store.cpu?[Self.key(now)] = c
        dirty = true
    }

    /// Пишем на диск только если что-то изменилось, и не на каждое событие.
    private func flush() {
        guard dirty else { return }
        dirty = false
        guard let data = try? JSONEncoder().encode(store) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - Запросы

    var todayKey: String { Self.key(Date()) }
    var total: Double { (store.days[todayKey] ?? [:]).values.reduce(0, +) }
    var productiveToday: Double { kindSeconds(todayKey)[.productive] ?? 0 }
    var cpuToday: (avg: Double, peak: Double) {
        let c = store.cpu?[todayKey] ?? [0, 0, 0]
        return (c[1] > 0 ? c[0] / c[1] : 0, c[2])
    }
    var menuTitle: String { let m = Int(total) / 60; return String(format: "%d:%02d", m / 60, m % 60) }

    func category(_ id: String) -> Category {
        if let c = store.overrides[id] { return c }
        if let c = Defaults.known(id) { return c }
        if store.autoClassify, let c = store.auto[id] { return c }
        return .other
    }
    func name(_ id: String) -> String { store.names[id] ?? id }

    func setLang(_ code: String) {
        store.lang = code
        Lang.apply(code)
        dirty = true; flush()
    }
    var dataFolder: URL { fileURL.deletingLastPathComponent() }

    func bind<T>(_ kp: WritableKeyPath<Store, T>) -> Binding<T> {
        Binding(get: { self.store[keyPath: kp] }, set: { self.store[keyPath: kp] = $0; self.dirty = true; self.flush() })
    }

    func keys(_ n: Int) -> [String] {
        (0..<n).reversed().map { Self.key(Calendar.current.date(byAdding: .day, value: -$0, to: Date())!) }
    }
    func kindSeconds(_ k: String) -> [Productivity: Double] {
        var r = [Productivity: Double]()
        for (id, s) in store.days[k] ?? [:] { r[category(id).kind, default: 0] += s }
        return r
    }
    func apps(_ n: Int) -> [AppStat] {
        var d = [String: Double]()
        for k in keys(n) { for (id, s) in store.days[k] ?? [:] { d[id, default: 0] += s } }
        return d.map { AppStat(id: $0.key, secs: $0.value) }.sorted { $0.secs > $1.secs }
    }
    func categories(_ n: Int) -> [CatSlice] {
        var d = [Category: Double]()
        for a in apps(n) { d[category(a.id), default: 0] += a.secs }
        return Category.allCases.compactMap { c in d[c].map { CatSlice(cat: c, secs: $0) } }
    }
    func hourPoints() -> [HourPoint] {
        let a = store.hourly[todayKey] ?? Array(repeating: 0, count: 72)
        return (0..<24).flatMap { h in
            Productivity.allCases.map { HourPoint(hour: h, kind: $0, minutes: a[h * 3 + $0.rawValue] / 60) }
        }
    }
    func series(_ n: Int) -> [DayPoint] {
        keys(n).flatMap { k -> [DayPoint] in
            let ks = kindSeconds(k)
            return Productivity.allCases.map { DayPoint(day: Self.date(k), kind: $0, hours: (ks[$0] ?? 0) / 3600) }
        }
    }
    func streak() -> Int {
        var n = 0
        for off in 0..<365 {
            let d = Calendar.current.date(byAdding: .day, value: -off, to: Date())!
            if (kindSeconds(Self.key(d))[.productive] ?? 0) >= Double(store.goalMinutes * 60) { n += 1 }
            else if off > 0 { break }
        }
        return n
    }

    func exportCSV() {
        var s = "date,bundle_id,app,category,minutes\n"
        for k in store.days.keys.sorted() {
            for (id, v) in store.days[k] ?? [:] {
                s += "\(k),\(id),\"\(name(id))\",\(category(id).title),\(String(format: "%.1f", v / 60))\n"
            }
        }
        let p = NSSavePanel(); p.nameFieldStringValue = "tempo.csv"
        if p.runModal() == .OK, let u = p.url { try? s.write(to: u, atomically: true, encoding: .utf8) }
    }

    // MARK: - Автоопределение: продуктивно или отвлекает

    /// Ручная категория. Заодно Tempo запоминает, как ты относишь приложения этого типа в App Store.
    func setCategory(_ id: String, _ c: Category) {
        store.overrides[id] = c
        if Defaults.known(id) == nil, let k = store.kinds[id], !k.isEmpty {
            store.votes[k, default: [:]][c.rawValue, default: 0] += 1
            reclassifyAuto()
        }
        dirty = true; flush()
    }

    func clearOverride(_ id: String) {
        store.overrides[id] = nil
        dirty = true; flush()
    }

    func isAuto(_ id: String) -> Bool {
        guard store.autoClassify, store.overrides[id] == nil, Defaults.known(id) == nil,
              let c = store.auto[id] else { return false }
        return c != .other
    }

    /// Проходит по всем уже известным приложениям (один раз, результат кешируется).
    func refreshAuto() {
        guard store.autoClassify else { return }
        for id in store.names.keys { learnApp(id) }
        flush()
    }

    func resetAuto() {
        store.auto = [:]; store.kinds = [:]; store.votes = [:]
        dirty = true
        refreshAuto()
    }

    private func learnApp(_ id: String) {
        guard store.auto[id] == nil, store.overrides[id] == nil, Defaults.known(id) == nil else { return }
        var kind = ""
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let b = Bundle(url: u) {
            kind = (b.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String) ?? ""
        }
        store.kinds[id] = kind
        store.auto[id] = classifyAuto(id, kind: kind)
        dirty = true
    }

    private func classifyAuto(_ id: String, kind: String) -> Category {
        // 1. Чему ты уже учил Tempo: минимум два совпадающих исправления для этого типа приложений.
        if !kind.isEmpty, let v = store.votes[kind] {
            let s = v.sorted { $0.value > $1.value }
            if let top = s.first, top.value >= 2, s.count == 1 || top.value > s[1].value,
               let c = Category(rawValue: top.key) { return c }
        }
        // 2. Известные названия, 3. категория App Store.
        if let c = AutoClass.byName(id, store.names[id] ?? "") { return c }
        if !kind.isEmpty, let c = AutoClass.byStoreCategory(kind) { return c }
        return .other
    }

    private func reclassifyAuto() {
        for id in Array(store.auto.keys) { store.auto[id] = classifyAuto(id, kind: store.kinds[id] ?? "") }
    }

    // MARK: - Блокировка приложений

    private static let protectedIDs: Set<String> = [
        "com.apple.finder", "com.apple.systempreferences", "com.apple.ActivityMonitor",
        "com.apple.dock", "com.apple.loginwindow", "com.apple.SecurityAgent"
    ]
    /// Эти приложения заблокировать нельзя, чтобы не потерять управление Mac.
    static func isProtected(_ id: String) -> Bool { id == Bundle.main.bundleIdentifier || protectedIDs.contains(id) }

    var focusEndDate: Date? {
        store.focusEnd > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: store.focusEnd) : nil
    }
    var blockingActive: Bool { store.blockAlways || focusEndDate != nil }
    var blockedToday: Int { store.blockedCount[todayKey] ?? 0 }

    func isBlocked(_ id: String) -> Bool {
        guard blockingActive, !Self.isProtected(id) else { return false }
        if store.blocked.contains(id) { return true }
        return store.blockDistracting && category(id).kind == .distracting
    }

    /// Возвращает true, если приложение заблокировано (и мы его спрятали или закрыли).
    @discardableResult
    private func enforce(_ app: NSRunningApplication?) -> Bool {
        guard let app, app.activationPolicy == .regular, let id = app.bundleIdentifier, isBlocked(id) else { return false }
        if store.blockQuit { app.terminate() } else { app.hide() }
        store.blockedCount[todayKey, default: 0] += 1
        dirty = true
        return true
    }

    /// Убирает уже запущенные заблокированные приложения (при старте сессии или смене правил).
    func sweep() {
        guard blockingActive else { return }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, isBlocked(id) else { continue }
            if store.blockQuit { app.terminate() } else if !app.isHidden { app.hide() }
        }
    }

    func startFocus(_ minutes: Int) {
        store.focusEnd = Date().timeIntervalSince1970 + Double(minutes * 60)
        dirty = true; flush()
        scheduleFocusEnd()
        sweep()
    }

    func stopFocus() {
        let wasActive = focusEndDate != nil
        store.focusEnd = 0
        focusTimer?.invalidate(); focusTimer = nil
        dirty = true; flush()
        if wasActive { NSSound(named: "Glass")?.play() }
    }

    private func resumeFocus() {
        if focusEndDate != nil { scheduleFocusEnd() } else if store.focusEnd != 0 { store.focusEnd = 0 }
    }

    /// Один таймер на конец сессии, без опроса.
    private func scheduleFocusEnd() {
        focusTimer?.invalidate()
        guard let end = focusEndDate else { return }
        let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.stopFocus() }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        focusTimer = t
    }

    func addBlocked(_ id: String, name: String? = nil) {
        guard !Self.isProtected(id), !store.blocked.contains(id) else { return }
        store.blocked.append(id)
        if let name, store.names[id] == nil { store.names[id] = name }
        if store.autoClassify { learnApp(id) }
        dirty = true; flush()
        sweep()
    }

    func removeBlocked(_ id: String) {
        store.blocked.removeAll { $0 == id }
        dirty = true; flush()
    }

    func addApp(at url: URL) {
        guard let b = Bundle(url: url), let id = b.bundleIdentifier else { return }
        let name = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (b.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        addBlocked(id, name: name)
    }

    /// Приложения, которые можно добавить в список: виденные Tempo и запущенные сейчас.
    func candidates() -> [AppRef] {
        var d = store.names
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            if let id = a.bundleIdentifier, d[id] == nil { d[id] = a.localizedName ?? id }
        }
        let blocked = Set(store.blocked)
        return d.filter { !blocked.contains($0.key) && !Self.isProtected($0.key) }
            .map { AppRef(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Что отвлекало больше всего за неделю и ещё не в списке блокировки.
    func suggestions() -> [AppStat] {
        let blocked = Set(store.blocked)
        let list = apps(7).filter { category($0.id).kind == .distracting && !blocked.contains($0.id) && !Self.isProtected($0.id) }
        return Array(list.prefix(5))
    }
}
