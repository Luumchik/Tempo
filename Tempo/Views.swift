import SwiftUI
import Charts
import ServiceManagement

func fmt(_ s: Double) -> String {
    let m = Int(s) / 60
    return m >= 60 ? tr("%ld ч %ld мин", m / 60, m % 60) : tr("%ld мин", m)
}

func appIcon(_ id: String) -> NSImage {
    if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return NSWorkspace.shared.icon(forFile: u.path) }
    return NSImage(named: NSImage.applicationIconName) ?? NSImage()
}

struct Card<C: View>: View {
    let title: String?
    let content: C
    init(_ title: String? = nil, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Text(title).font(.system(size: 15, weight: .semibold, design: .rounded)) }
            content
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .glass()
    }
}

struct StatCard: View {
    var icon = "circle.fill"
    var tint = Color.blue
    let title: String, value: String
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: icon).font(.system(size: 62, weight: .bold)).foregroundStyle(tint.opacity(0.13))
                .rotationEffect(.degrees(-8)).offset(x: 14, y: -8)
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: tint.opacity(0.45), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .glass()
        .hoverLift()
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case overview = "Обзор", apps = "Приложения", focus = "Фокус", history = "История", system = "Система", settings = "Настройки"
    var id: String { rawValue }
    var title: String { tr(rawValue) }
    var icon: String {
        switch self {
        case .overview: return "chart.pie.fill"
        case .apps: return "square.grid.2x2.fill"
        case .focus: return "lock.shield.fill"
        case .history: return "calendar"
        case .system: return "cpu.fill"
        case .settings: return "gearshape.fill"
        }
    }
    var tint: Color {
        switch self {
        case .overview: return Theme.blue
        case .apps: return Theme.violet
        case .focus: return .orange
        case .history: return .green
        case .system: return Theme.pink
        case .settings: return .gray
        }
    }
}

struct PageHeader: View {
    let tab: Tab
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: tab.icon).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(tab.tint.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .shadow(color: tab.tint.opacity(0.45), radius: 10, y: 5)
            Text(tab.title).font(.system(size: 30, weight: .bold, design: .rounded))
            Spacer()
        }
    }
}

struct SidebarItem: View {
    let item: Tab
    let selected: Bool
    let ns: Namespace.ID
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: item.icon).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Color.white : item.tint)
                    .frame(width: 28, height: 28)
                    .background(selected ? AnyShapeStyle(item.tint.gradient) : AnyShapeStyle(item.tint.opacity(0.15)),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(item.title).font(.system(size: 14, weight: selected ? .semibold : .medium, design: .rounded))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.09))
                        .matchedGeometryEffect(id: "sel", in: ns)
                } else if hover {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct Sidebar: View {
    @EnvironmentObject var t: Tracker
    @Binding var tab: Tab
    @Namespace private var ns
    @AppStorage("theme") private var theme = "system"

    var body: some View {
        let goal = Double(t.store.goalMinutes * 60)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 11) {
                Image(systemName: "timer").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Theme.brand, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .shadow(color: Theme.violet.opacity(0.5), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tempo").font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(tr("Время под контролем")).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.bottom, 18).padding(.horizontal, 4)

            ForEach(Tab.allCases) { item in
                SidebarItem(item: item, selected: tab == item, ns: ns) {
                    withAnimation(.snappy(duration: 0.3)) { tab = item }
                }
            }
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    GoalRing(progress: t.productiveToday / max(goal, 1), label: "", sub: "", size: 38, line: 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Сегодня")).font(.caption2).foregroundStyle(.secondary)
                        Text(fmt(t.total)).font(.system(size: 14, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    Button { theme = theme == "dark" ? "light" : "dark" } label: {
                        Image(systemName: theme == "dark" ? "sun.max.fill" : "moon.fill").font(.system(size: 13))
                            .frame(width: 28, height: 28).background(Color.primary.opacity(0.07), in: Circle())
                    }.buttonStyle(.plain).help(tr("Светлая / тёмная тема"))
                }
                if let end = t.focusEndDate {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").foregroundStyle(.orange)
                        Text(end, style: .timer).monospacedDigit()
                    }.font(.system(size: 12, weight: .semibold, design: .rounded))
                }
            }
            .padding(12).glass(radius: 16)
        }
        .padding(.horizontal, 14).padding(.top, 46).padding(.bottom, 14)
        .frame(width: 232)
        .background(Color.primary.opacity(0.03))
        .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1) }
    }
}

