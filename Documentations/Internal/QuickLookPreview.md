# LRCX 的 Quick Look 预览

在 Finder 里选中 `.lrcx` 按空格，看到的歌词由扩展 `LyricsXQuickLook` 提供。这份说明记录从代码里看不出来的取舍，以及改完怎么
检查。来龙去脉见提案 [0040 在 Finder 里按空格预览 LRCX 歌词](../Evolutions/0040-lrcx-quick-look.md)。

## 怎么搭的

扩展里只有一个类 `LyricsPreviewProvider`，它把文件交给包模块 `LyricsQuickLook`，再把得到的 HTML 交回系统。

- `LyricsPreviewDocument` 是「显示什么」：标题、歌手、专辑、各行。
- `LyricsPreviewDocument+File.swift` 读文件：大小上限、文字编码、Finder 里显示的文件名。
- `LyricsPreviewDocument+HTML.swift` 是「怎么画」：整页 HTML 与样式。

改动都应该落在包里，扩展本身没有测试 target。

## 关键取舍

### 交回网页，不交回视图

Quick Look 的扩展可以交回一个视图控制器，也可以交回一份数据由系统显示。歌词预览是静态的，交回 HTML 之后，从文件到画面全是纯函数，
`swift test` 就能测完。深浅外观、滚动、缩放都由系统负责，页面只要用系统颜色（`CanvasText`、`Canvas`）和
`color-scheme: light dark`。

页面写成合法的 XML，测试用 `XMLDocument` 把它读回来检查。改模板时，空元素要写成 `<meta …/>`，样式里不能出现 `<` 和 `&`；歌词里的
控制字符在转义时去掉，它们在 XML 里不合法。

### 系统按完全相同的类型找扩展

App 导出的 `org.lyricsx.lrcx` 虽然遵循 `public.text`，系统自带的文本预览和支持 `public.text` 的第三方扩展都不会接手它，所以没有这个
扩展时只有一个通用图标。扩展的 `QLSupportedContentTypes` 必须和 App 导出的标识符一字不差，`QuickLookExtensionConfigurationTests`
守着这一条。`.lrc` 与 `.lrcx` 同属一个类型，一并支持；别的 App 把 `.lrc` 声明成自己的类型时，那些 `.lrc` 就不归这个扩展。

### Release 不用描述文件

扩展只有沙盒和「只读用户所选文件」两项权限，任何 Developer ID 签名都可以带，所以 `LyricsXQuickLook-Release.xcconfig` 没有
`PROVISIONING_PROFILE_SPECIFIER`，`ExportOptions.plist` 和 `release.yml` 里也没有它。以后加 App Group 这类要授权的权限，三处都要补上，
否则别的 Mac 会拒绝加载扩展，而本机看不出来。

### 文件是不可信的输入

用户可能对任何下载来的 `.lrc` 按空格，所以解析之前先挡掉几种会出事的情况：

- **别种文字的数字**：LyricsKit 找时间标签时认任何文字的数字，读数值时只认 ASCII，遇到 `[１:00]` 会直接崩溃。扩展先把行首时间标签里的
  数字换成 ASCII；`[一:二]` 这种不是数字的，去掉标签，不当时间。
- **过大的文件**：超过 1 MB 就报错，符号链接按它指向的文件算。两千多首歌的歌词库里，最大的文件约 230 KB。
- **离谱的时间**：负数或大到放不下的时间，那一行不显示时间。

### 和 App 显示的内容有哪些不同

- 译文照 App 的默认规则选覆盖行数最多的语言（`Lyrics.bestCoveringTranslationLanguage()`，两边共用）。App 里另设的「显示语言」、过滤词、
  歌词偏移都不生效：扩展在沙盒里读不到 App 的设置。
- 时间是文件里写的时间，不叠加 `[offset:]`。
- LyricsKit 不当歌词的内容，这里同样不显示，例如整行用方括号括起来的 `[00:07.648][本作品……]`，和 `】` 之后的文字。

### 旧编码靠系统判断

先看是不是坏了一点的 UTF-8：下载时断在一个字中间的文件已经不是合法的 UTF-8，交给系统会整篇读成别的文字。坏字节比正常的非 ASCII 字符少，
就仍按 UTF-8 读，坏掉的字显示成 `�`。拿歌词库试过，转成六种旧编码的两千多份没有一份被误认；560 份截断的文件认出 557 份。

不是 UTF-8 的文件，由系统在 UTF-16（带 BOM）、GB18030、Big5、Shift_JIS、EUC-KR 和西欧的 Windows-1252 里判断。

候选里有 Windows-1252 时，个别中日文文件系统反而一个都选不出，所以选不出时去掉它再问一次。拿歌词库里的 560 份歌词转成 GB18030 试过，
含汉字的 551 份全部认对，认错的 7 份都是一个汉字也没有的英文歌词。只有零星几个汉字的 Big5 文件会认错。候选之外的编码读不对，也多半不报错，例如俄文的 Windows-1251 会显示成乱码。

## 怎么检查

自动测试（不到一秒）：

```bash
cd LyricsXPackage && swift test --filter LyricsQuickLookTests
```

页面的样子要实机看，深色和浅色各看一次：

1. 编出 `LyricsX-Debug.app` 并运行一次，系统才会登记扩展。
2. 在 Finder 里选中歌词文件按空格。至少看：有译文的、没有译文的、行很长的、没有时间的。

**同一台 Mac 上有几份 LyricsX 时，先确认系统用的是哪一份**：

```bash
pluginkit -mAvv -i com.JH.LyricsX.QuickLook    # Release
pluginkit -mAvv -i dev.JH.LyricsX.QuickLook    # Debug
```

Debug 与正式版的扩展支持同一个类型，两份都在时由系统挑一份。只想看其中一份，就把另一份设为忽略，看完用 `-e default` 还原：

```bash
pluginkit -e ignore -i com.JH.LyricsX.QuickLook
pluginkit -e default -i com.JH.LyricsX.QuickLook
```
