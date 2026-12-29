# 播放位置怎么算

> 面向维护者。讲的是「为什么这么实现」。算位置的代码在 MusicPlayer 仓库（`PlaybackPositionTracker`、`SystemMedia`），
> LyricsX 只负责把位置存下来、下次启动交回去（`PlaybackPositionRecordStore`）。

## 一句话

系统范围的「正在播放」只给一条上报：某个时刻放到第几秒。之后的位置都从它推算，所以这条上报偏多少，整首歌的歌词就偏多少。

## QQ 音乐的上报为什么会偏低

2026 年 12 月从系统日志里量了 13 次播放（QQ 音乐 Mac 版，macOS 27.2）：

- 播放时每秒报一次，只报整秒，比它说的那一秒晚 0.24～0.37 秒，也就是平时低约 0.3 秒。
- 偶尔有一次早报约 0.13 秒，数字还是上一秒的，于是低 1.1～1.24 秒。从来不会偏高。
- **系统不转发每一条**，只转发和上次转发的相差较大的。由录到的数据推断，界线在 0.87～1.23 秒之间。

所以平时那些准的上报到不了 LyricsX，偏低约 1.2 秒的反而过得了这道界线，并一直留到换歌。

## 两种情况，两种做法

**从头听这首歌**：开头的上报是 0 秒，很准。之后来一条偏低的，`PlaybackPositionTracker` 要等下一条与它吻合才采信，
而轮询重复的是同一条，不算，所以位置不动。

**歌放到一半才启动**：手里只有系统留下的那一条，没有别的可比。

1. **先看上次退出前记下的位置。** `SystemMedia.positionRecord` 记着曲目、最后一条上报和当时算出的位置。
   曲目相同、上报相同、播放或暂停的状态也相同，就接着用。上报变了，说明中途换过歌或拖过进度，记录作废。
2. **没有可用的记录，就取中间值。** 真实位置比上报多 0～1.2 秒，于是加 0.6 秒，最多差约 0.6 秒。再来一条上报时，
   两条里起点较早的那条更准，就此定下来。

取中间值只对 QQ 音乐做（`wholeSecondReportingApplications`）。别的播放器没有录到过这种上报，凭「正好是整数」去补，
会把本来准的补错，例如正好跳到第 30 秒。

中间值不写进记录：下次启动从同一条上报会得出同一个值，写进去反而会被当成可靠的位置。

## 还会偏的情况

- 歌放到一半第一次打开 LyricsX，最多差约 0.6 秒，到换歌为止。
- 拖动进度后的第一条上报照旧原样采用，也可能偏低。
- LyricsX 没开时在 QQ 音乐里短暂暂停又继续，新上报可能不够得上界线，位置会差出暂停的那一小段。

## 怎么量歌词差了多少

不用听，也不用截图，从系统日志算。info 级的几分钟就会被清掉，要尽早导出：

```bash
/usr/bin/log show --last 10m --info --style compact --predicate \
    '(process == "QQMusic" AND (eventMessage CONTAINS "start time resolved" OR eventMessage CONTAINS "setNowPlayingInfo: sending")) OR (subsystem == "com.JH.LyricsX.diagnostics" AND eventMessage CONTAINS "playback report")'
```

- `start time resolved` 是声音开始的时刻，`setNowPlayingInfo: sending` 是 QQ 音乐每次上报的时刻。
- LyricsX 的 `playback report` 带着它算出的位置。用这一行的时刻减去声音开始的时刻，再减去这个位置，就是歌词慢了多少。
- 中途暂停或拖动过的不能这样算。
