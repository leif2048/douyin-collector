import SwiftUI

/// 头像 fallback —— 当博主没有头像 URL 时生成
/// ─────────────────────────────────────────────────
/// 用昵称首字符 + 哈希选色板(粉/青/紫/绿/橙 5 套),
/// 任何博主都能有个有辨识度的圆形头像。
struct GeneratedAvatar: View {
    let seed: String   // 博主昵称(用于生成色 + 首字符)
    let size: CGFloat

    private var initial: String {
        // 取第一个有效字符(中英文都支持)
        let trimmed = seed.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    private var palette: [Color] {
        // ⚠️ Swift 的 String.hashValue 每次启动都不一样(per-process seed),
        // 会导致头像每次开 app 换色。用 djb2 写一个**稳定的**哈希替代。
        let hash = Self.stableHash(seed)
        let palettes: [[Color]] = [
            // 粉(品牌)
            [Color(red: 0.996, green: 0.173, blue: 0.333),
             Color(red: 0.85,  green: 0.10,  blue: 0.22)],
            // 青(品牌)
            [Color(red: 0.145, green: 0.957, blue: 0.933),
             Color(red: 0.10,  green: 0.55,  blue: 0.85)],
            // 紫
            [Color(red: 0.55,  green: 0.40,  blue: 0.95),
             Color(red: 0.95,  green: 0.40,  blue: 0.70)],
            // 绿
            [Color(red: 0.20,  green: 0.70,  blue: 0.40),
             Color(red: 0.10,  green: 0.50,  blue: 0.30)],
            // 橙
            [Color(red: 0.95,  green: 0.65,  blue: 0.20),
             Color(red: 0.85,  green: 0.45,  blue: 0.10)],
        ]
        return palettes[abs(hash) % palettes.count]
    }

    /// djb2 hash —— 跨进程稳定,同输入永远同输出
    private static func stableHash(_ s: String) -> Int {
        var hash = 5381
        for byte in s.utf8 {
            hash = ((hash &* 33) &+ Int(byte))
        }
        return hash
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: palette,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // 微妙的高光
            LinearGradient(
                colors: [.white.opacity(0.20), .clear],
                startPoint: .top,
                endPoint: .center
            )

            Text(initial)
                .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

#Preview {
    HStack(spacing: 12) {
        GeneratedAvatar(seed: "黄阳的学习分享", size: 64)
        GeneratedAvatar(seed: "老番茄", size: 64)
        GeneratedAvatar(seed: "何同学", size: 64)
        GeneratedAvatar(seed: "影视飓风", size: 64)
        GeneratedAvatar(seed: "科技美学", size: 64)
    }
    .padding()
}
