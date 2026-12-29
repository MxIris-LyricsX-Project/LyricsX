# 设置的存储

> 配套提案见 [设置存储迁到 UIFoundation 的 PersistentSettings](../Evolutions/0036-settings-persistent-storage.md)。
> 本文记录**实际落地的实现**、与提案的差异，以及已知降级。面向维护者。

## 背景与目标

设置窗口和状态菜单能改的 66 个偏好，从 `UserDefaults` 搬进了包模块 `LyricsSettings` 的模型 `Settings`
（UIFoundation 的 `PersistentSettings`），存成一个 JSON 文件。升级后第一次启动自动迁移，用户看不到变化。
此后新加的字段不经迁移、只有默认值，目前有两个：设置窗口样式 `general.settingsWindowStyle`（0006 加的），
以及写回内嵌歌词偏移的开关 `general.writeBackOffsetsToEmbeddedLyrics`。
设置窗口的页面直接读写这个模型，见[设置窗口](SettingsWindow.md)。

不在这次范围里的：数据表、运行状态、旧键、系统的键、隐藏开关，都留在 `UserDefaults`（见下文「什么留在 `UserDefaults`」）。

## 文件在哪

- `~/Library/Application Support/<包 ID>/Settings.json`：Release 是 `com.JH.LyricsX/`，Debug 是 `dev.JH.LyricsX/`。
  目录名取 `Bundle.main.bundleIdentifier`（`Settings.applicationDirectoryName`），所以两种构建像以前两个 defaults 域一样互不干扰。
- 文件由 UIFoundation 的 `SettingsStore` 写：观察到模型变化后防抖 1 秒，**整份**写盘。退出时 `applicationWillTerminate`
  末尾调 `SettingsAccess.flushSynchronously()` 立即写一次，否则退出前一秒内的改动会丢。这次写必须同步：
  推迟到 `.terminateLater` 之后，在 `terminate(_:)` 本身是从主队列 block 里调起时会死锁。
- 迁过去的项**不能再用 `defaults write` 改**。要手改得先退出 app，再编辑 `Settings.json`。

## 什么留在 `UserDefaults`，为什么

`LyricsXPackage/Sources/LyricsAppCore/Runtime/RuntimeDefaultsKeys.swift` 只声明留下的 `UserDefaults` 键（`LyricsX/Utility/Global.swift` 仅保留界面控件/场景标识），按下面几类分组，每组注释写了理由。迁走的 66 个键与没人读写的 3 个键
（`LyricsWindowFontNameFallback`、`AppleMusicLyricsBackgroundMode`、`NotifiedUpdateVersion`）都删掉了声明：
声明还在，就有人会再经 `defaults[.键]` 读到升级那一刻冻结的旧值，或写一个没人读的值。

| 类 | 键 | 为什么不搬 |
|---|---|---|
| 数据表 | `NoSearchingTrackIds`、`NoSearchingAlbumNames`、`LyricsSelectionOverrides`、`LyricsWrittenToMusic`、`PlaybackRouteLyricsOffsets`、`TrackLyricsOffsets` | 不是用户在设置页上改的偏好；多在后台队列写完立刻读，`UserDefaults` 任何线程写完即可读 |
| 运行状态 | `AILyricsTranslationStatus`、`isShowLyricsHUD`、`AppleMusicLyricsWindowPinned`、`DesktopLyricsX/YPositionFactor`、`isInMASReview`、`PlaybackPositionRecord` | app 记给自己的状态，不是设置 |
| Helper 的通道 | `LaunchAndQuitWithPlayer`、`PreferredPlayerIndex`、`launchHelperTime`（只写进 `sharedDefaults`） | LyricsXHelper 从共享 suite 按这些名字读；前两个偏好本身在 `Settings` 里，`AppDelegate` 订阅它们再镜像过去 |
| 旧键 | 10 个 `Shortcut*`、`MusixmatchToken`、`AppleMusicMediaUserToken`、`LyricsSourcePriorityEnabled`、`AILyricsTranslationEnabled` | 留给降级后的旧版本读 |
| 系统的键 | `AppleLanguages`、`SelectedLanguage` | AppKit 启动时读 `AppleLanguages` |
| 隐藏开关 | `MenuBarLyricsScrollFramesPerSecond`、`LyricsSearchPanelLayout`，以及 `Global.swift` 之外的 `AppleMusicLyrics*Variant` 等 | `defaults write` 是它们唯一的入口，或文档承诺 `defaults write` 立即生效 |

另外 `UserDefaults.plist` 只剩 `LyricsSourcePriorityEnabled` 与 `NSApplicationCrashOnExceptions` 两项，
`registerUserDefaults()` 只再注册桌面歌词的两个位置系数。迁走键的默认值只在模型字段上有一处。

## 关键设计决策

### 主线程写模型，后台只读快照

