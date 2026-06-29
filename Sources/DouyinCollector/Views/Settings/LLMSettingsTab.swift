import SwiftUI

/// 设置页 "AI 排版" Tab —— LLM 配置
/// ─────────────────────────────────────────────────
/// 整段搬自原 SettingsView.llmSection / llmField / testLLM,逻辑零改动。
struct LLMSettingsTab: View {
    @State private var llmEnabled: Bool = LLMConfig.enabled
    @State private var llmBaseURL: String = LLMConfig.baseURL
    @State private var llmAPIKey: String = LLMConfig.apiKey
    @State private var llmModel: String = LLMConfig.model
    @State private var llmTestStatus: String?
    @State private var llmTestOK: Bool = false
    @State private var llmTesting: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            header
            if llmEnabled {
                form
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.m))
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: DS.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.s)
                    .fill(DS.Palette.brandPink.opacity(0.12))
                    .frame(width: 28, height: 28)
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DS.Palette.brandPink)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("AI 排版")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("转写完成后用 LLM 把口语整理成结构化 Markdown")
                    .font(.system(size: 10))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
            Toggle("", isOn: $llmEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(DS.Palette.brandPink)
                .onChange(of: llmEnabled) { _, v in LLMConfig.enabled = v }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            llmField(label: "Base URL",
                     systemImage: "link",
                     binding: $llmBaseURL,
                     placeholder: "https://api.deepseek.com/v1") {
                LLMConfig.baseURL = $0
            }
            llmField(label: "API Key",
                     systemImage: "key.fill",
                     binding: $llmAPIKey,
                     placeholder: "sk-…",
                     secure: true) {
                LLMConfig.apiKey = $0
            }
            llmField(label: "Model",
                     systemImage: "cpu",
                     binding: $llmModel,
                     placeholder: "deepseek-chat") {
                LLMConfig.model = $0
            }

            // 测试 + 结果
            HStack(spacing: DS.Spacing.s) {
                Button {
                    Task { await testLLM() }
                } label: {
                    HStack(spacing: 4) {
                        if llmTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(llmTesting ? "测试中…" : "测试连接")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.s + 2)
                    .padding(.vertical, DS.Spacing.xs + 2)
                    .background(DS.Palette.brandPink, in: .rect(cornerRadius: DS.Radius.s))
                }
                .buttonStyle(.plain)
                .disabled(llmTesting)

                if let s = llmTestStatus {
                    Image(systemName: llmTestOK ? "checkmark.circle.fill"
                                                : "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(llmTestOK ? DS.Palette.statusSuccess
                                                   : DS.Palette.brandPink)
                    Text(s)
                        .font(.system(size: 11))
                        .foregroundStyle(llmTestOK ? DS.Palette.statusSuccess
                                                   : DS.Palette.brandPink)
                        .lineLimit(2)
                }
                Spacer()
            }
            .padding(.top, 4)

            Text("常见兼容服务: DeepSeek(deepseek-chat)/ 智谱(glm-4-flash)/ Kimi(moonshot-v1-8k)/ 通义(qwen-plus)/ OpenAI(gpt-4o-mini)")
                .font(.system(size: 10))
                .foregroundStyle(DS.Palette.textTertiary)
                .padding(.top, 2)
        }
    }

    // MARK: - 字段构造器

    @ViewBuilder
    private func llmField(
        label: String,
        systemImage: String,
        binding: Binding<String>,
        placeholder: String,
        secure: Bool = false,
        onCommit: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: DS.Spacing.s) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10))
                    .foregroundStyle(DS.Palette.textTertiary)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .frame(width: 78, alignment: .leading)

            Group {
                if secure {
                    SecureField(placeholder, text: binding)
                } else {
                    TextField(placeholder, text: binding)
                }
            }
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11, design: .monospaced))
            .onChange(of: binding.wrappedValue) { _, v in onCommit(v) }
        }
    }

    private func testLLM() async {
        llmTesting = true
        llmTestStatus = nil
        defer { llmTesting = false }
        do {
            let reply = try await LLMService.shared.testConnection()
            llmTestOK = true
            llmTestStatus = "连接成功:\(reply.prefix(40))"
        } catch {
            llmTestOK = false
            llmTestStatus = error.localizedDescription
        }
    }
}
