# 代码库体检账本

由 `audit-codebase` 维护。每轮体检先读它决定范围，跑完再更新。

## 模块表

模块按构建目标划分；app target 有 1.4 万行，按顶层目录拆成几块轮转。

| 模块 | 路径 | 源码行数 | 最近深审 | 深审时的提交 | 未结的严重问题 |
|------|------|---------|---------|-------------|---------------|
| LyricsX · Component | `LyricsX/Component/` | 5,022 | 2026-12-04 | `f5b606eb` | 0 |
| LyricsX · Controller | `LyricsX/Controller/` | 1,110 | 2026-12-04 | `f5b606eb` | 0 |
| LyricsX · Preferences | `LyricsX/Preferences/` | 2,925 | 2026-12-04 | `f5b606eb` | — |
| LyricsX · Search | `LyricsX/Search/` | 696 | 2026-12-04 | `f5b606eb` | 0 |
| LyricsX · Utility | `LyricsX/Utility/` | 2,078 | 2026-12-04 | `f5b606eb` | 0 |
| LyricsX · View | `LyricsX/View/` | 1,714 | 2026-12-04 | `f5b606eb` | — |
| LyricsX · 其余 | `LyricsX/AppleMusicLyrics/`、`Intents/`、`LyricsHUD/`、`TouchBar/` | 718 | 2026-12-04 | `f5b606eb` | — |
| LyricsXHelper | `LyricsXHelper/` | 113 | 2026-12-04 | `f5b606eb` | — |
| LyricsXWidget | `LyricsXWidget/` | 922 | 2026-12-04 | `f5b606eb` | — |
| LyricsXFoundation | `LyricsXPackage/Sources/LyricsXFoundation/` | 4,945 | 2026-12-04 | `f5b606eb` | 0 |
| LyricsXWidgetShared | `LyricsXPackage/Sources/LyricsXWidgetShared/` | 689 | 2026-12-04 | `f5b606eb` | — |
| AppleMusicLyricsPanel | `LyricsXPackage/Sources/AppleMusicLyricsPanel/` | 12,105 | 从未（2026-12-04 只审了改动集里的 10 个文件） | — | — |
| 发版工具 | `Release.zsh`、`Scripts/`、`.github/workflows/` | 709 | 从未（2026-12-04 只审了改动集） | — | — |
| AppleMusicLyricsPanelTests | `LyricsXPackage/Tests/AppleMusicLyricsPanelTests/` | 7,599 | 从未 | — | — |
| LyricsXFoundationTests | `LyricsXPackage/Tests/LyricsXFoundationTests/` | 4,268 | 从未 | — | — |
| LyricsXWidgetSharedTests | `LyricsXPackage/Tests/LyricsXWidgetSharedTests/` | 845 | 从未 | — | — |
| 菜单栏探针 | `LyricsXPackage/Tests/MenuBarLyricsTests/`、`StatusItemProbeHost/`、`StatusItemProbeSupport/` | 2,210 | 从未 | — | — |

2026-12-04 那一轮的 13 条严重问题当天都已修复（第 10、11 条为防御性修复）或判为误报，见那份报告的「修复状态」；
深审时的提交仍记体检时的 `f5b606eb`，下一轮的改动集从它算起。

**不审**：`swift-syntax/`（预编译 swift-syntax 的聚合 shim）、`docs/`（网站图片与旧设计文档）、`build/` 与 `Product/`（未跟踪的构建产物）、`Documentations/`、`ReleaseNotes/`（只做规则计数）、资源文件（`*.storyboard`、`*.xib`、`*.xcstrings`、`*.xcassets`，只在排除死代码的动态引用时搜）、`LyricsX.xcodeproj/`（只做规则计数）。

## 规则检查式

下面的 `<源码>` 指 `LyricsX LyricsXHelper LyricsXWidget LyricsXPackage/Sources LyricsXPackage/Tests`，命令都在仓库根执行。

