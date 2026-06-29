import Foundation

/// 设置页顶部 Tab 分类
/// ─────────────────────────────────────────────────
/// 命名直接对应视觉上的中文标题，保证 enum case 与 UI 文案一致可追溯。
enum SettingsTab: String, CaseIterable, Identifiable {
    case account
    case environment
    case llm
    case appearance
    case maintenance
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .account:     return "账号"
        case .environment: return "环境状态"
        case .llm:         return "AI 排版"
        case .appearance:  return "外观"
        case .maintenance: return "任务维护"
        case .about:       return "关于"
        }
    }
}
