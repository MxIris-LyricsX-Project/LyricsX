# 歌词库的存放

> 面向维护者。没有对应的提案：这里记的是歌词库落盘时几处修复的理由，来自两次代码库体检
> （[2026-12-04](../Reviews/CodebaseAudits/CodebaseAudit20261204.md) 第 4、5、13 条，
> [2026-12-25](../Reviews/CodebaseAudits/CodebaseAudit20261225.md) 第 1 条）。

## 一句话

歌词库默认在 `~/Music/LyricsX`，也可以在设置的「通用」页换成自定义目录，目录靠一个 security-scoped 书签记住。
文件名是「歌名 - 歌手.lrcx」，超过文件系统上限时缩短；自定义目录被移动或改名后，书签会跟过去并当场更新。
文件在 LyricsX 之外被改过之后，LyricsX 不再用手里的旧歌词写它。

## 过长的文件名会被缩短

APFS 一个文件名最多 255 个 UTF-16 单元（按分解形式数），HFS+、SMB 与 exFAT 卷也是这个上限。「歌名 - 歌手」
超过它时，写盘报 ENAMETOOLONG，歌词（包括手选的）永远存不进库，每次播放都重新搜索。实测 134 个字符、
386 字节的名字照常能写，所以门槛是字符数，不是字节数；只有一长串乐章名或演奏者列表才会碰到。

`LyricsStoragePolicy.libraryFileBaseName` 因此在超长时只保留放得下的前缀，后面接一段整个名字的 64 位 FNV-1a
指纹：两个只在末尾不同的长标题各有各的文件，同一首歌每次算出同一个名字。指纹不用 `hashValue`，它每个进程的
种子都不同。读和写都经过这个函数（读走 `libraryFileBaseNameCandidates` 的第一项），搜索面板把结果拖进 Finder
时的文件名也来自它。超过上限的名字以前写不进去，也就不存在需要兼容的旧文件名。
测试：`LyricsStoragePolicyTests` 里 Long titles 一组，修复前写盘报 POSIX 63。

## 自定义目录被移动或改名后，书签跟着更新

`SettingsSnapshotReader.lyricsCustomSavingPath`（`LyricsXPackage/Sources/LyricsAppCore/DomainExtensions.swift`）解析设置里的书签。目录被移动或改名后，书签仍能解析到新位置，同时报「过期」
（`bookmarkDataIsStale`）。原先一见过期就返回 `nil`，存储静默退回 `~/Music/LyricsX`：已经存下的歌词再也不被读取，
新歌词写到别处，否掉歌词时也不再删原目录里的文件，用户看不到任何提示。2017 年上游加书签时就是这样。

现在过期时照常用解析出的地址，并按新位置重建书签存回设置；重建失败就留着旧书签，它仍能解析，写 `nil` 反而会把
目录忘掉。解析可能发生在任何线程上，存回则交给主线程，由 `SettingsAccess.replaceCustomSavingPathBookmark` 写，
而且只在设置里存的还是那份旧书签时才写：期间用户换了或清掉了目录、或别的读取已经续期过，都不会被盖掉。

解析与续期在 `LyricsSettings` 的 `LyricsCustomSavingDirectory` 里：存储读写经 `directoryURL(resolving:)`，过期就续期；
设置的「通用」页只显示目录，经 `displayedDirectoryURL(resolving:)`，**只解析、从不续期**。页面盯着它显示的书签，在页面里续期会写回书签、
页面随之刷新、再解析新书签，系统若一直报过期就成了自己触发自己的写入循环。页面每次刷新都要算保存位置菜单和它下面的路径，所以两个控件各经
`BookmarkResolutionCache.lyricsCustomSavingDirectory()`（`BookmarkResolutionCacheTests`）只在存的书签变了时才解析一次，
和旧窗口只解析一次一样；读写歌词续期后存回的新书签算一次变化，再解析一次就记住了。`LyricsCustomSavingDirectoryTests` 用一个真的
被改名的目录锁住两边：读写会续期，页面的解析不写设置。续期的写入经 `withEscapedDependencies` 带上调用方的依赖到主线程。

## 在别处改过的歌词文件不会被写回去

「编辑歌词」把文件交给 TextEdit，用户什么时候保存，LyricsX 不知道，这首歌放完之前手里一直是改之前的歌词。原先下面几件事都会把
旧歌词整份写回去，冲掉用户刚改好的内容：再点一次「编辑歌词」（打开之前先写一次手选标记）、调过偏移后切歌、翻译做完。

现在 `Lyrics.persist()` 写之前先问 `LyricsFileRevisions.allowsSaving(_:to:)`，两种情况不写、返回 `false`：

