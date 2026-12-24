# 0040 - 在 Finder 里按空格预览 LRCX 歌词

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-24
- **最后更新**: 2026-12-24
- **所属愿景**: 无
- **关联提案**: 无
- **实现分支 / PR**: `feature/lrcx-quick-look`
- **配套文档**: [LRCX 的 Quick Look 预览](../Internal/QuickLookPreview.md)
- **网页版**: [0040-lrcx-quick-look.html](0040-lrcx-quick-look.html)

## 摘要

给 LyricsX 加一个 Quick Look 预览扩展。在 Finder 里选中 `.lrcx` 文件按空格，看到的是排好版的歌词：歌名、歌手、专辑，每行带时间，有译文的行下面跟着译文。装好并打开过一次 LyricsX 就能用，不需要设置。

## 动机

- **现在按空格什么都看不到。** 用 `QLPreviewView` 打开一份真实的 `.lrcx`，系统只画一个写着「LRCX」的通用文件图标（macOS 27.2 实测）。文件类型虽然声明为文本（`public.text`），系统自带的文本预览并不接手。
- **歌词库里的文件靠文件名分不清。** 歌词库按「歌名 - 歌手」存文件，同一首歌常有几个版本；这台 Mac 的歌词库有两千多个文件。要看内容只能用文本编辑器打开。
- **用文本编辑器打开也难读。** 2244 个文件里有 2136 个带逐字时间标签，几乎每行歌词后面都跟着一行 `[tt]<0,0><738,1>…`，正文被淹没。

## 前期调研

- **现状代码怎么走的**
  - App 已导出类型 `org.lyricsx.lrcx`，扩展名含 `lrcx` 与 `lrc`（`LyricsX/Supporting Files/Info.plist` 的 `UTExportedTypeDeclarations`）。`mdls` 确认真实文件被认成这个类型。
  - 解析用 LyricsKit 的 `Lyrics.init?(_:)`：返回按时间排好的行，译文、逐字时间、注音都在行的 `attachments` 里；一行带时间的歌词都没有时返回 `nil`。
  - 没有指定显示语言时显示哪种译文，规则是「覆盖行数最多的那种」，在 `LyricsAppCore/LyricsMetadata+Extension.swift` 的 `bestCoveringTranslationLanguage()`。它是 `private`，而 `LyricsAppCore` 依赖播放器、设置和 `swift-dependencies`，扩展不该链接它。
  - `LyricsTranslation` 只依赖 LyricsKit；`LyricsPolicies` 会带进 MusicPlayer 和动态库 `MediaRemoteAdapter.framework`。
  - LyricsKit 只有一个 product，含歌词源服务；只要解析的 `LyricsCore` 不能单独链接。
  - 更新后结束旧小组件进程的 `StaleWidgetExtensionTerminator` 按扩展类型过滤，`PlugIns/` 里多一个扩展不影响它。
