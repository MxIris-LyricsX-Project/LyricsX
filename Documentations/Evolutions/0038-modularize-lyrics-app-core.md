# 0038 - 拆出 LyricsUtilities 与 LyricsAppCore，分解 AppController 并收口核心依赖

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-20
- **最后更新**: 2026-12-23
- **所属愿景**: [LyricsX 应用模块化](../Visions/AppModularization.md)
- **关联提案**: [draft-split-lyricsx-foundation](draft-split-lyricsx-foundation.md)
- **实现分支 / PR**: `feature/modularize-lyrics-app-core`
- **配套文档**: 随本次同步既有实现说明、术语表与项目指令文档
- **网页版**: [0038-modularize-lyrics-app-core.html](0038-modularize-lyrics-app-core.html)

## 摘要

在 `LyricsXPackage` 中新建 `LyricsUtilities` 与 `LyricsAppCore` 两个模块，将主应用里的纯工具扩展、核心运行时服务以及拆责重构后的 `AppController` 迁入本地包，并通过 `swift-dependencies` 向各界面层暴露；同时将核心层依赖的 `GenericID` 与 `SwiftCF` 收口进 `Package.swift`，清理主工程中的重复依赖与两处旧 `Regex` 引用。用户看到的所有功能与配置行为保持完全不变，开发者获得编译期单向依赖边界与可直接 `swift test` 的核心逻辑。

## 动机

完整方向与整体取舍见愿景《[LyricsX 应用模块化](../Visions/AppModularization.md)》。本提案作为第 1 期落地，专门解决阻碍后续界面模块拆分的四处根因：

- **`Utility ↔ Component` 双向耦合锁死底座**：`LyricsX/Utility/Extension.swift:233-234,292` 反向读写 `Component/LyricsMetadata+Extension.swift` 与 `Component/PlaybackRouteLyricsOffsetController.swift`，不先拆清底座与核心层，任何上层界面模块都无法独立迁入 `LyricsXPackage`。
- **`AppController.swift` 单体过重（2,134 行）且不可单测**：一个类同时承担播放行同步、词源与 Apple Music Token 校验、自动/补充搜索与候选池、本地歌词与 Apple Music 写回、翻译调度、小组件数据桥接 7 块职责，且锁在 App target 中，导致 `LyricsSettingsTests/LyricsSourceSwitchChangesTests.swift` 等测试只能用正则扫描源码文本。
- **核心第三方依赖在主工程与本地包之间重复维护**：`GenericID` 与 `SwiftCF` 挂在 `LyricsX.xcodeproj` 上而不在 `LyricsXPackage/Package.swift` 中；主工程还留有一条无 `package` 字段的重复 `MarqueeLabel` 条目（`E983FA202C85EA6E00170CF7`）；`AppController.swift:649` 与 `Utility/Extension.swift:263` 仍隐式依赖即将从 `LyricsKit` 移除的第三方 `Regex` 库。
- **调试与正式环境标识符靠 `#if DEBUG` 硬编码在全局常量中**：`LyricsX/Utility/Global.swift:12-22` 直接用编译宏决定 `groupIdentifier` / `sharedSuiteName` / `helperIdentifier` / `errorDomain`，搬进独立 SwiftPM target 后必须改为由 App 壳显式注入，才能同时保证 Release 打包与单元测试隔离。

## 前期调研

- **主应用底层与核心文件盘点**：
  - `LyricsX/Utility/` 共 18 个文件（1,952 行）：纯工具 12 个（`CXExtensions/` 8 文件、`CombineExtension.swift`、`StdExtension.swift`、`Then.swift`、`CFExtension.swift`）零业务状态；`Observation.swift` 依赖 `AppKit`（KVO/Notification/Cocoa Binding）；`Global.swift`（337 行）与 `Extension.swift`（308 行）混装了纯队列、App 环境常量、业务 `DefaultsKeys`、歌词优先级/持久化/过滤/路由偏移与含 `#imageLiteral` 的 `MusicPlayerName.icon`；其余 `KeyboardShortcutNames.swift`、`IBInspection.swift`、`Polyfill.swift` 属于界面/壳层。
  - `LyricsX/Component/` 共 17 个文件（5,611 行）：除 `AppDelegate.swift`（764 行，壳入口）、`HelperLoginItem.swift`（25 行，登录项）与 `ChineseConverter+Singleton.swift`（30 行，绑定 `OpenCC` 留在壳内注入）外，其余 14 个文件均为无界面业务服务与 `AppController.swift`（2,134 行）。
  - `LyricsX/Utility/Global.swift` 与 `LyricsX/Component/AppController.swift` 中有两处第三方 `Regex` 使用：`AppController.swift:649`（`Regex(#"\n{3,}"#)`）与 `Extension.swift:263`（`NSRegularExpression.Options` 薄包装），均可零行为差异地替换为系统 `NSRegularExpression`。
  - `LyricsX/Component/AITranslationService.swift`、`LyricsSourceTokenStore.swift`、`HighResolutionArtworkService.swift`、`UserDefaultsMigrator.swift` 均通过 `Bundle.main.bundleIdentifier ?? "com.JH.LyricsX"` 生成 Keychain service 或缓存目录，迁入本地包后在宿主 App 进程内行为完全一致，且可为测试提供注入构造器。
- **本地化默认 bundle 核查**：查 `MacOSX27.2.sdk` 中 `Foundation.swiftinterface:21992-21997`，`String.init(localized:table:bundle:locale:comment:)` 默认 `bundle: Bundle? = nil`（运行时查 `Bundle.main`），`NSLocalizedString` 亦默认查 `Bundle.main`。因此 `AITranslationService`、`SystemLyricsTranslationStatus`、`LyricsTranslationCoordinator` 迁入 `LyricsAppCore` 后无需修改文案查找逻辑。
- **源码守卫测试约束核查（`LyricsXPackage/Tests/LyricsSettingsTests/`）**：
  - `MovedKeyLiteralTests.swift:38` 仅扫描 `LyricsX/` 且硬编码 `#expect(scannedFileCount > 50)`，第 1 期迁出 26 个文件后仍暂大于 50，但必须同步扩展至扫描 `LyricsX/` 与 `LyricsXPackage/Sources/` 以持续保护迁入包内的代码并兼容后续各期。
  - `RetiredDefaultsTests.swift`、`LyricsSourceOrderingModeLegacyKeyTests.swift`、`LyricsSourceSwitchChangesTests.swift`、`ApplicationLifecycleOrderTests.swift`、`LabSettingsPageTests.swift` 分别引用 `LyricsX/Utility/Global.swift`、`LyricsX/Component/UserDefaultsMigrator.swift`、`LyricsX/Component/AppController.swift`、`LyricsX/Component/AppDelegate.swift` 的路径或符号名。
