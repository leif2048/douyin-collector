import Foundation

/// 环境检查：首次启动时检测 yt-dlp / whisper / ffmpeg / 模型
/// 给 UI 提供友好的"待安装"提示
enum EnvironmentChecker {
    struct Status: Sendable {
        var ytDlpAvailable: Bool
        var ytDlpPath: String
        var ffmpegAvailable: Bool
        var ffmpegPath: String?
        var whisperBinaryAvailable: Bool
        var whisperBinaryPath: String
        var modelAvailable: Bool
        var modelPath: String

        var allReady: Bool {
            ytDlpAvailable && ffmpegAvailable && whisperBinaryAvailable && modelAvailable
        }
    }

    static func check() -> Status {
        let ytDlp = YTDLPService.isAvailable
        let ffmpeg = FFmpegService.detectFFmpeg()
        let whisperBin = FileManager.default.isExecutableFile(atPath: WhisperService.binaryURL.path)
        let model = FileManager.default.fileExists(atPath: WhisperService.modelURL.path)

        return Status(
            ytDlpAvailable: ytDlp,
            ytDlpPath: YTDLPService.expectedBinaryURL.path,
            ffmpegAvailable: ffmpeg != nil,
            ffmpegPath: ffmpeg,
            whisperBinaryAvailable: whisperBin,
            whisperBinaryPath: WhisperService.binaryURL.path,
            modelAvailable: model,
            modelPath: WhisperService.modelURL.path
        )
    }
}