- **歌词来自的那个文件被别人改过。** 歌词载入和保存时记下文件内容的指纹（`Lyrics.Metadata.localFileFingerprint`），写之前重读文件比对。
  只比指纹还不够：用户换到别的候选、再换回第一份时，文件里是 LyricsX 自己写的另一份，不算别人改的。所以 LyricsX 最近一次写进每个
  文件的内容也算自己的。**读到的不算**：「本地歌词」子菜单打开时会读到编辑过的文件，而屏幕上仍是旧歌词，若读过就算数，旧歌词又能写回去了。
  库里的 `.lrc` 同样适用：LyricsX 不改它，但会在旁边写一份 `.lrcx`，查找时 `.lrcx` 优先，编辑就等于没了。
- **没人选过的歌词要盖掉用户写的歌词。** 没有歌词时「编辑歌词」会新建一个只有手选标记的文件，这时还在跑的自动搜索可能晚一步找到
  结果，目标正是同一个文件；用户敲的若是不带时间的纯文本，之后每次播放也都会重新搜索。下面几种都算用户写的，不写：除了标记还有别的内容；
  LyricsX 这次运行里写过它（新建时写的标记也算）而内容已经不同，全选粘贴会连标记一起换掉；读不出 UTF-8，或读得出却不是歌词，
  LyricsX 只写自己读得懂的 UTF-8。只有标记，说明用户什么都没敲，照常写。

**用户正在亲手选的歌词可以盖掉已有的文件**：「下一条候选歌词」、搜索面板「使用」和导入都用 `persist(asHandPick: true)`，不做上面的检查。候选的
歌词都存进同一个文件，每一条记着的是自己存进去时的内容；不放行的话，编辑过之后，凡是存过盘的候选都选不回去。

「下一条候选歌词」是拿来来回比较的，用户不会料到它毁掉刚写的东西，所以多两道：切之前先把用户写进文件、还没上过屏的歌词放进候选池
（`LyricsLibraryRepository.lyricsWrittenByTheUser(for:)`），切得回来；文件里是读不成歌词的文本时进不了池子，这时只换屏幕上的歌词，不写文件。
候选池只管这一首歌：切到别的候选之后换了歌，文件里留下的就是最后选的那条。

「编辑歌词」本身也守同一条：屏幕上是还没存过盘的搜索结果、而文件里已经有用户写的歌词时，`Lyrics.prepareForEditing()` 直接打开那个文件，
既不写，也不给搜索结果打手选标记，否则下一次保存就当成用户选的，照样盖掉。

被拦下的歌词仍标着「待保存」，切歌时再试一次，照样被拦，没有别的影响。

调偏移和切「下一条候选歌词」之前，`LyricsPlaybackCoordinator` 会先看文件有没有被改过，改过就把新内容放上屏幕、换进候选池
（`LyricsLibraryRepository.lyricsEditedElsewhere(since:)`）。偏移因此和编辑后的歌词一起保存；切候选会把每一条存进同一个文件，池子里有了编辑后的
那份，切回来还是改过的内容。改到一半、暂时读不出歌词的文件不换，屏幕上仍是旧歌词，也不写。除此之外 LyricsX 不主动重新载入，改过的歌词
要到下次播放才显示。

测试是 `LyricsEditedElsewhereTests`，用临时目录里的真实文件；协调器在调偏移、切候选之前先看文件这一步，由 `LyricsPlaybackLaunchTests` 在独立进程里测。

## 读库里的文件时，从子文件 URL 开始访问是可以的

体检时怀疑：读歌词库时，`LyricsLibraryRepository`（原 `AppController`）把「书签目录 + 文件名」拼出的子文件 URL 当作 security-scoped URL 传给
`loadLyrics`，而它在 `startAccessingSecurityScopedResource()` 失败时直接返回 `nil`，于是自定义目录下的歌词库
可能一直读不到。实测不成立：LyricsX 没开沙盒，在同样不开沙盒的进程里，这个调用对子文件 URL 返回 `true`。

`SecurityScopedBookmarkProbes` 把这两条系统行为钉成探针：目录改名后书签跟过去并报过期，子文件 URL 能开始访问。
哪天 macOS 改了其中一条，探针会失败，到时再改代码（例如改从目录 URL 开始访问）。

## 怎么复查

真机目录改名后的 Finder 与书签续期完整流程建议按下列步骤手工复查（底层解析与续期逻辑已有 `LyricsCustomSavingDirectoryTests` 与 `SecurityScopedBookmarkProbes` 覆盖）：

1. 在设置的「通用」页把歌词保存位置换成一个自定义目录，播一首歌让歌词存进去。
2. 退出 LyricsX，在 Finder 里把那个目录改名。
3. 重新打开 LyricsX，再播那首歌：直接读到改名后目录里的歌词，不重新搜索；「通用」页的保存位置菜单里显示的是新名字。

「编辑歌词」到 TextEdit 的往返也要手工过一遍：

1. 播一首库里有歌词的歌，点「编辑歌词」，在 TextEdit 里改一行并保存。
2. 不切歌，再点一次「编辑歌词」：打开的仍是改过的内容。
3. 调一次歌词偏移：屏幕上换成改过的歌词。切歌再切回，改动和偏移都在。
