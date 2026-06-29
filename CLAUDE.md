# CLAUDE.md — 给 Claude Code 的项目说明

## 敏感数据：放在 `~/.leif/douyin-collector/`，**不进仓库**

本项目的所有运行时敏感数据都放在用户级目录 `~/.leif/douyin-collector/`，**绝不进 GitHub 仓库**：

| 文件 | 内容 |
|------|------|
| `llm.json`    | LLM/AI provider 配置：`enabled` / `baseURL` / `apiKey` / `model` |
| `cookies.txt` | 抖音登录 cookie（Netscape 格式） |

约定：

- 目录权限 `0700`，文件权限 `0600`（Swift 代码写入时自动收紧）
- 路径解析在 Swift 代码里：`HOME/.leif/douyin-collector/`
- 改动通过 app 设置面板（`LLMSettingsTab` / `AccountSettingsTab`）会自动写回 `.leif/`
- 备份与恢复流程见 `~/.leif/douyin-collector/README.md`

### 为什么不在 `~/Library/Application Support/{bundle}/` 也不在 UserDefaults

最初开发时 cookie 存在 `~/Library/Application Support/DouyinCollector/cookies.txt`、LLM 配置存在 `UserDefaults`。为了把项目推上 GitHub，把这两类敏感数据迁出 App Bundle / 用户域外的固定路径，统一进 `~/.leif/`。

### `.gitignore` 已兜底

即便敏感文件被误拷进项目目录，下面这些模式也不会被 commit：

```
accounts.json
llm.json
providers.json
*.cookies
cookies.txt
*.cookie
.env
.env.*
```

## 不要做的事

- 不要把 `cookies.txt` / `llm.json` 的真实内容打印到终端或 git diff
- 不要把 `~/.leif/douyin-collector/` 加进任何 dotfiles 公开仓库——里面有真实的登录凭据和付费 API key
- 不要假设 `~/.leif/douyin-collector/` 一定存在——Swift 代码读不到时应当给出明确提示，而不是 crash 或退回 UserDefaults

## 项目里其它可参考的章节

- `README.md` — 完整目录结构和构建说明
- `Sources/DouyinCollector/Services/LLMConfig.swift` — llm.json 的读写实现
- `Sources/DouyinCollector/Utilities/FileStorage.swift` — `leifDirectory` 和 `cookieFileURL` 的路径解析