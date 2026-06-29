// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DouyinCollector",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "DouyinCollector", targets: ["DouyinCollector"])
    ],
    dependencies: [
        // 无外部依赖（避免网络拉取失败）
    ],
    targets: [
        .executableTarget(
            name: "DouyinCollector",
            dependencies: [],
            resources: [
                .copy("Resources/douyin_api.py"),
                .copy("Resources/douyin_sign"),
            ],
            swiftSettings: [
                // MVP 阶段：先 Swift 5 模式 + 完整严格并发
                // 后续 Phase 7 打磨时再开启 .complete 模式逐个修
                .swiftLanguageMode(.v5),
                .enableUpcomingFeature("StrictConcurrency")
            ],
            linkerSettings: [
                // 把 Info.plist 嵌入到 Mach-O 的 __TEXT,__info_plist 段
                // 这样 SwiftUI app 才有合法的 bundle identifier，
                // 否则系统会报 "connection to com.apple.linkd.autoShortcut" 等错
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/DouyinCollector/Resources/Info.plist"
                ])
            ]
        ),
        .testTarget(
            name: "DouyinCollectorTests",
            dependencies: ["DouyinCollector"]
        ),
    ]
)
