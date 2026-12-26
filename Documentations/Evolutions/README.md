# LyricsX 提案索引

- **项目类型**: App（macOS 菜单栏应用）

提案的「影响」一节关注用户可见变化、可发现性、数据与配置兼容、平台与最低版本、发布流程，不涉及 ABI。

**提案未被批准（状态置为 `Accepted`）前不得开始写实现代码。** 被否的提案保留不删 —— 它是「当初为什么
没这么做」的唯一记录。

| # | 标题 | 状态 |
|---|------|------|
| [0001](0001-next-lyrics-candidate.md) | 切换到下一条歌词候选 | Implemented |
| [0002](0002-always-ignore-cached-lyrics.md) | 总是忽略歌词库缓存 | Implemented |
| [0003](0003-source-ordering-modes.md) | 歌词源排序模式：分数优先，同分再看源 | Implemented |
| [0004](0004-user-picked-lyrics-exemption.md) | 手动应用过的歌词豁免于「忽略已保存的歌词」 | Implemented |
| [0005](0005-keyboard-shortcuts-library-swap.md) | 快捷键库从 MASShortcut 换成 KeyboardShortcuts | Implemented |
| [0006](0006-swiftui-settings.md) | 设置界面迁移到 SwiftUI | Implemented |
| [0007](0007-apple-music-lyrics-animation-parity.md) | 对齐 Apple Music 26.6 歌词动画 | Implemented |
| [0008](0008-apple-music-metal-gradient.md) | 自绘 Metal 歌词渐变背景 | Implemented |
| [0009](0009-apple-music-line-cascade-parity.md) | 行间 cascade 对齐 Apple Music 26.6 并修复全屏掉帧 | Implemented |
| [0010](0010-apple-music-now-playing-backdrop.md) | 歌词面板背景改按 Music 26「正在播放」的 MediaCoreUI 管线重做 | Implemented |
| [0011](0011-apple-music-syllable-lift.md) | 行内抬高改成 Music 26.6 的逐音节软弹簧 | Implemented |
| [0012](0012-inline-tag-syllable-lift.md) | 行内标签歌词也走 Music 26.6 的逐音节抬高 | Implemented |
| [0013](0013-now-playing-lyrics-sizing-parity.md) | 歌词面板的字号、行距、锚点与边缘渐隐改按 Music 26.6「正在播放」模式 | Implemented |
| [0014](0014-panel-full-screen-titlebar.md) | 歌词面板全屏时收起标题栏，pin 按钮改挂标题栏视图 | Implemented |
| [0015](0015-high-resolution-panel-artwork.md) | 歌词面板封面改用联网取到的高清图 | Implemented |
| [0016](0016-lsuielement-tradeoff.md) | 重新评估 LSUIElement：这个应用还算不算纯菜单栏应用 | Draft |
| [0017](0017-menu-bar-lyrics-without-text-field.md) | 菜单栏歌词改为自绘，不再用 NSTextField | Implemented |
| [0018](0018-lab-apple-music-group.md) | 实验室页的 Apple Music 设置归入一组并补齐翻译 | Implemented |
| [0019](0019-widget-single-configuration.md) | 小组件统一成一种配置，显示翻译跟随「双语歌词」设置 | Implemented |
| [0020](0020-ai-lyrics-translation.md) | 实验室：用 OpenAI 兼容端点翻译歌词 | Implemented |
| [0021](0021-system-lyrics-translation.md) | 实验室：用系统翻译（Translation 框架）翻译歌词 | Implemented |
| [0022](0022-panel-playback-slider.md) | 歌词面板进度条换成 AppKitPlus 的 NSPlaybackSlider | Implemented |
| [0023](0023-panel-slider-from-uifoundation.md) | 歌词面板进度条改用 UIFoundation 的 PlaybackSlider，移除 AppKitPlus | Implemented |
| [0024](0024-apple-music-line-interaction-parity.md) | 歌词面板的悬停与按下反馈、非当前行亮度和翻译样式对齐 Music 26.6 | Implemented |
| [0025](0025-menu-bar-hide-lyrics-when-paused.md) | 菜单栏歌词的暂停隐藏改用独立开关 | Implemented |
| [0026](0026-apple-music-syllable-sweep.md) | 行内扫光改按 Music 26.6 的逐音节线性推进 | Implemented |
| [0027](0027-menu-bar-karaoke-progress.md) | 菜单栏歌词的卡拉OK进度 | Implemented |
| [0028](0028-netease-panel-artwork.md) | 网易云的歌在歌词面板上也换上高清封面 | Implemented |
| [0029](0029-playback-route-lyrics-offset.md) | 按播放器与输出设备设置歌词偏移 | Implemented |
| [0030](0030-apple-music-token-status.md) | 实验室页显示 Apple Music token 是否有效 | Implemented |
| [0031](0031-lyrics-source-switches.md) | 歌词源可以单独关掉 | Implemented |
| [0032](0032-search-panel-synced-preview.md) | 搜索歌词面板：底部改成跟着播放走的歌词预览，搜索框跟着切歌 | Implemented |
| [0033](0033-player-lyrics-source-bonus.md) | 歌词来源和正在播放的 App 是同一家时加分 | Implemented |
| [0034](0034-regex-builder-lyrics-patterns.md) | LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到 macOS 14 | Implemented |
| [0035](0035-search-panel-redesign.md) | 搜索歌词面板改版：双栏与精修两种布局，可切换比较 | Implemented |
| [0036](0036-settings-persistent-storage.md) | 设置存储迁到 UIFoundation 的 PersistentSettings | Implemented |
| [0037](0037-menu-bar-lyrics-layer-rendering.md) | 菜单栏歌词改为纯 CALayer 渲染并简化状态栏视图树 | Implemented |
| [draft](draft-split-lyricsx-foundation.md) | 拆分 LyricsXFoundation，包里的模块统一以 Lyrics 开头 | In Progress |
| [0038](0038-modularize-lyrics-app-core.md) | 拆出 LyricsUtilities 与 LyricsAppCore，分解 AppController 并收口核心依赖 | Implemented |
| [0039](0039-track-lyrics-offsets.md) | 记住每首歌的歌词偏移，并写进其他播放器读得到的时间里 | Implemented |
| [0040](0040-lrcx-quick-look.md) | 在 Finder 里按空格预览 LRCX 歌词 | Implemented |
| [draft](draft-panel-parity-music-27.md) | 歌词面板对齐 macOS 27.2 的 Music：全屏字号、逐字放大、悬停与背景色调 | In Progress |
