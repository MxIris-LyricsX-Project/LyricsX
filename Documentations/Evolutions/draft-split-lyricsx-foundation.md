# Draft - 拆分 LyricsXFoundation，包里的模块统一以 Lyrics 开头

- **状态**: In Progress
- **作者**: JH
- **创建日期**: 2026-11-15
- **最后更新**: 2026-12-20
- **所属愿景**: 无
- **关联提案**: [0036-settings-persistent-storage](0036-settings-persistent-storage.md)、[0037-menu-bar-lyrics-layer-rendering](0037-menu-bar-lyrics-layer-rendering.md)
- **实现分支 / PR**: `feature/split-lyricsx-foundation`
- **配套文档**: 随本次同步既有实现说明与项目指令文档
- **网页版**: [draft-split-lyricsx-foundation.html](draft-split-lyricsx-foundation.html)

## 摘要

将 `LyricsXFoundation` 按职责拆分为 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI` 三个内部模块，保留总入口模块 `LyricsFoundation` 只做 `@_exported import` 转发；同时把 `LyricsXPackage` 中的四个对外产品模块及其测试目标统一改为以 `Lyrics` 开头、不带 `X`（`LyricsFoundation`、`LyricsAppleMusicUI`、`LyricsWidgetShared`、`LyricsSettings`）。拆分后，歌词面板与状态栏探针不再连带编译翻译层代码，策略层引用不到界面层由编译器直接保证。

## 动机

`LyricsXFoundation` 已膨胀到 54 个文件，混装了五类不同职责的代码：纯业务策略与数据模型、两套歌词翻译引擎及设置规则、菜单栏与搜索面板等 AppKit 视图、MusicPlayer/LyricsKit 扩展，以及总入口的 `@_exported import` 转发。

- 歌词面板（`AppleMusicLyricsPanel`）仅使用 `LyricsKit` 类型与策略层的扩展，却不得不依赖整个 `LyricsXFoundation`，连带编译 AI 翻译、Translation 框架和 AppKit 菜单栏视图。
- 菜单栏探针宿主（`StatusItemProbeSupport`、`StatusItemProbeHost`）仅使用菜单栏视图、对齐/计时策略与 `LyricsCore`，同样被迫牵连翻译层。
- 策略层与界面层混在同一 target 中，编译器无法阻止纯策略代码意外依赖 AppKit 视图。
- `LyricsXPackage` 内产品模块命名不统一（既有 `LyricsX` 前缀，也有不带统一前缀的 `AppleMusicLyricsPanel`），需要统一收敛为 `Lyrics` 前缀。

## 前期调研

- **文件规模与分组核查（`LyricsXPackage/Sources/LyricsXFoundation/`）**：共 54 个 Swift 文件，按引用关系可分为四组：
  - 纯策略、数据模型与播放扩展 35 个（含 0029 引入的 `AudioOutputDevice.swift`，`PlaybackRouteLyricsOffsets.swift` 仅在注释中提及它，代码中零依赖；`MusicPlayerExtensions.swift` 因 `MusicTrack.artwork` 暴露 `NSImage` 而 import AppKit）。
  - 翻译层 5 个（`AILyricsTranslation.swift`、`SystemLyricsTranslation.swift`、`LyricsTranslationEngine.swift`、`AILyricsTranslationSettingsForm.swift`、`LyricsTranslationSettingsPolicy.swift`，彼此互相引用并共享语言标识与输入行处理）。
  - AppKit 视图与控件辅助 13 个（`AppleMusicLyricsWindowConfiguration.swift`、`LyricsHUDWindowConfiguration.swift`、`LyricsInteractionViews.swift`、`MenuBarMarqueeLabel.swift`、`MenuBarMarqueeLabelCell.swift`、`TitleAlignedMenuItemView.swift`、`LyricsFilePromiseProvider.swift`、`LyricsSearchPanelSearchField.swift`、`LyricsSearchResultsTable.swift`、`MenuBarLyricsContentView.swift`、`MenuItemSwitch.swift`、`SecureColorUnarchiveTransformer.swift`、`StatusMessageRowView.swift`）；跨组仅引用策略层的 `public` 类型 `KaraokeLineTiming` 与 `MenuItemTitleAlignmentPolicy`。
  - 总入口 1 个（`LyricsXFoundation.swift`）。
- **包内消费方核查**：
  - `AppleMusicLyricsPanel`（6 个文件）：引用 `LyricsKit` 类型、`MusicPlayerExtensions` 与 `LyricsOffsetStepPolicy`，完全不依赖 `LyricsUI` 和 `LyricsTranslation`。
  - `StatusItemProbeSupport`（6 个文件）与 `StatusItemProbeHost`（1 个文件）：引用 `LyricsUI` 视图、`KaraokeLineTiming` 及 `LyricsCore`（`LyricsLine.Attachments.InlineTimeTag`），完全不依赖 `LyricsTranslation`。
  - `LyricsXSettingsTests`（7 个文件）：仅普通 `import LyricsXFoundation`，无 `@testable import`，适合经 `LyricsFoundation` 总入口同时验证重导出。
- **非 `import` 的运行时与静态路径依赖核查**：
  - `LyricsX/Supporting Files/Base.lproj/Main.storyboard:379` 显式声明 `customClass="TitleAlignedMenuItemView" customModule="LyricsXFoundation"`。ObjC runtime 按定义模块名解析 Swift 类（`_TtC8LyricsUI24TitleAlignedMenuItemView`），`@_exported import` 不会在 `LyricsFoundation` 下注册类名，因此必须改为 `customModule="LyricsUI"`。
  - `LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkGradientShaders.metal` 通过 `Bundle.module` 打包为 `LyricsXPackage_<ModuleName>.bundle`；三个背景渲染测试（`NowPlayingBackdropRenderingTests.swift`、`ArtworkBackdropRenderingTests.swift`、`BackdropFrameCostProbes.swift`）硬编码了源码相对路径 `Sources/AppleMusicLyricsPanel/ArtworkGradientShaders.metal`。
  - `LyricsXPackage/Sources/LyricsXSettings/Settings.swift:94` 使用 `"LyricsXSettings.Unbundled"` 作为无 bundle 进程的回退目录名；`LyricsXSettingsTests` 中 `SettingsLocalizationTests.swift`、`OldSettingsWindowRemovalTests.swift` 硬编码了 `LyricsXPackage/Tests/LyricsXSettingsTests/Fixtures/...` 与 `LyricsXPackage/Sources/LyricsXSettings/...` 路径，`MenuBarKaraokeProgressPolicyTests.swift` 及 App 侧 3 个文件（`LyricsXSettingsWindowController.swift`、`AppleMusicSettingsControls.swift`、`TranslationSettingsControls.swift`）使用了模块限定符 `LyricsXSettings.Settings`。
  - `LyricsX.xcodeproj/project.pbxproj` 共有 5 个本地 package product 依赖条目：App 链接 4 个，小组件扩展链接 1 个。
  - 各模块的 `NSCoding` / `NSKeyedArchiver` 仅归档系统类 `NSColor`，未将自定义 Swift 模块名写入持久化文件；日志 subsystem（`com.JH.LyricsX.AppleMusicLyricsPanel.{Lyrics,Backdrop}`）与 App 侧类型/通知/启动参数（`LyricsXSettingsWindowController`、`LyricsXSettingsWindowStyle` 等）均不随模块改名而变。

## 提议方案

### 1. 拆分 `LyricsXFoundation`

| 模块 | 归属内容（共 54 文件） | 直接依赖 |
|---|---|---|
| `LyricsPolicies` | 35 个纯策略、数据模型与扩展文件：`AppleMusicTokenCheck`、`AppleMusicTokenStatus`、`ArtworkFingerprint`、`AudioOutputDevice`、`AutomaticLyricsReplacementWindow`、`HighResolutionArtworkPolicy`、`JapaneseAnnotation`、`KaraokeLineTiming`、`LocalLyricsSource`、`LyricsDisplayEligibilityPolicy`、`LyricsEditingPolicy`、`LyricsOffsetStepPolicy`、`LyricsPlaybackPositionPolicy`、`LyricsSearchCompletion`、`LyricsSearchPanelLayout`、`LyricsSearchPanelLayoutSwitch`、`LyricsSearchPanelOpening`、`LyricsSearchPanelResults`、`LyricsSearchResultPresentation`、`LyricsSelectionOverrideTable`、`LyricsSourceList`、`LyricsSourceOrderingPolicy`、`LyricsSourceSwitches`、`LyricsStoragePolicy`、`LyricsUserPickMark`、`LyricsWindowPresentationDecision`、`MenuBarLyricsLinePolicy`、`MenuItemTitleAlignmentPolicy`、`MusicLyricsWriteRecord`、`MusicPlayerExtensions`、`PlaybackRouteLyricsOffsets`、`PlayerLyricsSourcePolicy`、`PriorityOrderedCandidatePool`、`StringNormalization`、`TimestampedEntryTable` | `LyricsKit`、`MusicPlayer`、`OSToolbox` |
| `LyricsTranslation` | 5 个翻译与翻译设置策略文件：`AILyricsTranslation`、`AILyricsTranslationSettingsForm`、`LyricsTranslationEngine`、`LyricsTranslationSettingsPolicy`、`SystemLyricsTranslation` | `LyricsKit` |
| `LyricsUI` | 13 个 AppKit 视图与控件辅助文件：`AppleMusicLyricsWindowConfiguration`、`LyricsFilePromiseProvider`、`LyricsHUDWindowConfiguration`、`LyricsInteractionViews`、`LyricsSearchPanelSearchField`、`LyricsSearchResultsTable`、`MenuBarLyricsContentView`、`MenuBarMarqueeLabel`、`MenuBarMarqueeLabelCell`、`MenuItemSwitch`、`SecureColorUnarchiveTransformer`、`StatusMessageRowView`、`TitleAlignedMenuItemView` | `LyricsPolicies`、`OSToolbox` |
| `LyricsFoundation` | 1 个总入口文件 `LyricsFoundation.swift`，仅做 `@_exported import` 转发 | `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`、`LyricsKit`、`FoundationToolbox` |

- 只有总入口 `LyricsFoundation` 转发 `LyricsKit` 与 `FoundationToolbox`，三个子模块各自显式声明与 `import` 所需依赖，不对外二次重导出。
- 跨模块引用的符号仅在需要时调整为 `package` 或 `public`；已核查到的跨组引用均为既有 `public` API。

### 2. 统一改名（全员以 `Lyrics` 开头、不带 `X`）

| 现名 | 新名 |
|---|---|
| `LyricsXFoundation`（product 与 target） | `LyricsFoundation` |
| `AppleMusicLyricsPanel`（product 与 target） | `LyricsAppleMusicUI` |
| `LyricsXWidgetShared`（product 与 target） | `LyricsWidgetShared` |
| `LyricsXSettings`（product 与 target） | `LyricsSettings` |
| `LyricsXFoundationTests` | `LyricsFoundationTests` |
| `AppleMusicLyricsPanelTests` | `LyricsAppleMusicUITests` |
| `LyricsXWidgetSharedTests` | `LyricsWidgetSharedTests` |
| `LyricsXSettingsTests` | `LyricsSettingsTests` |

所有源码与测试目录通过 `git mv` 同步更名，保留完整 git 历史。

### 3. 使用方接入

- **App 与小组件扩展**：切换 `LyricsX.xcodeproj/project.pbxproj` 中全部 5 处 package product 依赖与源码中的 `import` / 模块限定名；`Main.storyboard` 中 `TitleAlignedMenuItemView` 的 `customModule` 改为 `LyricsUI`。
- **歌词面板（`LyricsAppleMusicUI`）**：不再依赖总入口，改为直接依赖 `LyricsPolicies` 与 `LyricsKit`。
- **状态栏探针（`StatusItemProbeSupport` / `StatusItemProbeHost` / `MenuBarLyricsTests`）**：切换为依赖 `LyricsUI`、`LyricsPolicies`（`StatusItemProbeSupport` 另加 `LyricsKit`），移除与翻译层的耦合及 `ToolbarSearchFieldProbes` 中多余的 `import`。
- **测试目标**：`LyricsFoundationTests` 保留单个测试 target，同时依赖 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI` 与 `LyricsFoundation`，所有 `@testable import` 指向被测类型实际所在模块；`LyricsSettingsTests` 通过 `LyricsFoundation` 接入被对比的策略/翻译/UI 类型，并更新硬编码源码路径。

