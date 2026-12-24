# 歌词库的存放

> 面向维护者。没有对应的提案：这里记的是歌词库落盘时两处修复的理由，来自 2026-12-04 的代码库体检
> （[报告](../Reviews/CodebaseAudits/CodebaseAudit20261204.md)第 4、5、13 条）。

## 一句话

歌词库默认在 `~/Music/LyricsX`，也可以在设置的「通用」页换成自定义目录，目录靠一个 security-scoped 书签记住。
文件名是「歌名 - 歌手.lrcx」，超过文件系统上限时缩短；自定义目录被移动或改名后，书签会跟过去并当场更新。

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
