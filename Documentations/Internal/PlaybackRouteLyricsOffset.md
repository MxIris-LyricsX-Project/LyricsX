# 按播放器与输出设备的歌词偏移

> 面向维护者。讲的是「为什么这么实现」，不是「实现了什么」——后者读代码更快。
> 提案：[0029 按播放器与输出设备设置歌词偏移](../Evolutions/0029-playback-route-lyrics-offset.md)。

## 一句话

歌词时间 = 播放进度 + 三层偏移之和：本曲偏移、「通用」页的全局偏移、当前
**播放路由**（正在播放的 App × 系统默认输出设备）的偏移。第三层存在 `PlaybackRouteLyricsOffsets`
这张表里，由 `PlaybackRouteLyricsOffsetController` 跟着播放器和输出设备切换，`Lyrics.adjustedOffset`
每次读都把它加进去，所以菜单栏、桌面歌词、HUD、Apple Music 面板、Touch Bar、小组件都不用各自改。

## 本曲偏移存在哪

歌词自带 `[offset:]` 的用它；用户在菜单或用快捷键调过的，以调的为准。调的值先记进偏好 `TrackLyricsOffsets`，
等歌词的来源真的存下它再删（`TrackLyricsOffsetCoordinator`，提案[记住每首歌的歌词偏移](../Evolutions/draft-track-lyrics-offsets.md)）：

- 能原地写回的来源（歌词库里的文件，以及开着写回开关时的同目录文件、「音乐」内嵌歌词），保存成功后就删。
- 不能写回的来源，一直留在表里。以前它只写进歌词库副本，而下次查找先读内嵌歌词和同目录文件，偏移就丢了。
- 按「曲目 ID + 来源」存，来源由行时间、文字、自带的偏移和所在位置认出：歌词换了就不再套用，同一首歌的几份来源各记各的。
  位置必须算进去：内嵌歌词和它的歌词库副本内容一模一样。文件只取文件名和文件夹名，搬动音乐资料库后偏移还在。
- 文件每次被写过（`LyricsSaveEvents`），指向新内容的旧记录就删掉，不管屏幕上是哪份歌词：搜索面板会替别的歌保存。
  超过 2000 条删到最近调过的 1800 条。
- 歌曲中途也会保存（译文到达、打开编辑器），这时文件的行时间已含偏移，屏幕上的歌词却还是旧时间。所以保存后来源按文件的
  新内容重新认，另记下「已进行时间的那部分」（`Source.offsetInLineTimes`）。沿用旧指纹的话，之后再调的偏移重新载入就找不到。

写进别的播放器也会读的地方时，本曲偏移移进每行时间，因为很多播放器不认 `[offset:]`；LyricsX 自己的歌词库仍写标签，
已存的翻译按行时间对应来源歌词。屏幕上的歌词始终保持原来的行时间。后两层只对这台 Mac 成立，从不写进歌词。

## 为什么要按「播放器 × 设备」，而不是按设备

播放器各自补偿输出延迟，而且补得不一样：

- QQ 音乐 11.11.1 在 `-[AudioPlayManager updateProgress:]` 里写死，输出的 transport 是 AirPlay（且设备
  UID 含 `-audio`）时把进度减 2.205 秒，蓝牙减 0.1 秒，从不读 CoreAudio 的 `kAudioDevicePropertyLatency`。
- 网易云音乐不补偿。

HomePod mini 2 当 Mac 扬声器时真实延迟几乎为零（1 代约 2 秒），于是同一台设备，QQ 音乐要修、网易云不用修。
按设备存一个值顾不过来，只能按组合存。

## 播放器怎么认

用 bundle ID，不用 `MusicPlayerName`：后者只有 Music、Spotify 等五个可脚本控制的播放器，QQ 音乐、网易云都不在里面。

- `MusicPlayers.Agent`（`Selected`、自动模式的 `NowPlaying`）只是转发，顺着 `designatedPlayer` 往下找。
- 脚本播放器取 `Scriptable.playerBundleID`。
- 系统级正在播放取 `SystemMedia.playerBundleID`（MusicPlayer 1.12.0 起）：来源 App 有宿主时取宿主，和
  `SystemMedia.name`、adapter 的白名单用的是同一个标识。它在 `currentTrack` 之前写入，所以订阅
  `currentTrackWillChange` 的一方拿到的已经是新曲目所在的 App。