struct RootView: View {
    @EnvironmentObject var t: Tracker
    @State private var tab: Tab = .overview

    @ViewBuilder private var page: some View {
        switch tab {
        case .overview: OverviewView()
        case .apps: AppsView()
        case .focus: FocusView()
        case .history: HistoryView()
        case .system: SystemView()
        case .settings: SettingsView()
        }
    }

    var body: some View {
        let lang = Lang.current
        HStack(spacing: 0) {
            Sidebar(tab: $tab).id(lang)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if tab != .overview { PageHeader(tab: tab) }
                    page
                }
                .padding(.horizontal, 30).padding(.top, 42).padding(.bottom, 30)
                .frame(maxWidth: 1100).frame(maxWidth: .infinity)
                .id("\(tab.rawValue)-\(lang)")
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.25), value: tab)
        }
        .background(AuroraBackground())
        .environment(\.layoutDirection, Lang.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: lang))
    }
}

struct OverviewView: View {
    @EnvironmentObject var t: Tracker
    var body: some View {
        let total = t.total
        VStack(spacing: 16) {
            Hero()
            HStack(spacing: 16) {
                StatCard(icon: "clock.fill", tint: Theme.blue, title: tr("За Mac"), value: fmt(total))
                StatCard(icon: "bolt.fill", tint: .green, title: tr("Продуктивно"), value: total > 0 ? "\(Int(t.productiveToday / total * 100))%" : "—")
                StatCard(icon: "flame.fill", tint: .orange, title: tr("Серия дней"), value: "\(t.streak())")
                StatCard(icon: "cpu.fill", tint: Theme.violet, title: tr("CPU сегодня"), value: "\(Int(t.cpuToday.avg))%")
            }
            HStack(alignment: .top, spacing: 16) {
                Card(tr("Категории")) { CategoryDonut(data: t.categories(1)) }
                Card(tr("Топ приложений")) {
                    let top = Array(t.apps(1).prefix(5))
                    if top.isEmpty { Text(tr("Пока нет данных. Поработай пару минут.")).foregroundStyle(.secondary) }
                    ForEach(top) { AppLine(s: $0, share: $0.secs / max(top.first?.secs ?? 1, 1), showPicker: false) }
                }
            }
            Card(tr("Активность по часам")) {
                Chart(t.hourPoints()) {
                    BarMark(x: .value("Hour", $0.hour), y: .value("Minutes", $0.minutes))
                        .foregroundStyle(by: .value("Type", $0.kind.title))
                        .cornerRadius(3)
                }
                .chartForegroundStyleScale(domain: Productivity.allCases.map(\.title), range: Productivity.allCases.map(\.color))
                .chartXAxis { AxisMarks(values: [0, 3, 6, 9, 12, 15, 18, 21]) }
                .frame(height: 190)
            }
        }
    }
}

struct Hero: View {
    @EnvironmentObject var t: Tracker

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<5: return tr("Доброй ночи")
        case 5..<12: return tr("Доброе утро")
        case 12..<18: return tr("Добрый день")
        default: return tr("Добрый вечер")
        }
    }

    var body: some View {
        let prod = t.productiveToday, goal = Double(t.store.goalMinutes * 60)
        let p = min(prod / max(goal, 1), 1)
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 6)
                Text(fmt(t.total)).font(.system(size: 50, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(tr("За Mac")).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                Spacer(minLength: 10)
                if let end = t.focusEndDate {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                        Text(end, style: .timer).monospacedDigit()
                        Button(tr("Стоп")) { t.stopFocus() }.buttonStyle(PillButtonStyle(tint: AnyShapeStyle(Color.white), foreground: Theme.violet))
                    }.font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                } else {
                    Button(tr("Фокус 25 мин")) { t.startFocus(25) }
                        .buttonStyle(PillButtonStyle(tint: AnyShapeStyle(Color.white), foreground: Theme.violet))
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Text(tr("Цель на день")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                GoalRing(progress: p, label: "\(Int(p * 100))%", sub: "", size: 140, line: 14, onDark: true)
                Text(prod >= goal ? tr("Цель выполнена") : tr("Осталось %@", fmt(goal - prod)))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(26).frame(height: 236)
        .background {
            ZStack {
                Rectangle().fill(Theme.brand)
                Circle().fill(Color.white.opacity(0.10)).frame(width: 300).offset(x: 190, y: -110)
                Circle().fill(Color.white.opacity(0.07)).frame(width: 220).offset(x: -40, y: 150)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.25)))
        .shadow(color: Theme.violet.opacity(0.40), radius: 26, y: 14)
    }
}