### 非目标

- **不改包名 `LyricsXPackage`**：包目录名牵连 Xcode 工程本地包引用与全部文档命令，不属于模块命名。
- **不改测试专用 target 名称**：`StatusItemProbeSupport`、`StatusItemProbeHost`、`MenuBarLyricsTests` 不是对外产品模块。
- **不改 Xcode target 与 App 目录名**：`LyricsX`、`LyricsXHelper`、`LyricsXWidget` 以及 `LyricsX/AppleMusicLyrics/`、`LyricsX/Settings/` 保持原样。
- **不改类型名、通知名、启动参数与日志 subsystem**：`AppleMusicLyrics.HostEnvironment`、`LyricsXSettingsWindowController`、`-LyricsXSettingsWindowStyle`、`com.JH.LyricsX.AppleMusicLyricsPanel.{Lyrics,Backdrop}` 均保持不变，确保既有排查命令、测试与使用习惯不失效。
- **不拆分 `LyricsFoundationTests`**：拆成三个只增加测试过滤成本，无实际收益。
- **不将 `AppleMusicLyricsWindowConfiguration` 挪入 `LyricsAppleMusicUI`**：该文件仅由 App 使用，且面板仍处于 Swift 5 语言模式。
- **不修改已落地的历史提案快照与体检报告**：它们记录当时状态，仅更新当前有效的项目指令、实现说明、术语表与 CI 注释。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Package.swift` | 修改 | 新增 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI` target，并完成 4 个 product 与 4 个测试 target 改名及最小依赖收敛 | 建立清晰模块边界并统一 `Lyrics` 前缀命名 | 1, 2 |
| `LyricsXPackage/Sources/LyricsXFoundation/*` (54 files) | 移动/修改 | 按分层 `git mv` 至 `LyricsPolicies/` (35)、`LyricsTranslation/` (5)、`LyricsUI/` (13)、`LyricsFoundation/LyricsFoundation.swift` (1)，补显式 `import` | 拆分混合职责，由编译器保证策略层不依赖 UI 层 | 1 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/*` | 移动/修改 | 目录改名为 `LyricsFoundationTests/`，将 `@testable import` / `import` 指向实际子模块 | `@testable` 不穿透总入口的 `@_exported import` | 1 |
| `LyricsXPackage/Sources/AppleMusicLyricsPanel/*`、`Tests/StatusItemProbe*/*`、`Tests/MenuBarLyricsTests/*` | 修改 | 将 `import LyricsXFoundation` 替换为最小模块依赖（`LyricsPolicies` / `LyricsKit` / `LyricsUI`） | 面板与探针不再连带依赖翻译层 | 1 |
| `LyricsXPackage/Sources/AppleMusicLyricsPanel/`、`Tests/AppleMusicLyricsPanelTests/` | 移动/修改 | 改名为 `LyricsAppleMusicUI/` 与 `LyricsAppleMusicUITests/`，更新测试 `import` 与 3 处 `.metal` 源码路径 | 统一模块前缀，确保 Metal 测试路径正确 | 2 |
| `LyricsXPackage/Sources/LyricsXWidgetShared/`、`Tests/LyricsXWidgetSharedTests/` | 移动/修改 | 改名为 `LyricsWidgetShared/` 与 `LyricsWidgetSharedTests/`，更新测试 `import` 与 suite 名 | 统一模块前缀 | 2 |
| `LyricsXPackage/Sources/LyricsXSettings/`、`Tests/LyricsXSettingsTests/` | 移动/修改 | 改名为 `LyricsSettings/` 与 `LyricsSettingsTests/`，更新 `Unbundled` 回退名、模块限定名、测试 `import` 及硬编码路径 | 统一模块前缀，保持源码守卫测试绿灯 | 2 |
| `LyricsX.xcodeproj/project.pbxproj` | 修改 | 将 5 处 package product 依赖更新为 `LyricsFoundation`、`LyricsAppleMusicUI`、`LyricsWidgetShared`、`LyricsSettings` | 让 App 与小组件链接改名后的 product | 3 |
| `LyricsX/Supporting Files/Base.lproj/Main.storyboard` | 修改 | `TitleAlignedMenuItemView` 的 `customModule` 从 `LyricsXFoundation` 改为 `LyricsUI` | 让运行期 ObjC 类解析找到真实模块 | 3 |
| `LyricsX/**/*.swift`、`LyricsXWidget/**/*.swift` | 修改 | 替换全部 4 个旧模块 `import` 与 3 处 `LyricsXSettings.` 限定符及注释 | 接入新模块名 | 3 |
| `CLAUDE.md`、`AGENTS.md`、`Documentations/Internal/*.md`、`Documentations/LyricsTranslation.md`、`Documentations/Glossary.md`、`Documentations/README.md`、`.github/workflows/release.yml` | 修改 | 同步最新模块划分、源码路径、测试命令与注释 | 文档与代码同批保持准确 | 4 |

## 架构图

```text
Before:
  LyricsX (app) ──┬──> LyricsXFoundation (54 files: policies + translation + UI + re-exports)
                  ├──> AppleMusicLyricsPanel ──> LyricsXFoundation
                  ├──> LyricsXWidgetShared
                  └──> LyricsXSettings
  LyricsXWidget ─────> LyricsXWidgetShared
  StatusItemProbe* ──> LyricsXFoundation

After:
  LyricsX (app) ──┬──> ~ LyricsFoundation (1 file: @_exported re-export facade)
                  │       ├──> + LyricsPolicies (35 files) ──> LyricsKit, MusicPlayer, OSToolbox
                  │       ├──> + LyricsTranslation (5 files) ─> LyricsKit
                  │       ├──> + LyricsUI (13 files) ─────────> LyricsPolicies, OSToolbox
                  │       └──> LyricsKit, FoundationToolbox
                  ├──> ~ LyricsAppleMusicUI ──> LyricsPolicies, LyricsKit, MusicPlayer, OSToolbox, UIFoundation, MSDisplayLink
                  ├──> ~ LyricsWidgetShared ──> FoundationToolbox
                  └──> ~ LyricsSettings ──────> UIFoundationSettings, Dependencies, MetaCodable, OSToolbox

  LyricsXWidget ─────> ~ LyricsWidgetShared
  StatusItemProbe* ──> LyricsUI, LyricsPolicies, LyricsKit  (- LyricsTranslation)
  Main.storyboard ───> TitleAlignedMenuItemView (customModule: LyricsUI)
```

## 界面原型图

无。本次改动仅调整 SwiftPM 模块划分、命名与工程依赖，不新增也不修改任何界面布局或交互。

## 详细设计

### 总入口转发文件（`LyricsXPackage/Sources/LyricsFoundation/LyricsFoundation.swift`）

```swift
@_exported import FoundationToolbox
@_exported import LyricsKit
@_exported import LyricsPolicies
@_exported import LyricsTranslation
@_exported import LyricsUI
```

### `LyricsXPackage/Package.swift` 产品与目标结构

- `products` 保持四个对外库：`LyricsFoundation`、`LyricsAppleMusicUI`、`LyricsWidgetShared`、`LyricsSettings`。
- 新增内部目标：
  - `LyricsPolicies`: 依赖 `LyricsKit`、`MusicPlayer`、`OSToolbox`
  - `LyricsTranslation`: 依赖 `LyricsKit`
  - `LyricsUI`: 依赖 `LyricsPolicies`、`OSToolbox`
- `LyricsFoundation`: 依赖 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`、`LyricsKit`、`FoundationToolbox`。
- `LyricsAppleMusicUI`: 依赖 `LyricsPolicies`、`LyricsKit`、`MusicPlayer`、`OSToolbox`、`UIFoundation`、`MSDisplayLink`（维持 `.swiftLanguageMode(.v5)` 与 `.process("ArtworkGradientShaders.metal")`）。
- `StatusItemProbeSupport`: 依赖 `LyricsUI`、`LyricsPolicies`、`LyricsKit`。
- `StatusItemProbeHost`: 依赖 `StatusItemProbeSupport`、`LyricsUI`、`LyricsPolicies`、`LyricsKit`。
- `MenuBarLyricsTests`: 依赖 `StatusItemProbeSupport`、`StatusItemProbeHost`。
- `LyricsFoundationTests`: 依赖 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`、`LyricsFoundation`。
- `LyricsSettingsTests`: 依赖 `LyricsSettings`、`LyricsFoundation`（保持 `.swiftLanguageMode(.v6)` 与 `.copy("Fixtures")`）。
- `LyricsAppleMusicUITests`: 依赖 `LyricsAppleMusicUI`、`LyricsUI`、`LyricsKit`、`UIFoundation`（保持 `.swiftLanguageMode(.v5)`；主 target `LyricsAppleMusicUI` 不依赖 `LyricsUI`，仅测试中的 `PanelWindowDragTests` 复用 `AppleMusicLyricsWindowConfiguration`）。
- `LyricsWidgetSharedTests`: 依赖 `LyricsWidgetShared`。

### 运行时关键点

- `Main.storyboard` 中 `LV9-pp-2tz` 节点：`customClass="TitleAlignedMenuItemView" customModule="LyricsUI"`。
- `LyricsAppleMusicUI` 的 Metal 着色器通过 `Bundle.module` 自动加载 `LyricsXPackage_LyricsAppleMusicUI.bundle` 中的默认金属库，需在打包后的 `.app` 中实查资源包存在且启动无报错。

## 影响

- **用户可见变化**：无任何功能、界面或交互变化。
- **配置与数据兼容**：偏好文件 `Settings.json`、钥匙串条目、App Group 小组件快照、`UserDefaults` 键名与 `.lrcx` 歌词文件格式完全不变；`ArchivedColor` 仅归档系统 `NSColor`，不受模块改名影响。
- **发布流程**：`Release.zsh` 与 GitHub Actions 会打包改名后的 `LyricsXPackage_LyricsAppleMusicUI.bundle`，下次发版前应执行一次 `gh workflow run release.yml --ref develop` 试运行，验证签名与公证无误。

## 落地步骤

1. **✅ 拆分 `LyricsXFoundation` 为 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI` 与总入口 `LyricsFoundation`** —— 改动地图第 1–4 行
   - 依赖：无
   - 行为：
     - `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`、`LyricsFoundation` 各自独立编译通过，策略层不依赖界面层与翻译层。
     - 面板与菜单栏探针切换到最小模块依赖，不再依赖 `LyricsTranslation`。
     - `LyricsFoundationTests` 全部测试在新模块划分下编译并通过。
   - 验收：运行 `queued-build swift build --target LyricsPolicies|LyricsTranslation|LyricsUI|LyricsFoundation` 与 `LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter LyricsFoundationTests` → 全部退出码 0，测试全绿。
   - 证据：7 个目标（`LyricsPolicies`、`LyricsTranslation`、`LyricsUI`、`LyricsFoundation`、`AppleMusicLyricsPanel`、`StatusItemProbeSupport`、`StatusItemProbeHost`）独立 `swift build --target` 均退出码 0；`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter LyricsFoundationTests` 退出码 0，`375 tests in 13 suites passed`（含 macOS 27 既有的 1 条 known issue）。

2. **✅ 重命名其余三个包产品模块与测试目标（`LyricsAppleMusicUI`、`LyricsWidgetShared`、`LyricsSettings`）** —— 改动地图第 1、5–7 行
   - 依赖：步骤 1
   - 行为：
     - 包内全部四个产品模块与四个测试目标统一以 `Lyrics` 开头、不带 `X`。
     - `LyricsAppleMusicUITests` 的无头测试与 Metal 背景离屏渲染测试在新路径与新资源包名下通过。
     - `LyricsSettingsTests`（含全部源码与本地化守卫测试）与 `LyricsWidgetSharedTests` 全部通过。
   - 验收：在 `LyricsXPackage/` 下带 `LYRICSX_USE_LOCAL_DEPENDENCY=1` 运行 `LyricsFoundationTests`、`LyricsSettingsTests`、`LyricsWidgetSharedTests`（`--no-parallel` 避开既有 `WidgetDataStoreTests` 并行竞态）及 `LyricsAppleMusicUITests` 的无头与 Metal 背景套件 → 全部退出码 0。
   - 证据：五组 `swift test` 均退出码 0：`LyricsFoundationTests`（375 passed，1 known issue）、`LyricsSettingsTests`（191 passed）、`LyricsWidgetSharedTests --no-parallel`（43 passed）、`LyricsAppleMusicUITests` 无头（36 passed）与 Metal 背景（42 passed）；`rg` 核对 `LyricsXPackage/` 无非保留旧模块名残留。

3. **✅ 切换 App、小组件扩展、Storyboard 与 Xcode 工程到新模块名** —— 改动地图第 8–10 行
   - 依赖：步骤 2
   - 行为：
     - `LyricsX`（含 `LyricsXHelper` 与 `LyricsXWidget`）通过 umbrella workspace 完整编译通过。
     - 编出的 `.app` 包含 `LyricsXPackage_LyricsAppleMusicUI.bundle` 及编译后的 `default.metallib`。
     - `Main.storyboard` 中 `TitleAlignedMenuItemView` 指向 `LyricsUI`，且源码与工程文件中无旧模块名残留。
     - `LyricsSettingsTests` 的源码守卫测试在新 App 源码上依然全绿。
   - 验收：`queued-build swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug --derived-data-path ...` 退出码 0；核对构建产物含 `LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib`（或对应 bundle 内 `.metallib`）；`rg` 检查源码与工程文件无旧模块名残留；重跑 `LyricsSettingsTests` 退出码 0。
   - 证据：`swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug` 退出码 0（1m32s，`-DAppleInternal` 30 处）；`LyricsX-Debug.app/Contents/Resources/LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib` 存在；`rg` 核对源码与 `project.pbxproj` 零残留；`LyricsSettingsTests` 退出码 0（191 passed）。

4. **✅ 同步项目文档与构建/测试指令** —— 改动地图第 11 行
   - 依赖：步骤 3
   - 行为：
     - `CLAUDE.md`、`AGENTS.md`、实现说明、术语表、文档索引与 CI 注释全部同步到新模块名、路径与测试命令。
     - 历史提案与保留的日志 subsystem / 类型名 / 启动参数保持不变。
   - 验收：`rg 'LyricsXFoundation|AppleMusicLyricsPanel|LyricsXWidgetShared|LyricsXSettings' CLAUDE.md AGENTS.md Documentations/Internal Documentations/README.md Documentations/LyricsTranslation.md Documentations/Glossary.md .github/workflows/release.yml` 仅命中明确保留项（日志 subsystem、启动参数、`LyricsXSettingsWindowController` 等）；重跑 `LyricsSettingsTests` 退出码 0。
   - 证据：`rg` 核对上述全部活跃文档（含 `Documentations/README.md`）与 `.github/workflows/release.yml` 仅命中 `LyricsXSettingsWindowController`、`-LyricsXSettingsWindowStyle`、`com.JH.LyricsX.AppleMusicLyricsPanel.{Lyrics,Backdrop}` 及 `AppleMusicLyricsAnimation.md:920` 历史报错原文；`LyricsSettingsTests` 退出码 0（191 passed）。

C1. **✅ 检查点：端到端完整构建、全量测试与实机启动核验** —— 依赖：步骤 1、2、3、4
   - 验收：经 workspace 完成 Debug 构建（退出码 0）；全量通过 `LyricsFoundationTests`、`LyricsSettingsTests`、`LyricsWidgetSharedTests`（`--no-parallel`）、`LyricsAppleMusicUITests` 关键无头与 Metal 套件、`MenuBarLyricsTests`（`StatusItemTextParityProbes|StatusItemKaraokeProbes|StatusMenuTitleAlignmentProbes|StatusItemFixedLengthProbes|ToolbarSearchFieldProbes`）；检查编出产物与运行时类符号/着色器（如本机无冲突实例则后台启动核验，否则静态核验并将界面确认列为「要你看」）。
   - 证据：workspace Debug 构建退出码 0；`LyricsFoundationTests`（375）、`LyricsSettingsTests`（191）、`LyricsWidgetSharedTests`（43）、`LyricsAppleMusicUITests` 无头（36）与 Metal（42）、`MenuBarLyricsTests` 中 4 组探针全绿，`StatusItemTextParityProbes` 4 项差异经基线 `develop` 对照为基线既有失败；`otool -oV` 与 `strings` 确认 `LyricsX-Debug.debug.dylib` 与 `Main.storyboardc` 均精确匹配 `_TtC8LyricsUI24TitleAlignedMenuItemView`，`default.metallib` 含全部 10 个着色器函数。要你看：重启新版 Debug 版后打开 Apple Music 风格歌词面板确认渐变背景正常渲染，并打开状态栏菜单确认「歌词偏移」行正常显示与对齐（本机当前运行着用户的 `LyricsX-Debug` 调试实例，未做后台重启以免打扰）。

## 实测结果

在 `JH's Mac Studio Ultra`（macOS 27.2，Xcode 27.2）的功能树 `MxIris-LyricsX-Project-SplitLyricsXFoundation` 上完成全部验证：

| 验证项 | 命令摘要 | 结果 |
|---|---|---|
| Workspace Debug 构建 | `queued-build swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug` | 退出码 0（1m32s，`-DAppleInternal` 30 处，零新增警告） |
| 子模块独立编译 | `swift build --target LyricsPolicies\|LyricsTranslation\|LyricsUI\|LyricsFoundation\|LyricsAppleMusicUI\|StatusItemProbeSupport\|StatusItemProbeHost` | 全部退出码 0 |
| `LyricsFoundationTests` | `LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsFoundationTests` | 退出码 0（375 tests in 13 suites passed，含 macOS 27 既有的 1 条 known issue） |
| `LyricsSettingsTests` | `LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsSettingsTests` | 退出码 0（191 tests passed） |
| `LyricsWidgetSharedTests` | `LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --no-parallel --filter LyricsWidgetSharedTests` | 退出码 0（43 tests in 7 suites passed） |
| `LyricsAppleMusicUITests`（无头 + Metal） | `swift test --filter "SyllableSweep…"` 与 `swift test --filter "NowPlayingBackdrop\|ArtworkBackdrop\|ArtworkGradient\|ArtworkRendering"` | 均退出码 0（36 + 42 tests passed） |
| `MenuBarLyricsTests` 探针 | `StatusItemFixedLengthProbes`、`StatusItemKaraokeProbes`、`StatusMenuTitleAlignmentProbes`、`ToolbarSearchFieldProbes` | 4 组全绿；`StatusItemTextParityProbes` 4 项差异（`Señorita 🎵` 各 8 px）在基线 `develop` 复测逐像素一致，属基线既有失败 |
| 二进制与资源包静态核验 | `otool -oV` / `strings` 查 `LyricsX-Debug.debug.dylib`、`Main.storyboardc`、`LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib` | 类名 `_TtC8LyricsUI24TitleAlignedMenuItemView` 完全一致，全部 10 个 Metal 着色器函数齐全 |

- **未做的验证**：因本机正运行着用户从 Xcode 启动的 `LyricsX-Debug` 实例，未在后台重复启动新编出的 `LyricsX-Debug.app`，改以二进制/storyboardc/metallib 核验并将面板与状态栏菜单视觉核对列入交付「要你看」清单；CI 签名与公证试运行推迟至合并落地发版前。

## 后续项

- **PR #201（客户端歌曲 ID 解析器）合入后的模块归属**：PR #201 截至本次开工仍未合并；将来若合入并引入多个播放环境适配器，可再评估是否将 `AudioOutputDevice` 与它们一并从 `LyricsPolicies` 拆出为 `LyricsPlayback`。
- **发版前 CI 试运行**：合并落地后，下次发版前执行 `gh workflow run release.yml --ref develop`，确认改名后的 product 与资源包可正常签名并通过公证。
- **基线既有的 `StatusItemTextParityProbes` 4 项差异**：`develop` 基线上 `Señorita 🎵` 存在 8 px 差异（推测由 `befb5f03` 垂直对齐改动引入），与本提案无关，留待后续单独排查。

## 决策日志

| 日期 | 变更 | 说明 |
|---|---|---|
| 2026-11-15 | Created as Draft | 按「纯策略 / 翻译 / AppKit 视图」拆成三个 target，保留原总入口做转发 |
| 2026-11-15 | 定名三个新模块 | 定为 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`，统一以 `Lyrics` 开头、不带 `X`，与 LyricsKit 的 `LyricsCore`/`LyricsService`/`LyricsServiceUI` 不重名 |
| 2026-11-15 | 总入口与测试改名 | 总入口改名 `LyricsFoundation`，测试改名 `LyricsFoundationTests` |
| 2026-11-15 | 面板与小组件模块改名 | `AppleMusicLyricsPanel` 改名 `LyricsAppleMusicUI`，`LyricsXWidgetShared` 改名 `LyricsWidgetShared` |
| 2026-11-16 | 归位 0028、0029 新增文件 | `ArtworkFingerprint`、`PlaybackRouteLyricsOffsets` 归入 `LyricsPolicies`，`AudioOutputDevice` 当时暂留待定 |
| 2026-12-20 | 定下增量归属 | 0036 引入的 `LyricsXSettings` 一并改名为 `LyricsSettings`（测试改名 `LyricsSettingsTests`）以落实全员去 `X` 规则；PR #201 仍未合并，暂不为单文件新建模块，将 `AudioOutputDevice` 归入 `LyricsPolicies`；2026-11-16 之后新增的 22 个文件按职责归入对应三层 |
| 2026-12-20 | 可选工序 | 用了带验收，没用每步交给 subagent |
| 2026-12-20 | Accepted | 用户批准，按带验收流程补齐改动地图、架构图与落地步骤，开始实现 |
| 2026-12-20 | 实现完成，待用户看过后收尾 | 全部 4 步与检查点 C1 验收通过；显式判断文档同步：不新增独立使用指南或实现说明（既有 14 篇实现说明、`CLAUDE.md`、`AGENTS.md`、`Glossary.md`、`Documentations/README.md` 已同批同步），无新增项目术语 |
