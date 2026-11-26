import Foundation

/// The languages `gpt-realtime-translate` can speak. The language it hears is detected by the model itself.
enum Language: String, CaseIterable, Identifiable {
    case ru, en, de, es, fr, it, pt, zh, ja, ko, hi, id, vi

    var id: String { rawValue }

    /// Shown in the language menu.
    var name: String {
        switch self {
        case .ru: "Русский"
        case .en: "Английский"
        case .de: "Немецкий"
        case .es: "Испанский"
        case .fr: "Французский"
        case .it: "Итальянский"
        case .pt: "Португальский"
        case .zh: "Китайский"
        case .ja: "Японский"
        case .ko: "Корейский"
        case .hi: "Хинди"
        case .id: "Индонезийский"
        case .vi: "Вьетнамский"
        }
    }
}
