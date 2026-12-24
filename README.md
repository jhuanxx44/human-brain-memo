# human-brain-memo

中文 | [English](README.en.md)

一个给人和 AI 共同维护的 macOS 桌面备忘录。

<img src="docs/screenshot.png" alt="Human Brain Memo 截图" width="480">

AI 时代的工作很碎：同时开着十几个 Claude Code / Codex 会话，每个都在推进一件事，人脑记不住哪些做完了、哪些卡着、哪些等自己拍板。这个备忘录让 AI 在干活时顺手记下来，你只需要看。

- **数据是纯 Markdown**：一周一个文件，放在 `~/human-brain-memo/weeks/`，顶层只有 `memo.md` 和 `config.json`。任何能写文件的 AI 都能维护，不需要 API、插件或额外权限。
- **指挥中心**：AI 开工时把事项标成进行中，卡住要你决定、审阅或登录时举手 🙋 并写清要你做什么。扫一眼窗口就知道哪些事在等你。
- **按天组织**：待排 + 周一到周日。没做完的事项每天顺延到今天，并标出拖了几天。
- **三层分类**：类别（如 `fix:`）、标记（任意 emoji）、标签（`#web`），全由你自己定义，都和状态分开。可以按标记和标签筛选。
- **桌面小窗**：可置顶。菜单栏只有一个图标，左键显示或隐藏窗口，鼠标移上去显示今天未完成和等你介入的数量。文件一改，窗口 1 秒内刷新。
- **安静**：彩色只留给状态图标和 🙋，标签、日期这些附属信息都是灰色小字。

## 安装

需要 macOS 14+ 和 Xcode 命令行工具。

```bash
git clone https://github.com/jhuanxx44/human-brain-memo.git
cd human-brain-memo
./build.sh                                   # 编译并安装到 ~/Applications/Human Brain Memo.app
open ~/Applications/"Human Brain Memo.app"
```

首次启动会在 `~/human-brain-memo/` 生成 `memo.md` 和 `config.json`。右键菜单栏图标可以打开它们、设置开机启动；窗口里按 ⌘, 直接打开 `config.json`。在任何地方按 ⌃⌥M 显示或收起窗口。

`build.sh` 还会装一个 launchd 任务 `~/Library/LaunchAgents/io.github.jhuanxx44.human-brain-memo.rollover.plist`，每天 00:05、登录时和睡过 00:05 后唤醒时做一次顺延，App 没开也会按时把事项挪到今天。出错写在 `~/Library/Logs/human-brain-memo-rollover.log`。不想要可以卸掉：

```bash
launchctl bootout gui/$(id -u)/io.github.jhuanxx44.human-brain-memo.rollover
rm ~/Library/LaunchAgents/io.github.jhuanxx44.human-brain-memo.rollover.plist
```

数据放在别处时，用 `MEMO_DIR=/你的/目录 ./build.sh` 安装，这个路径会写进 launchd 任务。

## 让 AI 维护它

把下面这段加进 `~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 或任何 agent 的全局说明：

```markdown
# 工作备忘录

`~/human-brain-memo/` 是我的工作备忘录，规则在 `~/human-brain-memo/memo.md`，动手改之前先读它。

做我关心的工作时，在这三个时刻更新对应事项：

- 开始干活：标 `[~]`，没有对应事项就按 memo.md 新增一条。
- 停下来等我（要我决定、审阅、登录、给数据）：标 `[!]`，说明行第一句写「要你做：……」。
- 做完：标 `[x]`，有结论或产出路径就在说明行追加一句。
```

`memo.md` 是唯一的说明文件：前半写你的要求（什么该记、用哪些类别和标签），最后是 App 依赖的文件格式。要求部分随便改，AI 会照着做。

用 Codex 的 workspace-write 沙箱时，它默认写不了 `~/human-brain-memo`，需要在 `~/.codex/config.toml` 里放开（换成你自己的路径）：

```toml
[sandbox_workspace_write]
writable_roots = ["/Users/<你的用户名>/human-brain-memo"]
```

## 文件格式

```markdown
# 2026-W52