struct GoalRing: View {
    let progress: Double, label: String, sub: String
    var size: CGFloat = 150
    var line: CGFloat = 14
    var onDark = false
    var body: some View {
        ZStack {
            Circle().stroke(onDark ? Color.white.opacity(0.22) : Color.primary.opacity(0.09), lineWidth: line)
            Circle().trim(from: 0, to: min(max(progress, 0.001), 1))
                .stroke(onDark ? AnyShapeStyle(Color.white)
                               : AnyShapeStyle(LinearGradient(colors: [Theme.mint, Theme.blue, Theme.violet], startPoint: .top, endPoint: .bottom)),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: (onDark ? Color.white : Theme.blue).opacity(0.45), radius: line / 2)
            if !label.isEmpty || !sub.isEmpty {
                VStack(spacing: 2) {
                    Text(label).font(.system(size: size * 0.2, weight: .bold, design: .rounded)).foregroundStyle(onDark ? Color.white : Color.primary)
                    if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .animation(.smooth, value: progress)
    }
}

struct CategoryDonut: View {
    @EnvironmentObject var t: Tracker
    let data: [CatSlice]
    var body: some View {
        if data.isEmpty { Text(tr("Пока нет данных")).foregroundStyle(.secondary) }
        else {
            HStack(spacing: 20) {
                Chart(data) {
                    SectorMark(angle: .value("Time", $0.secs), innerRadius: .ratio(0.62), angularInset: 2)
                        .foregroundStyle($0.cat.color.gradient).cornerRadius(5)
                }.frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(data.sorted { $0.secs > $1.secs }.prefix(5)) { d in
                        HStack(spacing: 8) {
                            Circle().fill(d.cat.color.gradient).frame(width: 9, height: 9)
                            Text(d.cat.title).lineLimit(1); Spacer(minLength: 6)
                            Text(fmt(d.secs)).foregroundStyle(.secondary).monospacedDigit()
                        }.font(.callout)
                    }
                }
            }
        }
    }
}

struct AppLine: View {
    @EnvironmentObject var t: Tracker
    let s: AppStat
    var share: Double? = nil
    var showPicker = true
    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: appIcon(s.id)).resizable().frame(width: 32, height: 32)
                .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(t.name(s.id)).lineLimit(1)
                if let share {
                    Capsule().fill(Color.primary.opacity(0.07)).frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in
                                Capsule().fill(t.category(s.id).color.gradient).frame(width: max(g.size.width * share, 5))
                            }
                        }
                }
            }
            Spacer(minLength: 8)
            Text(fmt(s.secs)).foregroundStyle(.secondary).monospacedDigit()
            if showPicker {
                if t.isAuto(s.id) {
                    Image(systemName: "sparkles").foregroundStyle(.secondary).help(tr("Категория определена автоматически"))
                } else if t.store.overrides[s.id] != nil && t.store.autoClassify {
                    Button { t.clearOverride(s.id) } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.borderless).help(tr("Вернуть автоматическое определение"))
                }
                Picker("", selection: Binding(get: { t.category(s.id) }, set: { t.setCategory(s.id, $0) })) {
                    ForEach(Category.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }.labelsHidden().frame(width: 160)
            }
        }
    }
}

