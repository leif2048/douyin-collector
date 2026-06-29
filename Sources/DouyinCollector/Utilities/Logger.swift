import Foundation
import os

/// 全局日志封装：用 Apple 推荐的 os.Logger，Console.app 可见
enum AppLog {
    static let ytdlp = Logger(subsystem: "com.local.douyincollector", category: "ytdlp")
    static let cookie = Logger(subsystem: "com.local.douyincollector", category: "cookie")
    static let whisper = Logger(subsystem: "com.local.douyincollector", category: "whisper")
    static let download = Logger(subsystem: "com.local.douyincollector", category: "download")
    static let ui = Logger(subsystem: "com.local.douyincollector", category: "ui")
    static let storage = Logger(subsystem: "com.local.douyincollector", category: "storage")
    static let api = Logger(subsystem: "com.local.douyincollector", category: "api")
    static let llm = Logger(subsystem: "com.local.douyincollector", category: "llm")
}