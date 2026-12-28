# 0041 - 歌词面板对齐 macOS 27.2 的 Music：全屏字号、逐字放大、悬停与背景色调

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-26
- **最后更新**: 2026-12-28
- **所属愿景**: 无
- **关联提案**: [0013 字号、行距、锚点与边缘渐隐](0013-now-playing-lyrics-sizing-parity.md)、[0012 行内标签歌词的逐音节抬高](0012-inline-tag-syllable-lift.md)、[0024 悬停与按下反馈](0024-apple-music-line-interaction-parity.md)、[0010 MediaCoreUI 背景管线](0010-apple-music-now-playing-backdrop.md)
- **实现分支 / PR**: `feature/panel-parity-music-27`
- **配套文档**: [Apple Music 歌词动画](../Internal/AppleMusicLyricsAnimation.md)、[Metal 渐变背景](../Internal/AppleMusicMetalGradient.md)
- **网页版**: [0041-panel-parity-music-27.html](0041-panel-parity-music-27.html)

## 摘要

歌词面板以 macOS 27.2.1 的 Music 为准做一轮对齐。全屏时字变小、行变密，换行不再一下窜很远；中文、日文歌里拖长音的字不再放大发光；鼠标停着不动时，滚过指针的歌词不再闪白；背景在广色域封面、暗部和浅色模式下的颜色更接近原版。

## 动机

全屏打开歌词面板时，换行跳得又快又远，逐字动画也和 Music 不像。2026-12-26 在 1920 × 1080 pt 的屏幕上全屏录屏，并对照两版 Music 的二进制，确认了下面几处：

- **字号档过时。** 面板按 Music 26.6 移植，全屏用 72 pt；27.2.1 的 Music 已去掉这一档，上限是 50 pt。行距又按字号放大到约 129 pt（Music 恒为 50 pt）。带翻译的单行歌词，一次换行移动约 270 pt，Music 是约 151 pt；两边弹簧参数相同，所以我们快了近一倍。
- **中日文被当成英文放大。** Music 对 `ar`、`he`、`zh`、`ja` 只抬高、不放大。面板靠歌词里的 `lang` 标签判断语言，没有标签就按"允许放大"处理，而只有 Apple Music 的歌词带这个标签。本地歌词库 3,268 首逐字歌词里 3,255 首没有标签，其中 2,865 首有超过 1 秒的中日文字，每首中位数 12 处会被错误放大。
- **指针不动也触发悬停。** 录屏里指针停在歌词列上，每次换行都有一行主歌词连同翻译整行变白，短则一两帧，长则一秒，这是悬停的 `colorBrightness +1`。
- **背景有三处偏色。** 与 Music 自己的渲染器逐像素比较，渲染公式一致，但广色域封面在蓝色区域最多差 26 个色阶（满分 255），暗部整体亮 2–3 个色阶；浅色模式下压暗系数取了 0.35，而 Music 恒为 0.5。

## 前期调研

地址都是未滑动地址：Music 1.7.2 与 MediaCoreUI 取自 macOS 27.2.1（26B131），26.6 的取自归档的 Music 26.6。

**Music 27.2.1 变了什么**

- 字号分档 `0x1010342e0`（26.6 是 `0x100128ad8`）：`< 300 → 24`、`≥ 300 → 28`、`≥ 528 → 38`、`≥ 672 → 50`，26.6 的 `≥ 760 → 72` 已删除。
- 没变的：翻译等字体系数、边缘渐隐、`lineSpacing = 50` 所在的模式参数、默认 specs、动态换行弹簧、换行 cascade、扫光、音节抬高、单字放大、按下反馈、选中变色、语言能力表。按常量、浮点运算与被调函数逐个配对核对过。
- `MediaCoreUI` 的 `default.metallib` 在 26.6.2 与 27.2.1 上反编译结果完全相同；渲染器代码里的常量也相同。

