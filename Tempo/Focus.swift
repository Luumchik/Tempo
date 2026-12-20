import SwiftUI
import UniformTypeIdentifiers

struct FocusView: View {
    @EnvironmentObject var t: Tracker

    var body: some View {
        VStack(spacing: 16) {
            sessionCard
            rulesCard
            blockedCard
            suggestionsCard
        }
        .onChange(of: t.store.blockAlways) { _, _ in t.sweep() }
        .onChange(of: t.store.blockDistracting) { _, _ in t.sweep() }
        .onChange(of: t.store.blockQuit) { _, _ in t.sweep() }
    }

    private var sessionCard: some View {
        Card(tr("Фокус-сессия")) {
            if let end = t.focusEndDate {
                HStack(spacing: 18) {
                    Image(systemName: "lock.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.orange.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .orange.opacity(0.5), radius: 10, y: 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Фокус включён")).font(.headline)
                        Text(end, style: .timer).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    Button(tr("Завершить")) { t.stopFocus() }.buttonStyle(.bordered).controlSize(.large)
                }
            } else {
                Text(tr("Выбери время: пока идёт сессия, Tempo не даёт открыть приложения из списка ниже."))
                    .font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach([25, 50, 90, 120], id: \.self) { m in DurationTile(minutes: m) { t.startFocus(m) } }
                }
            }
            Text(tr("Остановлено попыток сегодня: %ld", t.blockedToday)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var rulesCard: some View {
        Card(tr("Правила")) {
            Toggle(tr("Блокировать всегда, а не только во время фокус-сессии"), isOn: t.bind(\.blockAlways))
            Toggle(tr("Блокировать и всё, что Tempo считает отвлекающим"), isOn: t.bind(\.blockDistracting))
            Picker(tr("Что делать с приложением"), selection: t.bind(\.blockQuit)) {
                Text(tr("Прятать")).tag(false)
                Text(tr("Закрывать")).tag(true)
            }.pickerStyle(.segmented)
            Text(tr("«Прятать» ничего не теряет: приложение просто уходит из виду. «Закрывать» просит его завершиться, а если там есть несохранённая работа, оно само спросит про сохранение. Finder, Системные настройки и сам Tempo заблокировать нельзя."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var blockedCard: some View {
        Card(tr("Список блокировки")) {
            if t.store.blocked.isEmpty {
                Text(tr("Пока пусто. Добавь приложения, которые мешают.")).foregroundStyle(.secondary)
            }
            ForEach(t.store.blocked, id: \.self) { id in
                HStack(spacing: 12) {
                    Image(nsImage: appIcon(id)).resizable().frame(width: 28, height: 28)
                    Text(t.name(id)).lineLimit(1)
                    Spacer()
                    Button { t.removeBlocked(id) } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.borderless).help(tr("Убрать из списка"))
                }
            }
            Menu(tr("Добавить приложение")) {
                ForEach(t.candidates().prefix(40)) { c in
                    Button(c.name) { t.addBlocked(c.id, name: c.name) }
                }
                Divider()
                Button(tr("Выбрать в папке «Программы»…")) { pickApp() }
            }.fixedSize()
        }
    }

    @ViewBuilder private var suggestionsCard: some View {
        let list = t.suggestions()
        if !list.isEmpty {
            Card(tr("Что отвлекало больше всего за 7 дней")) {
                ForEach(list) { s in
                    HStack(spacing: 12) {
                        Image(nsImage: appIcon(s.id)).resizable().frame(width: 28, height: 28)
                        Text(t.name(s.id)).lineLimit(1)
                        Spacer()
                        Text(fmt(s.secs)).foregroundStyle(.secondary).monospacedDigit()
                        Button(tr("Заблокировать")) { t.addBlocked(s.id) }
                    }
                }
            }
        }
    }

    private func pickApp() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.applicationBundle]
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        if p.runModal() == .OK { p.urls.forEach { t.addApp(at: $0) } }
    }
}

private struct DurationTile: View {
    let minutes: Int
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: "bolt.fill").font(.system(size: 14, weight: .bold))
                Text(tr("%ld мин", minutes)).font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .foregroundStyle(hover ? Color.white : Color.primary)
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            .background(hover ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(hover ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hover)
    }
}
