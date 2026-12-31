import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
  case system = "system"
  case zh = "zh"
  case en = "en"
  var id: String { rawValue }
  var label: String {
    switch self {
    case .system: return L10n.t("跟随系统", "System")
    case .zh: return "简体中文"
    case .en: return "English"
    }
  }
}

final class L10n: ObservableObject {
  static let shared = L10n()
  @Published var language: AppLanguage {
    didSet {
      UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
    }
  }
  init() {
    let saved = UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.system.rawValue
    language = AppLanguage(rawValue: saved) ?? .system
  }
  var resolvedIsEnglish: Bool {
    switch language {
    case .en: return true
    case .zh: return false
    case .system:
      let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
      return !preferred.hasPrefix("zh")
    }
  }
  static func isEnglish(language: AppLanguage, preferredLanguages: [String]) -> Bool {
    switch language {
    case .en: return true
    case .zh: return false
    case .system:
      let first = preferredLanguages.first?.lowercased() ?? "en"
      return !first.hasPrefix("zh")
    }
  }
  static func t(_ zh: String, _ en: String) -> String {
    shared.resolvedIsEnglish ? en : zh
  }
  static func toggle() {
    shared.language = shared.resolvedIsEnglish ? .zh : .en
  }
}