- **真实数据**：2244 个文件都有歌名和歌手标签，1213 个有专辑，203 个有译文；译文语言标签都带语言代码；行数中位数 115、最多 445。
- **Apple 官方做法**：预览扩展有两种，一种交出视图控制器，一种继承 `QLPreviewProvider`、在 `QLPreviewReply` 里交回 HTML、PDF 等数据，由系统显示（[QLPreviewProvider](https://developer.apple.com/documentation/quicklookui/qlpreviewprovider)，macOS 12 起）。
- **验证过什么**（最小示例工程，在 `/tmp/spikes/lrcx-quicklook`，与项目代码无关）
  - **小实验：网页式预览会不会跟随深浅外观、能不能滚动** —— 做法：示例扩展交回带 `prefers-color-scheme` 的 HTML，用 `QLPreviewView` 分别在深、浅外观下打开真实文件；结论：跟随外观，超出部分可滚动，视图式扩展也一样；证据：两张截图里标记分别显示 `DARK`、`LIGHT`，底色随之改变。
  - **小实验：扩展不带描述文件，能不能用 Developer ID 手动签名** —— 做法：Release 配置手动签名，不写 `PROVISIONING_PROFILE_SPECIFIER`，权限只有沙盒与只读用户所选文件；结论：归档与 `method=developer-id`、`signingStyle=manual` 的导出都通过，`provisioningProfiles` 里不用列它；证据：`xcodebuild archive` 与 `-exportArchive` 退出码 0，导出的扩展由 `Developer ID Application` 签名、包内没有描述文件，`codesign --verify --deep --strict` 通过。没验证的：App 自己带描述文件、扩展不带的混合情形（示例 App 也不带，这台 Mac 上没有 LyricsX 的正式描述文件）；发版前按 `CLAUDE.md` 跑一次不带 tag 的发布流程就能验证，它只构建、签名、公证，不发布。

## 提议方案

新增扩展 target `LyricsXQuickLook`，随 App 打包，声明只支持 `org.lyricsx.lrcx`。它只做一件事：读文件，交给包里的新模块 `LyricsQuickLook` 变成一页 HTML，再交回系统。选网页式是因为内容是静态的：从文件到 HTML 全是纯函数，能在 `swift test` 里测完，扩展里不留逻辑。

**页面内容**

- 顶部是歌名；下面一行是歌手与专辑，缺哪个就省哪个。文件没有歌名标签时用 Finder 里显示的文件名，不带扩展名。
- 每行歌词左边是「分:秒」，右边是歌词；有译文时译文在歌词下面，颜色更淡、字号更小。
- 逐字时间、注音、罗马音等标签不显示，写在歌词中间的逐字时间（增强型 LRC 的 `<00:10.40>`）也去掉；不带小数的 `[3:16]` 当成歌词留着。
- 空行变成一段间隔；连续的空行只算一段，开头和结尾的空行去掉。
- 一个文件有几种译文时，照 App 的规则选覆盖行数最多的那种；某行缺这种译文、或译文是空的，就用没标语言的译文。
- 文件里没有带时间的歌词时，按原文逐行显示，时间那一列不出现；标题用文件名，`[ti:…]` 这类标签行也照原文显示。空文件只有标题。
- 文字编码先按 UTF-8 读，坏了个别字的 UTF-8 文件也一样，坏掉的字显示成 `�`；不是 UTF-8 时在常见的中日韩编码与西欧编码里判断（从别处下载的 `.lrc` 常见 GB18030）；都对不上就报错，由系统显示通用图标。超过 1 MB 的文件同样报错。

**假设**

- `.lrc` 与 `.lrcx` 是同一个类型，所以一并支持；别的 App 抢走了 `.lrc` 时不去争。
- 显示的时间是文件里写的时间，不叠加 `[offset:]`：预览是在看文件本身。
- 不读 App 的「显示语言」和过滤词设置：扩展在沙盒里，读不到 App 的 `Settings.json`。
- 哪些内容算歌词，听 LyricsKit 的：它不当歌词的行（例如整行用方括号括起来的声明）预览里也没有，和 App 一致。
- 沿用系统的浅色与深色外观，不跟随桌面歌词的颜色设置。

### 非目标

- **Finder 图标缩略图**：那是另一种扩展，歌词缩成图标大小也读不出内容。
- **逐字高亮或播放**：预览没有播放进度可以跟。
- **给 LyricsKit 单独拆出 `LyricsCore` product**：要先给上游发版，见「后续项」。
- **设置开关**：系统设置的扩展列表里已经能关掉它。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Package.swift` | 修改 | 新 product 与 target `LyricsQuickLook`（依赖 `LyricsTranslation`、LyricsKit），新测试 target `LyricsQuickLookTests` | 扩展的逻辑要能在 `swift test` 里测 | 1 |
| `LyricsXPackage/Sources/LyricsQuickLook/LyricsPreviewDocument.swift` · `LyricsPreviewDocument` | 新增 | 预览要显示的内容：标题、歌手、专辑、各行 | 把「显示什么」与「怎么画」分开 | 1、2 |
| `LyricsXPackage/Sources/LyricsQuickLook/LyricsPreviewDocument+File.swift` | 新增 | 从文件读出内容：猜编码、取 Finder 显示的文件名 | 读文件与解析分开 | 1、2 |
| `LyricsXPackage/Sources/LyricsQuickLook/LyricsPreviewDocument+HTML.swift` | 新增 | 生成整页 HTML 与样式，转义文字 | 系统按 HTML 显示 | 1、3 |
| `LyricsXPackage/Sources/LyricsTranslation/LyricsTranslationLanguages.swift` | 新增 | 从 `LyricsAppCore` 移来 `translationLanguages` 与 `bestCoveringTranslationLanguage()`，后者改为 `public` | App 与扩展共用一条规则，不抄第二份 | 2 |
| `LyricsXPackage/Sources/LyricsAppCore/LyricsMetadata+Extension.swift` | 修改 | 删掉移走的部分 | 同上 | 2 |
| `LyricsXPackage/Tests/LyricsQuickLookTests/LyricsPreviewDocumentTests.swift` | 新增 | 解析的行为清单 | 测试 | 2 |
| `LyricsXPackage/Tests/LyricsQuickLookTests/LyricsPreviewHTMLTests.swift` | 新增 | HTML 的行为清单 | 测试 | 3 |
| `LyricsXPackage/Tests/LyricsQuickLookTests/QuickLookExtensionConfigurationTests.swift` | 新增 | 读两份 `Info.plist`、权限文件与工程文件，核对类型、预览方式、入口类、权限与打包关系 | 这几处写错时编译照样通过，预览却不出现 | 1 |
| `LyricsXQuickLook/LyricsPreviewProvider.swift` · `LyricsPreviewProvider` | 新增 | 扩展入口，`QLPreviewProvider` 子类 | 系统从这里要预览 | 1 |
| `LyricsXQuickLook/Supporting Files/Info.plist`、`LyricsXQuickLook.entitlements` | 新增 | 扩展声明与沙盒权限 | 扩展必需 | 1 |
| `Config/LyricsXQuickLook/*.xcconfig`（三份） | 新增 | 共用、Debug、Release 的构建设置 | 本项目的构建设置都在 `Config/` | 1 |
| `LyricsX.xcodeproj/project.pbxproj` | 修改 | 新 target、依赖与打包；打包阶段改名 `Embed App Extensions` | 接进 App；原名只说小组件，已不准确 | 1 |
| `CLAUDE.md`、`AGENTS.md`、`README.md` | 修改 | target 表、配置树、模块说明、测试说明；功能列表加一条 | 文档同批 | 4 |
| `Documentations/Internal/QuickLookPreview.md`、`Documentations/README.md`、`Documentations/Evolutions/README.md`、`Documentations/ReviewDecisions.md` | 新增 / 修改 | 实现说明、索引与审查裁决 | 文档同批 | 1、4 |

## 架构图

```text
  LyricsX.app
    Contents/PlugIns/
      LyricsXWidget.appex
+     LyricsXQuickLook.appex            (sandboxed, no provisioning profile)
+       LyricsPreviewProvider ──────┐
                                    │
  LyricsXPackage                    ▼
+   LyricsQuickLook  (LyricsPreviewDocument)
+     ├──> LyricsTranslation
+     └──> LyricsKit
    LyricsTranslation
+     translationLanguages, bestCoveringTranslationLanguage()   <─┐ moved
    LyricsAppCore                                                 │
-     translationLanguages, bestCoveringTranslationLanguage()  ───┘
```

```text
Finder: Space on a .lrcx file
  Quick Look host
    LyricsPreviewProvider.providePreview(for:)
      LyricsPreviewDocument(contentsOf:)
        decode text  ->  Lyrics(_:)  ->  title, artist, album, lines
      LyricsPreviewDocument.html
    <- QLPreviewReply (.html)
  Quick Look host renders the page
```

## 界面原型图

页面由系统的 Quick Look 窗口承载，窗口本身不归 LyricsX 管。

```text
┌─ Quick Look panel (system) ───────────────────────────┐
│ + header                                              │
│   + h1                 Song Title                     │
│   + p                  Artist — Album                 │
│ ───────────────────────────────────────────────────── │
│ + main                                                │
│   + .line   00:12      Just wanna whisper to you      │
│                        只想在你耳边轻声说             │
│   + .line   00:15      Someone I love                 │
│                        我爱的人                       │
│   + .gap                                              │
│   + .line   01:02      A long line wraps inside its   │
│                        own column                     │
└───────────────────────────────────────────────────────┘
```

```text
  Quick Look panel (system)
+   HTML page                    LyricsPreviewProvider : QLPreviewProvider, value: LyricsPreviewDocument.html
+     header
+       h1                       value: title
+       p                        value: artist, album (omitted when both are missing)
+     main
+       div.line                 one per LyricsPreviewDocument.Line with text
+         time                   value: timestamp (omitted for untimed text)
+         p                      value: text
+         p.translation          value: translation (omitted when missing)
+       div.gap                  one per LyricsPreviewDocument.Line without text
```

## 详细设计

```swift
public struct LyricsPreviewDocument: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// "mm:ss", or nil for text without time tags.
        public var timestamp: String?
        /// Empty for a gap between verses.
        public var text: String
        public var translation: String?
    }

    public var title: String
    public var artist: String?
    public var album: String?
    public var lines: [Line]

    /// `fallbackTitle` is shown when the lyrics carry no title tag.
    public init(lyricsText: String, fallbackTitle: String)
    /// Throws when the file cannot be read or its text encoding is unknown.
    public init(contentsOf fileURL: URL) throws
    /// The whole page, for a `QLPreviewReply` of type `.html`.
    public var html: String { get }
}
```

```swift
final class LyricsPreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply
}
```

- **扩展声明**：`NSExtensionPointIdentifier` 为 `com.apple.quicklook.preview`；`NSExtensionAttributes` 里 `QLIsDataBasedPreview` 为真（漏了它，系统会按视图式扩展加载）、`QLSupportedContentTypes` 为 `[org.lyricsx.lrcx]`、`QLSupportsSearchableItems` 为假。
- **初始尺寸**：480 × 640 点，窗口由用户随意缩放。
- **时间**：分钟至少两位，超过一小时继续累加（`75:03`）；秒向下取整，不进位成 `00:60`；负数或放不下的时间不显示。
- **别种文字的数字**：LyricsKit 找时间标签时认任何文字的数字，读数值时只认 ASCII，遇到 `[１:00]` 会崩溃。解析前先把行首时间标签的数字换成 ASCII；`[一:二]` 这种不是数字的，去掉标签。
- **编码**：先严格按 UTF-8 解码；失败时把坏字节换成 `�` 再看，坏字节比正常的非 ASCII 字符少就用这份；否则用 `NSString.stringEncoding(for:encodingOptions:convertedString:usedLossyConversion:)`，只允许 UTF-16、GB18030、Big5、Shift_JIS、EUC-KR 与 Windows-1252（`useOnlySuggestedEncodingsKey`），判断不出时去掉 Windows-1252 再判断一次，不接受有损转换；以 `convertedString` 为 `nil` 判失败，因为失败时返回的编码值也可能不是 0。
- **转义**：`&`、`<`、`>`、`"`、`'` 全部转义，歌词里的 `<b>` 照原样显示成文字。
- **方向**：歌词、译文与标题用 `dir="auto"`，阿拉伯文、希伯来文从右往左排。
- **颜色**：由 `CanvasText` 与 `Canvas` 两个系统颜色混出，`color-scheme: light dark`，不写死色值。
- **签名**：Release 照其他 target 手动签 Developer ID，但不写 `PROVISIONING_PROFILE_SPECIFIER`；沙盒与只读文件两项权限不需要描述文件授权。

## 影响

### 用户可见变化

Finder、桌面、打开与存储面板里，对 `.lrcx`（以及归在同一类型下的 `.lrc`）按空格，从通用图标变成排好版的歌词。App 自己的界面不变。

### 可发现性

装好并打开过一次 LyricsX 后默认生效。系统设置的扩展列表里显示为「LyricsX Quick Look」，可以关掉。

### 发布

App 里多一个扩展，和其他部分一起签名、公证。发布流程预计不用加描述文件与密钥（混合签名的情形要到发版前那次只构建的流程里确认，见前期调研），也没有新的隐私清单条目。

## 落地步骤

1. **搭骨架：扩展接进 App，能交回一页最简单的 HTML** —— 改动地图里标 1 的各行
   - 依赖：无
   - 行为：
     - 扩展支持的类型正好是 App 导出的歌词类型，并声明为数据式预览
     - 扩展声明的入口类在扩展的源码里存在
     - 扩展被打包进 App 的 `PlugIns`
     - 扩展只要沙盒与只读所选文件两项权限
   - 验收：在 `LyricsXPackage` 里 `swift test --filter QuickLookExtensionConfigurationTests` → 退出码 0；编译整个 App → 退出码 0，产物里有 `LyricsX-Debug.app/Contents/PlugIns/LyricsXQuickLook.appex`
   - 证据：`QuickLookExtensionConfigurationTests` 4 条通过；`swift-xcode-build build … --configuration Debug` 退出码 0，`PlugIns/` 里有 `LyricsXQuickLook.appex`。
2. **读懂歌词文件** —— 改动地图里标 2 的各行
   - 依赖：步骤 1
   - 行为：
     - 歌名、歌手、专辑取自文件的标签
     - 没有歌名标签时用文件名，不带扩展名
     - 每行带「分:秒」，超过一小时分钟继续累加，秒向下取整
     - 时间照文件里写的显示，不叠加偏移
     - 时间大得离谱或为负数的行不显示时间，也不崩溃
     - 用全角等别种数字写的时间照常认出，`[一:二]` 这种不算时间，都不崩溃
     - 逐字时间与注音标签不出现在内容里，写在歌词中间的逐字时间也去掉，`[3:16]` 这种留着
     - 译文跟着它翻译的那一行
     - 有几种译文时选覆盖行数最多的一种
     - 缺选中的译文、或它是空的时，用没标语言的译文
     - 连续空行只算一段间隔，首尾空行去掉
     - 没有时间标签的文本照原文逐行显示、不带时间
     - 空文件只有标题
     - Windows 换行的文件不多出空行
     - UTF-16、GB18030、Big5、Shift_JIS、EUC-KR、Windows-1252 编码的文件能读对（汉字极少的可能认错）
     - 坏了个别字的 UTF-8 文件仍按 UTF-8 读
     - 哪种编码都对不上的文件（字节 `FF 81 FF`）报错
     - 超过 1 MB 的文件报错，指向它的符号链接也一样
   - 验收：在 `LyricsXPackage` 里 `swift test --filter LyricsQuickLookTests` → 退出码 0；移动译文规则后 `swift test --filter LyricsAppCoreTests` → 退出码 0
   - 证据：`LyricsQuickLookTests` 共 38 条通过，`LyricsAppCoreTests` 63 条通过。会崩溃的时间标签先复现：修之前测试进程以 `LyricsPatternMatching.swift:113: Fatal error` 退出。
3. **排版成页面** —— 改动地图里标 3 的各行
   - 依赖：步骤 2
   - 行为：
     - 页面依次是歌名、歌手与专辑、各行歌词；每行依次是时间、歌词、译文
     - 歌词里的 HTML 标记显示成文字，控制字符去掉
     - 从右往左写的文字按自己的方向排
     - 没有歌手和专辑时不留空的副标题
     - 没有译文的行不留空的译文
     - 没有时间的文本不留时间列
     - 页面声明支持深色与浅色外观
   - 验收：在 `LyricsXPackage` 里 `swift test --filter LyricsQuickLookTests` → 退出码 0
   - 证据：同一次运行，`LyricsPreviewHTMLTests` 全部通过。

C1. **检查点：真实文件能预览** —— 依赖：步骤 1、2、3
   - 验收：在本机编出签名的 Debug 版并登记，用 `QLPreviewView` 打开带译文、无译文、超长行的真实文件，深浅外观各截图 → 看到排好版的歌词，时间与歌词对齐，长行在自己那一列内折行
   - 证据：扩展由系统加载，截图看到排好版的歌词：真实的带译文歌词深浅外观各一张；长行在自己那一列折行，`<b>` 显示成文字，希伯来文从右往左；全角数字的时间、GB18030 的 `.lrc`、没有时间的文本都显示正确。

4. **文档** —— 改动地图里标 4 的各行
   - 依赖：C1
   - 行为：无代码行为
   - 验收：索引里的链接都指得到文件 → 逐个检查存在
   - 证据：`Documentations/README.md` 与提案索引里新增的链接都指得到文件。

## 实测结果

- **包测试**：`swift test --filter "LyricsQuickLookTests|LyricsAppCoreTests|LyricsFoundationTests|LyricsWidgetSharedTests|LyricsSettingsTests"`，新增的 38 条全部通过。只有 `WidgetDataStoreTests` 在一次运行里失败，是两个测试共用一个文件的旧问题（见 `CLAUDE.md`），不并行时通过。
- **Release**：照发版的方式（`-project`、依赖取已发布的版本）编译通过，没有签名。
- **体积**：去掉符号后扩展的可执行文件 9.8 MB（两种架构），压缩后约 3.8 MB；App 主程序是 22 MB。推测大头是一起链接进来的歌词源服务，没有逐项量过，见「后续项」。
- **没做的验证**：没在 Finder 里亲手按空格，截图用的是内嵌系统 Quick Look 的测试窗口；没有签名归档真正的 App，混合签名留到发版前那次只构建的流程；没跑面板与菜单栏的界面探针，这次没改它们。

## 后续项

- **在 LyricsKit 里修掉全角数字时间的崩溃**：App 打开这样的文件仍会崩溃，等 LyricsKit 下一次发版时一起修。
- **给 LyricsKit 拆出 `LyricsCore` product**：扩展就不必链接歌词源服务，体积会更小。要先给 LyricsKit 发版，不值得为这次单独发。
- **更多旧编码**：俄文的 Windows-1251 等不在候选里，会显示成乱码。候选越多，系统越容易把中日文认错，等有人遇到再加。
- **跟随「显示语言」设置**：要先把这个设置经 App Group 传给扩展，扩展也就需要描述文件。有人提出需要时再做。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-24 | Created as Draft | 起因：`.lrcx` 在 Finder 里按空格只显示通用图标，看不到歌词。 |
| 2026-12-24 | 批准方式 | 用户同意按 `implement-feature` 流程直接做完；提案由 agent 起草，用户事前未审阅。 |
| 2026-12-24 | 可选工序 | 用了带验收、做小实验、走不通就停；没用几步同时做。 |
| 2026-12-24 | 选网页式预览，否掉视图式 | 两种都实测可行；内容是静态的，网页式能把逻辑全部放进可测的包里。 |
| 2026-12-24 | 审提案后补全 | 定下无时间文本里标签行照原文显示；写明编码只在候选里选、以转换结果判失败；补上数据式预览的声明与核对；给几条没有对应行为的规则补上行为。 |
| 2026-12-24 | 译文规则搬到 `LyricsTranslation` | 扩展不能链接 `LyricsAppCore`，抄一份会漂移。 |
| 2026-12-24 | 开始实现 | 从 `develop` 切功能分支。 |
| 2026-12-24 | 在扩展里挡住会让解析库崩溃的时间标签 | 预览会读到任何来历的 `.lrc`，全角数字的时间会让 LyricsKit 崩溃；在扩展里挡住就不用给 LyricsKit 发版。 |
| 2026-12-24 | 编码候选加上 Windows-1252 | 西班牙文、法文、德文的旧 `.lrc` 原先读成汉字或报错；加上后含汉字的文件仍全部认对。 |
| 2026-12-24 | 坏了个别字的 UTF-8 仍按 UTF-8 读 | 断在一个字中间的文件交给系统判断会整篇乱码；按坏字节的比例就能认出来。 |
| 2026-12-24 | 文件上限定为 1 MB | 歌词库里最大的文件约 230 KB，更大的多半不是歌词。 |
| 2026-12-24 | 实现完成 | 待用户看过后收尾。 |
| 2026-12-24 | Implemented | 编号 0040。配了实现说明 `QuickLookPreview.md`；没有新术语要登记，也不需要使用指南，README 的一条就够。 |