## 待排
- [ ] 还没排到哪天的事 #work ^k3p

## 周三 12-23
- [~] 🚩 AI 正在做的事 #work @claude ↩12-22 ^d4m
    详细说明缩进 4 个空格，可以多行。
- [!] 等你拍板的事 #work @codex ^e7q
    要你做：选方案 A 还是 B。
- [~] 你自己在做的事 #work ^m2c
- [x] 做完的事 #work ^e9x
```

| 写法 | 含义 |
|---|---|
| `[ ]` `[~]` `[x]` `[-]` | 未开始、进行中（人或 AI 在做）、已完成、放弃 |
| `[!]` | 进行中且等你介入：要你决定、审阅、登录或给数据。窗口里显示 🙋。旧版的 `[>]` 按进行中读 |
| `🚩` | 标记：另一层分类，写在标题开头，可在 config.json 里自定义。和状态无关 |
| `fix:` | 类别，写在标题最前。默认没有，在 config.json 的 `kinds` 里定义后才识别 |
| `#work` | 标签（`#` 后紧跟数字的不算） |
| `@claude` | 哪个 AI 加的 |
| `↩12-22` | App 顺延时记下的起始日期 |
| `^d4m` | 事项 ID，由 App 自动补 |
| `曾用名：…` | 写在说明行。在窗口里改标题时 App 自动追加旧名，AI 下次按旧名也能找到这一条 |

## 使用窗口

- **状态**：空圆未开始、蓝色半圆进行中、绿色勾完成、斜线放弃。点图标在 未开始 → 进行中 → 已完成 之间切换，⌥ 点击直接放弃，右键可以选任意状态。
- **🙋**：等你介入的事项标题后有一个带光环的 🙋。展开说明看「要你做」，处理完把鼠标移到 🙋 上，点出现的叉号放下手，状态回到进行中。
- **编辑**：点标题文字直接编辑，点行里其他地方展开说明。
- **拖拽排序**：在今天和本周视图里上下拖一行，只改它在文件里的顺序。只能在同一节、同一类别、同一标记里拖；换天、换类别、换标记用右键菜单。按项目视图不支持拖拽。
- **顺延**：今天以前没做完的事项挪到今天，旧周的待排并入本周待排。App 启动时、每天零点和 launchd 任务（见安装）各做一次，重复做不会重复搬。关机期间错过的下次登录补齐。拖了 3 天以上显示「↩N天」，5 天以上变红。
- **标签**：本周超过一半事项都带的标签，行里不重复显示，在顶栏的标签菜单里仍可筛选。
- **删除和回收站**：右键删除。删掉的进回收站，最后一个「添加」那行右侧有个浅色垃圾桶，点开可以逐条恢复（最多留 200 条，存在 `weeks/.trash.json`）。恢复时放回原来的节，未完成且原来在今天以前的放到今天。
- **撤销**：顶栏的撤销按钮撤回窗口里的上一步。

## 和 AI 同时编辑

App 和多个 AI 会同时改同一批文件，App 这样避免互相覆盖：

- 窗口里的每次修改都先从磁盘重读文件，写之前再确认文件没变，变了就按新内容重做。
- 要改的事项刚被 AI 删掉或改了 ID 时，不写入，窗口底部提示。
- 编辑说明期间 AI 新加的说明行，保存时保留。
- 撤销前核对文件还是 App 上次写的样子。之后 AI 改过，撤销会取消，不会把 AI 的新内容抹掉。
- 文件里 App 不认识的内容（段落、代码块、自定义标题、节标题后的备注）原样留在原位。
- 文件不是合法 UTF-8 时 App 只提示，不写入。
- AI 直接改文件删掉的事项不进回收站。

## 配置：`~/human-brain-memo/config.json`

所有字段都可以省略，省略的用默认值。改完保存，1 秒内生效；JSON 写错时窗口底部会提示，并继续用上一版配置。