struct AppsView: View {
    @EnvironmentObject var t: Tracker
    @State private var days = 1
    @State private var query = ""
    var body: some View {
        let list = t.apps(days).filter { query.isEmpty || t.name($0.id).localizedCaseInsensitiveContains(query) }
        VStack(spacing: 16) {
            HStack {
                Picker("", selection: $days) { Text(tr("Сегодня")).tag(1); Text(tr("7 дней")).tag(7); Text(tr("30 дней")).tag(30) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 280)
                Spacer()
                TextField(tr("Поиск"), text: $query).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            Card(tr("Время по категориям")) {
                let cats = t.categories(days)
                if cats.isEmpty { Text(tr("Пока нет данных")).foregroundStyle(.secondary) }
                else {
                    Chart(cats) {
                        BarMark(x: .value("Hours", $0.secs / 3600), y: .value("Category", $0.cat.title))
                            .foregroundStyle($0.cat.color.gradient).cornerRadius(6)
                    }.frame(height: CGFloat(cats.count) * 34 + 20)
                }
            }
            Card(tr("Все приложения · категорию можно поменять")) {
                if list.isEmpty { Text(tr("Ничего не найдено")).foregroundStyle(.secondary) }
                ForEach(list) { AppLine(s: $0, share: $0.secs / max(list.first?.secs ?? 1, 1)) }
            }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject var t: Tracker
    @State private var days = 7
    var body: some View {
        let pts = t.series(days)
        let prod = pts.filter { $0.kind == .productive }
        let allHours = pts.map(\.hours).reduce(0, +)
        let best = prod.max { $0.hours < $1.hours }
        VStack(spacing: 16) {
            Picker("", selection: $days) { Text(tr("7 дней")).tag(7); Text(tr("30 дней")).tag(30) }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 16) {
                StatCard(icon: "clock.fill", tint: Theme.blue, title: tr("В среднем в день"), value: fmt(allHours / Double(days) * 3600))
                StatCard(icon: "bolt.fill", tint: .green, title: tr("Продуктивно в день"), value: fmt(prod.map(\.hours).reduce(0, +) / Double(days) * 3600))
                StatCard(icon: "star.fill", tint: .yellow, title: tr("Лучший день"),
                         value: (best?.hours ?? 0) > 0 ? best!.day.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: Lang.current))) : "—")
            }
            Card(tr("Время за Mac по дням")) {
                Chart(pts) {
                    BarMark(x: .value("Day", $0.day, unit: .day), y: .value("Hours", $0.hours))
                        .foregroundStyle(by: .value("Type", $0.kind.title))
                        .cornerRadius(4)
                }
                .chartForegroundStyleScale(domain: Productivity.allCases.map(\.title), range: Productivity.allCases.map(\.color))
                .frame(height: 280)
            }
        }
    }
}

/// Строка настроек: цветной значок, название с пояснением и элемент управления справа.
struct SettingRow<Trailing: View>: View {
    let icon: String, tint: Color, title: String, subtitle: String?
    let trailing: Trailing
    init(icon: String, tint: Color, title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon; self.tint = tint; self.title = title; self.subtitle = subtitle; self.trailing = trailing()
    }
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
    }
}

/// Крупная плитка выбора (тема оформления).
struct ChoiceTile: View {
    let value: String, title: String, symbol: String
    @Binding var selection: String
    var body: some View {
        let on = selection == value
        Button { withAnimation(.smooth) { selection = value } } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2)
                Text(title).font(.callout.weight(on ? .semibold : .regular))
            }
            .foregroundStyle(on ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(on ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.06)), lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain)
    }
}