**背景的事实**

- `Music.ArtworkCentricPresentationController`（`0x100f3e3ac`）显示背景时把窗口或视图的外观设为 `NSAppearanceNameDarkAqua`，所以压暗恒为 0.5。
- 封面只在三种情况下重绘（`0x22adf51d8`）：色彩空间是灰度，或 alpha 是 `premultipliedFirst` / `noneSkipFirst`。其余 RGB 图直接用原始色值，不转 sRGB。面板一律重绘到 sRGB。
- `pinch_fragment` 直接用颜色当 32³ 色表的归一化坐标，没有做半个纹素的修正，等于对颜色做 `(32c − 0.5) / 31`：0.1 变成 0.087，0.5 不变。面板的近似色表漏了这一步。
- macOS 的 Music 没有给渲染器接音频分析器（没有导入相关符号，框架内也没有调用者），频谱恒为 0；帧率上限 30。面板这两处已经一致。

**验证过什么**

- 维护者的私有仓库里有一个对比工具，调用系统里 Music 原版的渲染器，与面板的管线在同封面、同尺寸、同时刻下逐像素比较。三张 sRGB 封面、各四个时刻：平均差 1.6–2.4 个色阶，最大 8–9；广色域封面平均差 3.1–5.2，最大 26。
- 悬停：Music 的 tracking area 选项是 `0x221`（进出、窗口为 key 时、可见矩形）。它在指针不动时会不会同样闪白，没有条件验证（推测会，没有查到相应的保护）。
- 被证伪的：压暗应固定为 0.35；27.2.1 按屏幕最高帧率绘制；原版背景更模糊（对比工具条件没对齐造成的）；上一行唱完不变暗（实际是悬停提亮）。

## 提议方案

- **字号与行距**：去掉 72 pt 档，`≥ 672` 一律 50 pt；行距固定 50 pt，不再随字号放大。推翻 0013 里"行距按字号缩放"的决定：当时 Music 全屏是 72 pt 字配 50 pt 行距，确实挤；现在字缩到 50 pt，原来的理由不在了。
- **语言**：有 `lang` 标签时照旧用它；没有时，数整首歌原文里中日文字与其他文字的词数，哪种多算哪种，阿拉伯文与希伯来文同理。没有文字可数时维持现状（允许放大）。判断以整首歌为单位，和 Music 一致，中文歌里的英文词也不放大。
- **悬停**：指针真的动过才提亮。一行歌词滚到静止的指针下面不算悬停；指针一动，它下面那行立刻提亮。面板不在前台时照旧响应悬停。
- **背景**：
  - 压暗恒为 0.5，不再看外观。
  - RGB 封面缩小时保留原来的色彩空间与色值；非 RGB 的才转 sRGB。
  - 近似色表之前先做 `(32c − 0.5) / 31`。
  - 隐藏的 `legacyTSL` 变体不受影响。

### 非目标

- 间奏圆点、作词行、双行同时选中、对唱与和声：各自是独立的功能，另起提案。
- 悬停改成只在前台窗口响应：面板常浮在别的 app 上面，改了就很少看得到悬停。
- 分发或读取系统里的 `BackdropLUT`：Apple 的资源，不能随包分发。
- 面板的分栏比例、封面大小：这次没有发现偏差。

## 改动地图

