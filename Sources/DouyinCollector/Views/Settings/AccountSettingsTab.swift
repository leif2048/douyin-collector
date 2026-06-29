import SwiftUI

/// 设置页 "账号" Tab —— Cookie 管理
/// ─────────────────────────────────────────────────
/// 复刻 CookieImportView 的内容(去掉 sheet chrome:.frame / dismiss / 关闭按钮)。
/// 状态机、CookieManager 调用、文案保持与 CookieImportView 一致。
struct AccountSettingsTab: View {
    @State private var cookieText: String = ""
    @State private var statusMessage: String?
    @State private var statusKind: StatusKind = .info
    @State private var python3Path: String = DouyinAPIService.customPython3Path ?? DouyinAPIService.detectPython3() ?? ""

    private enum StatusKind { case info, success, error }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header
            helpDisclosure
            cookieEditor
            if let msg = statusMessage {
                statusBanner(msg)
            }
            saveBar
            python3Section
        }
        .onAppear {
            if let existing = CookieManager.readCookieFile() {
                cookieText = existing
            }
        }
    }

    // MARK: - 子视图

    private var header: some View {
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
                Text("点击按钮自动从浏览器导入，支持 Chrome / Edge / Brave / Arc")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
        }
    }

    private var helpDisclosure: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                AccountHelpStep(number: "1", text: "打开抖音网页版并登录")
                AccountHelpStep(number: "2", text: "安装浏览器扩展 [EditThisCookie] 或 [Cookie-Editor]")
                AccountHelpStep(number: "3", text: "点击扩展图标 → 导出 → Netscape 格式")
                AccountHelpStep(number: "4", text: "复制内容粘贴到下面文本框")
            }
            .padding(.top, DS.Spacing.xs)
        } label: {
            Text("如何导出 cookie?")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.Palette.brandPink)
        }
    }

    private var cookieEditor: some View {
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
                .frame(height: 240)
        }
    }

    private func statusBanner(_ msg: String) -> some View {
        Text(msg)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(statusColor)
            .padding(.horizontal, DS.Spacing.s + 2)
            .padding(.vertical, DS.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(statusColor.opacity(0.10), in: .rect(cornerRadius: DS.Radius.s))
    }

    private var saveBar: some View {
        HStack(spacing: DS.Spacing.s) {
            Button {
                refreshFromApp()
            } label: {
                Label("从浏览器自动导入 Cookie", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.brandPink)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.s)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.m)
                    .stroke(DS.Palette.brandPink.opacity(0.5), lineWidth: 0.5)
            )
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
            .disabled(cookieText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: - Python3 路径

    private var python3Section: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Divider()
                .padding(.vertical, DS.Spacing.xs)

            Text("Python 3 路径")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DS.Palette.textTertiary)
                .textCase(.uppercase)

            Text("抖音视频列表拉取需要 Python 3 运行桥接脚本。")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.textSecondary)

            HStack(spacing: DS.Spacing.s) {
                TextField("/usr/bin/python3", text: $python3Path)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.vertical, DS.Spacing.xs + 2)
                    .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.s)
                            .stroke(DS.Palette.separator.opacity(0.5), lineWidth: 0.5)
                    )

                Button("自动检测") {
                    if let detected = DouyinAPIService.detectPython3() {
                        python3Path = detected
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Palette.brandPink)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, DS.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.s)
                        .stroke(DS.Palette.brandPink.opacity(0.5), lineWidth: 0.5)
                )
            }

            HStack(spacing: DS.Spacing.s) {
                Circle()
                    .fill(pathExists ? DS.Palette.statusSuccess : DS.Palette.brandPink)
                    .frame(width: 6, height: 6)
                Text(pathExists ? "已检测到" : "未找到，请检查路径")
                    .font(.system(size: 11))
                    .foregroundStyle(pathExists ? DS.Palette.statusSuccess : DS.Palette.brandPink)

                Spacer()

                Button("保存路径") {
                    DouyinAPIService.customPython3Path = python3Path
                    statusMessage = "✓ Python 路径已保存"
                    statusKind = .success
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Palette.brandPink)
                .disabled(python3Path.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var pathExists: Bool {
        !python3Path.isEmpty && FileManager.default.isExecutableFile(atPath: python3Path)
    }

    // MARK: - 衍生

    private var statusColor: Color {
        switch statusKind {
        case .success: return DS.Palette.statusSuccess
        case .error:   return DS.Palette.brandPink
        case .info:    return DS.Palette.textSecondary
        }
    }

    private func refreshFromApp() {
        do {
            let count = try DouyinCookieExtractor.extractAndImport()
            if let existing = CookieManager.readCookieFile() {
                cookieText = existing
            }
            statusMessage = "✓ 已从浏览器导入 \(count) 条 douyin.com cookie"
            statusKind = .success
        } catch {
            statusMessage = "✗ \(error.localizedDescription)"
            statusKind = .error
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

/// 帮助步骤行(独立命名避免与 CookieImportView 内部 HelpStep 冲突)
private struct AccountHelpStep: View {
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
