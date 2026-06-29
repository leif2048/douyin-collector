import SwiftUI
import SwiftData

/// 视频详情面板 —— 叠加在视频列表上的右侧滑入面板
/// ─────────────────────────────────────────────────
/// v3:回到 ZStack overlay,从右侧滑入、叠在 NSCollectionView 之上
/// - 列表宽度永远不变 → NSCollectionView 完全不抖动(抖音/小红书评论区做法)
/// - 父容器(ContentView)负责 frame、background、shadow、transition
/// - 本视图只关心内容与关闭按钮
struct VideoDetailPanel: View {
    let snapshot: VideoSnapshot
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VideoDetailView(snapshot: snapshot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            // 关闭按钮(右上角)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(DS.Palette.bgRow))
            }
            .buttonStyle(.plain)
            .padding(10)
            .help("关闭  (Esc)")
            .keyboardShortcut(.cancelAction)
        }
    }
}