- **验证过什么**：
  - **小实验 1：7 个待收口第三方包与 `MediaRemoteAdapter` / `UIFoundationSettingsUI` 在纯命令行 `swift build`（Swift 6.2）下的兼容性** —— 做法：在 `Package.swift` 中引入 `GenericID`、`SwiftCF`、`SnapKit`、`KeyboardShortcuts`、`MarqueeLabel`、`TouchBarHelper`、`LaunchAtLogin-Legacy`、`mediaremote-adapter` 并建探针 target `SpikeDependencyProbe`（`.swiftLanguageMode(.v5)`）引用全部模块真实符号；结论：全部 10 个库在纯命令行 Swift 6.2 工具链下一次编译通过；证据：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift build --target SpikeDependencyProbe --scratch-path /Volumes/DerivedData/Agents.noindex/antigravity/SwiftPM/MxIris-LyricsX-Project-SpikePackageDeps/LyricsX` → `EXIT_CODE=0`，`Build complete! (35.28 sec)`；分支 `spike/modularize-lyrics-app-core-deps`（本地 `abb7b20f`，未推送）。
  - **小实验 2：从 `LyricsX.xcodeproj` 移除重复的 `GenericID`、`SwiftCF` 与孤立 `MarqueeLabel` 并经本地包传递暴露后的 Xcode umbrella workspace 构建与 trait 核验** —— 做法：在 `SpikeDependencyProbe` 中 `@_exported import GenericID` 与 `@_exported import SwiftCF`，从 `project.pbxproj` 移除重复的 `GenericID` / `SwiftCF` 远端包及无 `package` 的 `MarqueeLabel`（`E983FA20`），通过 umbrella workspace 编译 `LyricsX` Debug；结论：App target 原有 `import GenericID` / `import SwiftCF` 零报错、零重复符号、零新增警告，`UIFoundation` 的 `-DAppleInternal` 计数保持 30 处不变；证据：`queued-build swift-xcode-build build --workspace .../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug` → `EXIT_CODE=0`，`** BUILD SUCCEEDED ** 1m39s`，`grep -c -- '-DAppleInternal'` 为 `30`；分支 `spike/modularize-lyrics-app-core-deps`（本地 `abb7b20f`，未推送）。

## 提议方案

### 1. 新建基础工具模块 `LyricsUtilities`（Swift 5）

承载零业务状态、零 `UserDefaults`、零 `Component` 依赖的通用基础设施：
- 从 `LyricsX/Utility/` 迁入：`CXExtensions/`（8 文件）、`CombineExtension.swift`、`StdExtension.swift`、`Then.swift`、`Observation.swift`、`CFExtension.swift`（依赖 `SwiftCF` 和 `LyricsPolicies`），以及原 `Global.swift` 中的队列与基础工具（`DispatchQueue.lyricsDisplay`、`isOnLyricsDisplay`、`performOnLyricsDisplayQueue`、`CAMediaTimingFunction.mystery`/`.swiftOut`、`log(_:file:line:)`）。
- `LyricsUtilities` 显式依赖 `LyricsPolicies` 与 `SwiftCF`（并 `@_exported import SwiftCF` 以在过渡期平滑承接主工程中尚未迁出的桌面歌词视图），完全不依赖 `LyricsSettings`、`MusicPlayer`、`GenericID` 或业务单例。
- 顺带将泛型辅助中的单字母泛型参数改为完整描述性名称（如 `performOnLyricsDisplayQueue<Result>`）。

### 2. 新建应用核心模块 `LyricsAppCore`（Swift 5）

承载主应用运行时状态、服务编排与数据访问层，依赖 `LyricsUtilities`、`LyricsFoundation`、`LyricsSettings`、`LyricsWidgetShared`、`MusicPlayer`、`GenericID`、`Dependencies`、`OSToolbox`（`@_exported import GenericID` 以承接过渡期主 App 中的 `defaults[...]` 调用）：

- **显式壳配置与环境注入（`LyricsAppConfiguration` 与 `LyricsAppEnvironment`）**：
  - `LyricsAppConfiguration` 封装原 `#if DEBUG` 宏定义的 `groupIdentifier`、`sharedSuiteName`、`helperIdentifier`、`errorDomain` 及对应的 `standardDefaults` / `groupDefaults` / `sharedDefaults` 实例，提供 `.production` 与 `.development` 静态配置，由 `AppDelegate` 在启动最早期按主 App target 的 `#if DEBUG` 配置到 `LyricsAppRuntime.configure(...)`，同时允许单元测试通过 `swift-dependencies` 注入隔离配置。
  - `LyricsAppEnvironment` 封装壳专属能力：`convertChineseText: @Sendable (String) -> String`（由主 App 壳注入 `ChineseConverter.shared?.convert($0) ?? $0`，不把锁定分支的 `SwiftyOpenCC` 引入 `Package.swift`）和 `terminateApplication: @Sendable () -> Void`（由主 App 壳注入 `NSApplication.shared.terminate(nil)`）。
- **独立运行时服务与领域扩展迁入**：
  - 迁入 `SelectedPlayer.swift`（`MusicPlayers.Selected` 与 `currentPlayerBundleIdentifier`）、`PlaybackRouteLyricsOffsetController.swift`、`LyricsSourceTokenStore.swift`、`AITranslationService.swift`、`HighResolutionArtworkService.swift`、`ArtworkSimilarityScorer.swift`、`UserDefaultsMigrator.swift`、`StaleWidgetExtensionTerminator.swift`、`WidgetReloadCoordinator.swift`、`Lyrics+Language.swift`、`LyricsMetadata+Extension.swift`、`LyricsTranslationPreferences.swift`、`SystemLyricsTranslationStatus.swift`。
  - 从原 `Global.swift` 与 `Extension.swift` 迁入业务部分：`UserDefaults.DefaultsKeys`、`Lyrics` 优先级与元数据扩展、`Lyrics.associateWithTrack`、`Lyrics.persistDestination`、`Lyrics.persist()`、`Lyrics.filtrate()`、`Lyrics.adjustedOffset` / `adjustedTimeDelay`、`MusicTrack` 脚本扩展、`SettingsSnapshotReader` 歌词路径扩展、`MusicPlayerName.init?(index:)`。其中 `Extension.swift` 和 `MusicLyricsWriter` 中的两处第三方 `Regex` 替换为系统 `NSRegularExpression`，移除对 `ddddxxx/Regex` 的隐式依赖。
  - 保留 `MusicPlayerName.icon`（含 `#imageLiteral`）、`MusicPlayerName.preferredPlayerTitle`、`Settings.DesktopLyrics.desktopLyricsFont`、`NSFont` fallback 构造器、`NSImage.scaled(to:)`、`KeyboardShortcutNames.swift`、`IBInspection.swift`、`Polyfill.swift` 及 Search/HUD 标识符在 `LyricsX/Utility/`，留待第 2–4 期随界面与图片资产迁移。