| 规则 | 来源 | 检查式 | 2026-12-04 |
|------|------|--------|-----------|
| 不用 `print` 打日志 | 全局指令「编码风格」 | `rg -nP '\bprint\(' -g '*.swift' <源码>` | 13（生产代码 2 处，都在注释里） |
| 不手写 `NSLog` / `os_log` / `Logger` / `OSSignposter` | 全局指令「编码风格」 | `rg -nP '\b(os_log\|NSLog)\(\|\bLogger\(\|OSSignposter\(' -g '*.swift' <源码>` | 12 |
| 泛型参数不用单字母 | 全局指令「编码风格」 | `rg -nP '\b(func\|struct\|class\|enum\|extension\|typealias\|init)\b[^\n(=]*<\s*[A-Z]\s*[:,>]' -g '*.swift' <源码>` | 23 |
| 变量与闭包参数不用单字母（「不许缩写」的机械近似） | 全局指令「编码风格」 | `rg -nP '\b(let\|var)\s+[a-z]\s*[=:,)]\|\bfor\s+[a-z]\s+in\b\|[{(,]\s*[a-z]\s+in\b' -g '*.swift' <源码>` | 8 |
| `persist()` 只在歌词队列上调用 | `CLAUDE.md`「Data Flow」 | `rg -n '\.persist\(\)' -g '*.swift' LyricsX` 列出调用点，逐个人工核对 | 10 处，违规 0 |
| 桌面歌词不用 cursor rect | `CLAUDE.md`（桌面歌词一段） | `rg -n 'addCursorRect\|resetCursorRects\|discardCursorRects' LyricsX/View LyricsX/Controller` | 0 |
| 小组件保持 `StaticConfiguration` | `CLAUDE.md`（小组件一段） | `rg -n 'AppIntentConfiguration\|IntentConfiguration\(' LyricsXWidget` | 0 |
| 构建设置不写回 pbxproj | `CLAUDE.md`「Build System」 | 见下方 R8 | 2 |
| 依赖钉精确版本 | `CLAUDE.md`「Release Workflow」 | `rg -n 'branch:\|revision:' LyricsXPackage/Package.swift` | 0 |
| `MenuBarLyricsTests` 不在测试进程里碰 AppKit | `CLAUDE.md`（`MenuBarLyricsTests` 一段） | `rg -n '^import (AppKit\|Cocoa)' LyricsXPackage/Tests/MenuBarLyricsTests` | 0 |
| 发布说明不写 app 名 | `CLAUDE.md`「Release notes conventions」 | `rg -l 'LyricsX' ReleaseNotes/` | 6 个文件（都是 1.9.0-beta.10 及更早） |
| 新增或改名的文档都进索引 | `Documentations/README.md` 开头 | 见下方 R12 | 0 |

R8（数 `HEAD` 的 pbxproj 里非空的 `buildSettings` 块）：

```bash
git show HEAD:LyricsX.xcodeproj/project.pbxproj | awk '/buildSettings = \{/{inside=1; count=0; next} inside && /\};/{ if (count > 0) blocks++; inside=0; next} inside{count++} END{print blocks+0}'
```

R12（列出没进索引的文档）：

```bash
for file in $(git ls-files 'Documentations/*.md' | grep -v '^Documentations/README.md$' | grep -v '^Documentations/Evolutions/' | grep -v '^Documentations/Reviews/'); do relative=${file#Documentations/}; grep -q "$relative" Documentations/README.md || echo "$relative"; done
for file in $(git ls-files 'Documentations/Evolutions/*.md' | grep -v README); do name=$(basename "$file"); grep -q "$name" Documentations/Evolutions/README.md || echo "Evolutions/$name"; done
```

只保留最近 6 轮的计数列。规则改了就新增一行；旧行保留到计数归零或规则作废，作废时在「规则」栏注明。

## 运行记录

| 日期 | 分支 | 提交 | 范围 | 严重 bug | 结构类 | 报告 |
|------|------|------|------|---------|--------|------|
| 2026-12-04 | `develop` | `f5b606eb` | 首次。改动集 67 个生产文件（自 `a0f399fa`，近 30 天）+ 轮转 app target 全部、`LyricsXHelper`、`LyricsXWidget`、`LyricsXFoundation`、`LyricsXWidgetShared` | 13（5 待确认） | 13 | [CodebaseAudit20261204.md](CodebaseAudit20261204.md) |