`SettingsStore` 与 `SettingsAccess` 都隔离在主 actor 上，而以前约 55 处在后台读偏好（`DispatchQueue.lyricsDisplay` 上的桌面歌词、
菜单栏、小组件快照，`MusicLyricsWriter.scriptingQueue`，`actor HighResolutionArtworkService`……）。所以分成两条路：

- **主线程**经 `@Dependency(\.settings)` 拿 `SettingsAccess`，读写 `settings.desktopLyrics.desktopLyricsEnabled`。
  这是**唯一**能写的地方。Debug 构建里 `SettingsAccess` 的访问器 `dispatchPrecondition(.onQueue(.main))`，
  从别的队列碰到就停下；对 live 模型的写入经 `MainActor.assumeIsolated` 转给快照，Release 里也会停下，宁可崩也不悄悄弄坏状态。
- **其余线程**经 `@Dependency(\.settingsSnapshot)` 读 `SettingsSnapshotReader.current`：8 个分支值组成的 `Sendable` struct，
  放在 `OSAllocatedUnfairLock` 里（`Synchronization.Mutex` 要 macOS 15，部署目标是 14）。
  不在主 actor 上隔离的自由函数（如 `LyricsAppCore/Runtime/LyricsPriority.swift` 里的排序函数）即使只在主线程调用，也读快照。

以前唯一的后台写——存储路径书签过期时在读线程上续期——改为本次读用已解析出的 URL，续期后的书签回主线程，
由 `SettingsAccess.replaceCustomSavingPathBookmark` 写，只在设置里存的还是那份旧书签时才写（`SettingsBookmarkRenewalTests`）。

### 快照在 `didSet` 里同步刷新

根模型每个分支属性都带 `didSet`，经 `SettingsChangeRelay` 把整份快照存进锁里，再让 publisher 发出。
所以主线程的写入一返回，任何队列读到的都已是新值——和以前 `UserDefaults`「写后立即可读」一样；
订阅者在处理器里读 `current`，读到的也就是它收到的值。

看起来更简单的做法是让后台在 Observation 的 `onChange` 里异步刷新快照，但那样写入返回后有一段时间后台读到旧值，
以前依赖「写完立刻读」的代码会悄悄变错。

### 解码不碰 live 快照

`init(from:)` 会给每个分支赋值、触发每个 `didSet`。如果快照是全局的、由任何 `Settings` 实例的 `didSet` 刷新，
测试里解码一个夹具、或 store 解码一份文件，都会把正在用的快照改掉。所以转发对象 `changeRelay` 是 `@ObservationIgnored`、
不参与编码的实例属性，**只挂在 store 采用的那个模型上**；`load()` 换掉模型后由 `SettingsAccess` 重新挂上，并整份刷新一次快照。

### 订阅

`SettingsSnapshotReader.publisher(for:)` 先发当前值，之后每次变化去重后在写入线程（主线程）同步发出；
`changes(of:)` 订阅时不发，之后几个值任一变化发一次。原来 GenericID 的 `publisher(for:)` 处理器跑在写入方线程，
没有 `.receive(on:)` 的那些从此稳定跑在主线程。

### 界面怎么读写

- 设置窗口的页面经 `@Setting`（UIFoundation 的 `AppSettings`）绑定 store 采用的那个 live 模型，写入照常走分支的 `didSet`。
- 状态菜单「菜单栏歌词」「桌面歌词」两个勾选由 `MenuItemSwitch` 驱动：勾选来自快照的 `publisher(for:)`，点击在主线程写回设置。
- 桌面歌词、歌词窗口、Touch Bar 订阅快照的 `publisher(for:)`，颜色用 `colorPublisher(for:)` 拿解档好的 `NSColor`。

0036 落地时为旧 AppKit 窗口留过一层 Cocoa Bindings 代理（按旧键名把模型伪装成 KVC 对象），随 0006 删除了；
`OldSettingsWindowRemovalTests` 防止 `values.X` 绑定或代理的类型回来。

## 迁移与降级

`SettingsAccess.load(legacyDomainName:)` 在 `applicationDidFinishLaunching` 里同步调用：在 `LyricsAppRuntime.configure`、`UserDefaultsMigrator` 的两段迁移与
`registerUserDefaults()` 之后、启动 `LyricsPlaybackCoordinator` 之前。`store.load()` 有三种结果：

