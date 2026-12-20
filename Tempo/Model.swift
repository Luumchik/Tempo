import SwiftUI

enum Productivity: Int, CaseIterable, Codable {
    case productive, neutral, distracting
    var title: String { [tr("Продуктивно"), tr("Нейтрально"), tr("Отвлекает")][rawValue] }
    var color: Color { [Color.green, Color.gray, Color.orange][rawValue] }
}

enum Category: String, Codable, CaseIterable, Identifiable {
    case work, study, creative, communication, browsing, entertainment, system, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .work: return tr("Работа")
        case .study: return tr("Учёба")
        case .creative: return tr("Творчество")
        case .communication: return tr("Общение")
        case .browsing: return tr("Интернет")
        case .entertainment: return tr("Развлечения")
        case .system: return tr("Система")
        case .other: return tr("Другое")
        }
    }
    var symbol: String {
        switch self {
        case .work: return "briefcase.fill"
        case .study: return "book.fill"
        case .creative: return "paintbrush.pointed.fill"
        case .communication: return "bubble.left.and.bubble.right.fill"
        case .browsing: return "globe"
        case .entertainment: return "gamecontroller.fill"
        case .system: return "gearshape.fill"
        case .other: return "square.grid.2x2.fill"
        }
    }
    var color: Color {
        switch self {
        case .work: return .blue
        case .study: return .indigo
        case .creative: return .pink
        case .communication: return .teal
        case .browsing: return .cyan
        case .entertainment: return .orange
        case .system: return .gray
        case .other: return .mint
        }
    }
    var kind: Productivity {
        switch self {
        case .work, .study, .creative: return .productive
        case .entertainment: return .distracting
        default: return .neutral
        }
    }
}

enum Defaults {
    static let map: [String: Category] = {
        let src: [Category: [String]] = [
            .work: ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.apple.Terminal", "com.googlecode.iterm2",
                    "com.apple.Notes", "md.obsidian", "notion.id", "com.microsoft.Word", "com.microsoft.Excel",
                    "com.microsoft.Powerpoint", "com.apple.iWork.Pages", "com.apple.iWork.Numbers",
                    "com.apple.iWork.Keynote", "com.todesktop.230313mzl4w4u92"],
            .study: ["com.apple.iBooksX", "com.apple.Dictionary", "com.readdle.PDFExpert-Mac"],
            .creative: ["com.figma.Desktop", "com.adobe.Photoshop", "com.bohemiancoding.sketch3",
                        "com.apple.garageband10", "com.apple.iMovieApp", "org.blenderfoundation.blender"],
            .communication: ["ru.keepcoder.Telegram", "net.whatsapp.WhatsApp", "com.tinyspeck.slackmacgap",
                             "us.zoom.xos", "com.apple.MobileSMS", "com.apple.mail", "com.hnc.Discord",
                             "com.apple.FaceTime", "com.microsoft.teams2"],
            .browsing: ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox",
                        "company.thebrowser.Browser", "com.microsoft.edgemac"],
            .entertainment: ["com.apple.Music", "com.spotify.client", "com.apple.TV", "com.valvesoftware.steam",
                             "com.apple.news", "com.apple.podcasts"],
            .system: ["com.apple.finder", "com.apple.systempreferences", "com.apple.ActivityMonitor",
                      "com.apple.Preview"]
        ]
        var m = [String: Category]()
        for (c, ids) in src { for id in ids { m[id] = c } }
        return m
    }()

    /// Категория из встроенного списка или nil, если приложение Tempo не знает.
    static func known(_ id: String) -> Category? {
        if let c = map[id] { return c }
        return id.hasPrefix("com.jetbrains.") ? .work : nil
    }

    static func category(for id: String) -> Category { known(id) ?? .other }
}

/// Автоматическое определение категории для незнакомых приложений.
/// Работает офлайн и один раз на приложение: результат кешируется в хранилище.
enum AutoClass {
    /// Категория App Store (LSApplicationCategoryType из Info.plist приложения).
    static func byStoreCategory(_ k: String) -> Category? {
        let s = k.replacingOccurrences(of: "public.app-category.", with: "")
        if s.hasSuffix("games") { return .entertainment }
        switch s {
        case "developer-tools", "productivity", "business", "finance": return .work
        case "education", "reference": return .study
        case "graphics-design", "photography", "video": return .creative
        case "social-networking": return .communication
        case "entertainment", "music", "news", "sports", "lifestyle": return .entertainment
        case "utilities": return .system
        default: return nil
        }
    }

    private static let distracting = ["steam", "epicgames", "netflix", "youtube", "twitch", "tiktok", "instagram",
                                      "facebook", "twitter", "reddit", "minecraft", "roblox", "blizzard",
                                      "riotgames", "ubisoft", "kinopoisk", "okko"]
    private static let work = ["xcode", "vscode", "visualstudio", "sublime", "jetbrains", "iterm", "docker",
                               "postman", "tableplus", "sourcetree", "gitkraken", "github", "obsidian", "notion",
                               "jira", "trello", "asana", "todoist", "terminal", "cursor", "warp"]

    /// Подсказки по bundle id и названию. Короткие слова ищем только как целую часть id.
    static func byName(_ id: String, _ name: String) -> Category? {
        let lid = id.lowercased(), lname = name.lowercased()
        let parts = lid.split(whereSeparator: { ".-_".contains($0) }).map(String.init)
        func hit(_ w: String) -> Bool { parts.contains(w) || (w.count >= 6 && (lid.contains(w) || lname.contains(w))) }
        if distracting.contains(where: hit) { return .entertainment }
        if work.contains(where: hit) { return .work }
        return nil
    }
}
