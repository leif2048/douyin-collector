import SwiftUI

/// 反色头像 —— 选中态用:白底 + 品牌粉首字
/// ─────────────────────────────────────────────────
/// 解决"侧栏选中时头像跟行底撞色"问题:
/// - 正常态:GeneratedAvatar(渐变色 + 白字)
/// - 选中态:这里(白底 + 粉字)→ 跟品牌粉行底强对比,清晰可读
struct InvertedAvatar: View {
    let seed: String
    let size: CGFloat

    private var initial: String {
        let trimmed = seed.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
            Text(initial)
                .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                .foregroundStyle(.pink.opacity(0.95))
        }
        .frame(width: size, height: size)
        .overlay(
            Circle()
                .stroke(Color.white.opacity(0.5), lineWidth: 0.5)
        )
    }
}

extension Color {
    /// 简化的"粉"快捷引用(用于 InvertedAvatar)
    static let pink = Color(red: 0.996, green: 0.173, blue: 0.333)
}

#Preview {
    HStack(spacing: 12) {
        InvertedAvatar(seed: "黄阳的学习分享", size: 34)
        InvertedAvatar(seed: "老番茄", size: 34)
        InvertedAvatar(seed: "何同学", size: 34)
    }
    .padding()
    .background(Color.gray.opacity(0.3))
}