- **读到文件**：照用，不看 `UserDefaults`。
- **没有文件**（升级后第一次启动）：从 `UserDefaults.standard.persistentDomain(forName: 包 ID)` 逐个旧键拷贝，拷完立即保存。
  文件存在就代表迁移过，不另设旗标。只读这个持久域，所以注册的默认值不会被当成用户设的值固化进文件。
  - 转换规则在 `LegacySettingsKey`：`Int` 字段也接受能解析成整数的字符串（旧 plist 把 `LyricsWindowFontSize` 注册成 `"13"`），
    `Bool` 接受任何 `NSNumber`，颜色只在归档能解出 `NSColor` 时才拷（字节原样拷贝，色彩空间不丢）。
  - 类型对不上的值跳过、保留默认值，记一条日志，不影响其余项。
  - 翻译引擎没选过时，按旧的 AI 开关 `AILyricsTranslationEnabled` 算出引擎再存。规则在设置模块里重写了一份
    （不让它依赖 `LyricsFoundation`），测试逐种输入与 `LyricsTranslationEnginePolicy` 比对。
  - `UserDefaultsMigrator` 从更旧的勾选框推出的排序模式，仍先写进 `UserDefaults` 的 `LyricsSourceOrderingMode`，再由这次迁移拷走；
    这也是两者顺序不能颠倒的原因。
- **文件读不出**：见下一节。

**旧值只读不删，此后也不再写**，所以降级回旧版本看到的是升级前的设置，升级后的改动带不过去。
`AILyricsTranslationEnabled` 以前随引擎同步写回给更旧的版本读，这个同步也停了。
唯一的例外是 `LyricsSourcePriorityEnabled`：歌词源页仍随排序模式同步写它（这是更早一次迁移留下的做法）。

## 读不出时怎么办

`Settings.json` 解码失败时，先把它改名成同目录的 `Settings.unreadable-<UTC 时间>.json` 留着（重名加 `-2`、`-3`），
再照「没有文件」那样从 `UserDefaults` 迁移并保存——那里是升级前的值，比默认值更接近用户的设置。不弹窗，只记日志；
改名失败也只记日志，照样迁移保存。

UIFoundation 从 0.54.0 起，读不出时会暂停保存、直到 `resumeSaving()`，免得默认值写在读不出的数据上面。
`SettingsAccess.load` 在把文件挪开之后调 `resumeSaving()`（改名失败也调，照样迁移保存），否则之后再也不写盘。
`anUnreadableFileIsMovedAsideAndTheOldValuesMigrated` 会在漏掉时变红。

字段缺了不算读不出：分支用 MetaCodable 的 `@Default`，缺键的旧文件照样解码，缺的字段取默认值。

## 默认值会被写进文件

`SettingsStore` 每次整份保存，没设过的项也带上当时的默认值。后果：

- 「偏好双语歌词」「简繁转换」的默认值按系统语言算（`SettingsDefaultValues`，与以前 `registerUserDefaults()` 的规则相同），
  但写进文件以后就不再跟着之后的系统语言变化。
- **以后改某项的默认值，老用户拿不到。** 要让老用户也换上新默认值，得另写一段迁移，判断文件里的值还是旧默认值才改。

## 以后加一个设置要改哪几处

1. 在 `LyricsXPackage/Sources/LyricsSettings/Settings+Branches.swift` 对应的分支里加字段，带 `@Default(…)`。
   分支是 struct：嵌套写入就是对分支属性的写入，store 的观察与 `didSet` 都能看到。不要把分支改成 class。
2. 新加一个**分支**的话还要改：`Settings` 上带 `didSet { notifyChangeRelay() }` 的属性、`accessPersistedValues()`
   （漏了的分支照样编码，但只改它时永远不触发保存）、`SettingsSnapshot` 的字段与初始化、`SettingsAccess.apply(_:)`。
3. 不要在 `RuntimeDefaultsKeys.swift` 或 `Global.swift` 声明 GenericID 键，也不要往 `UserDefaults.plist` 或 `registerUserDefaults()` 里加默认值；
   `movedKeysAreDeclaredOnlyInLyricsSettings` 与 `registeredDefaultsCoverOnlyKeptKeys` 只管迁走的键，新键得靠自觉。
4. 要在设置窗口里改它，两种样式的页面都要加控件（`bothStylesShowTheSameSettings` 会提醒）、把判断规则写进 `LyricsSettings` 并测试、
   文案加进 `Localizable.xcstrings`，见[设置窗口](SettingsWindow.md)「怎么写一页」。`LegacySettingsKey.all` 只列从 `UserDefaults` 迁来的键，新字段不加。
5. 测试里有几处按「迁走的 66 个」写死：`theLegacyKeyTableCoversEveryFieldOnce` 数字段总数，`eachLegacyKeyIsTheOneGlobalSwiftDeclared`
   在冻结的旧声明清单里找每个字段，`everyRegisteredKeyHasAFieldDefault` 数默认值表。新字段不属于迁移：把它的 `branch.field`
   加进 `LegacySettingsKeyTests.swift` 的 `fieldsAddedAfterTheSettingsMigration`（`theLegacyKeyTableCoversEveryFieldOnce` 先减掉这份名单再数），
   不要改冻结清单；它的默认值另写测试（如 `settingsWindowStyleDefaultsToSidebar`）。