/// Плитка выбора языка.
struct LangTile: View {
    let title: String, badge: String
    var symbol: String?
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .bold)) }
                    else { Text(badge).font(.system(size: 13, weight: .bold, design: .rounded)) }
                }
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(selected ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.08)),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title).font(.system(size: 14, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.violet) }
            }
            .padding(8)
            .background(selected ? Theme.violet.opacity(0.12) : Color.primary.opacity(hover ? 0.07 : 0.04),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.06)), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct SettingsView: View {
    @EnvironmentObject var t: Tracker
    @State private var login = SMAppService.mainApp.status == .enabled
    @AppStorage("theme") private var theme = "system"

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    var body: some View {
        VStack(spacing: 16) {
            Card(tr("Оформление")) {
                HStack(spacing: 12) {
                    ChoiceTile(value: "system", title: tr("Системная"), symbol: "circle.lefthalf.filled", selection: $theme)
                    ChoiceTile(value: "light", title: tr("Светлая"), symbol: "sun.max.fill", selection: $theme)
                    ChoiceTile(value: "dark", title: tr("Тёмная"), symbol: "moon.fill", selection: $theme)
                }
            }

            Card(tr("Язык")) {
                Text(tr("Применяется сразу, без перезапуска")).font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(Lang.all) { l in
                        LangTile(title: l.native, badge: l.badge, symbol: nil, selected: t.store.lang == l.code) { t.setLang(l.code) }
                    }
                    LangTile(title: tr("Как в системе"), badge: "", symbol: "globe", selected: t.store.lang == "system") { t.setLang("system") }
                }
            }

            Card(tr("Цели и учёт")) {
                SettingRow(icon: "target", tint: .green, title: tr("Цель продуктивности"),
                           subtitle: tr("Сколько продуктивного времени в день считать успехом")) {
                    Stepper(value: t.bind(\.goalMinutes), in: 30...720, step: 30) {
                        Text(fmt(Double(t.store.goalMinutes * 60))).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
                    }
                }
                Divider()
                SettingRow(icon: "moon.zzz.fill", tint: .indigo, title: tr("Считать простоем через"),
                           subtitle: tr("Время без движений мыши и клавиатуры не засчитывается")) {
                    Picker("", selection: t.bind(\.idleMinutes)) {
                        ForEach([1, 2, 5, 10], id: \.self) { Text(tr("%ld мин", $0)).tag($0) }
                    }.labelsHidden().frame(width: 110)
                }
            }

            Card(tr("Автоопределение")) {
                SettingRow(icon: "sparkles", tint: .purple, title: tr("Самому определять, что продуктивно, а что отвлекает"),
                           subtitle: tr("Для незнакомых приложений Tempo смотрит на категорию в macOS и на название, а ещё учится на твоих исправлениях: если ты дважды отнёс приложения одного типа в одну группу, остальные такие же подхватятся сами.")) {
                    Toggle("", isOn: t.bind(\.autoClassify)).labelsHidden().toggleStyle(.switch)
                }
                .onChange(of: t.store.autoClassify) { _, _ in t.refreshAuto() }
                Divider()
                SettingRow(icon: "arrow.counterclockwise", tint: .orange, title: tr("Сбросить автоопределение"),
                           subtitle: tr("Забыть выученное и определить категории заново")) {
                    Button(tr("Сбросить")) { t.resetAuto() }
                }
            }

            Card(tr("Система")) {
                SettingRow(icon: "power", tint: .teal, title: tr("Запускать при входе в систему"),
                           subtitle: tr("Tempo считает время, только пока запущен")) {
                    Toggle("", isOn: $login).labelsHidden().toggleStyle(.switch)
                        .onChange(of: login) { _, on in
                            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        }
                }
            }

            Card(tr("Данные")) {
                SettingRow(icon: "square.and.arrow.up", tint: .blue, title: tr("Экспорт в CSV"),
                           subtitle: tr("Время по дням и приложениям для таблиц")) {
                    Button(tr("Экспортировать…")) { t.exportCSV() }
                }
                Divider()
                SettingRow(icon: "folder.fill", tint: .gray, title: tr("Папка с данными"),
                           subtitle: tr("Всё хранится только на этом Mac")) {
                    Button(tr("Показать в Finder")) { NSWorkspace.shared.open(t.dataFolder) }
                }
            }

            Text("Tempo \(version)").font(.caption).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
        }
    }
}

struct MiniView: View {
    @EnvironmentObject var t: Tracker
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let goal = Double(t.store.goalMinutes * 60)
        let p = min(t.productiveToday / max(goal, 1), 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Сегодня")).font(.subheadline).foregroundStyle(.secondary)
                    Text(fmt(t.total)).font(.system(size: 32, weight: .bold, design: .rounded))
                }
                Spacer()
                GoalRing(progress: p, label: "\(Int(p * 100))%", sub: "", size: 70, line: 8)
            }
            Text(tr("Цель: %@ из %@", fmt(t.productiveToday), fmt(goal))).font(.caption)
            Text(tr("Процессор сегодня: %ld%% в среднем", Int(t.cpuToday.avg))).font(.caption).foregroundStyle(.secondary)
            if let end = t.focusEndDate {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").foregroundStyle(.orange)
                    Text(tr("Фокус:")); Text(end, style: .timer).monospacedDigit()
                    Spacer()
                    Button(tr("Стоп")) { t.stopFocus() }
                }.font(.caption)
            } else {
                Button(tr("Фокус 25 мин")) { t.startFocus(25) }.font(.caption)
            }
            HStack {
                Button(tr("Открыть Tempo")) { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
                    .buttonStyle(PillButtonStyle())
                Spacer()
                Button(tr("Выйти")) { NSApp.terminate(nil) }
            }
        }
        .padding(18).frame(width: 300)
        .background(LinearGradient(colors: [Theme.blue.opacity(0.20), Theme.violet.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.layoutDirection, Lang.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: Lang.current))
    }
}