QQ 音乐的 iOS 内嵌进程报的是 `com.tencent.QQMusic.D5Q73692VW` 这种带 Team ID 后缀的标识，不是外壳 App 的
`com.tencent.QQMusicMac`。存的就是 MediaRemote 报的那个；显示名和图标经 `NowPlayingApplication` 去掉后缀后解析。

## 设备怎么认：UID，AirPlay 例外

一般设备用 `kAudioDevicePropertyDeviceUID`。它跨重启不变，用户改了设备名也不变。

**AirPlay 不行。** 2026-11-15 在 macOS 27.2 上，HomePod 立体声对当输出时查到的情况：

- CoreAudio 里是一台名字只叫「AirPlay」的设备，UID 形如 `7534dad1-c133-456f-8c49-2139a77aa23e-1050365501503375-Audio`。
- `/Library/Preferences/Audio/com.apple.audio.SystemSettings.plist` 按 UID 记着每台出现过的设备。同一个前缀
  `7534dad1-…` 带着 7 个不同的数字后缀，前缀本身历史上出现过 16 种。也就是说，**每次连接都换一个 UID**。
- 没有 data source；`kAudioDevicePropertyModelUID` 就是 UID 本身；自定义属性（`appt`、`flus`、`voic`、`apsl`、
  `btpt`）都是原始数据，没有接收端的名字。
- HomePod 在 Bonjour（`_airplay._tcp`）里广播的 `gid`、`pi`、`psi` 都和 UID 的前缀对不上。

所以 `AudioOutputDevice.persistentIdentifier` 对 AirPlay 返回固定的 `transport.airplay`，所有 AirPlay 输出共用一个偏移。
按 UID 存的话，下次连上 HomePod 就找不回来了。QQ 音乐的补偿本来也不分是哪台 AirPlay 接收端，
「播放器 × AirPlay」正好对得上它。

要分清是哪台接收端（HomePod mini 1 与 mini 2、HomePod 与 Apple TV），得经私有框架取接收端的稳定身份，
例如 AVFoundation 的 `AVOutputContext` 或 MediaRemote 的输出设备。这次没有做。

**复查**：新系统上跑 `swift test --filter AudioOutputDeviceProbes`，它会打印默认输出设备和全部输出设备的 UID、名字、
transport 与 data source。要看 AirPlay，就在 HomePod 当输出时跑；要看 UID 换没换，就对比上面那份 plist 里同一前缀有几条。

## 已知局限

- 播放器绕过系统输出、自己选设备时（Music 自带的 AirPlay 菜单、Spotify Connect、Audirvana 独占设备），读到的仍是系统默认输出。
- QQ 音乐交给系统「正在播放」的进度有没有带上那 −2.205 秒还没查。这只决定 QQ 音乐 × AirPlay 要填多少，实测即知。
- 小组件只在它本来就会刷新的时候拿到新偏移。全局偏移也是这样，切设备时不额外刷新。

## 线程

`Lyrics.adjustedOffset` 在歌词显示队列、主线程和 Apple Music 面板的每一帧上都会被读，所以当前组合的偏移放在锁里，
任何线程都能读。其余状态（当前播放器、当前设备、整张表）只在主队列上改，设置表单在主队列上订阅它们。

偏移变了要让显示立刻跟上，不能等下一行：`LyricsPlaybackCoordinator`、桌面歌词、菜单栏原来只在全局偏移或本曲偏移变化时
重排当前行，现在把 `currentRouteOffsetDidChange` 并进同一个信号。切歌、换播放器、换输出设备、改表，
只要当前组合的偏移变了，它就发一次。

## 设置入口为什么是按钮而不是一行

当初旧设置窗口不滚动，「通用」页已是最高的一页（窗口 870 pt），13 寸 MacBook Air 最多放得下约 876 pt，再加一行就会超出屏幕，
所以「Per Player & Output…」按钮放在全局偏移输入框的右边。[0006](../Evolutions/0006-swiftui-settings.md) 换成可滚动的
SwiftUI 设置窗口后高度不再是限制，按钮仍留在同一行（`GeneralSettingsPage` 的「Global offset (ms):」那一行）：两者改的是同一种偏移，
放在一起最好找。表本身是 `PlaybackRouteLyricsOffsetsSheet`，见[设置窗口](SettingsWindow.md)。
