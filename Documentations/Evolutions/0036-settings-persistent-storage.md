# 0036 - 设置存储迁到 UIFoundation 的 PersistentSettings

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-14
- **最后更新**: 2026-12-15
- **所属愿景**: 无
- **关联提案**: [0005 换快捷键库](0005-keyboard-shortcuts-library-swap.md)（设置迁移第一步，已落地）；[0006 设置界面迁移到 SwiftUI](0006-swiftui-settings.md)（第三步，依赖本提案的模型，正文待本提案定稿后修订）
- **实现分支 / PR**: `feature/settings-persistent-storage`（父仓库功能树 `.worktrees/MxIris-LyricsX-Project-SettingsPersistentStorage`）
- **配套文档**: 实现说明 [SettingsStorage](../Internal/SettingsStorage.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

把设置窗口和菜单开关能改的约 65 个偏好，从 `UserDefaults` 搬进 UIFoundation 的 `PersistentSettings`
模型，存成 `~/Library/Application Support/<包 ID>/Settings.json`。升级后第一次启动自动迁移，用户看不到任何变化；
旧的 AppKit 设置窗口照常可用，直到 0006 把它换成 SwiftUI。数据表、运行状态、隐藏开关和系统的键留在 `UserDefaults`。
代价：迁过去的项不能再用 `defaults write` 改；降级回旧版只能看到升级前的设置。

## 动机

这是设置迁移三步里的第二步（0005 换快捷键库 → 本提案换存储 → 0006 换界面）。方向已在 0006 的决策日志
（2026-12-14）里定下：接入 UIFoundation 的设置层，设置页用 SwiftUI。这一步单独存在的理由：

- **0006 的页面需要一个带类型的可观察模型。** UIFoundation 的 `AppSettings<Root: PersistentSettings, Value>` 只接受
  `PersistentSettings` 根模型；`SettingsWindowController` 的页面也按它的分支组织。不先有模型，0006 只能对着
  `UserDefaults` 的字符串键写 `Binding`，正是它要摆脱的东西。
- **一个偏好散在四处，靠字符串对齐，没有编译期检查。** 键名声明在 `LyricsX/Utility/Global.swift`；默认值一半在
  `LyricsX/Supporting Files/UserDefaults.plist`、一半在 `AppDelegate.registerUserDefaults()`（`LyricsX/Component/AppDelegate.swift:580`）；
  界面又在 storyboard 里用 `values.<键名>` 字符串绑一遍。已经积下的错：`LyricsWindowFontSize` 在 plist 里注册成字符串 `"13"`；
  `DesktopLyricsInsetBottom`、`DesktopLyricsInsetBottomEnabled` 还注册着默认值，代码里早已没人读；`lyricsWindowFontNameFallback`、
  `appleMusicLyricsBackgroundMode`、`notifiedUpdateVersion` 三个键声明着，没有任何读写。
- **设置变更通知跑在哪个线程没有规矩。** 24 个订阅里，约 10 个没有 `.receive(on:)`（见前期调研），处理器跑在写入方的线程上。
  进程内写入恰好都在主线程，所以现在没出事；`defaults write` 从别的进程改时线程不确定。
- **每一步都要能单独发版**（拆成三份提案时用户定的）。存储换掉而界面不动，是风险最小的切法：出问题只可能出在
  数据迁移和读写路径上，界面一点没变，回归面清楚。

## 前期调研

- **键的盘点**（`LyricsX/Utility/Global.swift:96–300`）：99 个 `UserDefaults.DefaultsKeys`。按去处分：
  - 偏好 66 个：设置窗口各页、状态菜单的开关、Lab 页能改的项。
  - 数据表 5 个：`noSearchingTrackIds`、`noSearchingAlbumNames`、`lyricsSelectionOverrides`、`lyricsWrittenToMusic`、`playbackRouteLyricsOffsets`。
  - 运行状态 7 个：`lyricsTranslationStatus`、`isShowLyricsHUD`、`appleMusicLyricsWindowPinned`、`desktopLyricsXPositionFactor`、
    `desktopLyricsYPositionFactor`、`launchHelperTime`、`isInMASReview`。
  - 为降级保留的旧键 14 个：10 个 `shortcut*`（0005 留下）、`musixmatchToken`、`appleMusicMediaUserToken`、`lyricsSourcePriorityEnabled`、
    `aiLyricsTranslationEnabled`。
  - 系统的键 2 个：`appleLanguages`、与它配对的 `selectedLanguage`（`PreferenceGeneralViewController.swift:73,152`）。
  - 隐藏开关 1 个：`menuBarLyricsScrollFramesPerSecond`。`lyricsSearchPanelLayout` 也算这一类：Lab 页能改，但它是比较两种
    布局用的临时开关，比较完要删落选的那个，而且文档承诺 `defaults write` 立即生效（`LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchPanelLayout.swift:5`）。
  - 没人读写的 3 个：`lyricsWindowFontNameFallback`、`appleMusicLyricsBackgroundMode`、`notifiedUpdateVersion`。
  - Global.swift 之外还有只靠 `defaults write` 打开的隐藏开关：`AppleMusicLyrics{Cascade,DeselectedLineOpacity,Sweep}Variant`、
    `AppleMusicLyricsStructuredEmphasisPolicy`（`AnimationVariants.swift`）、`AppleMusicLyricsBackdropVariant`、
    `AppleMusicLyricsDiagnosticsEnabled`、`DesktopLyricsIgnoreSafeArea`（`KaraokeLyricsController.swift:112`），以及库自己的
    `KeyboardShortcuts_*`、Sparkle 的 `SU*`。
- **默认值有两处来源**：`UserDefaults.plist` 注册 26 个；`AppDelegate.registerUserDefaults()` 再注册 6 个颜色、两个桌面歌词位置，
  以及两个跟系统语言走的值（`preferBilingualLyrics` 在中文系统为真，`chineseConversionIndex` 在繁体系统为 2）。没注册的键读出
  GenericID 的零值；个别读取点另有兜底，如 `defaults[.lyricsPriorityWindow] ?? 5`（`AppController.swift:709`）。
- **界面绑定**：`Preferences.storyboard` 41 条 `values.<键名>` 绑定，分属 4 个 `<userDefaultsController>`（`Preferences.storyboard:737,1143,1309` 等），
  涉及通用页 12 个键、显示页 12 个、Lab 页 13 个、过滤页 1 个（3 个键各绑了两处）；6 条颜色绑定用值转换器 `LyricsXSecureColorUnarchiveTransformer`。
  `Main.storyboard` 1 个控制器、2 条绑定。代码里经 `LyricsX/Utility/Observation.swift:105–160` 的 `bind(_:withDefaultName:)`
  直接绑到 `UserDefaults.standard` 的有：`KaraokeLyricsController.swift:72–83`（10 条）、`LyricsHUDViewController.swift:51–54`（4 条）、
  `PreferenceLabViewController.swift:87–91`（4 条）、`PreferenceSourceViewController.swift:55`、`TouchBarLyricsController.swift:19`、
  `AppDelegate.swift:124`。
- **读写在哪个线程**（只读排查全部约 180 处）：约 150 处在主线程。约 55 处在后台：
  - `DispatchQueue.lyricsDisplay`：桌面歌词（`KaraokeLyricsController.swift:193–249`）、菜单栏（`MenuBarLyricsController.swift:317,339`）、
    Touch Bar、小组件快照（`AppController.swift:1986–2051`）、`currentTrackChanged` 里的本地查找与搜索请求、AI 翻译请求的构造。
    `performOnLyricsDisplayQueue` 会 `sync` 到这个队列，从主线程调用时闭包也在队列上下文里。
  - `musicScriptingQueue`（写进 Music、记手选）、本地歌词菜单的 readQueue、非隔离 `Task {}` 的全局执行器、
    `actor HighResolutionArtworkService`。
  - 后台读到的偏好：`globalLyricsOffset`、`preferredLyricsTranslationLanguage`、`preferBilingualLyrics`、`desktopLyricsEnabled`、
    `disableLyricsWhenPaused`、`desktopLyricsOneLineMode`、`menuBarHidesLyricsWhenPaused`、`menuBarKaraokeProgressEnabled`、
    `lyricsFilterEnabled`/`lyricsFilterKeys`、存储路径三键、`loadLyricsBesideTrack`、`ignoreCachedLyricsLibrary`、
    `stripSearchTitleBracketsEnabled`、翻译引擎与 AI 的四个参数、`highResolutionPanelArtworkEnabled`、`appleMusicStorefront`。
  - 后台写的偏好只有一个：`lyricsCustomSavingPathBookmark`，读到过期书签时在读线程上续期重写（`Utility/Extension.swift:190`）。
    另外几处后台写都是留在 `UserDefaults` 的键（`lyricsTranslationStatus`、两张数据表）。
  - `Global.swift` 的 `lyricsHasHigherPriority`、`effectiveQuality` 及加分函数只在主线程调用。
- **订阅**：24 个，用 GenericID 的 `publisher(for:)` / `observeDefaults`，底层是 KVO（GenericID `DefaultsPublisher.swift:100`），处理器跑在写入方线程。
  没有 `.receive(on:)` 的：`AppController.swift:262`、`MenuBarLyricsController.swift:155`、`KaraokeLyricsController.swift:85,88,94`、
  `AppDelegate.swift:149–165`、`SelectedPlayer.swift:24`、`ChineseConverter+Singleton.swift:11`、`Utility/Extension.swift:278`、
  `LyricsHUDViewController.swift:56`。`PreferenceLabViewController.swift:146` 还监听 `UserDefaults.didChangeNotification`。
- **跨进程**：LyricsXHelper 只从 `sharedDefaults`（suite `com.JH.LyricsX.shared`）读 3 个值，由 `AppDelegate.swift:149–205` 主动写入；
  小组件扩展只从 App Group 读 `WidgetDataStore` 快照，不读用户设置。app 不沙盒（两份 entitlements 都关了 app-sandbox）。
- **UIFoundation 的设置层**（本地检出 `/Volumes/Repositories/Private/Personal/Library/Multi/UIFoundation`，0.53.1）：
  - `Sources/UIFoundationSettings`：`PersistentSettings` 要求 `static var store`；`SettingsStore` 是 `@MainActor @Observable`，
    观察 `accessPersistedValues()` 读到的属性，变化后防抖 1 秒整份写盘；`load()` 有同步与异步两个重载，读不出时返回 `.failed`。
    0.53.1 读不出时**不会**暂停保存；暂停保存与 `resumeSaving()` 只在 UIFoundation 还没发版的 main 上。
  - `FileSystemSettingsStorage(applicationDirectoryName:fileName:searchPathDirectory:)` 写 `<Application Support>/<目录>/Settings.json`。
  - 两个模块都在包的 `Settings` trait 之后，最低 macOS 14。LyricsX 现在钉 0.42.0，trait 只开了 `AppleInternal`
    （Xcode 工程的包引用与 `LyricsXPackage/Package.swift:102–108` 两处）。0.42.0 到 0.53.1 共 79 个提交，提交标题里没有标注破坏性改动。
  - 使用规范是 UIFoundation 插件的 `uifoundation-settings-layer` skill：分支必须是 struct（否则嵌套写入不触发保存）；
    经 swift-dependencies 的 `\.settings` 取 `SettingsAccess`，不写静态便捷访问器；用 MetaCodable 让缺键的旧文件也能解码。
  - 参考实现：RuntimeViewer 的 `RuntimeViewerPackages/Sources/RuntimeViewerSettings/Settings.swift`（`@Observable @Codable` 根模型、
    `@Default` 分支、`load()` 里一次性迁移旧 `UserDefaults`）。
- **依赖兼容**：swift-dependencies 要求 swift-syntax `509.0.0..<605.0.0`，MetaCodable 要求 `509.1.0..<605.0.0`，
  FrameworkToolbox 要求 `600.0.0..<604.0.0`；LyricsX 现钉 603.0.2，三者都满足。swift-dependencies 会带进 combine-schedulers、
  swift-clocks、swift-concurrency-extras、xctest-dynamic-overlay。
- **小实验：storyboard 的 `values.X` 绑定能否改指一个自定义对象** —— 做法：一个最小 storyboard，把 `<userDefaultsController>`
  换成 `customObject`，它的 `values` 是重写 `value(forKey:)` / `setValue(_:forKey:)`、手动发 KVO 的代理，背后是 `@Observable` 模型；
  复选框 `value`、`enabled`、弹出菜单 `selectedIndex`、颜色井 `value`（带归档 Data ↔ NSColor 的值转换器）四种绑定，经 LaunchServices
  启动的 `.app` 里逐项检查；结论：13 项全过——加载时显示模型值、模型改后控件跟着变、点控件写回模型、写回后观察照常重新挂上，
  `ibtool` 编译无告警；证据：`/tmp/spikes/SettingsBindingBridge/run.sh` → `EXIT 0`，`KVO notifications posted = 9`；不建分支（与项目代码无关，放 `/tmp/spikes`）。
- **小实验：`@Observable` 属性上的 `didSet` 能否同步刷新给后台读的快照** —— 做法：`@Observable` 类的分支属性挂 `didSet`，把值写进
  `OSAllocatedUnfairLock` 保护的快照，Swift 5 与 6 两种语言模式各编一次；结论：嵌套写入、按 key path 写入都会触发，写入一返回快照
  就是新值，后台队列可读；Observation 的 `onChange` 先于 `didSet` 运行；**解码（`init(from:)`）也会触发 `didSet`**，所以快照不能是全局的，
  只能挂在 store 采用的那个实例上；证据：`/tmp/spikes/ObservableDidSetMirror/main.swift` → 两种模式都 `EXIT 0`，
  `snapshot count after decoding a payload with count 5 = 5`。

## 提议方案

### 存什么、存在哪

- **搬进 `Settings.json` 的**只有偏好：前期调研里那 66 个，按设置页分成 8 个分支（清单见详细设计）。
- **留在 `UserDefaults` 的**：数据表、运行状态、旧键、系统的键、全部隐藏开关、库自己的键。它们大多在后台队列读写，
  `UserDefaults` 本身线程安全、写完即可读，不需要改。没人读写的 3 个键（`lyricsWindowFontNameFallback`、
  `appleMusicLyricsBackgroundMode`、`notifiedUpdateVersion`）删掉声明，不迁。
- 文件位置：`FileSystemSettingsStorage(applicationDirectoryName: <包 ID>)`，即 Release 的 `~/Library/Application Support/com.JH.LyricsX/Settings.json`、
  Debug 的 `…/dev.JH.LyricsX/Settings.json`。目录名取 `Bundle.main.bundleIdentifier`，Debug 与 Release 像现在两个 defaults 域一样互不干扰。

### 模型与访问

- 新建包模块 `LyricsXSettings`（在 `LyricsXPackage` 里，包内测试能覆盖它；模块名沿用现有的 `LyricsX*` 命名，模块改名草案还没批准）。
  语言模式 Swift 6。
- 照 UIFoundation 规范：`@Observable @Codable final class Settings: PersistentSettings`，8 个 struct 分支，每个分支 `@Codable @MemberInit`、
  字段带 `@Default`、有 `static let default`。属性名沿用现在的 GenericID 键名（`desktopLyricsColor`、`globalLyricsOffset`），
  让旧键 → 属性一一对应，180 处替换可以机械地做。
- 主线程代码经 `@Dependency(\.settings) var settings` 拿到 `@MainActor` 的 `SettingsAccess`，读写 `settings.desktopLyrics.desktopLyricsEnabled`。
  `SettingsAccess` 不写静态便捷访问器；包内测试经 `withDependencies` 注入隔离实例。
- 默认值规则：每个字段的默认值等于它**现在的有效默认值**——plist 或代码注册的值，没注册的取零值，读取点另有兜底的取兜底
  （`lyricsPriorityWindow` 取 5）。跟系统语言走的两项在 `General.default` 里照原逻辑按当前语言算。由一条对照测试守住。
- 颜色存成 `ArchivedColor`：包着原来的归档 `Data`（JSON 里是 base64），提供 `color: NSColor` 解档。迁移按字节原样拷贝，
  颜色绑定的值转换器原样保留，色彩空间与 catalog 颜色都不丢。

### 后台线程只读快照

- `SettingsSnapshot` 是 8 个分支值组成的 `Sendable` struct，放在 `SettingsSnapshotReader` 的 `OSAllocatedUnfairLock` 里
  （`Synchronization.Mutex` 要 macOS 15）。后台代码经 `@Dependency(\.settingsSnapshot)` 读 `current`，不碰 `SettingsAccess`。
- 刷新靠根模型每个分支属性的 `didSet`：写入一返回，快照已是新值，和 `UserDefaults`「写后立即可读」一致。
  因为解码也会触发 `didSet`，转发对象 `SettingsChangeRelay` 只挂在 store 采用的那个模型上（`@ObservationIgnored`、不参与编码），
  测试里解码出的模型不会动到正在用的快照。`load()` 换掉模型后重新挂上，并整份刷新一次。
- 规则：**偏好只在主线程写**。唯一的后台写——存储路径书签续期——改为本次读用已解析出的 URL，续期后的书签回主线程写。
- 漏改的后台读，实现时用两道关找：临时给 app target 打开 `SWIFT_STRICT_CONCURRENCY=complete` 编一次，看隔离错误；
  `SettingsAccess` 的访问器在 Debug 下 `dispatchPrecondition(condition: .onQueue(.main))`。

### 变更订阅

- `SettingsSnapshotReader.publisher(for: KeyPath<SettingsSnapshot, Value>)` 返回 `AnyPublisher<Value, Never>`：先发当前值，之后每次
  变化去重后发出，在写入线程（主线程）同步发出。24 个 GenericID 订阅换成它；原来不要初始值的加 `dropFirst()`，原来有
  `.receive(on:)` 的照留。没有 `.receive(on:)` 的那些，处理器从此稳定跑在主线程。
- `PreferenceLabViewController` 监听 `UserDefaults.didChangeNotification` 的那处，按它实际关心的键改成对应的 publisher；
  它关心的键若留在 `UserDefaults`（如 `lyricsTranslationStatus`），保留原监听。
- Helper：`AppDelegate` 订阅 `launchAndQuitWithPlayer`、`preferredPlayerIndex` 两个 publisher，照旧写进 `sharedDefaults`。

### 过渡期的旧设置窗口

- 新增 `SettingsBindingValues`：`NSObject` 子类，按**旧键名**（`DesktopLyricsColor`）读写模型，模型变了就给变了的键发
  `willChangeValue` / `didChangeValue`；颜色键交出归档 `Data`。`SettingsBindingController` 是 storyboard 里能实例化的壳，`values` 指向它。
- `Preferences.storyboard` 的 4 个、`Main.storyboard` 的 1 个 `<userDefaultsController>` 换成
  `customObject customClass="SettingsBindingController"`（不写 `customModule`：带显式 `@objc` 名字的 Swift 类按纯名字注册），43 条绑定的 keyPath 一字不改。
- 代码里的绑定改用新的 `bind(_:toSetting:)`，目标换成 `SettingsBindingValues`，键名用 `SettingsBindingKey` 的常量。
- 写回的语义照 `NSUserDefaultsController`：控件清空一个不能为空的字段时，回到该字段的默认值（以前是删键、回到注册的默认值）；
  每次写入后控件都会重新读到模型里的值，写入被拒或值没变时也一样。
- 这一层只为过渡：0006 换成 SwiftUI 页面时整层删掉。一条测试保证两份 storyboard 里的每个 `values.X` 都有对应条目。

### 迁移

- `SettingsAccess.load()` 在 `applicationDidFinishLaunching` 里同步调用：在 `UserDefaultsMigrator` 的两段迁移与 `registerUserDefaults()`
  之后、创建 `AppController.shared` 之前。
- `store.load()` 的三种结果：
  - `.loaded`：用文件里的值，不迁移。
  - `.noStoredData`（升级后第一次启动）：从 `UserDefaults.standard.persistentDomain(forName: 包 ID)` 逐个旧键拷贝。只读这个域，
    所以注册的默认值不会被当成用户值固化进文件。没设过的项保持模型默认值。拷完立刻 `save()`，文件存在即代表迁移过，不另设旗标。
  - `.failed`（文件读不出）：把它改名成同目录的 `Settings.unreadable-<UTC 时间>.json` 留存（重名加 `-2`、`-3`），再照第二种情况从 `UserDefaults` 迁移并保存——
    `UserDefaults` 里是升级前的值，比默认值更接近用户的设置。改名失败只记日志，照样迁移保存。0.53.1 读不出时本就不暂停保存，所以不调 `resumeSaving()`（见后续项）。
- 类型转换：数值、布尔、字符串、数组照拷；颜色拷归档字节；`LyricsWindowFontSize` 兼容存成字符串的旧值；翻译引擎没选过时，
  照 `LyricsTranslationEnginePolicy.engine(storedValue:legacyAITranslationEnabled:isSystemTranslationAvailable:)` 用旧的 AI 开关算出引擎再存。
  某个值类型对不上就跳过它、保留默认值，并记一条日志（`@Loggable` + `#log`）。
- 旧键只读不删、此后也不再写。`aiLyricsTranslationEnabled` 原本随引擎同步写给更旧的版本读，这个同步一并停掉。
- 退出时在现有的 `applicationWillTerminate` 里 `flushSynchronously()`，免得退出前一秒内的改动丢掉。

### 依赖与版本

- UIFoundation 升到 0.53.1，Xcode 工程与 `LyricsXPackage/Package.swift` 两处 trait 都加上 `Settings`（`AppleInternal` 保留）；
  改 trait 后删掉 agent 的 DerivedData 重编。新增 swift-dependencies（from 1.17.0）、MetaCodable（from 1.6.0），只由 `LyricsXSettings` 依赖；
  app target 只链接 `LyricsXSettings`，后者 `@_exported import Dependencies`，app 不必另加包引用。
- 根模型上 MetaCodable 与 `didSet` 若有冲突，根模型改为手写 `Codable`（8 个字段），分支照旧用 MetaCodable。

### 非目标

- **不改设置界面**：storyboard 页面、布局、文案都不动，这是 0006 的事。
- **不搬数据表与运行状态**：它们不是用户在界面上改的偏好，大多在后台队列先写后读，留在 `UserDefaults` 最稳（用户已定）。
- **不改隐藏开关**：`defaults write` 是它们唯一的界面，搬进 JSON 反而没法改。
- **不删旧的 `UserDefaults` 值**：留给降级用，过几个版本再另行清理。
- **不改属性名**：沿用 GenericID 键名，改得更顺口留给 0006 写页面时按需加 `CodingKeys`。
- **不接入 UIFoundation 的设置窗口与 `@AppSettings`**：本步只用 `UIFoundationSettings`，`UIFoundationSettingsUI` 归 0006。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsX.xcodeproj/project.pbxproj` · UIFoundation 包引用 | 修改 | 最低版本 0.53.1，traits 加 `Settings`；app target 加 `LyricsXSettings` 产品 | 用上设置层 | 1、2 |
| `LyricsX.xcodeproj/…/Package.resolved`、父仓库 workspace 的 `Package.resolved` | 修改 | UIFoundation 0.53.1，新增 swift-dependencies 一族与 MetaCodable | 版本表随依赖走 | 1 |
| `LyricsXPackage/Package.swift` | 修改 | UIFoundation trait 加 `Settings`；新增 `LyricsXSettings` 与 `LyricsXSettingsTests` target、产品；新增两个依赖 | 模型放包里才能测 | 1、2 |
| `LyricsXPackage/Sources/LyricsXSettings/Settings.swift` · `Settings` | 新增 | 根模型、`accessPersistedValues()`、`store`、分支 `didSet` 转发 | 规范形状的根 | 2 |
| `…/LyricsXSettings/Settings+Branches.swift` · `General` 等 8 个 | 新增 | 8 个分支 struct 与默认值 | 偏好按页分组 | 2 |
| `…/LyricsXSettings/ArchivedColor.swift` · `ArchivedColor` | 新增 | 归档颜色的 Codable 包装 | 迁移按字节拷贝、转换器不动 | 2 |
| `…/LyricsXSettings/SettingsSnapshot.swift` · `SettingsSnapshot`、`SettingsSnapshotReader`、`SettingsChangeRelay` | 新增 | 加锁快照、`publisher(for:)`、转发 | 后台读与订阅 | 2 |
| `…/LyricsXSettings/SettingsAccess.swift` · `SettingsAccess` | 新增 | 包 store、`load()`、`flushSynchronously()`、`preview` | 规范形状的访问层 | 2、3 |
| `…/LyricsXSettings/SettingsAccess+DependencyValues.swift` | 新增 | `\.settings`、`\.settingsSnapshot` 两个依赖入口 | 经依赖取用 | 2 |
| `…/LyricsXSettings/InMemorySettingsStorage.swift` | 新增 | 只在内存里的存储 | 测试与预览 | 2 |
| `…/LyricsXSettings/LegacySettingsKey.swift` · `LegacySettingsKey` | 新增 | 旧键名 → 读、写、迁移转换的一张表 | 迁移与绑定共用 | 3 |
| `…/LyricsXSettings/SettingsMigration.swift` | 新增 | 从 `persistentDomain` 迁移、读不出时改名留存 | 升级不丢设置 | 3 |
| `…/LyricsXSettings/SettingsBindingValues.swift` · `SettingsBindingValues`、`SettingsBindingController`、`SettingsBindingKey` | 新增 | Cocoa Bindings 的 KVC/KVO 代理 | 过渡期旧窗口 | 4 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/*` | 新增 | 见各步行为清单 | 包测试是唯一自动化关口 | 2–4 |
| `LyricsX/Component/AppDelegate.swift` | 修改 | 启动时 `load()`、退出 flush、Helper 同步改订阅、代码绑定、其余读写 | 接入新存储 | 5、7、8 |
| `LyricsX/Component/AppController.swift` | 修改 | 55 处：后台读改快照，主线程读写改 `settings`，订阅改 publisher | 主要使用方 | 6、7 |
| `LyricsX/Controller/KaraokeLyricsController.swift`、`MenuBarLyricsController.swift`、`TouchBar/TouchBarLyricsItem.swift`、`TouchBarLyricsController.swift` | 修改 | 后台读改快照，订阅改 publisher，代码绑定改绑代理 | 后台读者 | 6、7、8 |
| `LyricsX/Utility/Extension.swift` | 修改 | 存储路径、过滤、偏移的读改快照；书签续期回主线程 | 后台读写 | 6 |
| `LyricsX/Component/LyricsMetadata+Extension.swift`、`HighResolutionArtworkService.swift`、`ChineseConverter+Singleton.swift` | 修改 | 读改快照、订阅改 publisher | 后台读者 | 6、7 |
| `LyricsX/Preferences/*ViewController.swift`、`Search/*`、`AppleMusicLyrics/AppleMusicLyricsWindowController.swift`、`LyricsHUD/LyricsHUDViewController.swift`、`View/ScrollLyricsView.swift`、`Component/SelectedPlayer.swift`、`Component/PlaybackRouteLyricsOffsetController.swift`、`Utility/IBInspection.swift`、`Utility/Global.swift`（排序函数） | 修改 | 主线程读写改 `settings`，订阅改 publisher | 主线程使用方 | 7 |
| `LyricsX/Utility/Observation.swift` | 修改 | 新增 `bind(_:toSetting:)`；迁走的键不再经 `bind(_:withDefaultName:)` | 代码绑定 | 8 |
| `LyricsX/Supporting Files/Base.lproj/Preferences.storyboard`、`Main.storyboard` | 修改 | 5 个 `<userDefaultsController>` 换成 `SettingsBindingController` | 过渡期旧窗口 | 8 |
| `LyricsX/Utility/Global.swift` | 修改 | 删 66 个迁走的键与 3 个死键，留下的键注明为何留在 `UserDefaults` | 一个偏好只有一处声明 | 9 |
| `LyricsX/Supporting Files/UserDefaults.plist`、`AppDelegate.registerUserDefaults()` | 修改 | 删迁走键与两个死键的默认值，只留仍在 `UserDefaults` 的 | 默认值只有一处 | 9 |
| `CLAUDE.md` | 修改 | UIFoundation 版本与 trait、`LyricsXSettingsTests` 命令、设置存在哪、后台只读快照的规则 | 指令随改动同步 | 9 |
| `Documentations/Internal/SettingsStorage.md` | 新增 | 实现说明：文件位置、什么留在 `UserDefaults`、快照规则、迁移与降级 | 维护者要知道的规矩 | 9 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md` | 修改 | 登记提案与实现说明 | 索引 | 9 |

## 架构图

存储与读写路径，改前改后：

```text
before                                          after
------                                          -----
Global.swift keys ─┐                            LyricsXSettings (package module)
UserDefaults.plist ┼─> UserDefaults.standard      Settings : PersistentSettings  (@Observable, 8 struct branches)
registerUserDefaults┘     ▲   ▲   ▲                 └─ SettingsStore ──1 s debounce──> ~/Library/Application Support/<bundle id>/Settings.json
                          │   │   │               SettingsAccess (@MainActor)  <── @Dependency(\.settings)       main-thread code
 main thread ─────────────┘   │   │               SettingsSnapshotReader (lock) <── @Dependency(\.settingsSnapshot) background readers
 lyricsDisplay / musicScripting / Task ──┘         SettingsBindingValues (KVC/KVO) <── storyboards + code bindings (until 0006)
 storyboards (NSUserDefaultsController) ─┘
                                                UserDefaults.standard  (kept: data tables, runtime state, legacy keys,
                                                                        AppleLanguages, hidden switches, KeyboardShortcuts_*, SU*)
```

一次写入怎么传开（全部同步、都在主线程）：

```text
main thread write: settings.desktopLyrics.desktopLyricsEnabled = false
  └─ Settings.desktopLyrics.didSet
       └─ SettingsChangeRelay.settingsDidChange(model)
            ├─ SettingsSnapshotReader: lock { current = SettingsSnapshot(model) }   ─> background readers see it at once
            ├─ CurrentValueSubject.send(snapshot) ─> publisher(for:) ─> 24 subscribers (.receive(on:) kept where it was)
            └─ SettingsBindingValues: will/didChangeValue(forKey: "DesktopLyricsEnabled") ─> Cocoa Bindings
  └─ (Observation) SettingsStore auto-save ─1 s─> Settings.json

launch: applicationDidFinishLaunching
  UserDefaultsMigrator (2 legacy steps) ─> registerUserDefaults() ─> SettingsAccess.load()
    ├─ .loaded        ─> adopt
    ├─ .noStoredData  ─> SettingsMigration(persistentDomain) ─> save()
    └─ .failed        ─> rename to Settings.unreadable-<date>.json ─> SettingsMigration ─> save()
  ─> relay attached, full refresh ─> AppController.shared …
```

## 界面原型图

无。界面一点不变：storyboard 只把看不见的控制器对象换成桥接对象，控件、布局、文案都不动。

## 详细设计

### 分支与字段

属性名与旧键名一一对应（旧键名是属性名首字母大写，例外在括号里注明）。默认值按「模型与访问」一节的规则取。

| 分支 | 字段 |
|---|---|
| `General`（14） | `preferredPlayerIndex`、`launchAndQuitWithPlayer`、`lyricsSavingPathPopUpIndex`、`lyricsCustomSavingPathBookmark: Data?`、`loadLyricsBesideTrack`、`writeBackToLyricsBesideTrack`、`ignoreCachedLyricsLibrary`、`strictSearchEnabled`、`stripSearchTitleBracketsEnabled`、`preferBilingualLyrics`、`chineseConversionIndex`、`hideMenuBarItems`、`receiveBetaUpdates`、`globalLyricsOffset` |
| `DesktopLyrics`（17） | `desktopLyricsEnabled`、`desktopLyricsOneLineMode`、`desktopLyricsVerticalMode`、`desktopLyricsDraggable`、`desktopLyricsEnableFurigana`、`desktopLyricsUseSourceKana`、`desktopLyricsEnableRomajin`、`desktopLyricsFontName`、`desktopLyricsFontSize`、`desktopLyricsFontNameFallback`、`desktopLyricsColor`、`desktopLyricsProgressColor`、`desktopLyricsShadowColor`、`desktopLyricsBackgroundColor`（四个都是 `ArchivedColor`）、`hideLyricsWhenMousePassingBy`、`disableLyricsWhenPaused`、`disableLyricsWhenSreenShot` |
| `LyricsWindow`（5） | `lyricsWindowFontName`、`lyricsWindowFontSize`、`lyricsWindowTextColor`、`lyricsWindowHighlightColor`、`useAppleMusicLyricsWindow` |
| `MenuBar`（7） | `menuBarLyricsEnabled`、`combinedMenubarLyrics`、`menuBarPlaybackControlsEnabled`、`menuBarHidesLyricsWhenPaused`、`menuBarKaraokeProgressEnabled`、`menuBarKaraokeProgressColor: ArchivedColor?`（空表示跟随系统强调色）、`touchBarLyricsEnabled` |
| `Filter`（2） | `lyricsFilterEnabled`、`lyricsFilterKeys` |
| `LyricsSources`（10） | `lyricsSourceOrderingMode`、`lyricsSourcePriorityOrder`、`disabledLyricsSources`、`lyricsPriorityWindow`、`artworkSimilarityBoostEnabled`、`playerLyricsSourceBoostEnabled`、`highResolutionPanelArtworkEnabled`、`appleMusicNameRecoveryEnabled`、`appleMusicStorefront: String?`、`appleMusicLanguage: String?` |
| `Translation`（6） | `lyricsTranslationEngine: String?`、`preferredLyricsTranslationLanguage: String?`、`lyricsTranslationTargetLanguage`（旧键 `AILyricsTranslationTargetLanguage`）、`aiLyricsTranslationEndpoint`（旧键 `AILyricsTranslationEndpoint`，`Model`、`Prompt` 同理） |
| `Lab`（5） | `useSystemWideNowPlaying`、`systemWideNowPlayingAppList`、`writeToiTunesAutomatically`、`writeiTunesWithTranslation`、`writeiTunesConvertToPlainLRC` |

### 主要类型

```swift
// LyricsXSettings/Settings.swift
@Observable
@Codable
@Loggable
public final class Settings: PersistentSettings {
    @Default(General.default)
    public var general: General = .default { didSet { changeRelay?.settingsDidChange(self) } }
    // desktopLyrics, lyricsWindow, menuBar, filter, lyricsSources, translation, lab: the same shape

    /// Set only on the model the store adopted, so decoding a model elsewhere
    /// (a test fixture, a rejected payload) never touches the live snapshot.
    @ObservationIgnored @IgnoreCoding
    var changeRelay: SettingsChangeRelay?

    public func accessPersistedValues() { _ = general; _ = desktopLyrics; /* all eight */ }

    @MainActor
    public static let store = SettingsStore(
        defaultValue: Settings(),
        storage: FileSystemSettingsStorage(applicationDirectoryName: Bundle.main.bundleIdentifier ?? "com.JH.LyricsX")
    )
}

// LyricsXSettings/Settings+Branches.swift — branches nest in Settings so General, Filter, Lab stay out of the app's namespace
extension Settings {
    @Codable @MemberInit
    public struct DesktopLyrics: Sendable, Equatable {
        @Default(true) public var desktopLyricsEnabled: Bool
        @Default(SettingsDefaultValues.desktopLyricsColor) public var desktopLyricsColor: ArchivedColor
        // …
        public static let `default` = Self()
    }
}

/// Defaults that are not literals (colours, the language rule, filter words, source order).
/// A branch's @Default cannot refer to its own type, and the public memberwise initializer
/// needs defaults reachable from outside.
@usableFromInline enum SettingsDefaultValues { … }

// LyricsXSettings/ArchivedColor.swift
public struct ArchivedColor: Codable, Sendable, Equatable {
    public let archivedData: Data          // NSKeyedArchiver, secure coding, exactly what UserDefaults held
    public init(_ color: NSColor)
    public init(archivedData: Data)
    public var color: NSColor? { get }     // nil when the data is not a colour
}

// LyricsXSettings/SettingsSnapshot.swift
public struct SettingsSnapshot: Sendable, Equatable {
    public var general: General
    // … all eight branches
    init(_ settings: Settings)
}

public final class SettingsSnapshotReader: Sendable {
    public var current: SettingsSnapshot { get }       // OSAllocatedUnfairLock
    /// Current value first, then every change, de-duplicated, sent on the writing (main) thread.
    public func publisher<Value: Equatable & Sendable>(for keyPath: KeyPath<SettingsSnapshot, Value>) -> AnyPublisher<Value, Never>
    /// Nothing at first, then once per write that changes any of the watched values — for subscriptions that watched several keys.
    public func changes<each Value: Equatable>(of keyPath: repeat KeyPath<SettingsSnapshot, each Value>) -> AnyPublisher<Void, Never>
}

@MainActor
final class SettingsChangeRelay {
    /// Takes the Sendable snapshot rather than the model: Swift 6 region checking will not hand the
    /// non-Sendable model to the main actor. didSet calls it through MainActor.assumeIsolated, so a
    /// write to the live model off the main thread traps.
    func settingsDidChange(_ snapshot: SettingsSnapshot)  // snapshot reader, subject, binding KVO — in that order
}

// LyricsXSettings/SettingsAccess.swift
@MainActor
@dynamicMemberLookup
public final class SettingsAccess {
    public subscript<Value>(dynamicMember keyPath: ReferenceWritableKeyPath<Settings, Value>) -> Value { get set }
    public nonisolated let snapshot: SettingsSnapshotReader
    public let bindingValues: SettingsBindingValues

    /// Reads Settings.json, or migrates from `legacyDefaults` the first time. Call once at launch, before anything reads a setting.
    @discardableResult
    public func load(legacyDefaults: UserDefaults = .standard, legacyDomainName: String) -> SettingsLoadResult
    public func flushSynchronously()
    static var preview: SettingsAccess                 // in-memory storage; previews and tests
}

public enum SettingsLoadResult: Sendable {
    case loaded
    case migrated(copiedKeyCount: Int, skippedKeys: [String])
    case recoveredFromUnreadableFile(movedTo: URL?, copiedKeyCount: Int)   // nil: rename failed, logged
}

// LyricsXSettings/SettingsAccess+DependencyValues.swift
extension DependencyValues {
    @DependencyEntry(liveValue: MainActor.assumeIsolated { SettingsAccess.shared },
                     previewValue: MainActor.assumeIsolated { SettingsAccess.preview })
    public var settings: SettingsAccess

    @DependencyEntry(liveValue: SettingsSnapshotReader.live, previewValue: SettingsSnapshotReader())
    public var settingsSnapshot: SettingsSnapshotReader
}
```

两个依赖入口都不给 `testValue`：测试漏了注入就直接报错，而不是悄悄共用一个实例（UIFoundation 规范的规则 2）。
`SettingsSnapshotReader.live` 是不依赖主 actor 的静态实例，`SettingsAccess.shared` 用它构造，所以后台第一次解析
`\.settingsSnapshot` 也不会碰到 `MainActor.assumeIsolated`。

### 旧键表与绑定代理

```swift
// LyricsXSettings/LegacySettingsKey.swift
struct LegacySettingsKey: Sendable {
    let name: String                                                        // "DesktopLyricsColor"
    let migrate: @Sendable (_ storedValue: Any, _ snapshot: inout SettingsSnapshot) -> Bool  // pure; false: type mismatch, default kept
    let legacyValue: @Sendable (_ snapshot: SettingsSnapshot) -> Any?      // the field as UserDefaults held it (archived Data for colours)
    // step 4 adds what the binding proxy needs to write a value back
    static let all: [LegacySettingsKey]                                     // the 66 moved keys
}

// LyricsXSettings/SettingsBindingValues.swift
@MainActor
public final class SettingsBindingValues: NSObject {
    public nonisolated override func value(forKey key: String) -> Any?             // reads the snapshot; unknown keys raise as plain KVC does
    public nonisolated override func setValue(_ value: Any?, forKey key: String)   // MainActor.assumeIsolated; nil empties an optional field and puts a
                                                                                   // non-optional one back to its default; a wrong type is logged and ignored;
                                                                                   // when the model did not change, KVO still tells the control to read the field again
    public nonisolated override class func automaticallyNotifiesObservers(forKey key: String) -> Bool { false }
    func snapshotDidChange(from old: SettingsSnapshot, to new: SettingsSnapshot)   // will/did back to back, after the change, only for changed keys
}

@objc(SettingsBindingController)
public final class SettingsBindingController: NSObject {
    @objc public var values: SettingsBindingValues { MainActor.assumeIsolated { SettingsAccess.shared.bindingValues } }
}

public enum SettingsBindingKey: String, CaseIterable, Sendable { case desktopLyricsColor = "DesktopLyricsColor", … }  // 45: 40 in storyboards, 5 more bound in code
```

### 迁移细节

```text
SettingsMigration.run(domain: [String: Any], onto snapshot: SettingsSnapshot) -> (snapshot, copied: Int, skipped: [String])
  for key in LegacySettingsKey.all where domain[key.name] != nil:
      key.migrate(domain[key.name]!, &snapshot) ? copied += 1 : (skipped.append(key.name); log it)
  if domain["LyricsTranslationEngine"] == nil, let legacy = domain["AILyricsTranslationEnabled"] as NSNumber:
      snapshot.translation.lyricsTranslationEngine = legacy ? "ai" : "off"   // same rule as LyricsTranslationEnginePolicy, pinned by a test
SettingsAccess then assigns each branch that changed back to the live model, and saves.
```

`Int` 字段接受 `NSNumber` 与能解析成整数的 `String`（`LyricsWindowFontSize` 曾注册成 `"13"`）；`Bool` 接受任何 `NSNumber`（真实数据里有存成整数的布尔）；
颜色只在归档能解出 `NSColor` 时才拷；`[String]`、`Data`、`String` 只接受同类型。翻译引擎的回退规则在设置模块里重写了一份，
不让设置模块依赖 `LyricsXFoundation`；测试 target 依赖它，逐种输入与 `LyricsTranslationEnginePolicy` 比对。

## 影响

### 用户可见变化

- 正常使用看不出任何变化：设置窗口、菜单、快捷键、默认值都和以前一样，升级后的设置原样保留。
- 迁过去的 66 项不能再用 `defaults write com.JH.LyricsX <键> …` 改；要改得改 `Settings.json`（退出 app 后编辑）。
  隐藏开关（`AppleMusicLyrics*`、`DesktopLyricsIgnoreSafeArea`、`MenuBarLyricsScrollFramesPerSecond`、`LyricsSearchPanelLayout`）照旧用 `defaults write`。
- macOS 14 上「Apple Music 风格歌词窗口」的开关是灰的（要 macOS 15），以前只能靠 `defaults write` 打开；迁走后改为退出 app
  编辑 `Settings.json` 的 `lyricsWindow.useAppleMusicLyricsWindow`，已裁决清单里那条已补记。

### 可发现性

不涉及：没有新功能，也没有新设置项。

### 数据与配置兼容

- 升级后第一次启动，从 `UserDefaults` 迁移用户设过的值；没设过的项取模型默认值，与升级前看到的一样。
- **默认值会被写进文件。** `SettingsStore` 每次整份保存，没设过的项也带上当时的默认值，所以：
  - 「偏好双语歌词」「简繁转换」不再跟着之后的系统语言变化；
  - 以后的版本改某项默认值，老用户不会自动拿到，要改得另写迁移。
- **降级**：旧键原样保留、此后不再写，所以降级回旧版看到的是升级前的设置，升级后的改动不会带过去（用户已接受）。
  反方向同理：降级后在旧版里改的设置写在 `UserDefaults`，再升级时 `Settings.json` 已经存在，不会再迁移，这些改动也带不回来。
  `aiLyricsTranslationEnabled` 也不再随引擎同步。
- **文件读不出**：改名成 `Settings.unreadable-<时间>.json` 留着，从 `UserDefaults` 重新迁移（升级前的值），之后照常保存；不弹窗，只记日志。
- 迁移里个别值类型对不上：跳过那一项、保留默认值，记日志，不影响其余项。

### 发布

- 不新增权限、entitlement 或隐私清单条目；app 不沙盒，写 Application Support 不需要授权。
- 发版用的项目版本表里 FrameworkToolbox 从 0.15.0 升到 0.21.0（UIFoundation 0.53.1 要求至少 0.19.0）。日常的 workspace 构建本来就用 0.21.0；
  它的 0.14.0 修过 macOS 26.4 以下的启动崩溃，发版前在 macOS 15 虚拟机上确认 Release 能启动。
- 新增的 Swift 包都静态链接进 app，不新增 framework；UIFoundation 只多编进 `UIFoundationSettings`。发版前照常手动跑一次 CI 试运行，
  确认签名与公证不受影响。
- 这一版的发布说明要写一句「从这一版降级回旧版时，设置会回到升级前的样子」（与 0005 的「快捷键需要重新设置」同一版的话一起写在前面）。

## 落地步骤

1. **只升 UIFoundation、加依赖，不动任何设置**（完成） —— 改动地图里 pbxproj、两份 `Package.resolved`、`LyricsXPackage/Package.swift` 的依赖部分
   - 依赖：无
   - 行为：appBuildsAgainstUIFoundation0531WithSettingsTrait；packageResolvesSwiftDependenciesAndMetaCodable；noOtherDependencyMoves
   - 验收：删 agent DerivedData 后经 workspace 做 Debug 与 Release 构建 → 两次退出码 0，构建日志含 `-DSettings`，`Package.resolved` 的 diff 只有 UIFoundation 与新增的包；
     要你看：Apple Music 风格歌词面板的进度条拖动、点击跳转正常（`PlaybackScrubberProbes` 会在进程内开窗口，按约定不从终端跑）
   - 证据：删产物目录后 `swift-xcode-build build --workspace … --configuration Debug` → 退出码 0（42 s），`Release` → 退出码 0（1 m 29 s，Developer ID 签名 `codesign --verify` 通过）；
     UIFoundation 各 target 的编译命令含 `-DAppleInternal -DSettings`、`-user-module-version 0.53.1`；版本表只新增 swift-dependencies 1.17.2 一族、MetaCodable 1.6.2（带 swift-argument-parser 1.8.2），
     UIFoundation → 0.53.1，项目那份另有 FrameworkToolbox 0.15.0 → 0.21.0（见决策日志）。要你看：面板进度条。
2. **建 `LyricsXSettings`：模型、分支、快照、访问层、依赖入口**（完成） —— `Settings.swift`、`Settings+Branches.swift`、`ArchivedColor.swift`、`SettingsSnapshot.swift`、`SettingsAccess.swift`（不含迁移）、`SettingsAccess+DependencyValues.swift`、`InMemorySettingsStorage.swift`、测试 target
   - 依赖：步骤 1
   - 行为：aNestedWriteReachesStorage；snapshotHasTheNewValueWhenTheWriteReturns；snapshotIsReadableFromABackgroundQueue；decodingAModelLeavesTheLiveSnapshotAlone；
     loadReattachesTheRelayAndRefreshesTheWholeSnapshot；publisherSendsTheCurrentValueThenEachDistinctChange；aFileMissingKeysDecodesWithDefaults；
     defaultsMatchWhatUserDefaultsReturnedBefore（对照 `UserDefaults.plist` 与 `registerUserDefaults()` 的值、读取点兜底）
   - 验收：`cd LyricsXPackage && swift test --scratch-path <agent 目录> --filter LyricsXSettingsTests` → 退出码 0，上述测试名都在通过列表里
   - 证据：`LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsXSettingsTests` → 退出码 0，`Test run with 14 tests … passed`（8 条行为测试另加 6 条）；
     空实现时 9 条快照、加载、订阅测试失败；把 `lyricsWindowFontSize` 默认值改成 12，对照测试变红并指出该键。app Debug 构建（链接 `LyricsXSettings`）→ 退出码 0。
3. **一次性迁移**（完成） —— `LegacySettingsKey.swift`（迁移部分）、`SettingsMigration.swift`、`SettingsAccess.load()`
   - 依赖：步骤 2
   - 行为：migrationCopiesOnlyValuesTheUserSet；colourBytesAreCopiedUnchanged；anIntegerStoredAsAStringIsMigrated；anEngineNeverChosenFollowsTheOldAISwitch；
     aMismatchedTypeIsSkippedAndLogged；noMigrationWhenTheFileExists；userDefaultsAreLeftUntouched；anUnreadableFileIsMovedAsideAndTheOldValuesMigrated；
     theFileIsWrittenRightAfterMigrating
   - 验收：包测试退出码 0；再用真实数据跑一次：`defaults export dev.JH.LyricsX` 导出本机 Debug 域给探针 `RealDefaultsMigrationProbe`
     （设 `LYRICSX_SETTINGS_MIGRATION_DOMAIN` 才跑），逐键比对迁移结果与原值 → 打印 `mismatches: 0`
   - 证据：`swift test --filter LyricsXSettingsTests` → 退出码 0，`29 tests … passed`；桩实现下 9 条迁移测试失败。
     `RealDefaultsMigrationProbe` 用 `defaults export` 出的两个域各跑一次 → 退出码 0：Debug 域 `copied: 10`、Release 域 `copied: 18`，都是 `skipped: []`、`mismatches: 0`
     （真实数据里没有颜色键，颜色由单元测试覆盖）。app Debug 构建 → 退出码 0。
4. **Cocoa Bindings 代理**（完成） —— `LegacySettingsKey.swift`（绑定部分）、`SettingsBindingValues.swift`
   - 依赖：步骤 2
   - 行为：bindingValuesReadTheModelUnderOldKeyNames；aBindingWriteUpdatesTheModel；aModelWritePostsKVOOnlyForChangedKeys；colourKeysVendArchivedData；
     everyStoryboardBindingKeyHasAnEntry（解析两份 storyboard 的 `values.X`）
   - 验收：包测试退出码 0（代理只用 KVC/KVO，不开窗口）
   - 证据：`swift test --filter LyricsXSettingsTests` → 退出码 0，`41 tests … passed`；桩实现下 12 条新测试里 11 条失败。另有 `NSObject.bind` 的双向测试
     （颜色走 `SecureColorUnarchiveTransformer`、布尔走 `NSNegateBoolean`）。app Debug 构建 → 退出码 0，`otool -ov` 里类名是纯名字 `SettingsBindingController`。

C1. **检查点：模型、迁移、代理合起来能接住真实设置**（完成） —— 依赖：步骤 2、3、4
   - 验收：`RealDefaultsMigrationProbe` 迁移本机 Debug 域后，经 `SettingsBindingValues` 按旧键名逐个读回，与 `defaults read` 的值比对 → `mismatches: 0`
   - 证据：新增 `realDefaultsBindingReadBackProbe`（经 `SettingsAccess.load` 从真实域迁移，再经代理按旧键名读回），Debug、Release 两个导出域各跑一次 → 退出码 0：
     `migrated(copiedKeyCount: 10 / 18, skippedKeys: [])`，比了 6 / 11 个被绑定的键，`binding mismatches: 0`。

5. **启动时加载、退出时保存**（完成，启动验收转为要你看） —— `AppDelegate.swift`（`load()`、`flushSynchronously()`）
   - 依赖：C1
   - 行为：settingsLoadBeforeAppControllerStarts；quittingWritesPendingChanges（这一步 app 其余代码仍读旧 `UserDefaults`；两条由读 `AppDelegate.swift` 源码的守卫测试守住）
   - 验收：Debug 构建退出码 0；在后台启动 Debug app、正常退出 → `~/Library/Application Support/dev.JH.LyricsX/Settings.json` 出现，
     脚本把它与 `defaults export dev.JH.LyricsX` 逐键比对 → `mismatches: 0`（会在本机 Debug 域生成这份文件，`UserDefaults` 不受影响）
   - 证据：Debug 构建 → 退出码 0；`LyricsXSettingsTests` → 退出码 0（42 条，含 `flushSynchronouslyWritesBeforeItReturns`）。`applicationDidFinishLaunching` 里的顺序：
     两段 `UserDefaultsMigrator` → `registerUserDefaults()` → `settings.load(legacyDomainName:)`（记日志）→ `AppController.shared`；`applicationWillTerminate` 末尾 `flushSynchronously()`。
     启动验收没跑：用户从 Xcode 跑的同 bundle ID 的 Debug 版正开着，再起一个会抢同一份设置，退出时还可能关掉用户那个；改为要你看（见 C2）。
6. **后台读者改读快照，后台写回主线程**（完成） —— 改动地图里步骤 6 的各行
   - 依赖：步骤 5
   - 行为：后台读者不碰 `SettingsAccess`（一次性验证：严格并发构建；常驻防线是 Debug 下 `SettingsAccess` 的 `dispatchPrecondition`，以及后台写正在用的模型时的 trap）；
     书签续期回主线程、只盖旧书签 → `aRenewedBookmarkReplacesTheStaleOneItWasMadeFrom`、`aRenewedBookmarkLeavesAFolderChosenSinceAlone`、`aRenewedBookmarkLeavesAClearedFolderAlone`
     （写回方法是 `@MainActor` 的 `SettingsAccess.replaceCustomSavingPathBookmark`，由编译器挡住后台调用）
   - 验收：临时 `SWIFT_STRICT_CONCURRENCY=complete` 构建，`grep` 构建日志里涉及 `SettingsAccess` 的隔离诊断 → 0 条，关回去后 Debug 构建退出码 0；
     要你看：播放一首有歌词的歌，桌面歌词、菜单栏歌词、Touch Bar 正常，Console 里没有 `dispatchPrecondition` 断言
   - 证据：`-- SWIFT_STRICT_CONCURRENCY=complete` 的 Debug 构建 → 退出码 0，app 代码 158 条隔离诊断里涉及 `settings` / `SettingsAccess` / `SettingsSnapshot` 的 0 条；
     反向验证（把 `adjustedOffset` 临时改成经 `\.settings` 读）→ 退出码 65，`Main actor-isolated subscript … from a nonisolated context`。正常 Debug 构建 → 退出码 0，
     `LyricsXSettingsTests` → 退出码 0。播放验收转为要你看（见 C2）。
7. **主线程读写与订阅换成 `settings`**（完成） —— 改动地图里步骤 7 的各行
   - 依赖：步骤 5
   - 行为：noMovedKeyIsReadThroughUserDefaults（app 源码里不再以字符串出现迁走的键名，除了列明的例外）；
     订阅在主线程触发 → `changesSendNothingAtFirstThenOnceForEachWriteThatChangesAWatchedValue`
   - 验收：Debug 构建退出码 0；脚本在 `LyricsX/` 里搜 66 个迁走键的 `defaults[.键]`、`publisher(for:`、`observeDefaults` 用法 → 0 处
   - 证据：Debug 构建 → 退出码 0；搜索脚本（6 类写法加 5 个 `UserDefaults` 便利属性，对改动前的 HEAD 报 144 处）→ `swift files scanned: 72`、`findings: 0`；
     `LyricsXSettingsTests` → 退出码 0（43 条，新增的 `changesSendNothingAtFirstThenOnceForEachWriteThatChangesAWatchedValue` 断言处理器跑在主线程）；
     严格并发构建里设置相关隔离诊断 0 条（第一次查出 `LyricsHUDViewController` 的 `awakeFromNib` 一处，已改）。
8. **界面绑定改指代理**（完成） —— 两份 storyboard、`Observation.swift`、代码绑定所在的 6 个文件
   - 依赖：步骤 4、7
   - 行为：storyboardsHaveNoUserDefaultsController；codeBindingsTargetSettingsBindingValues
   - 验收：先确认 Xcode 没开着这两份 storyboard，再改；两份 storyboard 里 `<userDefaultsController` → 0 处，`xmllint` 通过，Debug 构建退出码 0 且没有 storyboard 告警
   - 证据：两份 storyboard 的 diff 只有 5 个 `<userDefaultsController>` → `<customObject … customClass="SettingsBindingController"/>`；`<userDefaultsController` 0 / 0 处，`xmllint` 通过；
     Debug、Release 构建 → 退出码 0，Release 主可执行文件 `nm` 有 `_OBJC_CLASS_$_SettingsBindingController`；ibtool 诊断改前改后逐行相同（Main 1 条、Preferences 24 条都是原有的）；
     `LyricsXSettingsTests` → 退出码 0（46 条，3 条新测试改前失败）。

C2. **检查点：整个 app 跑在新存储上**（自动部分完成，启动与手工核对要你看） —— 依赖：步骤 6、7、8
   - 验收：后台启动 Debug app、正常退出，`Settings.json` 与迁移前的 `defaults export` 逐键一致 → `mismatches: 0`；
     要你看（清单）：偏好设置各页的勾选、颜色、弹出菜单与升级前一致；改一项、退出重开仍在；状态菜单的开关、桌面歌词、菜单栏歌词、
     歌词窗口、播放一首歌都正常；`defaults write` 改一个隐藏开关仍然生效
   - 证据：不启动 app 能做的都过了——Debug、Release 构建退出码 0，`LyricsXSettingsTests` 46 条通过，C1 的真实域迁移与代理读回 `mismatches: 0`。
     启动比对与手工清单没跑：用户从 Xcode 跑的同 bundle ID 的 Debug 版一直开着。另要看：状态菜单里「菜单栏歌词」「桌面歌词」两个勾选（Main.storyboard 在 `load()` 之前加载，靠换模型时的 KVO 跟上）。
9. **删旧声明与旧默认值，补文档**（完成） —— `Global.swift`、`UserDefaults.plist`、`registerUserDefaults()`、`CLAUDE.md`、`Documentations/Internal/SettingsStorage.md`、两份索引
   - 依赖：C2
   - 行为：movedKeysAreDeclaredOnlyInLyricsXSettings；registeredDefaultsCoverOnlyKeptKeys
   - 验收：Debug 构建与 `LyricsXSettingsTests` 退出码都是 0；`plutil -p UserDefaults.plist` 只剩仍在 `UserDefaults` 的键
   - 证据：Debug 构建 → 退出码 0；`LyricsXSettingsTests` → 退出码 0（48 条，两条新测试删之前分别失败 2、3 处）；翻译引擎策略的 7 条测试 → 退出码 0；
     `plutil -p UserDefaults.plist` → `{ LyricsSourcePriorityEnabled => false, NSApplicationCrashOnExceptions => true }`。

## 实测结果

最终验证（Ultra，Xcode 27.2，功能树的 workspace）：

| 验证 | 命令 | 结果 |
|---|---|---|
| Debug 构建 | `swift-xcode-build build --workspace … --configuration Debug` | 退出码 0，app 代码无警告 |
| Release 构建 | 同上，`--configuration Release` | 退出码 0，Developer ID 签名；产物里有 `SettingsBindingController` 类 |
| 设置测试 | `LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsXSettingsTests` | 退出码 0，59 条通过，约 0.2 s，不开窗口 |
| 翻译引擎策略测试 | 同上，筛到 `LyricsTranslationEnginePolicyTests` 的 7 条 | 退出码 0 |
| 真实数据迁移 | `RealDefaultsMigrationProbe` + `realDefaultsBindingReadBackProbe`，本机 Debug 与 Release 两个导出域 | 各拷 10 / 18 个键，`skipped: []`，迁移与经代理读回都是 `mismatches: 0` |
| 后台读者 | 临时 `SWIFT_STRICT_CONCURRENCY=complete` 构建 | 设置相关的隔离诊断 0 条；反向验证时构建失败 |

没做的验证：

- **启动 app 的验收**（第 5 步、C2）：本机一直开着用户从 Xcode 跑的同 bundle ID（`dev.JH.LyricsX`）的 Debug 版，agent 再起一个会抢同一份设置，
  用 AppleScript 退出还可能关掉用户那个。改为要你看：启动后 `~/Library/Application Support/dev.JH.LyricsX/Settings.json` 出现、与
  `defaults export dev.JH.LyricsX` 一致；偏好设置各页显示与升级前一致，改一项重开仍在；状态菜单两个勾选、桌面歌词、菜单栏歌词、歌词窗口、
  播放一首歌都正常；`defaults write` 改一个隐藏开关仍生效；Apple Music 风格歌词面板的进度条拖动、点击跳转正常。
- **整个 `LyricsXFoundationTests` 与面板的探针**：其中有在测试进程里开 AppKit 窗口的套件，项目约定不从终端跑；只跑了受影响的翻译引擎策略测试。
- **macOS 15 上的 Release 启动**：FrameworkToolbox 升到 0.21.0，发版前在 macOS 15 虚拟机上确认（见「影响 › 发布」）。

## 后续项

- **两个静态观察者的初始值线程**：`ChineseConverter.shared` 与过滤谓词的初始值在第一次访问它们的线程上发出，之后的变化在主线程，期间读写不同步。
  改存储之前就是这样（原来带 `.initial` 的 KVO 也一样），与本提案无关，没在这条分支上改。
- **读不出时调 `resumeSaving()`**（已由 0006 第 14 步完成，随 UIFoundation 0.54.0）：UIFoundation 发版带上「读不出就暂停保存」后升级，`.failed` 分支要补调 `resumeSaving()`；
  代码里有注释，`anUnreadableFileIsMovedAsideAndTheOldValuesMigrated` 断言之后还能保存，漏加时会变红。
- **删掉 Cocoa Bindings 代理**：0006 把设置窗口换成 SwiftUI 时整层删除（`SettingsBindingValues`、`SettingsBindingController`、`SettingsBindingKey`、`bind(_:toSetting:)`）。
- **清理旧的 `UserDefaults` 值**：迁走的 66 个键留给降级用，过几个版本再另行删除。
- **数据表的存储**：留在 `UserDefaults` 是这次的决定；它们若继续变大，再单独考虑搬去自己的文件。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-14 | Created as Draft | 设置迁移第二步：0006 的 SwiftUI 页面需要 `PersistentSettings` 模型，存储先于界面单独落地，每一步都能单独发版。按完整档走：两轮澄清提问，问完才写提案。 |
| 2026-12-14 | 可选工序：用了带验收、独立方案对比、做小实验 | 步骤多、跨模块，迁移结果能用测试与真实数据实测；完整档推荐独立方案对比；Cocoa Bindings 能否改指自定义对象答案不同步骤就不同，先做实验。 |
| 2026-12-14 | 小实验：storyboard 绑定可以改指自定义代理 | 4 种绑定双向都通，过渡期只换 5 个控制器对象，43 条绑定不改；否掉了逐条改写绑定或改成 target/action。 |
| 2026-12-14 | 独立方案对比：差异 11 处，问用户 2 处、查证吸收 6 处、转小实验 1 处、主会话自定 2 处 | 问用户的是非偏好键放哪、要不要 swift-dependencies；吸收的是颜色按归档 Data 存、读不出时改名留存、临时开严格并发检查、第一步单独升 UIFoundation、MetaCodable 兼容性（查证可用）、`LyricsSearchPanelLayout` 是临时开关（独立版漏了这一事实）；转小实验的是快照怎么刷新。 |
| 2026-12-14 | 数据表与运行状态留在 `UserDefaults` | 用户定的。否掉了独立方案的「数据表各存一个文件、状态只放内存」：多一层文件存储和一次数据迁移，换来的只是离开 `UserDefaults`；也否掉了全放进 `Settings.json`：后台写要回主线程、写完读不到，数据表随每次设置变化整份重写。 |
| 2026-12-14 | 引入 swift-dependencies，按 UIFoundation 规范取 `SettingsAccess` | 用户定的，和其他 app 的设置层同一形状。否掉了「用 `SettingsAccess.shared` 加初始化器注入」：它省 5 个包，但偏离规范第 2 条。 |
| 2026-12-14 | 小实验：快照由分支属性的 `didSet` 同步刷新 | Swift 5 与 6 都可行，写完即可读；否掉了主会话原先的「观察到变化后异步刷新」（差一拍）。解码也会触发 `didSet`，所以转发对象只挂在 store 采用的模型上。 |
| 2026-12-14 | 颜色存归档 Data | 否掉了存 sRGB 分量：会丢色彩空间与 catalog 颜色，迁移也做不到按字节一致。 |
| 2026-12-14 | `LyricsSearchPanelLayout` 留在 `UserDefaults`，新模块叫 `LyricsXSettings`，属性名沿用旧键名 | 布局开关比较完就要删；模块改名草案还没批准；旧键 → 属性一一对应，替换可以机械地做。 |
| 2026-12-14 | 文件读不出时从 `UserDefaults` 重新迁移，不是直接用默认值 | 用户确认的是「改名留存、用默认值」；`UserDefaults` 里是升级前的值，比默认值更接近用户设置，写进简报请用户确认。 |
| 2026-12-14 | 用户批准，开始实现 | 状态改为 Accepted。 |
| 2026-12-14 | 实现方式：每步交给新开的 subagent，照提案跑验收、写证据 | 改动约 180 处，一个会话装不下；写提案时已选带验收。 |
| 2026-12-14 | 项目版本表里 FrameworkToolbox 随 UIFoundation 升到 0.21.0 | UIFoundation 0.53.1 要求 FrameworkToolbox 至少 0.19.0，改不回 0.15.0；取 0.21.0 与 workspace 版本表一致，日常构建已在用。 |
| 2026-12-14 | 分支嵌在 `Settings` 里（`Settings.General` 等），非字面量默认值放进 `SettingsDefaultValues` | 免得 `General`、`Filter`、`Lab` 进 app 的命名空间；MetaCodable 的 `@Default` 不能引用分支自身类型。根模型的 MetaCodable 与 `didSet` 没有冲突，不用手写 `Codable`。 |
| 2026-12-14 | 转发对象收 `SettingsSnapshot`，不收模型 | Swift 6 不让把非 Sendable 的模型交给主 actor；`didSet` 经 `MainActor.assumeIsolated` 调它，后台写正在用的模型直接 trap，守住「只在主线程写」。 |
| 2026-12-14 | 更正调研：0.53.1 读不出时不暂停保存，也没有 `resumeSaving()` | 调研读的是本地 UIFoundation 检出的 main，不是 0.53.1；文件先改名挪开再迁移，行为不受影响；升级后补调用记进后续项。 |
| 2026-12-14 | 迁移改为纯函数：写进 `SettingsSnapshot`，再由 `SettingsAccess` 把变了的分支赋回模型 | 迁移不依赖主 actor，好测；表项多带 `legacyValue`（字段按 `UserDefaults` 的形式读回），探针比对与第 4 步的代理都用它。 |
| 2026-12-14 | 翻译引擎的回退规则在设置模块里重写一份，测试与 `LyricsTranslationEnginePolicy` 逐例比对 | 设置模块依赖 `LyricsXFoundation` 会把 LyricsKit、MusicPlayer 整个带进来；只有测试 target 依赖它。 |
| 2026-12-14 | `SettingsBindingKey` 用 `enum`（`String` 原始值、`CaseIterable`），storyboard 不写 `customModule` | 调用处写法不变，`allCases` 让测试核对覆盖；产物里类按纯名字注册，写了 `customModule` 反而可能找不到。 |
| 2026-12-14 | 代理的 KVC 方法 `nonisolated`：读走快照，写经 `MainActor.assumeIsolated` | 读在哪个线程都安全；写不在主线程就 trap，守住「只在主线程写」。KVO 在改完之后紧挨着发 will/did，要旧值的观察者拿到的也是新值，Cocoa Bindings 不需要旧值。 |
| 2026-12-14 | 第 5 步的启动验收改为要你看 | 本机正开着用户的 Debug 版（同 bundle ID），agent 再启动一个会抢同一份设置，用 AppleScript 退出还可能关掉用户那个。 |
| 2026-12-14 | 存储路径 helpers 搬到 app 侧的 `extension SettingsSnapshotReader`；书签续期只在模型里还是那份旧书签时才写回 | 后台调用方直接拿快照读；用户期间换了文件夹、或另一次读已续期时不会被旧值覆盖。 |
| 2026-12-14 | 新增 `Settings.Translation.resolvedLyricsTranslationEngine`，引擎没选过按 off | 迁移已把旧 AI 开关折算进引擎，模型里不再需要回退到旧开关。 |
| 2026-12-14 | 订一组键的订阅改用新增的 `changes(of:)`，每次写入最多触发一次 | 原来 GenericID 按键各发一次 KVO；现在更窄但不漏。 |
| 2026-12-14 | 删掉 `UserDefaults` 上包着迁走键的 5 个便利属性；字体属性挪到 `Settings.DesktopLyrics` / `Settings.LyricsWindow`；原来 `defaults.remove` 的地方改写回该字段的默认值 | 一个偏好只有一处读写入口。 |
| 2026-12-14 | 翻译设置的订阅不再听 `aiLyricsTranslationEnabled` | 已经没有代码写它，引擎解析也不看它。 |
| 2026-12-14 | 代码绑定合成一个 `bind(_:toSetting:options:)`，颜色键由 `SettingsBindingKey.holdsArchivedColor` 自动加值转换器；删掉没人用的 `observeDefaults` 与 `withDefaultName` 系列 | 新键不带值类型，不再区分类型匹配与否；颜色键由旧键表决定，测试守住只有 6 个。 |
| 2026-12-14 | 写给 Helper 的两个键在 `Global.swift` 改名为 `helperLaunchAndQuitWithPlayer`、`helperPreferredPlayerIndex`，与 `launchHelperTime` 一组 | 它们仍要写进 `sharedDefaults`，键名字符串不变、Helper 不用改；改了 Swift 名字，再写 `defaults[.launchAndQuitWithPlayer]` 就编不过。 |
| 2026-12-14 | 删掉 `LyricsTranslationEnginePolicy.legacyAITranslationEnabled(for:)` 及其测试；默认值对照与旧键名改对照冻结夹具 | 旧 AI 开关不再同步写；被删的声明与 plist 条目不能再当对照，改用分支切出时的冻结副本。 |
| 2026-12-14 | 配套文档：新增实现说明 `Documentations/Internal/SettingsStorage.md`；术语表加「设置快照」并更正「翻译引擎」一条 | 只在主线程写、后台读快照是以后每次碰设置都要守的规矩；「设置快照」容易和模型、小组件快照混淆。 |
| 2026-12-14 | 自审后补了三条缺测试的行为：书签回写的判断挪进 `SettingsAccess.replaceCustomSavingPathBookmark` 并加测试，启动加载与退出保存的顺序由读 `AppDelegate.swift` 的守卫测试守住；macOS 14 打开 Apple Music 风格窗口的办法改为编辑 `Settings.json` | 这三条原来只有读代码的证据，没有能变红的回路；那个窗口在 macOS 14 上本来只能靠 `defaults write` 打开。 |
| 2026-12-14 | 绑定写回照 `NSUserDefaultsController` 的语义：不能为空的字段收到 nil 回到默认值，模型没变时也给该键发一次 KVO | 自审发现清空全局偏移输入框后它一直空着、实际仍用旧值；以前删键会回到默认值 0 并刷新输入框。 |
| 2026-12-14 | 第 6、7 步的行为改写成真实的测试名，只能一次性验证的写明；补常驻测试 `noMovedKeyIsReadThroughUserDefaults` | 自审发现行为清单里有四个名字并不是测试；app 源码以字符串读迁走的键能编过，原来没有防线。 |
| 2026-12-14 | 实现完成，待用户看过后收尾 | 9 步与 C1 完成，C2 的启动部分转为要你看；整体自审三轮，发现都已处理。配套文档：实现说明 `Internal/SettingsStorage.md`，术语表加「设置快照」。 |
| 2026-12-15 | Implemented，编号 0036 | 用户确认收尾；合进 develop 并推送。配套文档已在实现时写好：实现说明 `Internal/SettingsStorage.md`，术语表加「设置快照」；不需要使用指南（没有新的用户功能）。启动 app 的手工核对仍按「实测结果」的清单由用户看。 |
