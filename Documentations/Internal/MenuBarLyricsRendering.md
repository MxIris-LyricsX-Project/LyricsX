# 菜单栏歌词的绘制：实现说明

> 配套提案见 [菜单栏歌词改为自绘，不再用 NSTextField](../Evolutions/0017-menu-bar-lyrics-without-text-field.md)、
> [菜单栏歌词的卡拉OK进度](../Evolutions/0027-menu-bar-karaoke-progress.md) 与
> [菜单栏歌词改为纯 CALayer 渲染并简化状态栏视图树](../Evolutions/0037-menu-bar-lyrics-layer-rendering.md)。
> 本文记录**实际落地的实现**、为什么这样做，以及已知降级。面向维护者。

## 背景与目标

macOS 26 起，`NSSceneStatusItem` 在启用 Control Center 管线后采用**双轨呈现**：`NSStatusItemHost` 为每个条目维护 1 个实时
`primaryPresentation`（直接经 FrontBoard `FBScene` + `CAContext` / `CALayerHost` 由 WindowServer GPU 合成 App 的
`NSStatusBarWindow.contentView` 图层树）和 2 个后台静态[截图副本（replicant）](../Glossary.md#截图副本replicant)
（`ActiveSnapshot` / `InactiveSnapshot`，用于非活跃屏幕与过渡态）。本机 macOS 27.2 上，LyricsX 的状态栏窗口号是 2³²，
不在 WindowServer 的传统窗口列表里，但其图层树在活跃屏幕上由 GPU 直接实时合成。

早期版本曾误以为菜单栏本身全靠静态副本显示，而 `NSStatusBarWindow` 只要收到子视图的 `NSViewNeedsDisplayInRectNotification`
或几何变化通知就会调度 `-[NSStatusItem _updateReplicantsUnlessMenuIsTracking:]` 重绘全部后台副本：

1. **静止时的循环（0017 解决）**：MarqueeLabel 里的 `NSTextField` 会对副本截图时的外观翻转做出反应、把条目重新标脏，
   导致 1.9.0 什么都不播也稳定占 ~49% CPU（每秒 ~300 次截图）。
2. **播放时的副本截图风暴（本次解决）**：0017 / 0027 虽去掉了 `NSTextField`，但每帧滚动或推进卡拉OK进度时仍写入
   `needsDisplay = true`，每帧强行触发 2 次后台副本 `cacheDisplayInRect:toBitmapImageRep:`、4 次外观翻转、4 次
   `layoutSubtreeIfNeeded` 和 2 次半径 5.0 的 CPU 阴影模糊（`_NSCreateStatusItemShadowImage`），导致播放时 LyricsX
   占 25%–51% CPU、WindowServer 占 ~45% CPU，拖慢系统全局动画。

目标是：在保持外观逐像素一致和完整 **60 fps** 流畅度的前提下，消除播放期间的逐帧副本重绘与状态栏 Auto Layout 重排，
让静止为零开销、播放期间压至 ~1% CPU。

## 关键设计决策

### 不能用 `NSTextField`，调它的属性也没用

每次截图，AppKit 都会把条目的外观从实时外观（本机是 `VibrantDark`）切到截图外观（`DarkAqua`）、画完再切回。
条目里的 `NSTextField` 对这次切换的反应是把条目重新标脏，于是又安排下一次截图，形成每秒约 300 轮的循环；
同一条目里的按钮、图片也被一并重画，所以带三个播放按钮时是每秒约 1,200 次重画。

这个循环是**间歇性**的：同一个配置，有的启动会进入，有的不会，探针里大约 30–60% 的启动会进入。
一旦进入就不再退出——本机装着的 1.9.0 运行 24.7 小时累计用掉 11.9 小时 CPU，全程平均 48%（`ps -o etime,time`）；MarqueeLabel 滚动途中也会掉进去。

试过的规避都无效：`drawsBackground = false`、`NSTextField(labelWithString:)` 式配置，照样间歇进入循环。
旁边有没有按钮也不是条件，单独一个文字框也会进入。

而「`NSControl` 子类 + `cellClass` 返回 `NSTextFieldCell`」——也就是 `NSTextField` 去掉它自己额外加的那些行为——
**不会**进入循环：无论走 `NSControl` 默认的绘制还是自己在文字框位置画 cell、旁边有没有播放按钮，24 次启动全部为 0。
所以循环来自 `NSTextField` 这个类本身，不是 `NSControl` 把事件转给 cell 造成的（那是之前的猜测，已证伪）。
**不要因为某次启动没进入循环，就认为某个配置把它修好了**，这正是探针要跑多次启动的原因。

### 用 `NSTextFieldCell` 画字，而不是更「快」的写法

截图是 `cacheDisplay(in:to:)` 渲染出来的位图，两种画法截出来的字节一样，菜单栏上就一样。探针逐像素比较的结果：

| 画法 | 与 `NSTextField` 截图一致的张数（共 32） | 问题 |
|---|---|---|
| 复制 `NSTextField` 的 cell 来画 | 32 | — |
| `NSAttributedString` 画进 cell 的 title rect | 0 | 每句约 1,500 个像素不同，整句偏移 |
| PR 198：白字遮罩、填 `labelColor` | 0 | 位置不同；**彩色 emoji 变成单色剪影** |

`MenuBarMarqueeLabel` 本身是 `NSControl` 子类，`cellClass` 返回 `MenuBarMarqueeLabelCell`（`NSTextFieldCell` 的子类）——
这是 AppKit 里「由 cell 绘制的视图」的惯用写法，`NSTextField` 本身就是这样构成的。cell 由控件自己创建、持有，
文字走 `NSControl` 标准的 `stringValue`。全部配置都在 cell 的 `init(textCell:)` 里：按 `MLMarqueeLabel` 的
`-initWithFrame:` 逐项设置，再补上 `NSTextField(frame:)` 留下的那一项——背景是要画的（`drawsBackground = true`），
只是颜色为透明。`NSControl` 经 `init()` 创建 cell，`NSTextFieldCell` 会把它转到 `init(textCell:)`；
要是配置没跑到，cell 会画出边框和白底，截图比对立刻失败。控件本身是 183 × 24 的裁剪框（`clipsToBounds = true`），
现已改为 `wantsUpdateLayer = true` 的纯 `CALayer` 子图层呈现，不再覆盖 `draw(_:)`：位图仍由 `MenuBarMarqueeLabelCell`
离屏渲染并缓存，再交给内部子图层显示与裁切。
探针里「只画 cell 的视图」从来没有进入过循环，证明问题出在 `NSTextField` 这个视图，不在画字这件事。

两处细节决定了能不能逐像素一致：

- **尺寸**：`sizeToFit` 给出的是把 `cellSize` 向外取整到设备像素（Retina 上 0.5 pt）的结果，所以这里用
  `backingAlignedRect(_:options: .alignAllEdgesOutward)`。窄半个点，句子会被截断；宽半个点，会多露出一截溢出的字形。
- **裁剪**：行尾的彩色 emoji 会溢出文字框。**在运行中的 App 里**，文字框的图层会把溢出部分裁到自己的边框为止，
  所以缓存位图就按文字框大小来画，不留白。
  注意：同样的比对放在测试进程里跑时，`NSTextField` 不裁剪溢出部分，曾经误导出「四周留 7 pt」的做法。
  这正是截图比对也必须放进探针宿主（真正的 App 进程）里跑的原因之一。

这个 cell 和 `NSTextField` 自己的 cell 仍有一处不同：`NSTextField(frame:)` 把 cell 的换行策略
（`lineBreakStrategy`）设成了空集，而这个属性只在 `NSTextField` 上公开，这里的 cell 保持 `.standard`。
它影响的是多行折行，单行歌词的截图里看不出差别（32/32 一致）。

- **纵向基线对齐**：原 `MarqueeLabel` 在 24 pt 非翻转框里对 `(24 - 17) / 2 = 3.5` 用 `.rounded(.up)` 取成 `4.0 pt`，
  使文字比 AppKit `-[NSStatusBarButtonCell titleRectForBounds:]` 对 >13 pt 字体规定的基线（24 pt 框顶下 `17.0 pt`，30 pt 菜单栏第 40 px）
  偏高 0.5 pt（1 px）。现改为按设备像素向下取整居中（`(((bounds.height - fieldSize.height) * 0.5) * scale).rounded(.down) / scale`，
  Retina 下精确为 `3.5 pt`），既保持整设备像素零重采样，又精准贴齐系统菜单栏基线。

### 位图按外观分别缓存

因为每次截图都会把外观切走再切回，一个视图每张截图要按两种外观各画一次。只缓存一份位图的话，
每次切换都会重新渲染，和直接画 cell 没有区别。按外观（以及缩放、色彩空间）分别缓存后，每次绘制都只是一次拷贝。

色彩空间取**窗口的**，不向绘制用的 context 要。探针实测，一个条目每张截图的几次绘制里，只有画进截图本身的那一次是
bitmap context，色彩空间就是窗口的；其余几次画进 display list。`CGContext.colorSpace` 其实是
`CGBitmapContextGetColorSpace`，在 display list 上每调一次都会记一条
「CGBitmapContextGetColorSpace: invalid context」错误日志并返回 nil。早先的写法就是这样，滚动时每秒几条，
卡拉OK进度推进时每秒几百条：调试版跑半小时往 Xcode 控制台写了约 180 MB，App 退出后 Xcode 还要花不少时间渲染这些积压。
`StatusItemDrawingErrorProbes` 守着这一点：它在真实条目里推进卡拉OK进度，断言宿主自己的日志里没有 CoreGraphics 错误。

### 为什么改用纯 `CALayer` 子图层能消除 97% 播放开销

逆向 AppKit 27.2（Build 26B123）与 MenuBarAgent（Build 26B131）确认了两件事：

1. **活跃屏幕显示的是实时 `CAContext`，不是静态副本**：`NSStatusItemVariantPresentationView` 在活跃屏幕上的
   `displayMode == 2`，直接合成 `NSStatusBarWindow.contentView` 的实时 `CALayer` 树。2 个静态副本只用于非活跃屏幕与过渡态。
2. **`NSStatusBarWindow` 不监听 `CALayer` 变化**：`-[NSStatusBarWindow _viewAttaching:]` 仅向子视图注册了
   `NSViewNeedsDisplayInRectNotification` 和 `NSViewGeometryInWindowDidChangeNotification`。

因此 `MenuBarMarqueeLabel` 启用 `wantsUpdateLayer = true`、`layerContentsRedrawPolicy = .onSetNeedsDisplay`、
`clipsToBounds = true`，覆写 `intrinsicContentSize` 返回 `(NSView.noIntrinsicMetric, NSView.noIntrinsicMetric)`，
并在内部维护 5 个关闭隐式 `actions`、使用 `.nearest` 滤波、关闭边缘抗锯齿的被动 `CALayer`：

- `textContainerLayer`（锚点 `(0, 0)`，`position = textFrame.origin`）：负责水平滚动。
- `sungClipLayer`（`masksToBounds = true`，锚点 `(0, 0)`，`bounds = (0, 0, sungWidth, height)`）→ `sungImageLayer`（已唱位图）。
- `unsungClipLayer`（`masksToBounds = true`，锚点 `(1, 0)`，`position = (width, 0)`，`bounds = (sungWidth, 0, width - sungWidth, height)`）→ `unsungImageLayer`（原色位图）。

由此把更新分成两条清晰边界：

- **高频 60 Hz 动画**（`scrollPosition` / `sungWidth` 推进）：在 `CATransaction.setDisableActions(true)` 内仅改子图层
  `position`/`bounds`/`isHidden`（首次进入已唱态时懒加载已唱位图），**绝不置位 `needsDisplay = true`**。活跃屏幕经
  `CAContext` 由 GPU 以 60 fps 实时合成，后台副本零唤醒，CPU 从 ~44% 直降至 ~1%。
- **低频内容/状态变化**（`setStringValue` 换新行、`discardSungBitmaps` 换进度色、`setFrameSize`、`viewDidChangeBackingProperties`、
  从播放切入暂停且已有位移或进度、以及关掉卡拉OK进度）：更新子图层内容与几何并置一次 `needsDisplay = true`，让后台非活跃屏幕的静态副本保持同步。
- **外观切换（`viewDidChangeEffectiveAppearance()`）**：静默按最新 `effectiveAppearance` 切子图层 `contents`，**绝不置 `needsDisplay = true`**，
  避免副本截图翻转外观时陷入无限循环。

### 状态栏视图树与固定长度（`MenuBarLyricsContentView`）

实机采样还发现：即使播放控制按钮开关处于关闭状态，旧实现放在 `HStackView` 里用 `isHidden = true` 隐藏的三个
`MenuBarControlButton` 仍留在 `_subviews` 中（`-[NSStackView _removesDetachedViewsFromSubviews]` 默认返回 `NO`），
每次外观翻转都会被 `-[NSView _viewDidChangeAppearance:]` 递归唤醒，触发 `NSButtonAppearanceBasedVisualProvider.layout`
与 Auto Layout 重排（占采样墙钟 26.8%）。此外 `NSStatusItem.variableLength` 会把状态栏宽度约束优先级从 `750` 降至 `501`，
而 `didActivateApplicationNotification` 每次切 App 都会重调 `layoutSubtreeIfNeeded()` 并重设 `button.frame`。

现在 `MenuBarLyricsController` 改用 `LyricsUI` 中的手算容器 `MenuBarLyricsContentView`：

- 不使用 `HStackView` 或 SnapKit/Auto Layout 约束，在 `layout()` 中直接将歌词（183 × 24）和三个播放按钮（各 24 × 24，
  间隔 6 pt / 4 pt）按 `bounds.height` 垂直居中摆好（兼容 22 pt 外部屏与 37 pt 刘海屏）。
- `showsControls == false` 时对三个按钮真正执行 `removeFromSuperview()`，彻底移出视图树；开启时再挂回。
- 覆写 `hitTest(_:)`：仅对挂载中的播放按钮返回命中，歌词区与间隙返回 `nil` 直接穿透给 `NSStatusBarButton`，保证合并模式下点击开菜单和 `Cmd` 拖拽行为与原生按钮一致。
- 状态栏条目使用固定正数长度（183 pt 或 269 pt），仅在长度、按钮显示状态或挂载状态实际变化时才更新 `lyricStatusItem.length` 与视图树，切换 App 时零额外开销。

### 帧率：跟随屏幕，上限 60

最初定的是 30 fps（带按钮时约 40% CPU），被否掉了：**「30帧太卡了」**。要还原的是 MarqueeLabel 的流畅度，实测它在
60 Hz 屏上由 `animator().frame` 每帧把文字框挪**整 1 pt**、每秒约 60 次。

所以移动阶段改由屏幕的 `CADisplayLink`（`NSScreen.displayLink(target:selector:)`）逐帧驱动，与刷新同步，
上限 60 fps：60 Hz 屏上与 MarqueeLabel 一致；ProMotion 屏上不跟到 120，否则开销再翻一倍，换来的差别很难看出。

上限做成了隐藏偏好 `MenuBarLyricsScrollFramesPerSecond`（`Int`，0 或不设 = 60；高于屏幕刷新率就等于跟随屏幕），
`MenuBarLyricsController` 在运行时订阅它，`defaults write` 下一帧即生效，供肉眼对比流畅度和 CPU：

```bash
defaults write dev.JH.LyricsX MenuBarLyricsScrollFramesPerSecond -int 30    # Debug 构建；Release 是 com.JH.LyricsX
defaults delete dev.JH.LyricsX MenuBarLyricsScrollFramesPerSecond           # 回到默认 60
```

### 位置对齐设备像素，不用小数坐标

试过让位置带小数、贴图时插值，想比 MarqueeLabel 更顺。结果每次贴图都变成软件插值重采样，乘以每帧 6 次，
只有歌词时 60 fps 从 35% 涨到 43% CPU；而 MarqueeLabel 自己也是整数位置，并不更顺。
现在位置对齐到设备像素（Retina 上 0.5 pt，比 MarqueeLabel 的 1 pt 还细），每次绘制都是纯拷贝。

### 只在 macOS 26 及以上启用

循环只出现在截图副本路径上。更早的系统没有这个问题的报告，而且本机无法验证旧系统上 vibrancy
（菜单栏的毛玻璃混合）下的观感，因此保持 MarqueeLabel 不变。

所以 `MenuBarMarqueeLabel` 整个类标为 `@available(macOS 26, *)`，内部不再做任何版本判断，直接用 `CADisplayLink`。
App 的最低系统是 12，控制器里仍要有一处 `#available`；为了只留这一处，两种视图都遵循控制器里的私有协议
`MenuBarLyricsMarquee`（`MarqueeLabel` 对「暂停」和「帧率上限」两项是空实现，它本来就不支持）。

### 探针必须以真实 App 的身份运行

这是写探针时踩出来的，三个条件缺一不可，缺了任何一个，状态栏条目都会悄悄退回旧的「自己窗口直接显示」路径，
什么都复现不出来：

1. **测试不能在主线程任务里嵌套跑 run loop。** 菜单栏场景的建立要靠主队列回调，嵌套 run loop 期间主队列不会排空。
   测试里要用 `await` 让出主线程。
2. **进程要有 bundle identifier。** 测试进程（`swiftpm-testing-helper`）没有。
3. **要经 LaunchServices 启动。** 由测试进程直接 exec 出来的子进程，即使有 bundle 也不行。

所以 `StatusItemProbeHostLauncher` 把 `StatusItemProbeHost` 可执行文件拷进一个临时 `.app`，写 `Info.plist`、
ad-hoc 签名，再用 `open -n -W` 启动；宿主把测量结果写成 JSON 报告。判断走对了路径的依据是报告里
状态栏窗口号为 2³²、窗口不在屏幕上。

不需要状态栏条目的截图比对也在宿主里跑，测试进程本身完全不碰 AppKit，原因有两个：

- 测试进程里的 `NSTextField` 不裁剪溢出的字形，和真正的 App 不一样（见上文「裁剪」）。
- macOS 27.2 beta 上，从终端启动、又开过窗口的测试进程会在 Dock 留下一个退出后也不消失的终端图标，每跑一次多一个。

### 什么时候显示占位文字

菜单栏这一行由 `MenuBarLyricsLinePolicy` 决定显示什么：当前行、占位文字「LyricsX」（启动后还没有歌词时就是它），
或者保持不变。

- **没有歌词，显示占位文字。** 换歌时 `LyricsPlaybackCoordinator` 先把歌词清空，所以新歌的前奏、找不到歌词的歌都是占位文字。
  原来这里什么也不做，菜单栏一直停在上一首的最后一句：上游会清空，2024 年 9 月改用占位文字时清空那一行被注释掉了。
- **开着「暂停时隐藏菜单栏歌词」时暂停，显示占位文字。** 这个开关在设置的「菜单栏」页，字段是 `menuBar.menuBarHidesLyricsWhenPaused`，
  默认关，所以默认暂停时菜单栏保留当前那一句。暂停本身既不换歌词也不换行，所以控制器还跟着播放状态和这个设置的变化
  重新判断，继续播放时换回当前行。
- **菜单栏不看桌面歌词的「隐藏歌词：暂停播放时」。** 1.9.0-rc.2 曾让菜单栏也跟着这个设置走，可它放在桌面歌词的选项卡里、
  默认开着，结果没碰过设置的人每次暂停都只看到「LyricsX」。所以菜单栏改用自己的开关，桌面歌词那个设置回到只管桌面歌词。
- **有歌词但没有行号，保持不变。** 每次换下屏幕上的歌词（翻译到了、换了一条候选），`LyricsPlaybackCoordinator` 都先把行号清空、
  马上再设回来；这时换成占位文字会闪一下，当前行还会从头滚。新歌开头本来就已经是占位文字，所以不受影响。代价是
  同一首歌里往回拖到第一行之前，菜单栏还停在拖动前那一行，直到唱到第一行。
- 行号超出歌词的行数时也保持不变，不去读那一行。

### 卡拉OK进度

设置「菜单栏」页的「Show karaoke progress in menu bar lyrics」（字段 `menuBar.menuBarKaraokeProgressEnabled`，默认关）打开后，
有逐字时间标签的行把已唱的部分画成系统强调色，未唱的部分照旧。只有行时间的歌词没有进度，和桌面歌词一样。

- **颜色**：勾选框下面那一行可以另选颜色（`Settings.json` 的 `menuBar.menuBarKaraokeProgressColor`，`ArchivedColor?`，
  包着 keyed archive 的 `NSColor`），「Use Accent Color」把它写成 `nil`、回到强调色。`nil` 就是强调色，所以这个字段默认是 `nil`：
  给一个固定颜色就跟不上系统设置了。
  设置页上是一个 `ColorPicker`，经 `Binding<ArchivedColor?>.color(fallback:)` 读写：没选颜色时显示强调色，
  取色器写回的若仍是强调色就不存，否则颜色面板一开就会把动态的强调色固定成当时的颜色（`MenuBarKaraokeProgressPolicy`
  决定这一行哪些控件可用，见[设置窗口](SettingsWindow.md)）。

- **进度怎么算**：`LyricsPolicies` 的 `KaraokeLineTiming` 从行的 `attachments.timetag` 算出某一时刻已唱了几个字符：
  一个标签表示那个字符从这一刻开始唱，两个标签之间按时间线性增长，第一个之前、最后一个之后保持不动；
  行有时长时在行末补一个「全部唱完」的关键帧。这和桌面歌词的进度动画读标签的方式一致。
- **怎么画**：在原有的按外观缓存的位图之外，再按外观缓存一张强调色版本，由 cell 的副本画出、只换了文字色。
  两张位图分别挂在 `sungImageLayer` 与 `unsungImageLayer` 上，分别由 `sungClipLayer` 与 `unsungClipLayer`
  在设备像素对齐的接缝处裁切，使用 `.nearest` 滤波，没有哪个像素是两张位图混出来的。还没唱到第一个字时隐藏 `sungClipLayer`，
  和关掉开关时逐像素一致。系统强调色一变（`NSColor.systemColorsDidChangeNotification`）、或者换了颜色（`sungTextColor`），
  就清掉已唱位图的缓存并刷新一次静态副本。
- **字符在哪**：用 Core Text 按 cell 的属性字符串排成一行，再加上 cell 的文字内边距 2 pt
  （`MenuBarMarqueeLabelCell.horizontalTextPadding`，`cellSize` 比文字宽 4 pt 就是这两边的内边距）。
  探针拿它和截图里的墨迹比：内边距写成 4 时两头都偏 2.2 pt、探针变红；写成 2 时偏差约 0.25 pt。
  只要 Core Text 排出了一段从右到左的 run（从右到左的文字、混排），这一行就不记位置，也就不显示进度。判断看 run 的方向，
  不看位置是否递增：英文里夹一个希伯来字母时，位置照样递增，只是那个字母的宽度被并进了它前面的空格。
- **一份位图缓存**：原样的和强调色的位图放在同一个字典里，key 里多一位「是否已唱」，换行时一起清，强调色变化时只清已唱的。
- **怎么走**：控制器每次给的是「此刻的歌词时间」（播放位置加上歌词偏移），视图记下它和当时的时钟，之后按自己的时钟推进。
  暂停时锚点停在暂停那一刻，继续播放时和滚动的起点一起后移，所以暂停前后进度不跳。
  推进期间和滚动共用同一个 display link 与帧率上限 `MenuBarLyricsScrollFramesPerSecond`，到下一个设备像素才重画；
  还没唱到第一个字时挂一次性定时器，唱完就停。
- **什么时候重新锚定**：换行、播放状态变化（跳转、暂停、继续）、歌词偏移变化（这首歌的和全局的）、开关变化。
  跳到另一行时，新行到达前的一瞬间旧行会按新位置画成全满或全空，随即被新行替换。控制器每次切换 App
  都会重发当前行（开关关着时也一样），带着刚从播放器读到的位置，它会抖动几十毫秒：所以「没有进度」再说一遍什么都不做，
  同一行的时间和视图自己的时钟相差不到 0.1 秒也什么都不做，否则每次切换 App 都会重启滚动的 display link、
  让进度边缘前后抖一下。暂停、继续、跳转都超过这个差值。
- **主线程只读交给它的那一份**：控制器在歌词显示队列上写 `screenLyrics`，每次写完把整份（文字、时长、进度）交给主线程，
  主线程只读这一份。原先主线程直接读 `screenLyrics`，既是跨线程读，也可能把这一行的文字和下一行的进度凑在一起。
- **文字相同的连续两行**：关着进度时，菜单栏把它们当成同一行，不重新滚动（原有行为）。开着进度时第二行有自己的时间，
  视图收到另一行的时间就从头滚动，否则长句第二遍的进度会从左边看不见的地方开始。
- **只在 macOS 26 及以上**：更早的系统用 MarqueeLabel，`setKaraokeTiming` 是空实现，「菜单栏」页的开关不可用、
  提示「Requires macOS 26 or later」。
- **开销**：改为纯 `CALayer` 子图层更新后，推进期间不再触发任何副本截图或视图重绘（`0.0 draws/s`），
  不论是否开启播放按钮，实机 CPU 均在 ~1% 左右，详见下文「验证」。开关目前仍保持默认关，是否改默认开启另行评估。

## 模块结构

```
LyricsXPackage/
├── Sources/LyricsUI/MenuBarMarqueeLabel.swift             # 正式实现：滚动、位图缓存、纯 CALayer 5 层渲染
├── Sources/LyricsUI/MenuBarMarqueeLabelCell.swift         # 它的 cell，复刻 MarqueeLabel 文字框的全部配置
├── Sources/LyricsUI/MenuBarLyricsContentView.swift        # 状态栏手算布局容器：移除隐藏按钮、点击穿透
├── Sources/LyricsPolicies/KaraokeLineTiming.swift         # 卡拉OK进度：从逐字时间标签算已唱的字符数
├── Tests/LyricsFoundationTests/
│   ├── MenuBarMarqueeLabelLayerTests.swift                  # 无头单测：wantsUpdateLayer、零逐帧重绘、低频同步
│   └── MenuBarLyricsContentViewTests.swift                  # 无头单测：固定宽度、隐藏按钮移出视图树、居中与点击穿透
├── Tests/StatusItemProbeSupport/                            # 探针与宿主共用
│   ├── StatusItemContentFixtures.swift                      # 复刻 MarqueeLabel 文字框、播放按钮、条目布局
│   ├── LiveStatusItemHarness.swift                          # 真实状态栏条目、绘制与位置计数、进程 CPU 时间
│   ├── StatusItemFixedLengthProbe.swift                     # 真实固定长度条目 + MenuBarLyricsContentView 探针
│   ├── StatusItemSnapshotParity.swift                       # 截图逐像素比对本身（在宿主里跑）
│   ├── StatusItemKaraokeRendering.swift                     # 卡拉OK进度的离屏截图检查与时钟检查（在宿主里跑）
│   └── StatusItemProbeProtocol.swift                        # 宿主的命令行请求与 JSON 报告
├── Tests/StatusItemProbeHost/StatusItemProbeHost.swift      # 探针宿主 App 的入口
└── Tests/MenuBarLyricsTests/
    ├── StatusItemProbeHostLauncher.swift                    # 打包临时 .app、经 LaunchServices 启动、读报告
    ├── StatusItemTextParityProbes.swift                     # 截图逐像素比对（宿主里离屏渲染）
    ├── StatusItemKaraokeProbes.swift                        # 卡拉OK进度的画法、字符位置与暂停（宿主里离屏渲染）
    ├── StatusItemKaraokeCostProbes.swift                    # 卡拉OK进度推进时的步长、频率、零重绘与开销（真实条目）
    ├── StatusItemDrawingErrorProbes.swift                   # 真实条目沉淀绘制、推进零重绘与零 CoreGraphics 报错
    ├── StatusItemFixedLengthProbes.swift                    # 真实固定长度条目尺寸、flipped 点击穿透与重复刷新零重绘
    ├── StatusItemIdleRedrawProbes.swift                     # 静止时是否还在重画（真实条目）
    └── StatusItemScrollCostProbes.swift                     # 滚动流畅度、零重绘与开销（真实条目）
```

App 端：`MenuBarLyricsController` 按系统版本选视图（唯一一处 `#available`），经私有协议 `MenuBarLyricsMarquee`
转发文字、卡拉OK时间、播放状态和帧率偏好；`RuntimeDefaultsKeys.swift` 声明隐藏偏好 `menuBarLyricsScrollFramesPerSecond`；暂停开关 `menuBar.menuBarHidesLyricsWhenPaused`
和卡拉OK开关 `menuBar.menuBarKaraokeProgressEnabled` 在 `Settings` 里。显示哪一行由
`LyricsPolicies` 里的 `MenuBarLyricsLinePolicy` 决定，测试是 `LyricsFoundationTests` 里的
`MenuBarLyricsLinePolicyTests.swift`。

## 核心数据流

1. 控制器把当前行和行时长交给 `setStringValue(_:lineDisplayTime:)`；空字符串和重复的同一行直接忽略。
   开着卡拉OK进度时，紧接着用 `setKaraokeTiming(_:lyricsTime:)` 交上这一行的 `KaraokeLineTiming` 和此刻的歌词时间。
2. 新的一行会量出 `fieldSize`、清空位图缓存与已应用 key、量出每个字符的位置、丢掉上一行的进度、记下起始时间、
   更新子图层内容与几何，并置一次 `needsDisplay = true` 同步后台静态副本。
3. `updateMotion()` 按「停 → 走 → 停」的时间表算出当前位置，并按歌词时间算出已唱的宽度：两者有一个在动就开
   display link（加在 common modes 上，菜单展开时也会继续走），否则为先开始动的那个挂一次性定时器。每一帧把位置和
   宽度对齐到设备像素后写进 `scrollPosition` 与 `sungWidth`，变化时仅在关闭隐式动画的事务里更新 5 个 `CALayer` 子图层
   （首次出现已唱宽度时懒加载已唱位图），**不触发 `needsDisplay`**；都停了就关掉 display link。
4. `updateLayer()` 在初始挂载或低频 `needsDisplay` 触发时按 `effectiveAppearance` 刷新子图层位图与几何；`viewDidChangeEffectiveAppearance()`
   静默按最新 `effectiveAppearance` 切换缓存位图而不标脏。

## 与提案的差异

无。

## 验证

```bash
cd LyricsXPackage
# 无头单测：纯 CALayer 零逐帧重绘 + 状态栏手算容器（<1 秒）
swift test --filter "MenuBarMarqueeLabelLayerTests|MenuBarLyricsContentViewTests"
# 真实固定长度状态栏 + MenuBarLyricsContentView：尺寸、flipped 点击穿透与零重绘（约 2 秒）
swift test --filter StatusItemFixedLengthProbes
# 截图逐像素比对：启动一次探针宿主，在里面离屏渲染，约 5 秒
swift test --filter StatusItemTextParityProbes
# 卡拉OK进度：同样在宿主里离屏截图，再检查字符位置与暂停（约 1 秒）
swift test --filter StatusItemKaraokeProbes
# 卡拉OK进度在真实条目上推进时的步长、频率、零重绘与 CPU（约 15 秒，会在菜单栏出现测试条目）
swift test --filter StatusItemKaraokeCostProbes
# 真实条目里沉淀绘制、推进零重绘且 CoreGraphics 不报错（约 5 秒，会在菜单栏出现测试条目）
swift test --filter StatusItemDrawingErrorProbes
# 真实条目：会启动一个临时 App，并在菜单栏出现几秒测试条目；空闲约 80 秒，滚动约 25 秒
swift test --filter "StatusItemIdleRedrawProbes|StatusItemScrollCostProbes"
```

- **外观**：5 句短句（含中、英、日文和 emoji）加一句长句停在 3 个滚动位置，在 4 种外观下比对，共 32 张截图；
  另外每一句的文字框尺寸都要与 `sizeToFit` 完全相同。说明：在 macOS 27.2.1（Build 26B131）上，基线与改造后均出现
  28/32 完全一致、仅 `"Señorita 🎵" @0.0` 在 4 种外观下存在 8 px 彩色 emoji 差异（两者字节结果完全相同，属于系统文本渲染基线变化）。
- **空闲**：正式实现与 MarqueeLabel 文字框各配三种旁邻（无 / 播放按钮 / 符号图片），每种启动 3 次。
  正式实现 9/9 启动全部 `0.0% / 0 draws/s`；文字框作为已知问题记录（它会间歇进入循环）。
- **滚动与卡拉OK进度（真实条目）**：要求推进期间每秒移动次数、步长维持 60 fps / 设备像素精度，**且视图级重绘次数严格为 0**。
  本机（Mac Studio M3 Ultra，macOS 27.2.1，Debug 构建，2026-12-19）实测对比：

  | 场景 | 改造前（`needsDisplay` 方案） | 改造后（纯 `CALayer`） | 降幅 |
  |---|---|---|---|
  | 卡拉OK进度，无按钮 | 34.8% CPU / 286.1 draws/s | **1.2% CPU** / 47.9 moves/s / **0.0 draws/s** | -96.6% |
  | 卡拉OK进度 + 3 播放按钮 | 43.9% CPU / 1005.4 draws/s | **1.0% CPU** / 47.2 moves/s / **0.0 draws/s** | -97.7% |
  | 长句滚动，无按钮（3 次中位数） | 44.3% CPU / 350.7 draws/s（textField 48.5%） | **0.9% CPU** / 58.2 moves/s / **0.0 draws/s** | -98.0% |
  | 长句滚动 + 3 播放按钮 | 44.0% CPU / 1228.1 draws/s（textField 53.8%） | **0.9% CPU** / 58.5 moves/s / **0.0 draws/s** | -98.0% |

- **卡拉OK进度（截图）**：36/36 张截图全部通过（0 问题），包含 4 种外观、短句/长句、自定义红色与强调色切回、字符墨迹对齐、暂停与重锚定。
- **实机肉眼预览**：已在真实菜单栏（Studio Display 5K 60Hz）进行 2×8 秒卡拉OK与长句滚动实机预览并确认 60 fps 流畅度与外观正常。

## 已知降级

- **多显示器非活跃屏幕的静态副本**：活跃屏幕由 GPU `CAContext` 以 60 fps 实时渲染滚动与卡拉OK进度；
  非活跃屏幕上的静态菜单栏只在换行、换色、改尺寸、暂停或关闭卡拉OK时同步，不逐帧跟随动画。
- **卡拉OK进度的几处粗糙**：从右到左书写的文字、以及两种方向混排的行不显示进度（这类行
  从左边填会先显示成全唱完、再从左往右变空）；只有行时间的歌词没有进度；换歌、跳到另一行、在行的交界处调偏移时，
  新行到达前的一瞬间旧行会画成全满或全空。
- **探针的副作用**：会在菜单栏短暂出现名为「LyricsX Status Item Probe」的测试条目，临时 App
  （bundle id `dev.JH.LyricsX.StatusItemProbe`）会在 LaunchServices 里留下一条记录，可能出现在系统设置的菜单栏 App 列表里。

## 后续工作

- 评估是否在大幅降耗后将「菜单栏卡拉OK进度」改为默认开启。
- PR 198 的静态分页（翻页式，不连续滚动）可以作为可见设置项另行提案。
- 等最低系统升到 macOS 26，再删掉 MarqueeLabel 依赖和旧路径。
- 长句的滚动目前按固定时间表走，与演唱进度无关；可以改成跟着进度滚，让进度边缘始终在可见区域里。

## 延伸阅读

- [菜单栏歌词改为自绘，不再用 NSTextField](../Evolutions/0017-menu-bar-lyrics-without-text-field.md)
- PR 198（SmallSquare，未合并）：同一问题的另一种实现