- **将 `AppController` 拆解为 7 个职责清晰的协作者 + 轻量门面 `LyricsPlaybackCoordinator`**：
  1. `LyricsProviderCoordinator`：持有 `lyricsManager: LyricsProvider` 与 `@Published private(set) var appleMusicTokenCheck`，处理 `reloadProviders()`、生成号防乱序与 Apple Music 源就绪回调。
  2. `LyricsLineSynchronizer`：持有 `previousPlaybackState` 与 `currentLineCheckSchedule`，在 `DispatchQueue.lyricsDisplay` 上计算并回调当前行索引，封装零时间暂停保护与单曲循环回卷边缘计时。
  3. `LyricsLibraryRepository`：负责手选覆盖读取与记录（`rememberSelection`）、自动本地查找、搜索失败回退缓存、列举本地歌词（`localLyricsChoices`）与导入文本解析（LRC/LRCX/TTML）。
  4. `MusicLyricsWriter`：独占串行 `musicScriptingQueue`，负责 `writeLyrics(for:lyrics:automatically:)`、`removeRejectedLyrics(of:currentLyrics:)` 与纯文本/双语/简繁转换格式化（调用注入的 `convertChineseText`）。
  5. `LyricsSearchCoordinator`：负责构造搜索请求、自动搜索与优先级窗口、补充搜索、维护 `PriorityOrderedCandidatePool<Lyrics>` 与钉住状态、封面相似度异步加分、`advanceToNextCandidate()` 与 `adoptCandidates(...)`，发布 `candidateSwitchOutcomes`。
  6. `LyricsTranslationCoordinator`：负责 AI 与系统翻译请求组装、优先级窗口等待、已存译文复用、翻译状态写回与发布 `@Published private(set) var systemTranslationLanguagePairToDownload`。
  7. `LyricsWidgetBridge`：封装 `WidgetDataStore`、`WidgetCoverArtworkCache`、`WidgetReloadCoordinator`，负责小组件快照构建、退出清理（`retireSnapshot`）与远程播放控制（`togglePlayback`、`skipToNextTrack`、`skipToPreviousTrack`）。
  8. `LyricsPlaybackCoordinator`：对外统一协调门面（继承 `NSObject` 以保留 `@objc dynamic var lyricsOffset: Int` 支持状态栏菜单 Cocoa Binding），持有单一数据源 `@Published public var currentLyrics: Lyrics?`、`@Published public var currentLineIndex: Int?` 及各协作者引用，并按原有精确队列契约串联事件流。
- **经 `swift-dependencies` 注册暴露**：
  - 在 `DependencyValues` 上注册 `lyricsPlayback`（`LyricsPlaybackCoordinator`）、`lyricsProviders`（`LyricsProviderCoordinator`）、`playbackRouteOffsets`（`PlaybackRouteLyricsOffsetController`）、`artworkSimilarityScorer`（`ArtworkSimilarityScorer`）、`highResolutionArtwork`（`HighResolutionArtworkService`）、`lyricsAppConfiguration` 与 `lyricsAppEnvironment`。
  - 主 App 侧全部调用方（`AppDelegate`、4 个 `Controller/`、`LyricsHUD`、`Search`、`Settings` 控件/Sheet、`TouchBar`、`AppleMusicLyricsWindowController`、`WidgetPlaybackIntents`）切换为通过 `@Dependency(\.lyricsPlayback)` 等访问，彻底删除 `LyricsX/Component/AppController.swift`。

### 3. 主工程依赖收口与测试升级

- 在 `LyricsXPackage/Package.swift` 中新增 `GenericID`（`from: "1.8.0"`）与 `SwiftCF`（`from: "0.2.2"`），新增 `LyricsUtilities`、`LyricsAppCore` 两个 library product 与 `LyricsAppCoreTests` 测试目标。
- 在 `LyricsX.xcodeproj/project.pbxproj` 中：为 `LyricsX` target 链接 `LyricsUtilities` 与 `LyricsAppCore`；移除重复的 `GenericID`、`SwiftCF` 远端包引用，并清理孤立重复的 `MarqueeLabel` 条目（`E983FA202C85EA6E00170CF7`）。
- 新建 `LyricsAppCoreTests` 覆盖拆出的核心协作者；升级 `LyricsSettingsTests` 中的 `MovedKeyLiteralTests` 为扫描 `LyricsX/` 与 `LyricsXPackage/Sources/`，更新其余路径守卫指向新位置，并将 `LyricsSourceSwitchChangesTests` 升级为直接验证 `LyricsProviderCoordinator`。

### 非目标