```json
{
  "language": "zh",
  "font": { "family": "", "size": 13 },
  "theme": {
    "background": "#FEF8DB",
    "tag": "#007AFF"
  },
  "kinds": [
    { "name": "feature" },
    { "name": "fix" }
  ],
  "marks": [
    { "mark": "🔥", "label": "紧急" },
    { "mark": "🚩", "label": "重点" }
  ],
  "views": ["today", "week", "project"],
  "hotkey": "ctrl+option+m",
  "show": {
    "filterBar": true,
    "kindHeaders": true,
    "tags": true,
    "agents": false,
    "carryOver": true,
    "progress": true,
    "weekends": false,
    "waitingPulse": true
  }
}
```

| 字段 | 作用 |
|---|---|
| `language` | 界面语言：`zh` 中文（默认）或 `en` 英文。也决定 App 新建节时的标题（`## 待排` / `## Backlog`）和曾用名前缀。读取时两种都认。切到英文后删掉 `memo.md`，会重新生成英文版 |
| `font.family` | 字体名，留空用系统字体 |
| `font.size` | 正文字号（8–40），其他文字等比缩放 |
| `theme.background` | 窗口背景，`#RRGGBB` 或 `#RRGGBBAA`。窗口固定浅色，不跟随系统深色模式 |
| `theme.tag` | 筛选里选中标记时的颜色 |
| `kinds` | 类别，默认为空（不分类）。顺序就是窗口里分组的顺序。上面的 feature / fix 只是示例 |
| `marks` | 标记分类。`mark` 可以是任何 emoji 或不含空格的词（如 `P0`），分几种都行；置空数组则不用标记。同一类别里，带标记的按数组顺序排在前面 |
| `views` | 顶栏显示哪些视图、什么顺序：`today` 今天、`week` 本周、`project` 按标签分组 |
| `hotkey` | 显示/收起窗口的全局快捷键，默认 `ctrl+option+m`。修饰键写 `cmd` `ctrl` `option` `shift`（也认 `⌘⌃⌥⇧`），至少带 cmd、ctrl、option 之一；键可以是字母、数字、`space`、`f1`–`f12` 和常用符号。空字符串关闭。被别的 App 占用时窗口底部会提示 |
| `show.filterBar` | 顶栏的标签菜单和标记筛选 |
| `show.kindHeaders` | 类别小标题 |
| `show.tags` / `show.agents` | 事项后面的 `#标签` / `@AI`。`@AI` 默认不显示 |
| `show.carryOver` | 顺延天数「↩N天」 |
| `show.progress` | 每节右上角的完成数 |
| `show.waitingPulse` | 🙋 的光环动画。系统开了「减少动态效果」时始终不动 |
| `show.weekends` | 本周视图是否总显示周六周日（有事项的日子始终显示） |

类别、标记和标签的**用法**（每个类别什么意思、谁来加标记、有哪些标签）写在 `memo.md` 里给 AI 看；`config.json` 只管窗口怎么显示。

## 从旧版升级

- 旧版装在 `~/Applications/Memo.app`。重新运行 `./build.sh` 会装成 `Human Brain Memo.app` 并删掉旧的。之前开了开机启动的，在右键菜单里重新勾一次。
- 旧版把周文件放在 `~/human-brain-memo/` 顶层。新版启动后会自动挪进 `weeks/`；`weeks/` 里已有同名文件时按事项合并，原件备份在 `weeks/.merged/`。`memo.md` 不会被自动改写，记得把里面的文件路径改成 `weeks/`。

## 开发

```bash
swift test                         # 解析、往返序列化、顺延、标签识别
MEMO_DIR=/tmp/memo-dev swift run   # 用临时目录调试，不碰真实数据
```

- `Sources/MemoCore/`：数据模型、Markdown 解析和序列化、顺延，不依赖 UI
- `Sources/Memo/`：SwiftUI 窗口、菜单栏、文件监听、配置、回收站

## 已知不足

- 只支持 macOS
- 拖拽只能在同一组里改顺序，不能拖到别的天或类别
- 关机时不会顺延，开机登录后补齐

## License

MIT