路径省略前缀 `LyricsXPackage/`；面板源码在 `Sources/LyricsAppleMusicUI/`，测试在 `Tests/LyricsAppleMusicUITests/`。

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `NowPlayingLyricsLayoutPolicy.swift` | 修改 | 删 `(760, 72)` 档；`lineSpacing(forMainFontSize:)`、`musicConstantLineSpacing`、`lineSpacingReferenceFontSize` 换成常量 `lineSpacing = 50`；注释改写到 27.2.1 | 对齐新版 Music | 1 |
| `LyricsLineRowView.swift` · `verticalPadding` | 修改 | 取 `lineSpacing / 2` | 行距不再依赖字号 | 1 |
| `NowPlayingLyricsLayoutPolicyTests.swift` | 修改 | 760 / 1200 / 1728 的期望改成 50；行距测试改成各档恒为 50 | 旧断言固定了过时的值 | 1 |
| `SongLanguagePolicy.swift` · `SongLanguagePolicy` | 新增 | 标签优先，没有标签按整首歌的文字判断语言 | 大多数来源没有标签 | 2 |
| `LyricsLineRowView.swift` · `configure` | 修改 | 接收 `languageIdentifier`，不再自己读标签 | 每首歌只判断一次 | 2 |
| `AppleMusicLyricsScrollView.swift` · `rebuildLineViews` | 修改 | 建行前判断一次，交给每一行 | 同上 | 2 |
| `SongLanguagePolicyTests.swift` | 新增 | 各种文字、标签、署名行与译文的判定，以及面板里拖长音的字是否发光 | 回归 | 2 |
| `LyricsLibraryFixtureProbes.swift` | 修改 | 真实歌词库里中日文歌不产生任何放大计划 | 验收 | 2 |
| `LinePointerTracker.swift` · `LinePointerTracker` | 新增 | 记住行移动时指针在哪，判断之后指针动过没有 | 分清"指针移到歌词上"与"歌词滚到指针下" | 3 |
| `LyricsLineRowView.swift` | 修改 | tracking area 加 `.mouseMoved`；进入时先问 tracker，`mouseMoved` 时补提亮 | 同上 | 3 |
| `AppleMusicLyricsScrollView.swift` | 修改 | 容器持有一个 tracker 交给每一行，行移动时通知它 | 只有容器知道行什么时候移动 | 3 |
| `LinePointerTrackerTests.swift` | 新增 | 静止与移动的判定 | 回归 | 3 |
| `LineInteractionProbes.swift` | 修改 | 新增指针静止、移动、跨行、取消选中、行离开指针等情形的探针 | 回归 | 3 |
| `NowPlayingBackdropConfiguration.swift` | 修改 | `darken` 变成常量 0.5，删 `lightAppearanceDarken` 与 `darken(isDarkAppearance:)`；新增 `lookupTableDimension = 32` | Music 强制深色；色表取样 | 4 |
| `ArtworkBackdropFramePipeline.swift`、`ArtworkBackdropRenderer.swift`、`ArtworkGradientMetalView.swift` | 修改 | 删去 `isDarkAppearance` 的传递 | 没有使用者了 | 4 |
| `NowPlayingBackdropPipeline.swift`、`NowPlayingBackdropUniforms.swift` | 修改 | 传色表边长，去掉外观分支 | 同上 | 4 |
| `ArtworkGradientShaders.metal` · `nowPlayingPinchFragment` | 修改 | 近似色表前做取样坐标换算 | 对齐 Music 的取样 | 4 |
| `ArtworkBackdropImageProcessor.swift`、`ArtworkBackdropVariant.swift` | 修改 | `prepare` 接收"保留原色值"，由变体决定 | 广色域封面不再转 sRGB | 4 |
| `GradientBackgroundView.swift` | 修改 | 把变体的选择传给 `prepare` | 同上 | 4 |
| `NowPlayingBackdropConfigurationTests.swift`、`NowPlayingBackdropRenderingTests.swift`、`ArtworkGradientTests.swift`、`BackdropFrameCostProbes.swift` | 修改 | 压暗、色表取样、广色域封面的断言；去掉外观参数 | 回归 | 4 |
| `Documentations/Internal/AppleMusicLyricsAnimation.md`、`AppleMusicMetalGradient.md`、`CLAUDE.md` | 修改 | 基线改到 27.2.1，写入新行为、地址与测试说明 | 文档同批落地 | 1–4 |

## 架构图

