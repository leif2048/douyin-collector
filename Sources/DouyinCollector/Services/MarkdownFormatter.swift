import Foundation

/// 把 whisper 原始转写(口语化连续文本)交给 LLM 排版成 Markdown
enum MarkdownFormatter {

    struct Context {
        let videoTitle: String
        let bloggerNickname: String
        let durationText: String   // 如 "3:21"
        let publishDateText: String // 如 "2026-03-15"
    }

    /// 系统提示
    private static let systemPrompt: String = """
    你是一位中文内容编辑,擅长把口语化的视频转写整理成结构清晰、易读的 Markdown 文档。

    工作原则:
    1. 严格忠于原始转写内容,**不要编造、不要添加原文没有的信息**
    2. 不要写"作为AI助手""根据您的要求"等套话
    3. 不要返回 yaml frontmatter,不要返回 ```markdown 代码块包裹
    4. 不要在开头写"以下是整理后的内容"等说明
    5. 直接输出 Markdown 正文

    排版规范:
    - 用 `## 一级标题` 切分主题(2~5 个为宜,根据内容自然分段)
    - 必要时用 `### 二级标题` 进一步细化
    - 把口语化的长段落拆成 2~4 句一组的短段落,便于阅读
    - **重要观点 / 关键术语 / 数字** 用粗体强调
    - 行动建议、列举性内容用 `-` 列表
    - 引用原文金句可用 `> 引用` 块
    - 末尾用 `## 总结` 或 `## 重点` 用 3~6 条要点收束(根据内容性质选择)

    口语处理:
    - "嗯""啊""那个""然后呢"等口头禅删除
    - 重复表达合并(口语经常说两遍)
    - 残缺的句子按上下文补全,但不要凭空加新信息
    - 数字按习惯统一(如 "三个" 改 "3 个","百分之二十" 改 "20%")
    """

    /// 把 (videoMeta + 原始转写) 包成 user prompt
    static func userPrompt(context: Context, rawTranscript: String) -> String {
        """
        请把以下抖音视频《\(context.videoTitle)》的语音转写整理成结构化的 Markdown 文档。

        视频信息:
        - 标题:\(context.videoTitle)
        - 作者:\(context.bloggerNickname)
        - 时长:\(context.durationText)
        - 发布日期:\(context.publishDateText)

        原始转写文字(口语连续无段落):
        ====================
        \(rawTranscript)
        ====================

        请直接输出 Markdown 正文,无需 frontmatter。
        """
    }

    /// 给最终 .md 文件加 yaml frontmatter 头
    static func wrapWithFrontmatter(context: Context, body: String) -> String {
        // yaml frontmatter 里的字符串需要转义引号
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\"", with: "\\\"")
        }
        let header = """
        ---
        title: "\(esc(context.videoTitle))"
        author: "\(esc(context.bloggerNickname))"
        duration: "\(context.durationText)"
        publish_date: "\(context.publishDateText)"
        generated_by: "AI 排版 / DouyinCollector"
        ---

        # \(context.videoTitle)

        > 作者:\(context.bloggerNickname) · 时长:\(context.durationText) · 发布:\(context.publishDateText)


        """
        return header + body
    }

    /// 一次性:调 LLM + 加 frontmatter,返回完整 markdown 文本
    static func format(rawTranscript: String, context: Context) async throws -> String {
        let user = userPrompt(context: context, rawTranscript: rawTranscript)
        let body = try await LLMService.shared.chat(
            systemPrompt: systemPrompt,
            userPrompt: user,
            temperature: 0.3,
            timeout: 180
        )
        // 去掉模型可能误加的 ```markdown ... ``` 包装
        let cleaned = stripCodeFence(body.trimmingCharacters(in: .whitespacesAndNewlines))
        return wrapWithFrontmatter(context: context, body: cleaned)
    }

    /// 移除 ```markdown ``` 或 ``` ``` 包装(模型偶尔会加)
    private static func stripCodeFence(_ s: String) -> String {
        var result = s
        if result.hasPrefix("```markdown") {
            result = String(result.dropFirst("```markdown".count))
        } else if result.hasPrefix("```md") {
            result = String(result.dropFirst("```md".count))
        } else if result.hasPrefix("```") {
            result = String(result.dropFirst(3))
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasSuffix("```") {
            result = String(result.dropLast(3))
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
