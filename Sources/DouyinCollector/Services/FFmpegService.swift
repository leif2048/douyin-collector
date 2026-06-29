import Foundation

/// FFmpeg 封装：抽音频、格式转换
enum FFmpegService {
    /// 探测系统中可用的 ffmpeg 路径
    static func detectFFmpeg() -> String? {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    enum FFmpegError: LocalizedError {
        case notInstalled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled: return "未找到 ffmpeg。请运行 `brew install ffmpeg`"
            case .failed(let msg): return "ffmpeg 失败：\(msg)"
            }
        }
    }

    /// 探测音频总时长（秒），用于把 whisper 进度归一化
    /// 用 `ffmpeg -i` 让它只输出元信息（不真正转码），从 stderr 抓 `Duration: HH:MM:SS.xx`
    static func audioDuration(videoPath: String) async -> Double? {
        guard let ffmpeg = detectFFmpeg() else { return nil }

        return await withCheckedContinuation { cont in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ffmpeg)
            process.arguments = [
                "-hide_banner",
                "-loglevel", "error",
                "-nostats",
                "-i", videoPath,
            ]

            // stderr 重定向到临时文件，避免 Pipe buffer 满导致 ffmpeg block
            let stderrURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ffmpeg-duration-\(UUID().uuidString).log")
            FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
            let stderrFH = try? FileHandle(forWritingTo: stderrURL)
            process.standardInput = FileHandle.nullDevice   // 避免 ffmpeg tcsetattr hang
            process.standardOutput = FileHandle.nullDevice
            process.standardError = stderrFH

            do {
                try process.run()
            } catch {
                try? stderrFH?.close()
                try? FileManager.default.removeItem(at: stderrURL)
                cont.resume(returning: nil)
                return
            }

            // 用 waitUntilExit 兜底，不依赖 terminationHandler
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                try? stderrFH?.close()
                let errData = (try? Data(contentsOf: stderrURL)) ?? Data()
                try? FileManager.default.removeItem(at: stderrURL)
                let text = String(data: errData, encoding: .utf8) ?? ""
                cont.resume(returning: Self.parseDuration(from: text))
            }
        }
    }

    /// 从 `Duration: HH:MM:SS.xx` 行解析秒数
    private static func parseDuration(from text: String) -> Double? {
        guard let range = text.range(of: "Duration:") else { return nil }
        let after = text[range.upperBound...]
        // 形如 " 00:09:36.48,"
        let scanner = Scanner(string: String(after))
        scanner.charactersToBeSkipped = CharacterSet.whitespaces
        var h: Double = 0
        var m: Double = 0
        var s: Double = 0
        guard scanner.scanDouble(&h),
              scanner.scanString(":") != nil,
              scanner.scanDouble(&m),
              scanner.scanString(":") != nil,
              scanner.scanDouble(&s) else { return nil }
        return h * 3600 + m * 60 + s
    }

    /// 从视频中抽取音频为 16kHz mono WAV（whisper 最佳输入格式）
    /// - Returns: 临时 WAV 文件路径
    static func extractAudio(videoPath: String) async throws -> URL {
        guard let ffmpeg = detectFFmpeg() else {
            throw FFmpegError.notInstalled
        }

        let videoURL = URL(fileURLWithPath: videoPath)
        let baseName = videoURL.deletingPathExtension().lastPathComponent
        let outputURL = FileStorage.tempAudioDirectory.appendingPathComponent("\(baseName).wav")

        // 如果已存在直接复用（避免重复抽）
        if FileManager.default.fileExists(atPath: outputURL.path) {
            return outputURL
        }

        return try await withCheckedThrowingContinuation { cont in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ffmpeg)
            process.arguments = [
                "-hide_banner",         // 不输出编译信息
                "-loglevel", "error",   // 只输出 error，避免 stats 进度行灌满 pipe
                "-nostats",             // 关闭 -stats 进度统计
                "-i", videoPath,
                "-vn",                  // 不处理视频流
                "-acodec", "pcm_s16le", // 16-bit PCM
                "-ar", "16000",         // 16kHz 采样率（whisper 推荐）
                "-ac", "1",             // 单声道
                "-y",                   // 覆盖
                outputURL.path
            ]

            // stdout 重定向到 /dev/null；stderr 重定向到临时文件，
            // 完成后一次性读取（避免 readabilityHandler 与 terminationHandler 互相干扰）
            let stderrURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ffmpeg-stderr-\(UUID().uuidString).log")
            FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
            let stderrFH = try? FileHandle(forWritingTo: stderrURL)
            process.standardInput = FileHandle.nullDevice   // 关键：ffmpeg 默认读 stdin 在非 tty 下 tcsetattr 会永久 hang
            process.standardOutput = FileHandle.nullDevice
            process.standardError = stderrFH

            AppLog.whisper.debug("抽取音频：\(process.arguments ?? [])")

            do {
                try process.run()
            } catch {
                try? stderrFH?.close()
                try? FileManager.default.removeItem(at: stderrURL)
                cont.resume(throwing: error)
                return
            }

            // 在 background Task 跑 waitUntilExit()，不依赖 terminationHandler
            // （避免 Process 派发问题导致 terminationHandler 永远不被调用）
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                try? stderrFH?.close()
                let exitCode = process.terminationStatus
                let errData = (try? Data(contentsOf: stderrURL)) ?? Data()
                try? FileManager.default.removeItem(at: stderrURL)
                let err = String(data: errData, encoding: .utf8) ?? ""

                if exitCode == 0 {
                    cont.resume(returning: outputURL)
                } else {
                    cont.resume(throwing: FFmpegError.failed(err))
                }
            }
        }
    }
}