```text
What changes
============
LyricsX (app)
  no change
LyricsAppleMusicUI
+ SongLanguagePolicy         lang tag, else what most of the song is written in
  SyncedLyricsContainerView
~   rebuildLineViews  ------- asks it once a song
+   LinePointerTracker ----------------------------+
    SyncedLyricsLineView                           |
~     configure(languageIdentifier:)               |
~     mouseEntered / mouseMoved -> asks <----------+
~     verticalPadding = 50 / 2
  NowPlayingLyricsLayoutPolicy
-   (760 -> 72 pt)
-   lineSpacing(forMainFontSize:)
+   lineSpacing = 50
  GradientBackgroundView
~   ArtworkBackdropImageProcessor   keeps an RGB cover's own values
    NowPlayingBackdropPipeline
-     isDarkAppearance
~     darken = 0.5
~     nowPlayingPinchFragment       (32c - 0.5) / 31, then the grading
```

```text
A line slides under a resting pointer
=====================================
a line change moves the rows
  -> SyncedLyricsContainerView: clip bounds changed
       -> LinePointerTracker.rowsDidMove()          remembers the pointer's location
       -> rows no longer under the pointer go out
  -> AppKit: mouseEntered(row)
       -> hasPointerMovedSinceRowsDid == false  ->  row stays as it is
the user moves the mouse
  -> AppKit: mouseMoved(row)
       -> hasPointerMovedSinceRowsDid == true   ->  row brightens, blur off
```

## 界面原型图

无。视图层级与排布不变，只改字号、行距的数值和颜色。

## 详细设计

语言判断：

```swift
extension AppleMusicLyrics {
    enum SongLanguagePolicy {
        /// The `lang` tag, or the writing most of the song uses.
        static func languageIdentifier(for lyrics: Lyrics) -> String?
        static func languageIdentifier(writtenIn contents: some Sequence<String>) -> String?
    }
}
```

中日文按字数、其他文字按词数计，大致都对应一个唱的单位。

指针判断：

```swift
extension AppleMusicLyrics {
    /// Tells a pointer that moves onto a line from a line that scrolls under a
    /// pointer at rest. AppKit reports both as `mouseEntered(with:)`.
    @MainActor
    final class LinePointerTracker {
        init(pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation })
        /// The container calls this whenever its rows move.
        func rowsDidMove()
        /// Whether the pointer is somewhere else than when the rows last moved.
        var hasPointerMovedSinceRowsDid: Bool { get }
    }
}
```

- 行移动的时机：clip bounds 变化（换行、滚动）、`relayout()`（尺寸、字号、歌词变化）、容器进入窗口。
- 行只有在"指针在行内"且"指针在行内动过"时才算 focused；移出时两者都清掉，当前行退成非当前行时清掉后者。
- 已经动过的行不会因为 AppKit 重发 `mouseEntered` 而变回去。
- 行移动后，指针已经不在某行里，容器就收回它的提亮：换行途中 tracking area 会重建，AppKit 不再为它发 `mouseExited`。

色表取样换算（`nowPlayingPinchFragment`，在 `clamp` 之后、`nowPlayingGradeColor` 之前）：

```metal
// Music samples its 32³ table with the colour itself as the normalized
// coordinate, so 0 and 1 fall half a texel outside the outer texel centres.
float dimension = uniforms.lookupTableDimension;
float3 tableColor = clamp((color * dimension - 0.5) / (dimension - 1.0), 0.0, 1.0);
float3 graded = nowPlayingGradeColor(tableColor, uniforms.colorGrading);
```

`lookupTableDimension` 占用 uniforms 现有的 `padding` 字段，布局不变。换算只进上色分支，`ColorGrading.mix = 0` 时仍输出未上色的颜色。

封面处理：`prepare(_:maximumDimension:keepsSourceColorValues:)`。为真且来源是 RGB 色彩空间时，用来源自己的色彩空间建缩小用的 context，色值原样保留；否则照旧用 sRGB。`mediaCoreUI26` 传真，`legacyTSL` 传假。

