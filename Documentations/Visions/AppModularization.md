# 愿景：LyricsX 应用模块化

- **状态**: Active
- **最后更新**: 2026-12-23
- **相关提案**: [0038 拆出 LyricsUtilities 与 LyricsAppCore](../Evolutions/0038-modularize-lyrics-app-core.md)

## 这是什么领域

本愿景覆盖 `LyricsX` 主应用 target（当前位于 `LyricsX/` 下的全部业务运行时、服务、界面控制器与自定义视图）向本地 Swift Package（`LyricsXPackage`）迁移的整体架构演进，以及主工程第三方依赖收口、资源归属和测试守卫升级的统一规则。

本愿景涵盖：
- `LyricsX/` 下核心运行时服务、状态协调层、五个功能界面域（搜索面板、传统悬浮窗口、双样式设置窗口、桌面歌词、菜单栏与 Touch Bar）以及终态组合门面 `LyricsApp` 的分层边界。
- 业务与界面第三方 SwiftPM 依赖从 `LyricsX.xcodeproj` 向 `LyricsXPackage/Package.swift` 的收口边界。
- 资源文件、本地化表、`Main.storyboard`、Swift 语言模式与自动化测试的演进约定。

本愿景不涵盖：
- 上游独立库 `LyricsKit`、`MusicPlayer`、`mediaremote-adapter` 自身的内部架构调整。
- `LyricsXHelper`（登录项）与 `LyricsXWidget`（桌面小组件扩展）作为独立 Xcode target 的进程形态与跨进程通道。
- `LyricsXPackage` 已有 7 个模块的命名体系（已由前序提案 `draft-split-lyricsx-foundation` 确立为无 `X` 的 `Lyrics*` 前缀）。

## 为什么值得系统性投入

`LyricsX` 已经通过多轮独立演进把纯策略、翻译接口、通用控件、设置存储、Apple Music 歌词面板和小组件共享层迁入 `LyricsXPackage`（7 个 target，约 21,200 行）。但主应用 target `LyricsX/` 里仍留存 102 个 Swift 文件（约 18,140 行），涵盖 2,134 行的 `AppController`、5,116 行的双样式设置窗口、1,888 行的搜索面板、桌面歌词、菜单栏与 HUD 控制器。

这部分代码体量大、跨多个界面域且与 Storyboard、资源和源码守卫测试深度交织，无法靠一份提案安全落地；如果不先定下统一的模块拓扑、依赖方向、资源归属和语言模式取舍，后续每一期拆包都会在「按层合还是按功能域拆」「第三方包放工程还是放本地包」「文案和图片放哪」「是否顺带升 Swift 6」「源码正则守卫留不留」上反复争论并产生漂移。

## 现状与代价

1. **7 组双向耦合导致编译器无法兜底边界**：`Component/` 与 `Controller/`、`LyricsHUD/`、`Search/`、`Settings/`、`AppleMusicLyrics/`、`View/`、`Utility/` 全部存在循环引用——`AppDelegate` 直接构造并持有全部窗口控制器，而 `LyricsHUDViewController` 反向强转 `NSApp.delegate as? AppDelegate`；各展示层与设置层广泛直连 `AppController.shared`、`selectedPlayer`、`PlaybackRouteLyricsOffsetController.shared` 与 `ChineseConverter.shared`；`Utility/Extension.swift` 反向调用 `Component/` 里的偏移控制器与元数据扩展。
2. **中枢膨胀且不可单测**：`AppController.swift`（2,134 行）混合了播放器行同步、词源与 Apple Music Token 校验、自动/补充搜索与候选池、本地歌词与 Apple Music AppleEvents 写回、AI/系统翻译调度、小组件数据桥接 7 块职责；由于代码锁在 Xcode App target 中，无法在 `swift test` 中独立验证。
3. **测试被迫依赖脆弱的源码文本扫描**：`LyricsSettingsTests` 中十余个测试不得不通过 `ApplicationSource.swift` 读取 `LyricsX/` 下的 Swift 文本并做正则/括号匹配（且 `MovedKeyLiteralTests` 硬编码要求在 `LyricsX/` 下扫到超过 50 个文件），任何文件移动或函数重构都容易误伤守卫。
4. **第三方依赖双轨分裂与重复声明**：`LyricsX.xcodeproj` 单独维护 12 个远端 SwiftPM 包，`LyricsXPackage/Package.swift` 另管 7 个包，`UIFoundation`（带 `AppleInternal` / `Settings` traits）与 `MSDisplayLink` 在两处重复配置且必须手工保持同步，`MarqueeLabel` 甚至存在一条历史遗留的孤立重复依赖。
5. **Storyboard 与 `#imageLiteral` 阻碍独立编译**：`Main.storyboard` 仍残留传统 `LyricsHUD` 3 个 Scene；代码中 14 处 `#imageLiteral(resourceName:)` 隐式依赖主 App target 的 Asset Catalog，无法直接放进 SwiftPM target。

