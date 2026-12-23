# 0039 - 记住每首歌的歌词偏移，并写进其他播放器读得到的时间里

- **状态**: Implemented
- **作者**: JH；原始实现 Gary Yeap（PR #228）
- **创建日期**: 2026-12-22
- **最后更新**: 2026-12-23
- **所属愿景**: 无
- **关联提案**: [0029 按播放器与输出设备设置歌词偏移](0029-playback-route-lyrics-offset.md)；代码基线依赖[0038 拆出 LyricsUtilities 与 LyricsAppCore](0038-modularize-lyrics-app-core.md)
- **实现分支 / PR**: `feature/track-lyrics-offsets`；移植自 [PR #228](https://github.com/MxIris-LyricsX-Project/LyricsX/pull/228)
- **配套文档**: [把歌词写进「音乐」](../Internal/MusicLyricsWriting.md)、[按播放器与输出设备的歌词偏移](../Internal/PlaybackRouteLyricsOffset.md)、[设置的存储](../Internal/SettingsStorage.md)
- **网页版**: [0039-track-lyrics-offsets.html](0039-track-lyrics-offsets.html)

## 摘要

在状态菜单或用快捷键调过的单曲偏移，以后每次播放都还在，内嵌歌词和只读的同目录歌词也一样。允许写回时，偏移直接改进每行的时间，其他播放器显示的歌词也跟着对齐。写回「音乐」内嵌歌词由一个新开关控制，默认关闭。

## 动机

- **偏移写成 `[offset:]`，很多播放器不认。** `Lyrics.persist()` 写的是 `description`，偏移只落在标签里（`DomainExtensions.swift:136`），在别的播放器里歌词仍然不准。
- **内嵌歌词和只读的同目录歌词，调完下次就丢。** 这两种来源的 `persist()` 只写到歌词库副本（`persistDestination`，`DomainExtensions.swift:121`），而下次查找先读内嵌歌词、再读同目录文件，根本轮不到副本（`LyricsLibraryRepository.automaticLocalLookup`）。
- **PR #228 解决了这两点，但不能直接合。** 审查 `fd1dca57` 时确认了下面几个问题：
  - app 编译不过；
  - 写回同目录文件会丢译文；
  - 一个设置测试失败；
  - 它主要改的 `AppController.swift` 已被核心模块拆分删除。

## 前期调研

- **现状代码怎么走的**
  - 改偏移：`LyricsPlaybackCoordinator.lyricsOffset` 的 setter 改内存里的歌词并标记 `needsPersist`，切歌时由 `currentTrackChanged()` 保存。setter 目前在调用方线程上直接改，没有切到歌词显示队列。
  - 保存：调用 `persist()` 的有十处，分布在 `AppDelegate`、`SearchLyricsViewController`、播放、搜索、翻译几个协调器里。所以「保存成功」要由 `persist()` 自己通知，不能靠某个调用方。
  - 写「音乐」：`MusicLyricsWriter` 在串行队列 `scriptingQueue` 上写。歌曲背后的脚本对象总指向「现在播放的那首」，切歌之后拿它写会写到下一首（`musicIsPlaying` 的注释）。
  - 指纹：`LyricsSearchCoordinator.contentFingerprint(for:)` 已经按「行时间 + 文字」识别一份歌词，与 PR 的 `timedContentFingerprint` 算法相同。
  - 有上限的表：`TimestampedEntryTable` 已为手动选择、写入记录两张表提供「超限先删最旧」。
- **PR #228 的实测**（导出 `fd1dca57` 单独编译）
  - app target 编译失败：`AppController.swift:155` 与 `Extension.swift:237` 在 `UserDefaults` 上调用 `lyricsPersistRewritesFileInPlace`、`lyricsDefaultSavingDirectory`，它们在设置迁移时已搬到 `SettingsSnapshotReader`。
  - `LyricsFoundationTests` 除下一条的探针外全部通过；`LyricsSettingsTests` 只有 `classicGeneralPaneShowsTheOldLayout` 失败，它断言的还是旧开关文案。
  - 丢译文可复现：两行分别在 0.5 秒和 0.9 秒、各带译文，偏移 +1000 ms 写回后两行都在 0 秒，再读入时译文错位、少一条。原因是 LyricsKit 按时间把译文挂到行上（`Lyrics.init?(_:)` 里的 `lineIndex(of:)`），时间相同就分不清。
  - 同样的歌词交给 PR 的内嵌写回，它会整首跳过；同目录文件那条路径没有这层保护。
- **推测，未亲自验证**：把 `current track` 解析成具体歌曲的引用后，切歌之后仍能写到原来那首。PR 描述说作者实测过；放进检查点 C2 验收。

## 提议方案

**偏移记在哪。** LyricsX 新增一张偏移表，按「曲目 ID + 来源」存。来源由行时间、文字、来源原有的偏移和所在位置认出，位置是内嵌，或文件名加所在文件夹名。同一首歌的内嵌歌词、同目录文件、歌词库副本各记各的，内容一样也不混。

- 每次调整都先记进表里，等来源真的存下它再删。保存之前切到别的歌词再切回来，或者 app 意外退出，偏移都还在。
- 下次载入同一份歌词时，指纹对得上就用表里的偏移；歌词换了就用新来源自带的值。
- 调回来源自带的偏移时，删掉这条记录。
- 偏移成功写回原来源后，也删掉这条记录。
- 歌曲中途保存过的（译文到达、打开编辑器都会保存），来源按文件里现在的内容重新认，之后再调的偏移只记超出文件的那部分。
- 从搜索结果选用的歌词会立即存进歌词库，此后它就以那个文件为来源，偏移照样记。
- 文件每次被写过，指向这份新内容的旧记录随即删除，不管屏幕上是哪份歌词。
- 表超过 2000 条时，删到最近调过的 1800 条。

**偏移写到哪。**

| 目标 | 条件 | 写法 |
|---|---|---|
| 同目录歌词文件 | 现有开关「允许将修改写回音轨同目录歌词文件」打开 | 改进每行时间，去掉 `[offset:]` |
| 「音乐」内嵌歌词 | 新开关打开，播放器是「音乐」，歌曲有本地文件 | 切歌时只平移原文的时间标签，其余原样保留 |
| 手动或自动写进「音乐」的普通 LRC | 与现在相同 | 改进每行时间，去掉 `[offset:]` |
| LyricsX 歌词库 | 与现在相同 | 仍写 `[offset:]`，行时间不变 |

- 全局偏移和按播放器、输出设备的偏移补偿的是本机播放延迟，任何情况都不写进歌词。
- 屏幕上的歌词保持原来的时间，只有写出去的那份变，面板和译文匹配不受影响。

**不能整份平移时。** 两种歌词不平移：

- 开头几行会被压到 0 秒：早于 0 秒的行只能停在 0 秒，原本不同的两个时间合到一起，译文和逐字时间会错配，原时间也找不回。
- 行里的字自带绝对时间（增强 LRC，如 `[00:10.00]<00:10.00>你<00:10.40>好`）：只移行首，字就和行错开，其他播放器的逐字高亮会乱。

遇到时这样处理：

- 同目录文件和普通 LRC 改写 `[offset:]` 标签，也就是现在的做法。LyricsX 里照常对齐，不认标签的播放器维持现状。
- 内嵌歌词不写，偏移留在表里。

**写内嵌歌词的保护。**

- 歌词上屏时就在脚本队列里固定歌曲引用，并核对 persistent ID；对不上就不写。
- 「音乐」已经退出就不写：退出也算这首歌结束，这时发脚本命令会把它重新打开。
- 写之前重读一遍，和载入时的原文逐字节相同才写。
- 写完再读回来，内容一致才删掉表里的记录；失败就留着，下次再试。

**否掉歌词时只看写入记录。** 点「错误的歌词」会清掉「音乐」里 LyricsX 写的那份。现在还会把屏幕上的歌词重新生成一遍去比对，而屏幕上的歌词可能就来自用户的内嵌歌词，一比就相同，于是用户自己的歌词被清掉。改为只认写入记录和本次启动的最后一次写入。

**译文复用。** 来源的时间平移之后，歌词库副本还是旧时间加标签。比对时先按原时间，对不上再按「时间减去各自偏移」比一次。

### 非目标

- **不把全局偏移、按设备的偏移写进歌词**：它们只对这台 Mac 成立。
- **不改写逐字时间**：LyricsKit 的逐字时间从行首起算，随行移动；增强 LRC 的绝对逐字时间整份不平移，因为 LyricsKit 不解析它，改错了也看不出来。
- **不在退出 app 时写「音乐」**：退出时等脚本调用会拖慢退出；偏移已在表里，下次播完再写。
- **不做查看或清空偏移表的界面**：调回原值就会删除，暂时没有需要。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsPolicies/TrackLyricsOffsets.swift` · `TrackLyricsOffsets` | 新增 | 偏移表：记录、恢复、写回后删除 | 移植；改存 `TimestampedEntryTable` 的格式并设上限 | 1 |
| `LyricsPolicies/LyricsTimedContentFingerprint.swift` · `Lyrics.timedContentFingerprint` | 新增 | 从搜索协调器移来的指纹；`showsTheSame(as:)` 按显示时刻比较 | 偏移表和候选池共用一种算法；重读过的同一份歌词不算新候选 | 1 |
| `LyricsPolicies/LyricsOffsetInLineTimes.swift` · `Lyrics.withOffsetInLineTimes` | 新增 | 平移后的副本；不能整份平移时返回 `nil` | 移植；补上防丢译文、防字行错开的判断 | 1 |
| `LyricsPolicies/EmbeddedLyricsWriteBack.swift` · `EmbeddedLyricsWriteBack` | 新增 | 只平移原文时间标签，写前写后核对 | 移植；补上绝对逐字时间与组合字符 | 1 |
| `LyricsPolicies/AbsoluteWordTimes.swift` · `AbsoluteWordTimes` | 新增 | 认出行里自带绝对时间的歌词 | 这类歌词不能只移行首 | 1 |
| `LyricsPolicies/LyricsStoragePolicy.swift` | 修改 | 加 `putsOffsetInLineTimes` | 区分歌词库与同目录文件 | 1 |
| `LyricsPolicies/MusicLyricsWriteRecord.swift` | 修改 | 加 `hasRecordedWrite` | 否掉歌词时只认写入记录 | 1 |
| `LyricsTranslation/AILyricsTranslation.swift` | 修改 | 译文复用多比一次显示时间 | 来源时间平移后仍能复用 | 1 |
| `LyricsAppCore/Coordinators/LyricsSearchCoordinator.swift`、`LyricsTranslationCoordinator.swift` | 修改 | 改用 `timedContentFingerprint`，删掉 `contentFingerprint(for:)` | 同一算法只留一份 | 1 |
| `LyricsAppCore/DomainExtensions.swift` · `Lyrics.persist()` | 修改 | 同目录文件写平移后的内容；成功后发 `didSave` | 十处调用都要能更新偏移表 | 2 |
| `LyricsAppCore/LyricsSaveEvents.swift` · `LyricsSaveEvents` | 新增 | 保存成功的通知 | 让 `persist()` 不依赖协调器单例，测试里可直接观察 | 2 |
| `LyricsSettings/Settings+Branches.swift` · `General` | 修改 | 加 `writeBackOffsetsToEmbeddedLyrics`，默认关 | 写「音乐」单独授权 | 3 |
| `LyricsSettings/Policies/PreferredPlayerPolicy.swift` | 修改 | 选了读不到歌曲文件的播放器时一并关掉 | 与现有两个开关一致 | 3 |
| `GeneralSettingsPage.swift`、`ClassicGeneralSettingsPane.swift` | 修改 | 各加一行开关 | 两种设置窗口样式要一致 | 3 |
| `Localizable.xcstrings` | 修改 | 新开关的英、简、繁文案 | — | 3 |
| `LyricsAppCore/Coordinators/LyricsLibraryRepository.swift` · `LoadedLocalLyrics` | 新增 / 修改 | 载入结果带上来源与内嵌原文 | 偏移表按来源匹配，写回要核对原文 | 4 |
| `LyricsAppCore/Coordinators/TrackLyricsOffsetCoordinator.swift` | 新增 | 恢复、记录、保存后更新、切歌收尾 | 原来在 `AppController` 里的部分，独立出来可单测 | 4 |
| `LyricsAppCore/Runtime/RuntimeDefaultsKeys.swift` | 修改 | 加 `trackLyricsOffsets` 键 | 数据表留在 `UserDefaults` | 4 |
| `LyricsAppCore/Coordinators/LyricsPlaybackCoordinator.swift` | 修改 | 上屏、改偏移、切歌、换成译文时接入 | 组合根 | 4、5 |
| `LyricsAppCore/Coordinators/MusicLyricsWriter.swift` | 修改 | 固定歌曲引用、写回内嵌歌词；导出改用平移后的时间；否掉歌词只认记录 | 写「音乐」的代码都在这里 | 5 |
| `LyricsFoundationTests`、`LyricsAppCoreTests`、`LyricsSettingsTests` | 新增 / 修改 | PR 的测试加本次新增的用例 | 见落地步骤 | 1–5 |
| `CLAUDE.md`、`AGENTS.md`、`Documentations/Internal/` 五篇 | 修改 | 同步行为与模块说明 | 与代码同批 | 6 |

## 架构图

```text
LyricsXPackage/Sources/
  LyricsPolicies/
+   TrackLyricsOffsets                 bounded table, matched by fingerprint
+   Lyrics.timedContentFingerprint     moved from LyricsSearchCoordinator
+   Lyrics.withOffsetInLineTimes       nil when lines cannot be moved whole
+   EmbeddedLyricsWriteBack            shifts the original text in place
+   AbsoluteWordTimes                  finds enhanced LRC, which stays as it is
~   LyricsStoragePolicy, MusicLyricsWriteRecord
  LyricsTranslation/
~   AILyricsTranslationPolicy          also matches display times
  LyricsSettings/
~   Settings.General                   + writeBackOffsetsToEmbeddedLyrics
  LyricsAppCore/
+   LyricsSaveEvents                   sent by Lyrics.persist()
~   LyricsLibraryRepository            returns + LoadedLocalLyrics
+   TrackLyricsOffsetCoordinator       owns the source on screen
~   MusicLyricsWriter                  + PinnedMusicTrack
~   LyricsPlaybackCoordinator          wires them together
```

```text
display local lyrics
  LyricsLibraryRepository -> LoadedLocalLyrics
    -> TrackLyricsOffsetCoordinator.display(_:for:)
         restore the stored offset if the fingerprint matches
         pin the Music track (scriptingQueue)

adjust the offset
  LyricsPlaybackCoordinator.lyricsOffset
    -> TrackLyricsOffsetCoordinator.recordAdjustment(_:on:trackIdentifier:)
         store in the table until the source holds it

track changes
  Lyrics.persist()
    beside the track -> shifted line times, or the [offset:] tag
    library          -> [offset:] tag
    -> LyricsSaveEvents.didSave -> drop the stored offset
  TrackLyricsOffsetCoordinator.finishTrack(displaying:)
    switch on, Music, local file, offset changed
      -> MusicLyricsWriter.writeBackOffset
           Music running ? same track ? same text ?
             write, read back -> drop the stored offset
```

## 界面原型图

「通用」页「歌词文件」一组多一行开关，两种窗口样式都加，排在现有写回开关下面。启用条件与现有写回开关相同。

```text
┌─ GeneralSettingsPage : View ─ Section "Lyrics Files" ────────────────┐
│ Lyrics saving path:                     [LyricsSavingLocationPicker] │
│ Always ignore saved lyrics and search again                     ( o) │
│ Load lyrics from music file (order: embedded > beside)          ( o) │
│ Allow writing changes back to lyrics beside the track           ( o) │
│ + Allow writing offset changes back to lyrics embedded in Music (o ) │
└──────────────────────────────────────────────────────────────────────┘

┌─ ClassicGeneralSettingsPane : View ─ Grid ───────────────────────────┐
│              [x] Load lyrics from music file (order: ...)            │
│              [x] Allow writing changes back to lyrics beside the ... │
│            + [ ] Allow writing offset changes back to lyrics ...     │
│    Language (Requires Restart):  [InterfaceLanguagePicker]           │
└──────────────────────────────────────────────────────────────────────┘
```

```text
  GeneralSettingsPage : View
    Section "Lyrics Files"
      Toggle   $general.loadLyricsBesideTrack
      Toggle   $general.writeBackToLyricsBesideTrack
+     Toggle   $general.writeBackOffsetsToEmbeddedLyrics
                 disabled: disablesLyricsBesideTrack || !loadLyricsBesideTrack
  ClassicGeneralSettingsPane : View
    Grid
+     GridRow { emptyLabel; Toggle $general.writeBackOffsetsToEmbeddedLyrics }
                 same disabled rule, shortRowHeight
```

## 详细设计

```swift
// LyricsPolicies
extension Lyrics {
    public var timedContentFingerprint: String { get }
    public func showsTheSame(as other: Lyrics) -> Bool
    /// `nil` when two line times would meet at zero or words have times of their own.
    public var withOffsetInLineTimes: Lyrics? { get }
}

public struct TrackLyricsOffsets: Equatable, Sendable {
    public static let entryLimit = 2000
    public static let trimmedEntryCount = 1800

    public struct Source: Equatable, Sendable {
        public let fileURL: URL?
        public let isEmbedded: Bool
        public let offset: Int
        /// How much of the offset on screen the source has in its line times.
        public let offsetInLineTimes: Int
        public var displayedOffset: Int { get }
        public init(lyrics: Lyrics, fileURL: URL?, isEmbedded: Bool = false)
        public init(savedLyrics: Lyrics, fileURL: URL, displayedOffset: Int)
    }

    /// `table` is the preference as stored: "track id\tfingerprint" -> `TimestampedEntryTable` entry.
    public init(table: [String: String] = [:])
    public private(set) var table: [String: String]
    public mutating func recordAdjustment(_ displayedOffset: Int, for trackIdentifier: String, source: Source, at date: Date) -> Bool
    public func restoration(for trackIdentifier: String, source: Source, writesBackInPlace: Bool) -> (displayedOffset: Int, needsPersist: Bool)?
    public mutating func recordEmbeddedWriteBack(for trackIdentifier: String, source: Source, displayedOffset: Int) -> Bool
    public mutating func forgetAdjustment(for trackIdentifier: String, source: Source) -> Bool
    public mutating func forgetAdjustments(in source: Source)
}

// LyricsAppCore
public enum LyricsSaveEvents {
    public struct Save {
        public let lyrics: Lyrics
        public let fileURL: URL
        /// The text now in the file, whose line times can hold the offset.
        public let contents: String
    }
    /// Sent on `DispatchQueue.lyricsDisplay`, before `persist()` returns.
    public static let didSave: PassthroughSubject<Save, Never>
}

/// Shared by the menu's cached choices and the display.
public final class LoadedLocalLyrics {
    public let lyrics: Lyrics
    public let embeddedText: String?
    public internal(set) var source: TrackLyricsOffsets.Source
}

public final class TrackLyricsOffsetCoordinator {
    public func display(_ loaded: LoadedLocalLyrics, for track: MusicTrack)
    public func recordAdjustment(_ offset: Int, on lyrics: Lyrics, trackIdentifier: String?)
    public func noteTranslatedCopy(_ translatedLyrics: Lyrics, of lyrics: Lyrics?)
    public func finishTrack(displaying lyrics: Lyrics?)
}

extension MusicLyricsWriter {
    /// Filled in on `scriptingQueue`; stays empty when the lookup fails.
    public final class PinnedMusicTrack { }
    public func pin(_ track: MusicTrack) -> PinnedMusicTrack
    public func writeBackOffset(_ offset: Int, into originalText: String, of pinnedTrack: PinnedMusicTrack, completion: @escaping () -> Void)
    public func removeRejectedLyrics(of track: MusicTrack)
}

extension MusicLyricsWriter {
    /// One song's lyrics field; tests stand a fake in for Music here.
    public struct LyricsField {
        public init(hasLocalFile: @escaping () -> Bool, read: @escaping () -> String?, replace: @escaping (String) -> Void)
    }
}
```

- 偏移表的一条是 `"<曲目 ID>\t<内容指纹>:<来源偏移>:<位置指纹>"` 对应 `"<时间戳>\t<偏移>"`，偏移以来源现在的内容为准。指纹用已有的 `StableFingerprint`，不再另引 CryptoKit。
- 「两个时间是否合并」按毫秒比较，与写出的 `mm:ss.SSS` 精度一致。原本就共用一个时间的行不算。
- `withOffsetInLineTimes` 返回 `nil` 时，`persist()` 和普通 LRC 导出都写原来的 `description` / `legacyDescription`。
- `lyricsOffset` 的 setter 改在 `performOnLyricsDisplayQueue` 里执行，与其他改歌词的地方一致。`LyricsX` 和包源码里没有 `DispatchQueue.main.sync`，不会互相等待。
- `TrackLyricsOffsetCoordinator` 的状态只在歌词显示队列上读写；`PinnedMusicTrack` 只在 `scriptingQueue` 上读写。

## 影响

### 用户可见变化

- 调过的单曲偏移不再丢失，包括内嵌歌词和只读的同目录歌词。
- 现有写回开关打开时，同目录文件里的偏移从 `[offset:]` 变成改好的时间；下次播放这首歌，菜单里的偏移显示为 0。
- 手动或自动写进「音乐」的普通 LRC 同样改成平移后的时间。
- 点「错误的歌词」不再误清用户自己的内嵌歌词。写入记录出现之前由 LyricsX 写进去的错误歌词会留下，要在「音乐」里手动删。

### 可发现性

新开关在「通用」页现有写回开关下面，默认关闭：它改的是用户「音乐」资料库里的歌词，要用户自己打开。

### 数据与配置兼容

- 新增偏好键 `TrackLyricsOffsets`，旧版本不认识也不会动它。
- `Settings.json` 多一个字段，旧文件缺它时取默认值。
- 降级后，已写回的文件时间是对的；还没写回的偏移看不到，升级回来仍在。

## 落地步骤

PR 里能直接用的文件，提交时保留 Gary Yeap 的作者署名；改写过的部分加 `Co-authored-by`。

1. **搬入纯规则** —— 改动地图里步骤 1 的各行
   - 依赖：无
   - 行为：
     - 同一首歌、同一份歌词，存下的偏移能恢复；歌词换了就不用
     - 调回来源自带的偏移，记录删除
     - 超过 2000 条时删到 1800 条，先删最旧的
     - 偏移移进每行时间，译文和逐字时间跟着走
     - 两个不同的时间会一起落到 0 秒，或字自带绝对时间时，不给出平移后的歌词
     - 平移后的时间是整毫秒，不会写出 `00:60.000`
     - 时间或偏移大得离谱的歌词不平移，也不会让 app 崩溃
     - 内嵌原文只改行首时间标签；原文变过、读不到、会合并时间、字自带绝对时间都不写
     - 来源时间平移之后，歌词库副本的译文仍能复用
   - 验收：`swift test --filter LyricsFoundationTests` 退出码 0；新加的「时间合并」用例在 PR 原实现上失败
   - 证据：PR 原实现上 `linesThatWouldMeetAtZeroAreNotShifted` 三个输入全部失败，退出码 1；换上本步实现后 `swift test --filter "LyricsFoundationTests|LyricsAppCoreTests"` 退出码 0
   - **已完成**
2. **保存同目录文件时改时间** —— 改动地图里步骤 2 的各行
   - 依赖：步骤 1
   - 行为：
     - 写回同目录文件时，时间已平移，没有 `[offset:]`
     - 会合并时间时改写 `[offset:]`，译文和时间都不变
     - 存进歌词库仍写 `[offset:]`
     - 保存成功发一次通知，失败不发
   - 验收：`swift test --filter LyricsAppCoreTests`，在临时目录写真实文件再读回，退出码 0
   - 证据：`swift test --filter LyricsAppCoreTests` 退出码 0，其中 `LyricsSavingTests` 四项在临时目录写真实文件再读回
   - **已完成**
3. **新开关** —— 改动地图里步骤 3 的各行
   - 依赖：无
   - 行为：
     - 默认关闭；旧的 `Settings.json` 照常读入
     - 选 Spotify 等读不到文件的播放器时一并关掉
     - 两种设置窗口样式都有这一行，三种语言都有文案
   - 验收：`swift test --filter LyricsSettingsTests` 退出码 0；两种样式各截一张「通用」页，看到新开关
   - 证据：`swift test --filter LyricsSettingsTests` 退出码 0（192 项）
   - **已完成**：两种窗口样式的「通用」页都有新开关、默认关闭；用户已验收，没有另留截图
4. **记住并恢复偏移** —— 改动地图里步骤 4 的各行
   - 依赖：步骤 1、2
   - 行为：
     - 内嵌歌词、只读同目录歌词调过的偏移，再次载入时恢复
     - 换成译文副本后再调偏移，仍记在原来源上
     - 从「本地歌词」菜单重选同一份，偏移不丢
     - 换到搜索得到的候选歌词后，不再往原来源记；它存进歌词库之后，偏移记在那个文件上
     - 保存到原文件后，表里的记录删除
     - 歌曲中途保存之后再调偏移，重新载入时一毫秒都不少
     - 同一首歌的几份来源各记各的偏移，内容相同的也一样
     - 别的歌词存进同一个文件后，旧偏移不再出现，不管当时屏幕上是哪份
     - 从菜单重选同一份歌词后，「下一条候选」不会切回它的旧读本，中间换过译文副本也一样
   - 验收：`swift test --filter LyricsAppCoreTests` 退出码 0；app 以 Debug 配置编译通过
   - 证据：`TrackLyricsOffsetCoordinatorTests` 全部通过，退出码 0；workspace 的 `LyricsX` scheme 以 Debug 配置编译，退出码 0
   - **已完成**

C1. **检查点：同目录歌词从调整到再次载入** —— 依赖：步骤 2、4
   - 验收：测试里走一遍「载入 → 调 +300 ms → 保存 → 重新载入」，写回开和关各一次 → 两次显示时间都提前 300 ms；开的那次文件时间已改，关的那次原文件逐字节不变
   - 证据：`besideTrackOffsetSurvivesReload` 写回开、关各跑一次都通过：显示时间都是 9.7、12.2 秒；开的那次文件是 `[00:09.700]Line`，关的那次原文件一字未变
   - **已完成**
5. **写回「音乐」** —— 改动地图里步骤 5 的各行
   - 依赖：步骤 1、3、4
   - 行为：
     - 开关关着、没有本地文件、偏移没变时都不写
     - 歌曲对不上或原文变过时不写，偏移留在表里
     - 写入后读回一致才删除记录
     - 普通 LRC 导出用平移后的时间，会合并时保留 `[offset:]`
     - 否掉歌词只清有写入记录的内容
   - 验收：`swift test --filter "LyricsAppCoreTests|LyricsFoundationTests"` 退出码 0（只有单元测试，读写用替身）
   - 证据：`EmbeddedLyricsOffsetWriteBackTests` 全部通过，退出码 0；只有单元测试，用替身代替「音乐」里的歌
   - **已完成**

C2. **检查点：真实的「音乐」里跑一遍** —— 依赖：步骤 5
   - 验收：要你看：用一首带内嵌 LRC 的本地测试歌曲，打开新开关，调 −500 ms 后切歌 → 「显示简介 › 歌词」里每行晚 0.5 秒、没有 `[offset:]`、译文还在，下一首的歌词没被动过
   - 证据：用户 2026-12-23 验收后确认收尾，没有另留截图或日志
   - **已完成**
6. **文档** —— 改动地图里步骤 6 的一行
   - 依赖：步骤 1–5
   - 行为：文档写的是实际落地的做法；测试说明列出新套件
   - 验收：在 `CLAUDE.md`、`AGENTS.md`、`Documentations/` 里搜 `contentFingerprint`，除本提案外没有残留
   - 证据：`grep -rn contentFingerprint CLAUDE.md AGENTS.md Documentations` 只命中本提案
   - **已完成**

## 实测结果

- 包测试：`swift test --filter "LyricsFoundationTests|LyricsAppCoreTests|LyricsSettingsTests"` 与 `--filter LyricsWidgetSharedTests --no-parallel`，退出码都是 0（共 713 项，其中 1 项是早已登记的已知问题）。
- app：workspace 的 `LyricsX` scheme 以 Debug 配置编译，退出码 0，未签名、未启动。
- 真实「音乐」里的写回（检查点 C2）与两种设置窗口由用户验收，没有自动化覆盖，也没有另留截图。
- `LyricsAppleMusicUITests` 与 `MenuBarLyricsTests` 没跑：它们测的代码没有改动，还会在用户的屏幕上弹窗口、放菜单栏图标。

## 后续项

- **`LyricsStoragePolicy.contains` 对 `/private` 下还不存在的文件判断不准**：系统标准化路径时，只有文件存在才去掉 `/private`。真实的歌词文件夹碰不到，本次的判断也不依赖它，留给以后单独改。
- **平移时逐行保留两位小数的写法**：现在统一写成三位小数，个别老播放器可能只认两位；还没有人反馈，先不做。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-22 | Created as Draft | PR #228 功能有用但不能直接合，由维护者按拆分后的结构移植，保留原作者署名 |
| 2026-12-22 | 可选工序 | 用了带验收，没用独立方案对比、做小实验 |
| 2026-12-22 | 拆成两个写回开关 | 否了 PR 的「一个开关同时管同目录文件和「音乐」」：已打开它的用户没有同意改「音乐」里的歌词 |
| 2026-12-22 | 时间会合并时退回 `[offset:]` | 否了 PR 的「都停在 0 秒」：译文和原时间会丢，且无法还原 |
| 2026-12-22 | 偏移表设上限 | 否了 PR 的无限增长：与另外两张按曲目存的表一致 |
| 2026-12-22 | 新建 `TrackLyricsOffsetCoordinator` | 否了把这部分塞进播放协调器：它是组合根，且不便单测 |
| 2026-12-22 | Accepted | 用户批准，开始实现；在当前会话里按步做，不交给 subagent |
| 2026-12-22 | 每次调整都先记进表 | PR 对能原地写回的来源不记，保存前切走再切回来就丢了；统一先记、存下后删，规则也更简单 |
| 2026-12-22 | 「音乐」退出后不写 | PR 没处理：退出会触发切歌，脚本命令会把「音乐」重新打开 |
| 2026-12-22 | 偏移按来源各存一条 | 审查后改：原先一首歌只存一条，调第二份歌词会冲掉第一份 |
| 2026-12-22 | 保存后按文件内容重新认来源 | 审查后改：原先沿用旧指纹，中途保存后再调的偏移重新载入就丢 |
| 2026-12-23 | 字自带绝对时间的歌词不平移 | 审查后改：否了「只移行首」，它会把用户的增强 LRC 改坏；内嵌的不写，文件退回标签 |
| 2026-12-23 | 来源加上所在位置 | 审查后改：内嵌歌词和它的歌词库副本内容一样，只按内容认会互相复活旧偏移；用文件名加文件夹名而不是完整路径，搬动音乐资料库后偏移还在 |
| 2026-12-23 | 实现完成，待用户看过后收尾 | 使用指南不需要（开关文案已说明）；没有新术语；提案步骤 3 的界面与检查点 C2 待用户验收 |
| 2026-12-23 | Implemented | 用户验收后确认收尾；不另配使用指南，没有新术语 |