## 影响

### 用户可见变化

- 全屏（面板宽约 1,675 pt 以上）：主歌词 72 → 50 pt，一屏能看到的行数接近翻倍。
- 面板宽约 1,164 pt 以上的窗口：行距从 68–89 pt 收到 50 pt，比现在密。更窄的窗口不变；字号落在 24 pt 的极窄窗口从 43 pt 放宽到 50 pt。
- 中文、日文歌：拖长音的字只抬高，不再放大发光。
- 指针停着不动时不再有歌词闪白；浅色模式下背景略暗；广色域封面的背景没那么艳。

### 可发现性

没有新设置，更新后直接生效。隐藏开关 `AppleMusicLyricsStructuredEmphasisPolicy fullEmphasis` 照旧能让所有字都放大。

## 落地步骤

1. **字号与行距** —— 改动地图里步骤 1 的行
   - 依赖：无
   - 行为：歌词列不小于 672 pt 时主字号恒为 50；每一档行距都是 50；28 pt 档的画面与现在相同
   - 验收：`NowPlayingLyricsLayoutPolicyTests` 与 `LineTransitionProbes` → 通过；画面效果在 C1 看
   - 证据：`swift test --filter NowPlayingLyricsLayoutPolicyTests` 在旧代码上退出码 1（7 处不符），改后退出码 0；`LineTransitionProbes` 随面板全部测试通过
2. **语言判断** —— 改动地图里步骤 2 的行
   - 依赖：无
   - 行为：没有标签的中文、日文歌不放大；有标签时以标签为准；英文、韩文歌照旧放大；第一行是英文歌名的中文歌仍算中文；中文署名行不影响英文歌；译文不参与判断
   - 验收：对本机歌词库跑 `LyricsLibraryFixtureProbes` → 中日文歌产生的放大计划为 0
   - 证据：从本机 3,290 首逐字歌词里随机抽 220 首，197 首中日文歌、2,957 处超过 1 秒的长音，放大 0 处，退出码 0；新测试在旧代码上编不过（没有 `SongLanguagePolicy`）
3. **悬停** —— 改动地图里步骤 3 的行
   - 依赖：无
   - 行为：歌词滚到静止的指针下不提亮；指针在行内一动就提亮；移出恢复，行自己随换行离开指针时也恢复；当前行从不提亮；按下反馈不变
   - 验收：先让新探针在旧代码上失败，再通过；画面效果在 C1 看
   - 证据：关掉"指针动过没有"的判断、去掉 `.mouseMoved`（等于旧行为）跑 `LineInteractionProbes|LinePointerTrackerTests`，退出码 1、5 条失败；恢复后退出码 0
4. **背景色调** —— 改动地图里步骤 4 的行
   - 依赖：无
   - 行为：深浅外观画面相同；广色域封面保留原色值；灰度封面照旧转换；暗部按 Music 的取样变暗；`legacyTSL` 的输出不变
   - 验收：对比工具跑三张 sRGB 封面和两张广色域封面，各四个时刻 → 每行平均差不超过 1.5 个色阶、最大不超过 9
   - 证据：20 行的平均差 0.58–1.11、最大 7，退出码 0（改前 1.62–5.19、最大 26）；新测试在旧代码上编不过（`prepare` 与帧上下文的参数不同），改后随面板全部测试通过

C1. **检查点：全屏实测** —— 依赖：步骤 1–4
   - 验收：全屏播放同一首歌录屏，指针停在歌词列上 → 带翻译的单行歌词换行移动约 151 pt；没有整行闪白；换一首中文歌，拖长音的字不放大
   - 证据：MacBook 全屏 1920 × 1080 pt 录《Hall of Fame》，逐帧量得带翻译的单行歌词换行移动 150–152 pt（改前约 270）；指针静止时 24 秒里 15 次换行没有一行闪白，动一下只亮指针下那行，换行后立即收回；中文逐字歌词里拖 1.3–1.5 秒的字只扫亮、轻微抬高

