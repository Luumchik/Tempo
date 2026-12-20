import Foundation

/// Язык интерфейса, доступный в настройках.
struct AppLanguage: Identifiable, Equatable {
    let code: String      // код языка, он же ключ в таблице переводов
    let native: String    // название на самом языке
    let badge: String     // короткая метка для плитки
    let rtl: Bool         // пишется справа налево
    var id: String { code }
}

/// Язык интерфейса. Русский — исходный: строки в коде русские, остальные берутся из таблиц в Translations.swift.
enum Lang {
    static var current = "ru"

    /// Десять самых распространённых языков мира (по общему числу говорящих).
    static let all: [AppLanguage] = [
        AppLanguage(code: "en", native: "English", badge: "EN", rtl: false),
        AppLanguage(code: "zh", native: "中文", badge: "中", rtl: false),
        AppLanguage(code: "hi", native: "हिन्दी", badge: "हि", rtl: false),
        AppLanguage(code: "es", native: "Español", badge: "ES", rtl: false),
        AppLanguage(code: "fr", native: "Français", badge: "FR", rtl: false),
        AppLanguage(code: "ar", native: "العربية", badge: "ع", rtl: true),
        AppLanguage(code: "bn", native: "বাংলা", badge: "বা", rtl: false),
        AppLanguage(code: "pt", native: "Português", badge: "PT", rtl: false),
        AppLanguage(code: "ru", native: "Русский", badge: "RU", rtl: false),
        AppLanguage(code: "ur", native: "اردو", badge: "اُ", rtl: true),
    ]

    static var isRTL: Bool { all.first { $0.code == current }?.rtl ?? false }

    /// setting: код языка из списка выше или "system" (язык системы, а если его нет в списке, то английский).
    static func apply(_ setting: String) {
        if all.contains(where: { $0.code == setting }) { current = setting; return }
        for p in Locale.preferredLanguages {
            let code = p.split(separator: "-").first.map(String.init) ?? "en"
            if all.contains(where: { $0.code == code }) { current = code; return }
        }
        current = "en"
    }
}

/// Перевод строки. Если перевода нет, показывается английский, а потом русский оригинал.
func tr(_ key: String, _ args: CVarArg...) -> String {
    var s = key
    if Lang.current != "ru" { s = translations[Lang.current]?[key] ?? translations["en"]?[key] ?? key }
    return args.isEmpty ? s : String(format: s, arguments: args)
}
