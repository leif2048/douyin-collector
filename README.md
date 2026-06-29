# DouyinCollector

Mac 桌面工具：批量管理抖音博主、自动下载视频、本地生成文字稿归档。

## 功能

- ✅ 添加博主（输入主页 URL，自动拉取所有视频）
- ✅ 浏览博主所有视频（标题、时长、封面、互动数据）
- ✅ 一键下载视频到本地
- ✅ 一键生成文字稿（TXT 格式）
- ✅ Cookie 双模式：自动从 Chrome 读取 / 手动导入 JSON 兜底

## 不在 MVP 范围

批量下载、标签分类、字幕 SRT、视频内嵌播放、搜索、多平台（B站/小红书）等——后续迭代再说。

## 环境要求

- **macOS 15 (Sequoia) 或更高**
- **Apple Silicon**（M1/M2/M3/M4）—— whisper.cpp CoreML 加速必需
- **Xcode 16+** 或 **Swift 5.10+ 命令行工具**
- 系统已装 `ffmpeg`（`brew install ffmpeg`）

## 第三方依赖

首次启动会自动检查并提示下载：
- `yt-dlp_macos` 二进制 → `~/Library/Application Support/DouyinCollector/yt-dlp`
- whisper 模型 `ggml-medium.bin`（~1.5GB）→ 同目录

## 开发运行

```bash
cd ~/project/douyin-collector
swift run
```

首次 `swift run` 会从 GitHub 拉 swift-collections 依赖，约 10~30 秒。

## 目录结构

```
~/Library/Application Support/DouyinCollector/
├── store.sqlite              # SwiftData 数据库
├── yt-dlp                    # 二进制（自动检测）
└── Models/
    └── ggml-medium.bin       # Whisper 模型（首次使用提示下载）

~/.leif/douyin-collector/     # 用户级敏感数据（不进仓库）
├── llm.json                  # LLM 配置（apiKey / baseURL / model / enabled）
└── cookies.txt               # 抖音登录 cookie（Netscape 格式）

~/Movies/DouyinCollector/     # 默认下载路径（可在设置中改）
└── {博主昵称}/
    ├── {视频标题}.mp4
    └── TXT/
        └── {视频标题}.txt
```

## 敏感数据（不进仓库）

所有运行时敏感数据都放在 `~/.leif/douyin-collector/`，权限 0700：

| 文件 | 内容 | 由谁读 / 写 |
|------|------|-------------|
| `llm.json`    | LLM API key、baseURL、模型名、启用开关 | `Services/LLMConfig.swift` |
| `cookies.txt` | 抖音登录 cookie（Netscape 格式） | `Services/CookieManager.swift` |

设置面板里改 LLM 配置或导入 cookie 后，Swift 代码会自动写回 `~/.leif/`，权限收紧到 0600。

`.gitignore` 已对 `accounts.json / llm.json / cookies.txt / *.cookies / .env*` 等
模式做防御性兜底——即便误把敏感文件拷到项目目录也不会被 commit。

## 许可证

仅供个人学习使用。请遵守抖音平台规则。