## 实测结果

2026-12-26，家里的 MacBook（M2 Pro，macOS 27.2，Xcode 27.2）：

- `swift test --no-parallel --filter LyricsAppleMusicUITests`：236 项全部通过，退出码 0。
- 其余测试（不含 `MenuBarLyricsTests`，没有改到相关代码）：787 项全部通过，退出码 0。
- Debug 版 LyricsX 构建：退出码 0。
- 没有验证的：中文是借《Hall of Fame》的播放、换上一份中文逐字歌词录的，那台机器上的中文歌播不了；公司那台与 macOS 26 上没有跑。

背景与 Music 原版渲染器逐像素比较（Mac Studio，macOS 27.2.1；单位是色阶，满分 255；每格是四个时刻的平均差，括号里是最大差）：

| 封面 | 改前 | 改后 |
|---|---|---|
| 红色，sRGB | 2.07（9） | 0.64（7） |
| 多彩，sRGB | 2.12（8） | 0.99（6） |
| 照片，sRGB | 1.95（8） | 0.91（5） |
| 多彩，Display P3 | 4.75（26） | 0.74（5） |
| 照片，Display P3 | 3.25（16） | 0.91（5） |

## 后续项

- 背景还有没有渲染公式之外的差异：等同一首歌、相近窗口大小的两张截图再查。逐像素结果说明公式不是原因。
- 没有保存过窗口位置时，面板第一次打开只有 24 pt 宽（`NSWindow(contentViewController:)` 按内容的最小尺寸定宽，`contentMinSize` 不会撑大已有的窗口）。2026-12-26 验收时发现，与本提案无关，已单独修复，与本提案一起进 1.13.0：打开时至少 980 × 600。
- 近似色表本身的误差（最大约 0.04）：步骤 4 之后平均差约 1 个色阶，肉眼看不出，不再拟合。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-26 | Created as Draft | 用户指出全屏时动画奇怪、背景仍与 Music 不同，要求继续对齐 |
| 2026-12-26 | 基线从 26.6 换到 27.2.1 | 用户对照的就是 27.2.1；两版差异只有字号上限 |
| 2026-12-26 | 字号与行距完全照新版，否掉"只改字号"和"留开关" | 字缩到 50 pt 后，0013 里放大行距的理由不在了 |
| 2026-12-26 | 悬停改成指针动过才提亮，否掉只在前台窗口响应 | 全屏时窗口就在前台，后者去不掉闪白 |
| 2026-12-26 | 可选工序：用了带验收，没用独立方案对比 | 用户选定 |
| 2026-12-26 | 用户批准，开始实现 | 提案随功能分支提交；实现在当前会话里逐步做，不分给 subagent、不并行 |
| 2026-12-26 | 语言改在面板里按文字判断，否掉用 app 识别好的 `metadata.language` | 抽样 866 首，后者把约 5% 的中文歌判成英文；也不用新增对外接口 |
| 2026-12-26 | 悬停改记"行移动时指针在哪"，否掉"指针上次出现在哪" | 审查指出后者看不到指针在行外的移动，仍会错亮一行 |
| 2026-12-26 | 小于 128 像素的灰度封面也转 RGB | 旧代码漏掉，正好在这次改的函数里 |
| 2026-12-26 | 行离开指针时由容器收回提亮，不等 `mouseExited` | 全屏录屏发现指针移到过的行换行后仍亮着，直到被唱 |
| 2026-12-26 | 实现完成，待用户看过后收尾 | 四步与 C1 都已验收 |
| 2026-12-28 | Implemented | 编号 0041，随 1.13.0 发布。不另配使用指南（没有新设置），没有新术语；实现说明已随实现改好 |
