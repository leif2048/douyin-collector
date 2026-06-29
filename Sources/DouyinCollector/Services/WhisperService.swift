import Foundation

/// Whisper 转写服务
/// 实现策略：调本地 whisper.cpp CLI（已编译的 main 二进制）
/// 原因：whisper.cpp 有官方 macOS 编译好的 main 二进制，体积小（~2MB），
///       通过 stdin/stdout 传递音频和结果，集成最简单
///
/// 优势：
///   - 不需要写 Swift 绑定
///   - 模型文件通用（ggml-*.bin）
///   - 支持 CoreML 加速
///   - 苹果 Silicon 上 medium 模型约 1 分钟转写 9 分钟音频
enum WhisperService {
    /// 模型文件名
    static let modelName = "ggml-medium.bin"
    /// 模型下载 URL（Hugging Face 镜像）
    static let modelDownloadURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(modelName)")!

    /// whisper.cpp main 二进制路径（首次运行时检测）
    static var binaryURL: URL {
        FileStorage.appSupportDirectory.appendingPathComponent("whisper-cli")
    }

    /// 模型文件路径
    static var modelURL: URL {
        FileStorage.modelsDirectory.appendingPathComponent(modelName)
    }

    enum WhisperError: LocalizedError {
        case binaryMissing
        case modelMissing
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .binaryMissing: return "whisper-cli 二进制不存在：\(binaryURL.path)"
            case .modelMissing: return "Whisper 模型不存在：\(modelURL.path)"
            case .failed(let msg): return "转写失败：\(msg)"
            }
        }
    }

    /// 整体环境检查
    static var isReady: Bool {
        FileManager.default.isExecutableFile(atPath: binaryURL.path) &&
        FileManager.default.fileExists(atPath: modelURL.path)
    }

    /// 转写一个 WAV 文件
    /// - Parameter language: ISO 639-1 码，"zh" / "en" / "auto"
    /// - Parameter onProgress: 0.0~1.0 进度回调，从 stderr 中的 `whisper_print_timestamps:` 解析
    /// - Returns: (完整文本, segments JSON 字符串, 检测到的语言)
    static func transcribe(
        audioURL: URL,
        language: String = "zh",
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> TranscriptResult {
        guard FileManager.default.isExecutableFile(atPath: binaryURL.path) else {
            throw WhisperError.binaryMissing
        }
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw WhisperError.modelMissing
        }

        // 输出 JSON 格式以便解析 segments
        let outputBase = audioURL.deletingPathExtension()
        let outputJSON = audioURL.deletingPathExtension()
            .appendingPathExtension("json")

        return try await withCheckedThrowingContinuation { cont in
            let process = Process()
            process.executableURL = binaryURL
            process.arguments = [
                "-m", modelURL.path,
                "-f", audioURL.path,
                "-l", language,
                "--output-json",  // 旧版叫 --output-json，新版是 --json
                "--output-file", outputBase.lastPathComponent,  // 输出到同目录
                "-pp",            // 打印进度（如果有）
            ]

            // 设置工作目录为音频所在目录（--output-file 用相对路径）
            process.currentDirectoryURL = audioURL.deletingLastPathComponent()

            let stderrPipe = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = stderrPipe

            AppLog.whisper.info("开始转写：\(audioURL.lastPathComponent)")

            // 流式读 stderr，按行切，解析 whisper 进度
            var stderrBuffer = Data()
            var lastReported: Double = 0
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty { return }
                stderrBuffer.append(chunk)
                // 按换行切，处理完整行
                while let nlIndex = stderrBuffer.firstIndex(of: 0x0A) {
                    let lineData = stderrBuffer.subdata(in: 0..<nlIndex)
                    stderrBuffer.removeSubrange(0...nlIndex)
                    guard let line = String(data: lineData, encoding: .utf8) else { continue }
                    // parseProgressTimestamp 返回的是"当前处理到的音频秒数"，
                    // 不是 0~1。节流按绝对秒数差，避免对大值做无意义的限幅。
                    if let t = parseProgressTimestamp(from: line), t.isFinite, t >= 0 {
                        if t - lastReported >= 0.5 {
                            lastReported = t
                            onProgress(t)
                        }
                    }
                }
            }

            do {
                try process.run()
            } catch {
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                cont.resume(throwing: error)
                return
            }

            process.terminationHandler = { proc in
                // 解除 readable handler，避免在 fd 关闭后再回调
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let remaining = stderrBuffer
                if let tail = String(data: remaining, encoding: .utf8),
                   let t = Self.parseProgressTimestamp(from: tail),
                   t > lastReported {
                    onProgress(t)
                }
                // 也用一次性读取兜底（某些情况下 readability handler 没拿到所有数据）
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let err = String(data: errData, encoding: .utf8) ?? ""

                if proc.terminationStatus == 0 {
                    // 读取 JSON 输出
                    // 兼容新旧 whisper-cli JSON 结构:
                    //   旧版: { "text": "...", "segments": [...], "detected_language": "zh" }
                    //   新版: { "systeminfo", "model", "params", "result": { "language": "zh" }, "transcription": [ { "text": "...", "timestamps": {...}, "offsets": {...} } ] }
                    if let data = try? Data(contentsOf: outputJSON),
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        let text: String
                        let segments: [[String: Any]]
                        let detectedLang: String

                        if let transcription = json["transcription"] as? [[String: Any]],
                           !transcription.isEmpty {
                            // 新版结构：把所有 segments 的 text 拼起来（trim 后用换行分隔）
                            text = transcription
                                .compactMap { $0["text"] as? String }
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                                .joined(separator: "\n")
                            segments = transcription
                            detectedLang = (json["result"] as? [String: Any])?["language"] as? String ?? language
                        } else {
                            // 旧版结构
                            text = (json["text"] as? String) ?? ""
                            segments = (json["segments"] as? [[String: Any]]) ?? []
                            detectedLang = (json["detected_language"] as? String) ?? language
                        }

                        let segsJSON = (try? JSONSerialization.data(withJSONObject: segments, options: []))
                            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                        cont.resume(returning: TranscriptResult(
                            text: text,
                            segmentsJSON: segsJSON,
                            language: detectedLang
                        ))
                    } else {
                        // JSON 没生成，尝试 .txt 兜底
                        let txtURL = outputBase.appendingPathExtension("txt")
                        if let text = try? String(contentsOf: txtURL, encoding: .utf8) {
                            cont.resume(returning: TranscriptResult(
                                text: text,
                                segmentsJSON: "[]",
                                language: language
                            ))
                        } else {
                            cont.resume(throwing: WhisperError.failed("无输出文件"))
                        }
                    }
                } else {
                    cont.resume(throwing: WhisperError.failed(err))
                }
            }
        }
    }

    /// 从 whisper 的一行 stderr 中解析「当前进度时间」（秒）
    /// 典型行：`whisper_print_timestamps:   0.000 ->   5.000  (...文本...)`
    /// 退而求其次：`time_us=12345` / `time_ms=12.345`
    private static func parseProgressTimestamp(from line: String) -> Double? {
        // 形如 "0.000 -> 5.000"：取右侧（段尾时间）
        if let arrowIndex = line.firstIndex(of: ">") {
            let beforeArrow = line[line.startIndex..<arrowIndex]
            // beforeArrow 形如 "whisper_print_timestamps:   0.000 "
            if let lastSpace = beforeArrow.lastIndex(where: { $0 == " " || $0 == "\t" }) {
                let token = String(beforeArrow[beforeArrow.index(after: lastSpace)...])
                if let t = Double(token) {
                    return t
                }
            }
        }
        // 兜底：time_ms / time_us
        if let r = line.range(of: "time_ms="),
           let v = Double(line[r.upperBound...].split(separator: " ").first ?? "") {
            return v / 1000
        }
        if let r = line.range(of: "time_us="),
           let v = Double(line[r.upperBound...].split(separator: " ").first ?? "") {
            return v / 1_000_000
        }
        return nil
    }

    /// 下载 Whisper 模型（首次使用时）
    /// - Parameter progress: 0.0~1.0 进度回调（@Sendable，可跨 actor）
    static func downloadModel(progress: @escaping @Sendable (Double) -> Void) async throws {
        let dest = modelURL

        // 创建临时文件
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(modelName + ".download")

        // 异步下载
        let (asyncBytes, response) = try await URLSession.shared.bytes(from: modelDownloadURL)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw WhisperError.failed("模型下载 HTTP 失败")
        }

        let total = Int64(httpResponse.expectedContentLength)
        var data = Data()
        data.reserveCapacity(total > 0 ? Int(total) : 1_500_000_000)

        var lastReported: Double = 0
        for try await byte in asyncBytes {
            data.append(byte)
            if total > 0 {
                let p = Double(data.count) / Double(total)
                if p - lastReported >= 0.01 {
                    lastReported = p
                    progress(p)
                }
            }
        }

        try data.write(to: tempURL)
        // 原子移动到目标位置
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: tempURL, to: dest)
        progress(1.0)
        AppLog.whisper.info("模型下载完成：\(dest.path)")
    }
}

struct TranscriptResult {
    let text: String
    let segmentsJSON: String
    let language: String
}