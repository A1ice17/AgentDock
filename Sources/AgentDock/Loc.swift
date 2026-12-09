import Foundation
import SwiftUI

/// 界面语言：跟随系统 / 中文 / English / 日本語。在设置页切换，立刻生效（各个窗口的根视图按语言重建）。
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, zh, en, ja
    static let prefKey = "appLanguage"
    var id: String { rawValue }

    /// 选项名：用各自的语言写，谁都认得出来
    var label: String {
        switch self {
        case .system: L("跟随系统")
        case .zh: "中文"
        case .en: "English"
        case .ja: "日本語"
        }
    }

    /// 实际使用的语言（跟随系统时按系统首选语言，不是中 / 日就用英文）
    static var resolved: AppLanguage {
        let pick = AppLanguage(rawValue: UserDefaults.standard.string(forKey: prefKey) ?? "") ?? .system
        if pick != .system { return pick }
        for lang in Locale.preferredLanguages {
            if lang.hasPrefix("zh") { return .zh }
            if lang.hasPrefix("ja") { return .ja }
            if lang.hasPrefix("en") { return .en }
        }
        return .en
    }
}

/// 界面文字：源码里写中文原文当 key，按当前语言查英文 / 日文；`{0}` `{1}` 是参数位置（各语言可以换顺序）。
/// 没有翻译的 key 直接显示中文原文。
func L(_ key: String, _ args: Any...) -> String {
    var text = key
    switch AppLanguage.resolved {
    case .en: text = Translations.table[key]?.en ?? key
    case .ja: text = Translations.table[key]?.ja ?? key
    default: break
    }
    for (i, arg) in args.enumerated() {
        text = text.replacingOccurrences(of: "{\(i)}", with: "\(arg)")
    }
    return text
}

/// 包一层窗口的根视图：语言一变就按新语言重建整棵视图（L() 是在 body 里取的文字）
struct LanguageRoot<Content: View>: View {
    @AppStorage(AppLanguage.prefKey) private var language = AppLanguage.system.rawValue
    let content: Content
    init(_ content: Content) { self.content = content }
    var body: some View { content.id(language) }
}