## 根本的设计取舍

### 1. 终态深度：彻底薄壳化还是核心迁包、界面留壳
- **彻底薄壳化**：将核心运行时与五个功能界面域分期全部迁入 `LyricsXPackage`，终态 `LyricsX` 仅留极薄入口、主菜单/状态栏菜单、系统扩展胶水与壳资源。代价是迁移周期更长，需处理图片资源、传统 HUD 去 Storyboard 和大量源码守卫测试更新。
- **核心迁包、界面留壳**：仅把工具层、核心运行时和纯代码搜索面板迁入本地包，设置窗口、桌面/菜单栏/Touch Bar 与 HUD 留在 App target 内做依赖倒置。代价是近 1 万行界面代码仍锁在 Xcode target 中，无法独立编译或直接做 `swift test`。

### 2. 模块拓扑：按功能域拆多个 `Lyrics*UI` 还是仿脚手架收敛为少数横切层
- **按功能域拆多个 `Lyrics*UI`**：延续 `LyricsAppleMusicUI` 先例，为设置、搜索、传统 HUD、桌面歌词、菜单栏/Touch Bar 各自建立独立的 `Lyrics*UI` 模块，模块之间零横向依赖。代价是包内 target 数量增至约 14 个，需要清晰的门面聚合。
- **按横切层收敛**：仿 `ApplicationScaffold` 合并为少数横切模块（如 `LyricsAppCore` + 单一 `LyricsAppKitUI`）。代价是 SwiftUI 设置页（`UIFoundationSettingsUI` / `Translation` / `KeyboardShortcuts`）、搜索面板（`MSDisplayLink` / `SnapKit`）、桌面歌词（`SwiftCF` / `SnapKit`）与菜单栏（`MarqueeLabel` / `TouchBarHelper`）混在同一编译单元中，增量编译和测试隔离变差。

### 3. 核心拆解时机：`AppController` 同步拆责还是先平移再拆
- **同步拆责**：迁入 `LyricsAppCore` 时直接把 `AppController` 拆成职责聚焦的协作者，由轻量协调器组合并通过 `swift-dependencies` 暴露。代价是第 1 期重构量更大、需精细保留队列隔离与并发不变量。
- **先平移再拆**：先剥离 `AppDelegate`/界面耦合把 2,134 行整体迁入包内，后续另起提案拆内部。代价是把大单体原封不动搬进新模块，测试依然难以隔离单一职责，后续还需二次改动全部调用点。