6. 枚举字段要读得出不认识的值：新版本加了一个 case、写进文件后降级，旧版本读到它不该让整份设置读不出。字段的 `@Default` 已把解码失败退回默认值，
   类型自己的 `init(from:)` 也把未知值读成默认值，在别处解码才不抛错（`SettingsWindowStyle` 照此写，`anUnknownStyleReadsAsSidebar` 锁住）。
7. 后台要读的，经 `\.settingsSnapshot`；主线程读写经 `\.settings`。

## 验证

- `LyricsSettingsTests`（`LyricsXPackage/Tests/LyricsSettingsTests/`，无界面，不到 1 秒）：
  - 默认值：每个字段的默认值等于迁移前 `UserDefaults` 给 app 的值。对照的是冻结的
    `Fixtures/RegisteredDefaultsBeforeSettingsMigration.plist`（分支切出时的 `UserDefaults.plist`）加上测试里抄下的代码注册规则，
    不随现在的 plist 变。
  - 旧键表：每个字段恰有一个旧键，键名与冻结清单 `KeyDeclarationsBeforeSettingsMigration.swift`（分支切出时 `Global.swift` 的声明）一致。
  - 迁移、读不出时的改名、快照与 publisher、解码不碰 live 快照、迁走的键不再在 app 里声明或注册。
  - 设置窗口页面背后的规则、设置文案的本地化、旧窗口不再回来、状态菜单与显示层的订阅，见[设置窗口](SettingsWindow.md)「验证」。
  - 命令：`cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsSettingsTests`。
- **真实数据探针**：拿一台真机的 defaults 域跑一遍迁移，逐键比对迁移前后（`realDefaultsMigrationProbe`）；再照启动时的做法
  经 `SettingsAccess.load` 载入一个临时的 `Settings.json`，在模型、快照和写出的文件里各比一遍（`realDefaultsLoadProbe`）：

  ```bash
  defaults export dev.JH.LyricsX /tmp/settings-domain.plist   # Release 用 com.JH.LyricsX
  cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 \
      LYRICSX_SETTINGS_MIGRATION_DOMAIN=/tmp/settings-domain.plist \
      swift test --filter "LyricsSettingsTests.realDefaults"
  ```

  不设环境变量时探针自己跳过。有不一致的键会逐条列出。
- 后台读漏改的检查：临时给 app target 打开 `SWIFT_STRICT_CONCURRENCY=complete` 编一次，看涉及 `SettingsAccess` 的隔离诊断；
  Debug 下运行时的 `dispatchPrecondition` 是第二道关。

## 与提案的差异

- **Helper 通道的两个键改了 Swift 名字。** 提案要求删掉迁走的 66 个声明，但 `AppDelegate` 仍要把 `LaunchAndQuitWithPlayer`、
  `PreferredPlayerIndex` 写进 `sharedDefaults` 给 Helper 读。它们改名为 `helperLaunchAndQuitWithPlayer`、`helperPreferredPlayerIndex`，
  和 `launchHelperTime` 一起归在「Helper 的通道」一组：`defaults[.launchAndQuitWithPlayer]` 这种误用编译不过，
  键名字符串不变，Helper 不用改。
- **`UserDefaultsMigrator` 用字面量键名。** 它推排序模式时原来经 GenericID 键取 `LyricsSourceOrderingMode`，声明删掉后改成私有常量。
- **`LyricsTranslationEnginePolicy.legacyAITranslationEnabled(for:)` 删掉了**，连同它的测试：同步写回旧开关停掉以后没有调用方。

## 已知降级

- 降级回旧版本时设置回到升级前的样子，升级后的改动带不过去（用户已接受；发布说明要写）。
- 反方向也一样：降级后在旧版里改的设置写在 `UserDefaults`，再升级回来时 `Settings.json` 已经存在，`load()` 直接读文件、
  不再迁移，旧版里的改动就丢了。要手动降级才会遇到，不做检测（见已裁决清单）。
- 改默认值不影响老用户，见「默认值会被写进文件」。
- 文件读不出时静默恢复成升级前的值，只记日志，用户可能发现最近改的设置不见了；原文件留在 `Settings.unreadable-*.json`。

## 延伸阅读

- [设置存储迁到 UIFoundation 的 PersistentSettings](../Evolutions/0036-settings-persistent-storage.md)（配套提案）
- [0005 换快捷键库](../Evolutions/0005-keyboard-shortcuts-library-swap.md)（设置迁移第一步）、
  [0006 设置界面迁移到 SwiftUI](../Evolutions/0006-swiftui-settings.md)（第三步）
- [设置窗口](SettingsWindow.md)：页面怎么读写模型
- [歌词候选的排序](LyricsSourceOrdering.md)：排序模式那段更早的迁移