- **不迁出任何界面控制器、自定义视图或 Storyboard**：`Search/`、`LyricsHUD/`、`Settings/`、`Controller/`、`View/`、`TouchBar/`、`AppleMusicLyrics/` 与 `Main.storyboard` 留待第 2–5 期，避免单期范围失控。
- **不改动图片资源或本地化文案表**：`Assets.xcassets`（含 14 处 `#imageLiteral`）与 `Localizable.xcstrings` 维持原位，图片随第 2–4 期界面模块迁入 SPM 资源。
- **不把 `SwiftyOpenCC`、`Sparkle`、`HelperLoginItem` 或 `WidgetPlaybackIntents.swift` 迁入本地包**：理由见愿景《[LyricsX 应用模块化](../Visions/AppModularization.md)》「不在此愿景内」。
- **不将新模块升至 Swift 6 严格并发模式**：`LyricsUtilities` 与 `LyricsAppCore` 显式使用 `.swiftLanguageMode(.v5)`，聚焦结构拆解，不叠加并发模式改造风险。
- **不更改持久化格式、键名、文件路径或日志 subsystem**：`Settings.json`、`UserDefaults` 键名、Keychain service（`<bundleID>.ai-lyrics-translation` / `<bundleID>.lyrics-source-tokens`）、高清封面缓存目录（`HighResolutionArtwork-2`）和 `com.JH.LyricsX.AppController` 日志 subsystem 均保持不变。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Package.swift` | 修改 | 新增 `GenericID`、`SwiftCF` 依赖，新增 `LyricsUtilities`、`LyricsAppCore`（产品与目标，Swift 5）及 `LyricsAppCoreTests` | 建立底层工具与核心运行时模块边界并收口核心依赖 | 1, 2, 4 |
| `LyricsX/Utility/{CXExtensions/*,CombineExtension,StdExtension,Then,Observation,CFExtension}.swift` → `LyricsXPackage/Sources/LyricsUtilities/` | 移动/修改 | `git mv` 迁入 `LyricsUtilities`，调整公开访问级别与完整泛型参数名，`LyricsUtilities.swift` 承载队列与基础工具及 `@_exported import SwiftCF` | 沉淀纯工具底座，消除对业务层的反向依赖 | 1 |
| `LyricsX/Utility/Global.swift`、`Extension.swift` | 拆分/修改 | 队列/计时/日志进 `LyricsUtilities`；运行时常量、业务 `DefaultsKeys`、歌词优先级/持久化/过滤/路由偏移与 `MusicTrack`/`SettingsSnapshotReader` 扩展进 `LyricsAppCore`（替换 `Regex` 为 `NSRegularExpression`）；仅保留含 `#imageLiteral`/AppKit 字体与 Search/HUD 标识符于 `LyricsX/Utility/` | 彻底切断 `Utility ↔ Component` 双向循环与旧 `Regex` 传递依赖 | 1, 2 |
| `LyricsXPackage/Sources/LyricsAppCore/Runtime/` · `LyricsAppConfiguration`, `LyricsAppEnvironment`, `LyricsAppRuntime`, `DependencyValues+LyricsAppCore` | 新增 | 定义壳配置、繁简转换/退出回调环境、初始化配置入口与 `swift-dependencies` 注册键 | 替代 `#if DEBUG` 宏硬编码并解耦 `OpenCC` 与 `NSApplication.shared.terminate` | 2, 5 |
| `LyricsX/Component/SelectedPlayer.swift`、`LyricsMetadata+Extension.swift`、`Lyrics+Language.swift`、`LyricsTranslationPreferences.swift`、`SystemLyricsTranslationStatus.swift` → `LyricsXPackage/Sources/LyricsAppCore/` | 移动/修改 | 迁入 `LyricsAppCore`，补 `public` 访问级别与显式 `import` | 将播放器代理与核心领域扩展归入核心层 | 2 |
| `LyricsX/Component/{PlaybackRouteLyricsOffsetController,LyricsSourceTokenStore,AITranslationService,HighResolutionArtworkService,ArtworkSimilarityScorer,UserDefaultsMigrator,StaleWidgetExtensionTerminator,WidgetReloadCoordinator}.swift` → `LyricsXPackage/Sources/LyricsAppCore/Services/` | 移动/修改 | 迁入 `LyricsAppCore`，支持依赖/配置注入并统一读取 `LyricsAppConfiguration`，调整 `public` 接口 | 让全部独立运行时服务脱离 App target 并可独立单测 | 3 |
| `LyricsXPackage/Sources/LyricsAppCore/Coordinators/` · `LyricsProviderCoordinator`, `LyricsLineSynchronizer`, `LyricsLibraryRepository`, `MusicLyricsWriter`, `LyricsSearchCoordinator`, `LyricsTranslationCoordinator`, `LyricsWidgetBridge`, `LyricsPlaybackCoordinator` | 新增 | 将原 `AppController.swift`（2,134 行）拆解为 7 个高内聚协作者与轻量协调门面 `LyricsPlaybackCoordinator`（替换 `Regex` 为 `NSRegularExpression`） | 消除巨型单体，解耦 7 块核心业务职责并保留队列与 KVO 契约 | 4, 5 |
| `LyricsX/Component/AppController.swift` | 删除 | 全部逻辑拆解迁入 `LyricsAppCore/Coordinators/` 后删除 | 避免新旧双份协调中心并存 | 5 |
| `LyricsX/Component/AppDelegate.swift`、`Controller/*.swift`、`LyricsHUD/LyricsHUDViewController.swift`、`Search/*.swift`、`Settings/{Controls,Sheets}/*.swift`、`TouchBar/*.swift`、`AppleMusicLyrics/AppleMusicLyricsWindowController.swift`、`Intents/WidgetPlaybackIntents.swift`、`View/ScrollLyricsView.swift` | 修改 | `AppDelegate` 启动最早期调用 `LyricsAppRuntime.configure(...)` 注入配置与 `ChineseConverter`；全部调用点从 `AppController.shared` / 全局单例切换到 `@Dependency(\.lyricsPlayback)` 等新入口 | 完成主 App 与核心层的单向解耦 | 5 |
| `LyricsX.xcodeproj/project.pbxproj` | 修改 | 链接 `LyricsUtilities`、`LyricsAppCore`；移除重复的 `GenericID`、`SwiftCF` 远端包引用与孤立 `MarqueeLabel` 条目（`E983FA20`） | 收口主工程重复依赖并清理历史冗余条目 | 1, 2 |
| `LyricsXPackage/Tests/LyricsAppCoreTests/*` | 新增 | 为 7 个协作者与核心服务新增无头单元测试（词源开关、行同步、候选池与钉住、翻译延迟窗口、导入解析、换行规整、迁移逻辑） | 兑现核心层模块化后的真实自动化测试覆盖 | 4 |
| `LyricsXPackage/Tests/LyricsSettingsTests/{MovedKeyLiteralTests,RetiredDefaultsTests,LyricsSourceOrderingModeLegacyKeyTests,LyricsSourceSwitchChangesTests,ApplicationLifecycleOrderTests,LabSettingsPageTests}.swift` | 修改 | `MovedKeyLiteralTests` 扩为扫描 `LyricsX/` + `LyricsXPackage/Sources/`；`LyricsSourceSwitchChangesTests` 升级面向 `LyricsProviderCoordinator`；更新其余路径/符号断言 | 同步守卫测试并消除因移动文件导致的路径漂移 | 6 |
| `CLAUDE.md`、`AGENTS.md`、`Documentations/README.md`、`Documentations/Glossary.md`、`Documentations/Internal/*.md` | 修改 | 同步 `LyricsUtilities`、`LyricsAppCore` 模块说明、新测试套件命令与协作者架构 | 保持文档与代码同批准确 | 6 |

## 架构图

### 模块依赖前后变化

```text
Before:
  LyricsX (app target, 102 files)
    ├── Component/  <═══ cyclic ═══> Utility/ (Extension.swift -> PlaybackRouteLyricsOffsetController, LyricsMetadata)
    ├── Component/AppController.swift (2,134 lines: 7 mixed domains)
    ├── xcconfig/pbxproj: duplicate GenericID, SwiftCF, duplicate MarqueeLabel (x2), implicit Regex
    └──> LyricsFoundation, LyricsSettings, LyricsAppleMusicUI, LyricsWidgetShared

After (Phase 1):
  LyricsX (app target, UI + thin shell glue, -26 files)
    │   injects LyricsAppConfiguration (#if DEBUG) + ChineseConverter (OpenCC) + terminateApplication
    ├──> + LyricsAppCore (Swift 5, @_exported import GenericID)
    │       ├──> + LyricsUtilities (Swift 5, @_exported import SwiftCF) ──> LyricsPolicies, SwiftCF
    │       ├──> LyricsFoundation (LyricsPolicies, LyricsTranslation, LyricsUI, LyricsKit, FoundationToolbox)
    │       ├──> LyricsSettings (Swift 6, Dependencies)
    │       ├──> LyricsWidgetShared
    │       ├──> MusicPlayer
    │       └──> GenericID, OSToolbox   (- implicit Regex)
    ├──> LyricsAppleMusicUI
    ├──> LyricsSettings
    ├──> LyricsWidgetShared
    └──> remaining UI/shell remote packages (- GenericID, - SwiftCF, - duplicate MarqueeLabel)
```

### `LyricsAppCore` 内部协作者与队列流转

```text
  AppDelegate (shell bootstrap)
    └── LyricsAppRuntime.configure(configuration:, environment:)
          │
          ▼
  LyricsPlaybackCoordinator (@Dependency(\.lyricsPlayback), NSObject for KVO lyricsOffset)
    │  owns: @Published currentLyrics, @Published currentLineIndex, @objc dynamic lyricsOffset
    │
    ├──> SelectedPlayer (MusicPlayers.Selected, PollScheduling queue)
    │       └── track & playbackState publishers ──► DispatchQueue.lyricsDisplay
    │
    ├──> LyricsLineSynchronizer (DispatchQueue.lyricsDisplay)
    │       └── schedules currentLineIndex updates (pause preservation + repeat-one wrap)
    │
    ├──> LyricsProviderCoordinator (reloadProviders() @MainActor, @Dependency(\.lyricsProviders))
    │       └── builds LyricsProviders.Group + Apple Music token check (@Published appleMusicTokenCheck)
    │
    ├──> LyricsLibraryRepository (lyricsDisplay + musicScriptingQueue)
    │       └── override table -> embedded/beside-track -> library cache -> import parser
    │
    ├──> LyricsSearchCoordinator (MainActor + lyricsDisplay)
    │       ├── PriorityOrderedCandidatePool + replacement window + candidateSwitchOutcomes
    │       └──> ArtworkSimilarityScorer (actor)
    │
    ├──> LyricsTranslationCoordinator (lyricsDisplay + async Task)
    │       ├── OpenAICompatibleLyricsTranslator + AILyricsTranslationCredentialStore
    │       └── SystemLyricsTranslator -> @Published systemTranslationLanguagePairToDownload
    │
    ├──> MusicLyricsWriter (serial musicScriptingQueue)
    │       └── ScriptingBridge write/remove + injected convertChineseText
    │
    └──> LyricsWidgetBridge (lyricsDisplay)
            └── WidgetDataStore + WidgetCoverArtworkCache + WidgetReloadCoordinator
```

## 界面原型图

无。本提案仅拆分基础工具与核心运行时模块、重构 `AppController` 内部结构并收口依赖，不新增也不修改任何界面布局、文案或交互。

## 详细设计

### 1. `LyricsXPackage/Package.swift` 新增依赖与目标

```swift
// products
.library(name: "LyricsUtilities", targets: ["LyricsUtilities"]),
.library(name: "LyricsAppCore", targets: ["LyricsAppCore"]),

// dependencies
.package(url: "https://github.com/MxIris-LyricsX-Project/GenericID", from: "1.8.0"),
.package(url: "https://github.com/MxIris-Library-Forks/SwiftCF", from: "0.2.2"),

// targets
.target(
    name: "LyricsUtilities",
    dependencies: [
        "LyricsPolicies",
        .product(name: "SwiftCF", package: "SwiftCF"),
    ],
    swiftSettings: [.swiftLanguageMode(.v5)]
),
.target(
    name: "LyricsAppCore",
    dependencies: [
        "LyricsUtilities",
        "LyricsFoundation",
        "LyricsSettings",
        "LyricsWidgetShared",
        .product(name: "MusicPlayer", package: "MusicPlayer"),
        .product(name: "GenericID", package: "GenericID"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "OSToolbox", package: "FrameworkToolbox"),
    ],
    swiftSettings: [.swiftLanguageMode(.v5)]
),
.testTarget(
    name: "LyricsAppCoreTests",
    dependencies: [
        "LyricsAppCore",
        "LyricsUtilities",
        "LyricsSettings",
        "LyricsFoundation",
        "LyricsWidgetShared",
    ],
    swiftSettings: [.swiftLanguageMode(.v5)]
)
```

### 2. 壳配置、环境注入与 `swift-dependencies` 注册

```swift
public struct LyricsAppConfiguration: Sendable, Equatable {
    public let bundleIdentifier: String
    public let groupIdentifier: String
    public let sharedSuiteName: String
    public let helperIdentifier: String
    public let errorDomain: String

    public static let development = LyricsAppConfiguration(
        bundleIdentifier: "dev.JH.LyricsX",
        groupIdentifier: "D5Q73692VW.group.dev.JH.LyricsX",
        sharedSuiteName: "dev.JH.LyricsX.shared",
        helperIdentifier: "dev.JH.LyricsXHelper",
        errorDomain: "dev.JH.LyricsX"
    )

    public static let production = LyricsAppConfiguration(
        bundleIdentifier: "com.JH.LyricsX",
        groupIdentifier: "D5Q73692VW.group.com.JH.LyricsX",
        sharedSuiteName: "com.JH.LyricsX.shared",
        helperIdentifier: "com.JH.LyricsXHelper",
        errorDomain: "com.JH.LyricsX"
    )
}

public struct LyricsAppEnvironment: Sendable {
    public var convertChineseText: @Sendable (String) -> String
    public var terminateApplication: @Sendable () -> Void

    public init(
        convertChineseText: @escaping @Sendable (String) -> String = { $0 },
        terminateApplication: @escaping @Sendable () -> Void = {}
    )
}

public enum LyricsAppRuntime {
    /// Called once in `AppDelegate.applicationDidFinishLaunching` before any
    /// `LyricsAppCore` coordinator starts.
    public static func configure(
        configuration: LyricsAppConfiguration,
        environment: LyricsAppEnvironment
    )
}

extension DependencyValues {
    public var lyricsAppConfiguration: LyricsAppConfiguration { get set }
    public var lyricsAppEnvironment: LyricsAppEnvironment { get set }
    public var lyricsPlayback: LyricsPlaybackCoordinator { get set }
    public var lyricsProviders: LyricsProviderCoordinator { get set }
    public var playbackRouteOffsets: PlaybackRouteLyricsOffsetController { get set }
    public var artworkSimilarityScorer: ArtworkSimilarityScorer { get set }
    public var highResolutionArtwork: HighResolutionArtworkService { get set }
}
```

### 3. `LyricsPlaybackCoordinator` 与 7 个协作者核心契约

```swift
public enum LyricsCandidateSwitchOutcome: Equatable, Sendable {
    case switched(position: Int, total: Int, service: String?)
    case searching
    case exhausted
    case unavailable
}

public struct LocalLyricsChoice {
    public let source: LocalLyricsSource
    public let isLibraryFile: Bool
    public let lyrics: Lyrics
}

@Loggable(subsystem: "com.JH.LyricsX.AppController", category: "AppController")
public final class LyricsPlaybackCoordinator: NSObject {
    @Published public var currentLyrics: Lyrics?
    @Published public var currentLineIndex: Int?
    @objc public dynamic var lyricsOffset: Int { get set }

    public let providers: LyricsProviderCoordinator
    public let search: LyricsSearchCoordinator
    public let translation: LyricsTranslationCoordinator
    public let library: LyricsLibraryRepository
    public let musicWriter: MusicLyricsWriter
    public let widgetBridge: LyricsWidgetBridge

    public var currentLyricsPublisher: AnyPublisher<Lyrics?, Never> { $currentLyrics.eraseToAnyPublisher() }
    public var currentLineIndexPublisher: AnyPublisher<Int?, Never> { $currentLineIndex.eraseToAnyPublisher() }
    public var candidateSwitchOutcomes: AnyPublisher<LyricsCandidateSwitchOutcome, Never> { search.switchOutcomes }

    public func advanceToNextLyricsCandidate()
    public func adoptLyricsCandidates(_ candidates: [Lyrics], selecting selectedCandidate: Lyrics, for track: MusicTrack)
    public func localLyricsChoices(for track: MusicTrack) -> [LocalLyricsChoice]
    public func applyLocalLyrics(_ choice: LocalLyricsChoice, for track: MusicTrack)
    public func rememberLyricsSelection(_ pick: LocalLyricsSource, for track: MusicTrack)
    public func importLyrics(_ lyricsString: String, filePath: String? = nil) throws
    public func writeLyricsToMusic(for track: MusicTrack, automatically: Bool)
    public func removeRejectedLyricsFromMusic(of track: MusicTrack)
    public func cancelLyricsSearches()
    public func retryLyricsTranslation()
    public func updateWidgetSnapshot()
    public func retireWidgetSnapshot()
    public func togglePlaybackFromWidget() async
    public func skipToNextTrackFromWidget() async
    public func skipToPreviousTrackFromWidget() async
}
```

### 4. 关键队列与不变量保持

- **`DispatchQueue.lyricsDisplay` 写独占不变**：`Lyrics.persist()` 保持 `#if DEBUG` 的 `dispatchPrecondition(condition: .onQueue(.lyricsDisplay))`；`LyricsLineSynchronizer`、`LyricsTranslationCoordinator` 的应用与持久化、`LyricsWidgetBridge` 的 `widgetCoverArtworkCache` 与 `widgetSnapshotIsRetired` 全部维持在 `DispatchQueue.lyricsDisplay` 串行读写。
- **`musicScriptingQueue` 写独占不变**：`MusicLyricsWriter` 与 `LyricsLibraryRepository.rememberSelection` 共用同一条串行 `DispatchQueue(label: "LyricsX.MusicScripting", qos: .userInitiated)`，保证手选覆盖记录与 Apple Music 写入严格有序。
- **KVO 主线程通知不变**：`LyricsPlaybackCoordinator.lyricsOffset` 在 `currentLyrics` 变更时仍于主线程触发 `willChangeValue` / `didChangeValue`，维持状态栏菜单偏移输入框的 Cocoa Binding 安全。
- **两处 `Regex` 替换等价性**：
  - `MusicLyricsWriter` 中换行折叠改用 `NSRegularExpression(pattern: #"\n{3,}"#)` 替换为 `"\n\n"`。
  - `Lyrics.filtrate()` 中关键词过滤改用 `NSRegularExpression(pattern: pattern, options: isRegex ? [] : [.ignoreMetacharacters])`，与旧 `ddddxxx/Regex` 底层行为逐位一致。

## 影响

### 用户可见变化

无。全部菜单项、快捷键、歌词搜索、排序、翻译、Apple Music 写回、桌面小组件与偏好设置行为保持原样。

### 数据与配置兼容

- `Settings.json`、所有 `UserDefaults` 键名（含 `sharedDefaults` 的 Helper 同步键）、App Group 小组件容器（`D5Q73692VW.group.{dev,com}.JH.LyricsX`）、Keychain service 名称（`<bundleID>.ai-lyrics-translation` / `<bundleID>.lyrics-source-tokens`）与高清封面缓存路径均完全不变。
- `LyricsAppConfiguration` 由 `AppDelegate` 按主 App target 的 `#if DEBUG` 显式注入 `.development` 或 `.production`，消除 SwiftPM target 自行判断编译宏带来的错配风险。

### 发布

- `LyricsXPackage/Package.swift` 新增了 `GenericID` 与 `SwiftCF` 两个远端语义版本依赖，均使用稳定版本范围（无 `branch:` 依赖），不影响 `Release.zsh` 的 `LYRICSX_USE_LOCAL_DEPENDENCY=0` 策略。
- 合并落地后、下次发版前应跑一次 `gh workflow run release.yml --ref develop` 验证 Archive、签名与公证流程。

## 落地步骤

1. **✅ 新建 `LyricsUtilities` 模块，迁移纯工具与清理主工程孤立依赖** —— 改动地图第 1、2、3、10 行
   - 依赖：无
   - 行为：
     - `LyricsUtilities` 仅依赖 `LyricsPolicies` 与 `SwiftCF` 即可独立编译通过，不包含任何业务状态或 `UserDefaults` 引用。
     - `LyricsX.xcodeproj` 链接 `LyricsUtilities`，移除重复的 `SwiftCF` 远端包引用与孤立 `MarqueeLabel` 条目（`E983FA20`）。
     - 原 `LyricsX/Utility/` 下的队列、Combine 扩展、基础值扩展、观察辅助与 `CFExtension` 全部由 `LyricsUtilities` 提供。
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift build --target LyricsUtilities --scratch-path /Volumes/DerivedData/Agents.noindex/antigravity/SwiftPM/LyricsX` 退出码 0；`queued-build swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug --derived-data-path /Volumes/DerivedData/Agents.noindex/antigravity/DerivedData/LyricsX` 退出码 0。
   - 证据：`swift build --target LyricsUtilities` 退出码 0（27.29s）；workspace Debug 增量复验退出码 0，零新增警告（顺手删除无调用方的 `MusicPlayers.SystemMedia: Then` 消除 retroactive 警告）。

2. **✅ 新建 `LyricsAppCore` 底座、壳配置/环境注入与领域扩展，切断 `Utility ↔ Component` 环** —— 改动地图第 1、3、4、5、10 行
   - 依赖：步骤 1
   - 行为：
     - `LyricsAppConfiguration`、`LyricsAppEnvironment`、`LyricsAppRuntime` 与 `SelectedPlayer`、运行时 `DefaultsKeys`、歌词优先级/持久化/过滤/元数据扩展迁入 `LyricsAppCore`。
     - `LyricsX.xcodeproj` 移除重复的 `GenericID` 远端包引用，改由 `LyricsAppCore` 承载。
     - `Lyrics.filtrate()` 移除对第三方 `Regex` 的依赖，改用系统 `NSRegularExpression`；`LyricsX/Utility/` 不再反向引用任何 `Component/` 类型。
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift build --target LyricsAppCore --scratch-path ...` 退出码 0；`rg 'PlaybackRouteLyricsOffsetController|LyricsMetadata' LyricsX/Utility` 无命中；workspace Debug 构建退出码 0。
   - 证据：`swift build --target LyricsAppCore` 退出码 0（17.24s）；`rg 'PlaybackRouteLyricsOffsetController|LyricsMetadata' LyricsX/Utility` 零命中；workspace Debug 构建退出码 0（36.0s，零新增警告）。

3. **✅ 迁入 8 个独立无界面运行时服务至 `LyricsAppCore/Services/`** —— 改动地图第 6 行
   - 依赖：步骤 2
   - 行为：
     - `PlaybackRouteLyricsOffsetController`、`LyricsSourceTokenStore`、`AITranslationService`、`HighResolutionArtworkService`、`ArtworkSimilarityScorer`、`UserDefaultsMigrator`、`StaleWidgetExtensionTerminator`、`WidgetReloadCoordinator` 全部迁入 `LyricsAppCore/Services/`。
     - 各服务通过 `LyricsAppConfiguration` 读取标识符或默认套件，并保留默认构造以兼容过渡期调用点。
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift build --target LyricsAppCore --scratch-path ...` 退出码 0；workspace Debug 构建退出码 0。
   - 证据：`swift build --target LyricsAppCore` 退出码 0（4.54s）；workspace Debug 构建退出码 0（22.6s，零新增警告）。

C1. **✅ 检查点：底座与独立服务迁包后全量构建与既有测试回归** —— 依赖：步骤 1、2、3
   - 验收：workspace Debug 构建退出码 0 且日志中 `-DAppleInternal` 为 30 处；`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter "LyricsFoundationTests|LyricsWidgetSharedTests"`（`--no-parallel`）退出码 0。
   - 证据：workspace Debug 构建退出码 0（首次全量日志 `-DAppleInternal` 30 处）；`LyricsFoundationTests`（375 tests / 13 suites，含 macOS 27 既有 1 条 known issue）与 `LyricsWidgetSharedTests`（43 tests / 7 suites）均退出码 0。

4. **✅ 拆解 `AppController` 为 7 个协作者并新增 `LyricsAppCoreTests` 单元测试** —— 改动地图第 1、7、11 行
   - 依赖：步骤 3
   - 行为：
     - `LyricsProviderCoordinator`、`LyricsLineSynchronizer`、`LyricsLibraryRepository`、`MusicLyricsWriter`、`LyricsSearchCoordinator`、`LyricsTranslationCoordinator`、`LyricsWidgetBridge` 在 `LyricsAppCore/Coordinators/` 中各自职责单一且不依赖 `AppKit` 窗口/菜单。
     - `MusicLyricsWriter` 经注入的 `convertChineseText` 执行繁简转换，并用系统 `NSRegularExpression` 替代第三方 `Regex`。
     - `LyricsAppCoreTests` 覆盖词源开关构建、行同步暂停保护与单曲循环回卷、候选池去重与钉住豁免、翻译优先级窗口延迟、导入解析（LRC/TTML）、Music 换行规整与 `UserDefaultsMigrator` 迁移逻辑。
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter LyricsAppCoreTests --scratch-path ...` 退出码 0，全部新增测试通过。
   - 证据：`swift test --filter LyricsAppCoreTests` 退出码 0（7 个套件 30 条测试全部通过，耗时 0.025s，零新增警告；含三轮独立自审补齐的真实钉住豁免、词源开关观察重建、路由偏移隔离、动态转发 `liveEnvironment`、服务配置与 Keychain 缓存隔离、小组件桥接释放安全等回归测试）。

5. **✅ 装配 `LyricsPlaybackCoordinator` 与 `swift-dependencies` 依赖键，切换主 App 全部调用点并删除 `AppController.swift`** —— 改动地图第 4、7、8、9 行
   - 依赖：步骤 4
   - 行为：
     - `AppDelegate.applicationDidFinishLaunching` 在设置加载与协调器启动前调用 `LyricsAppRuntime.configure(configuration:environment:)` 注入 `#if DEBUG` 配置、`ChineseConverter` 闭包与退出回调。
     - `AppDelegate`、全部 4 个 `Controller/`、`LyricsHUD`、`Search/`、`Settings/`、`TouchBar/`、`AppleMusicLyricsWindowController`、`WidgetPlaybackIntents.swift` 切换为经 `@Dependency(\.lyricsPlayback)` / `@Dependency(\.lyricsProviders)` 等访问；`LyricsX/Component/AppController.swift` 删除。
     - `LyricsX/` 中不再存在 `import Regex` 或对 `AppController.shared` 的引用。
   - 验收：`rg 'AppController\.shared|import Regex' LyricsX/` 无命中；workspace Debug 构建退出码 0；`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter LyricsAppCoreTests` 退出码 0。
   - 证据：`rg 'AppController|import Regex' LyricsX/` 零命中；workspace Debug 构建退出码 0（24.3s，零新增警告）；`LyricsAppCoreTests` 退出码 0（6 个套件 20 条测试全部通过，0.298s）。

6. **✅ 升级 `LyricsSettingsTests` 守卫测试并同步项目文档** —— 改动地图第 12、13 行
   - 依赖：步骤 5
   - 行为：
     - `MovedKeyLiteralTests` 扩展为同时扫描 `LyricsX/` 与 `LyricsXPackage/Sources/`，断言总扫描文件数下限并确保零已迁移键字面量残留。
     - `LyricsSourceSwitchChangesTests` 升级为面向 `LyricsProviderCoordinator` 验证；`RetiredDefaultsTests`、`LyricsSourceOrderingModeLegacyKeyTests`、`ApplicationLifecycleOrderTests`、`LabSettingsPageTests` 指向新路径与 `LyricsPlaybackCoordinator`。
     - `CLAUDE.md`、`AGENTS.md`、`Documentations/README.md`、`Documentations/Glossary.md` 与相关 `Documentations/Internal/*.md` 同步新模块名、路径与测试命令。
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 queued-build swift test --filter LyricsSettingsTests --scratch-path ...` 退出码 0；`rg 'LyricsX/Component/AppController\.swift' CLAUDE.md AGENTS.md Documentations/Internal` 无命中。
   - 证据：`LyricsSettingsTests` 退出码 0（191 条测试全部通过，6.128s；同时按 `SettingsPageModelStartTests` 约束将 `AppleMusicSettingsPageModel` 与 `TranslationSettingsPageModel` 调整为方法内惰性读取 `@Dependency`）；旧路径扫描零命中；workspace Debug 构建退出码 0（37.3s，零新增警告）。

C2. **✅ 检查点：第 1 期端到端构建、全量测试与运行时产物核验** —— 依赖：步骤 4、5、6
   - 验收：经 umbrella workspace 完成 Debug 构建（退出码 0、`-DAppleInternal` 30 处）；全量跑通 `LyricsAppCoreTests`、`LyricsFoundationTests`、`LyricsSettingsTests`、`LyricsWidgetSharedTests`（`--no-parallel`）、`LyricsAppleMusicUITests` 无头与 Metal 套件、`MenuBarLyricsTests` 核心探针；检查编出 `.app` 内 `LyricsXHelper.app`、`LyricsXWidget.appex` 与 `LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib` 均齐全；若需界面确认（状态栏偏移绑定、切歌搜词与小组件刷新）列为「要你看」。
   - 证据：workspace Debug 构建退出码 0（最终 29.6s，零新增警告；同 DerivedData 全量日志 `-DAppleInternal` 30 处）；`LyricsAppCoreTests`（30/30，0.025s）、`LyricsFoundationTests`（375/375，macOS 27 既有 1 条 known issue，5.222s）、`LyricsSettingsTests`（191/191，终版复跑通过）、`LyricsWidgetSharedTests --no-parallel`（43/43，0.061s）、`LyricsAppleMusicUITests` 无头 + Metal 套件（78/78，5.960s）、`MenuBarLyricsTests` 核心探针（5/5，9.685s）全部退出码 0；静态核验编出 `.app` 内 `LyricsXHelper.app`、`LyricsXWidget.appex`、`LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib` 与 `Main.storyboardc` 中的 `_TtC8LyricsUI24TitleAlignedMenuItemView` 均存在。

## 实测结果

- **构建**：`queued-build swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug --derived-data-path /Volumes/DerivedData/Agents.noindex/antigravity/DerivedData/MxIris-LyricsX-Project-ModularizeLyricsAppCore` 退出码 0（最终 29.6s），零新增告警；同 DerivedData 全量日志中 `-DAppleInternal` 30 处保持不变。
- **单测与探针**：
  - `LyricsAppCoreTests`：30/30 通过（7 套件，0.025s）
  - `LyricsSettingsTests`：191/191 通过（含全仓 `MovedKeyLiteralTests`、`SettingsPageModelStartTests` 与 `LyricsSourceSwitchChangesTests`）
  - `LyricsFoundationTests`：375/375 通过（13 套件，含 macOS 27 既有 1 条 known issue）
  - `LyricsWidgetSharedTests --no-parallel`：43/43 通过（7 套件）
  - `LyricsAppleMusicUITests`（无头 + Metal 套件）：78/78 通过（16 套件）
  - `MenuBarLyricsTests` 核心探针：5/5 通过（4 套件）
- **静态产物检查**：编出 `.app` 内 `Contents/Library/LoginItems/LyricsXHelper.app`、`Contents/PlugIns/LyricsXWidget.appex`、`Contents/Resources/LyricsXPackage_LyricsAppleMusicUI.bundle/Contents/Resources/default.metallib` 及 `Main.storyboardc` 内 `_TtC8LyricsUI24TitleAlignedMenuItemView` 均完整存在。
- **没有自动化覆盖、也没有单独抽查记录的界面项**：状态栏菜单「歌词偏移」输入框 Cocoa Binding 读写、切歌自动搜词与下一条候选快捷键、桌面小组件播放控制按钮联动。

## 后续项

- **第 2 期（`LyricsSearchUI` + `LyricsHUDUI` + 共享视图上收 `LyricsUI`）**：剥离 `ScrollLyricsView` / `DragNDropView` 单例耦合，将搜索面板迁入 `LyricsSearchUI`，将 `Main.storyboard` 中的传统 HUD 改写为纯代码迁入 `LyricsHUDUI`。
- **第 3–5 期（`LyricsSettingsUI`、`LyricsDesktopUI`、`LyricsMenuBarUI` 与 `LyricsApp` 聚合门面）**：详见愿景《[LyricsX 应用模块化](../Visions/AppModularization.md)》分阶段设想。
- **核心模块升级至 Swift 6 严格并发模式**：待各阶段结构边界稳定后单独评估并演进。

## 决策日志

| 日期 | 变更 | 说明 |
|---|---|---|
| 2026-12-20 | Created as Draft | 启动全应用模块化第 1 期提案，归属愿景《LyricsX 应用模块化》 |
| 2026-12-20 | 可选工序 | 用了带验收、独立方案对比、技术未知先做小实验 |
| 2026-12-20 | 独立方案对比 | 差异 6 处：查证吸收 2 处（本地化默认查 `Bundle.main`、14 处 `#imageLiteral` 与守卫扫描阈值），转入澄清提问 3 处，转小实验 2 项并完成验证 |
| 2026-12-20 | 否决单提案一次性薄壳化与界面留壳折中 | 经三轮澄清确定走「愿景 + 5 期提案」终态彻底薄壳化，每期独立交付、降低回归风险 |
| 2026-12-20 | 否决 `AppController` 先平移再拆 | 迁入 `LyricsAppCore` 时同步拆为 7 个协作者并经 `swift-dependencies` 暴露，避免二次大改全部调用点 |
| 2026-12-20 | 否决将 `SwiftyOpenCC` / `Sparkle` / `WidgetPlaybackIntents` 迁入本地包 | 避免 `branch:` 依赖、更新器二进制与 AppIntents 静态库元数据提取风险；繁简转换改由 `LyricsAppEnvironment` 注入 |
| 2026-12-20 | 否决第 1 期同步升 Swift 6 | 新建 `LyricsUtilities` 与 `LyricsAppCore` 沿用 `.swiftLanguageMode(.v5)`，聚焦模块解耦与拆责 |
| 2026-12-20 | 开工可选工序 | 启用带验收，未启用每步交给 subagent（在当前会话按步实现） |
| 2026-12-20 | Accepted | 用户批准愿景与第 1 期提案，开始建功能树实现 |
| 2026-12-21 | 细化运行时默认值与页面模型依赖读取 | `LyricsAppConfiguration` 补充 `bundleIdentifier` 与按进程 bundle ID 推断默认配置；`LyricsAppRuntime.liveEnvironment` 改动态转发；设置页模型按既有守卫改为方法内惰性读取 `@Dependency` |
| 2026-12-21 | 实现完成，待用户看过后收尾 | 完成三轮独立自审并补齐回归测试（`LyricsAppCoreTests` 30/30 通过）；已同步 `CLAUDE.md`、`AGENTS.md`、`Glossary.md` 与 11 篇 `Internal/` 实现说明；无用户可见变化故无需新增使用指南，无新增术语需登记术语表 |
| 2026-12-23 | Implemented | 用户确认与《记住每首歌的歌词偏移》一起落地，后者建在本次拆分之上；不另配使用指南，没有新术语 |