### 4. 第三方依赖归宿：收口进 `LyricsXPackage` 还是留在主工程注入
- **业务与界面依赖收口进本地包，壳与分支依赖留主工程**：将常规业务/UI 依赖（`GenericID`、`SwiftCF`、`SnapKit`、`KeyboardShortcuts`、`MarqueeLabel`、`TouchBarHelper`、`LaunchAtLogin-Legacy`、`MediaRemoteAdapter`、`UIFoundationSettingsUI` 等）随对应阶段统一收口到 `LyricsXPackage/Package.swift` 并从 `pbxproj` 去重；仅将纯壳更新器（`Sparkle`、`Semver`）及当前锁定 `branch: "v2.0.0-beta"` 的 `SwiftyOpenCC` 留在主 App 壳，其中繁简转换经协议/闭包注入包内。代价是繁简转换需走一层极薄注入接口。
- **全部强行收口进本地包**：把 `Sparkle` 和走分支的 `SwiftyOpenCC` 也塞进 `Package.swift`。代价是把非正式版本 tag 的 `branch:` 依赖和二进制更新框架引入命令行 `swift test` 依赖图，违背仓库消除 `branch:` 依赖的原则。

### 5. Storyboard 与资源本地化：零 Storyboard / 拆分译文表还是务实保留壳边界
- **传统 HUD 转纯代码、菜单留 Storyboard；单表文案留主 App、模块图片进 SPM 资源**：传统 HUD 仅 3 个小 Scene，转纯代码彻底消除 Storyboard 跨模块类解析脆弱性；主菜单与状态栏菜单留在 `Main.storyboard`，保住 `mul.lproj/Main.xcstrings` 的几十条多语言菜单译文。`Localizable.xcstrings` 留在主 App（SDK 实证 `String(localized:)`、`NSLocalizedString` 与 SwiftUI 字面量默认均查 `Bundle.main`），保持 18 种语言单一翻译表；模块内使用的非 `AppIcon` 图片迁入 SPM `resources`（`Bundle.module`）并顺手清理 4 张未用旧图。代价是包内界面测试读不到主 App 的中文译文（回退到英文源串，但功能与键名完全可测）。
- **彻底去 Storyboard 或拆分 `.xcstrings`**：菜单全转纯代码或按模块拆翻译表。代价是手工搬运并核对大量多语言译文极易丢翻译，且需给全仓百余处本地化调用显式指定 `bundle: .module`。

### 6. Swift 语言模式与测试守卫：分步升级还是同步迁移
- **先结构拆分（新模块沿用 Swift 5），再按模块演进 Swift 6；守卫测试分两类演进**：避免把模块拆包与 Swift 6 严格并发迁移叠在同一批次；本地化表、双样式覆盖、禁用旧键字面量等静态不变量继续用源码扫描并扩至全仓，行为类守卫随对应模块迁入包内后逐步替换为直接 `import` 模块的真单元测试。代价是过渡期内包内同时存在 Swift 6（`LyricsSettings` 等）与 Swift 5（新迁业务/UI 模块）两类 target。
- **新模块直接全员 Swift 6 或全留文本正则守卫**：前者会引爆大量双队列/AppKit 并发重写，后者放弃了模块化最核心的可测性收益。

## 我们选的方向

采取**愿景统辖 + 分期可独立交付提案**，最终将 `LyricsX` 演进为「**极薄 App 壳 + `LyricsApp` 聚合门面 + 按功能域隔离的 `LyricsXPackage` 本地多模块**」：

1. **命名与拓扑**：延续 `Lyrics` 前缀（无 `X`，避开 `LyricsKit` 既有的 `LyricsCore` / `LyricsService` / `LyricsServiceUI`），在已有 7 个模块之上形成四层单向依赖：
   - **基础支撑层**：`LyricsUtilities`、`LyricsPolicies`、`LyricsTranslation`、`LyricsSettings`、`LyricsWidgetShared`、`LyricsUI`、`LyricsFoundation`（总入口转发）。
   - **应用核心层**：`LyricsAppCore`（拆解后的核心协作者、轻量协调器、运行时服务、通过 `swift-dependencies` 暴露依赖、通过环境配置接收壳注入的繁简转换与生命周期回调）。
   - **功能界面层**：`LyricsAppleMusicUI`（已有）、`LyricsSearchUI`、`LyricsHUDUI`（纯代码）、`LyricsSettingsUI`、`LyricsDesktopUI`、`LyricsMenuBarUI`（含 Touch Bar）；各界面模块彼此零依赖，只单向依赖核心与基础层。
   - **组合门面与薄壳层**：`LyricsApp` 聚合全部包内模块与窗口装配（含 `AppleMusicLyricsWindowController`），让 `LyricsX` 主 App target 终态只链接 `LyricsApp` 一个本地 product，加上 `Sparkle`、`OpenCC`、`Semver`；壳内只保留极薄 `AppDelegate`、`Main.storyboard`（仅主菜单与状态栏菜单）、`Intents/WidgetPlaybackIntents.swift`、`HelperLoginItem`、`ChineseConverter` 注入胶水与 `Supporting Files/` 资源。
