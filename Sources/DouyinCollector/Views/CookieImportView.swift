import SwiftUI

/// Cookie 导入弹窗 v3 —— 网易云 / 抖音风格
struct CookieImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cookieText: String = ""
    @State private var statusMessage: String?
    @State private var statusKind: StatusKind = .info

    enum StatusKind { case info, success, error }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            // 顶部标题
            HStack(spacing: DS.Spacing.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.s)
                        .fill(DS.Palette.statusWarning.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: "key.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DS.Palette.statusWarning)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Cookie 设置")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("抖音部分视频需要登录才能访问")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            // 帮助
            DisclosureGroup {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HelpStep(number: "1", text: "打开抖音网页版并登录")
                    HelpStep(number: "2", text: "安装浏览器扩展 [EditThisCookie] 或 [Cookie-Editor]")
                    HelpStep(number: "3", text: "点击扩展图标 → 导出 → Netscape 格式")
                    HelpStep(number: "4", text: "复制内容粘贴到下面文本框")
                }
                .padding(.top, DS.Spacing.xs)
            } label: {
                Text("如何导出 cookie?")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.brandPink)
            }

            // 输入区
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                HStack {
                    Text("Netscape 格式 cookie")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.textTertiary)
                        .textCase(.uppercase)
                    Spacer()
                    if CookieManager.currentMode() == .manual {
                        Button(role: .destructive) {
                            try? CookieManager.clearCookies()
                            statusMessage = "✓ 已清空"
                            statusKind = .success
                        } label: {
                            Label("清空", systemImage: "trash")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DS.Palette.brandPink)
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextEditor(text: $cookieText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(DS.Spacing.s)
                    .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.s)
                            .stroke(DS.Palette.separator.opacity(0.5), lineWidth: 0.5)
                    )
                    .frame(height: 220)
            }

            // 状态
            if let msg = statusMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, DS.Spacing.s + 2)
                    .padding(.vertical, DS.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(statusColor.opacity(0.10), in: .rect(cornerRadius: DS.Radius.s))
            }

            Spacer(minLength: 0)

            // 底部按钮
            HStack {
                Spacer()
                Button {
                    save()
                } label: {
                    Label("保存 Cookie", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.l)
                        .padding(.vertical, DS.Spacing.s)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink)
                )
                .keyboardShortcut(.defaultAction)
                .disabled(cookieText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(DS.Spacing.l)
        .frame(width: 560, height: 580)
        .background(DS.Palette.bgWindow)
        .onAppear {
            if let existing = CookieManager.readCookieFile() {
                cookieText = existing
            }
        }
    }

    private var statusColor: Color {
        switch statusKind {
        case .success: return DS.Palette.statusSuccess
        case .error:   return DS.Palette.brandPink
        case .info:    return DS.Palette.textSecondary
        }
    }

    private func save() {
        do {
            try CookieManager.importNetscapeCookie(cookieText)
            statusMessage = "✓ 已保存到 \(FileStorage.cookieFileURL.path)"
            statusKind = .success
        } catch {
            statusMessage = "✗ \(error.localizedDescription)"
            statusKind = .error
        }
    }
}

private struct HelpStep: View {
    let number: String
    let text: String

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Text(number)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(DS.Palette.brandPink, in: Circle())
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}