2. **我们明确放弃了什么**：
   - 放弃一次性大爆炸重构，宁可经历几期清晰稳定的中间态，也不在单条分支上同时改 102 个文件。
   - 放弃把 `SwiftyOpenCC`、`Sparkle`、`WidgetPlaybackIntents.swift` 和 `Main.storyboard` 的菜单迁进本地包，换取依赖图干净、零 AppIntents 静态库黑盒风险与多语言菜单零丢失。
   - 放弃在模块化阶段同步强推 Swift 6 严格并发迁移，把并发升级留待边界稳固后逐模块单独推进。
   - 放弃按模块拆分 `Localizable.xcstrings`，维持全应用单一翻译表以降低 18 种语言维护成本。

### 终态模块架构图

```text
Xcode Targets:
  LyricsX (thin shell: AppDelegate, Main.storyboard menus, WidgetPlaybackIntents,
           HelperLoginItem, ChineseConverter bridge, Localizable.xcstrings, AppIcon)
    ├──> LyricsApp (umbrella & composition root product)
    ├──> Sparkle, OpenCC, Semver (shell-only remote packages)
    ├──> embeds LyricsXHelper (independent LoginItem target, zero SPM deps)
    └──> embeds LyricsXWidget (sandboxed extension -> LyricsWidgetShared + shared Intents)

LyricsXPackage Modules (unidirectional, top to bottom):
  LyricsApp (composition root & facade, Stage 5)
    ├──> LyricsAppleMusicUI  (existing, Swift 5 + Metal)
    ├──> LyricsSearchUI      (Stage 2, Swift 5)
    ├──> LyricsHUDUI         (Stage 2, Swift 5, code-only)
    ├──> LyricsSettingsUI    (Stage 3, Swift 5, SwiftUI)
    ├──> LyricsDesktopUI     (Stage 4, Swift 5)
    └──> LyricsMenuBarUI     (Stage 4, Swift 5, menu bar + Touch Bar)
           │
           ▼  (all feature UI modules depend only downward, never on each other)
  LyricsAppCore (Stage 1, Swift 5: decomposed coordinators & runtime services)
    ├──> LyricsSettings      (existing, Swift 6)
    ├──> LyricsWidgetShared  (existing)
    ├──> LyricsFoundation    (existing facade -> LyricsPolicies, LyricsTranslation, LyricsUI)
    └──> LyricsUtilities     (Stage 1, Swift 5: pure Combine/Foundation/CF utilities)
```

## 分阶段设想

每一期对应一份独立提案，单独编译、测试、合入 `develop` 且随时可发版：

1. **第 1 期：底座与核心运行时模块化（`LyricsUtilities` + `LyricsAppCore`）**——已落地（2026-12-23，提案 0038）
   - 切断 `Utility ↔ Component` 双向耦合；将纯工具与队列基础设施迁入 `LyricsUtilities`。
   - 将 `AppController` 拆分为职责清晰的协作者与 `LyricsPlaybackCoordinator`，连同独立无 UI 服务（播放器代理、AI/系统翻译客户端、Token 存储、高清封面与相似度、路由偏移、迁移器、小组件协调）迁入 `LyricsAppCore`，通过 `swift-dependencies` 暴露并通过环境结构注入繁简转换与应用配置。
   - 收口第 1 期第三方依赖（`GenericID`、`SwiftCF`）至 `Package.swift`，清理主工程中重复的 `GenericID`、`SwiftCF` 与孤立 `MarqueeLabel` 条目；替换两处旧 `Regex` 依赖；补写核心协作者单元测试并升级对应源码守卫。
2. **第 2 期：搜索面板与传统 HUD 模块化（`LyricsSearchUI` + `LyricsHUDUI` + 共享视图上收 `LyricsUI`）**
   - 剥离 `ScrollLyricsView`、`DragNDropView`、`TransientMessageWindowController` 对全局单例的依赖并迁入 `LyricsUI`（注入繁简转换与缺失封面图，图片迁入 SPM `resources`）。
   - 将纯代码搜索面板迁入 `LyricsSearchUI`，同步收口 `SnapKit`、`MSDisplayLink`。
   - 将 `Main.storyboard` 中传统 `LyricsHUD` 3 个 Scene 改写为纯代码迁入 `LyricsHUDUI`，解除 `LyricsHUDViewController` 对 `AppDelegate` 的强转，将 HUD 按钮图片迁入 SPM `resources` 并清理未用旧图。
3. **第 3 期：设置窗口模块化（`LyricsSettingsUI`）**
   - 将 `LyricsX/Settings/`（44 文件）迁入 `LyricsSettingsUI`，同步收口 `KeyboardShortcuts`、`LaunchAtLogin-Legacy`、`MediaRemoteAdapter`、`UIFoundationSettingsUI` 及播放器图标资源。
   - 将 `LyricsSettingsTests` 中的行为守卫逐步替换为直接面向 `LyricsSettingsUI` 的真实测试，保留并更新本地化与双样式覆盖静态守卫。
4. **第 4 期：桌面歌词与菜单栏/Touch Bar 模块化（`LyricsDesktopUI` + `LyricsMenuBarUI`）**
   - 将 `KaraokeLyricsController`、`KaraokeLyricsView`、`KaraokeLabel` 迁入 `LyricsDesktopUI`。
   - 将 `MenuBarLyricsController`、`LocalLyricsMenuController`、`TouchBarLyricsController` 与 `TouchBar/` 迁入 `LyricsMenuBarUI`，收口 `MarqueeLabel`、`TouchBarHelper` 与状态栏图标资源。
5. **第 5 期：组合根 `LyricsApp` 与薄壳收口**
   - 引入 `LyricsApp` 聚合门面与窗口装配（吸纳 `AppleMusicLyricsWindowController` 等壳胶水），将 `LyricsX` App target 的本地包依赖收敛为单一 `LyricsApp` product，清理冗余 `UIFoundation` 等工程级重复包引用与未用旧图片资源。

## 不在此愿景内

- **全仓 Swift 6 严格并发迁移**：模块化阶段新迁模块默认使用 `.swiftLanguageMode(.v5)`，并发模式升级待边界稳固后另立提案按模块推进。
- **彻底移除 `Main.storyboard` 的主菜单与状态栏菜单**：避免手工迁移并维护 `mul.lproj/Main.xcstrings` 的几十条多语言菜单译文。
- **拆分 `Localizable.xcstrings` 为按模块独立的翻译表**：继续保持单一翻译表以降低 18 种语言维护与本地化守卫成本。
- **将 `SwiftyOpenCC`、`Sparkle` 或 `WidgetPlaybackIntents.swift` 迁入 `LyricsXPackage`**：规避 `branch:` 依赖污染、二进制更新框架介入 `swift test` 以及 AppIntents 静态库元数据提取风险。
- **重构 `LyricsXHelper` 与 `LyricsXWidget` 的进程模型或跨进程存储通道**：两者继续保持独立 Xcode target 与现有双通道设计。

## 相关提案

| 提案 | 状态 | 它推进了愿景的哪一部分 |
|------|------|------------------------|
| [0038](../Evolutions/0038-modularize-lyrics-app-core.md) | Implemented | 第 1 期：拆分 `LyricsUtilities` 与 `LyricsAppCore`，分解 `AppController` 并收口核心第三方依赖 |
