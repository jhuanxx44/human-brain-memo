# human-brain-memo

中文 | [English](README.en.md)

一个给人和 AI 共同维护的 macOS 桌面备忘录。

<img src="docs/screenshot.png" alt="Human Brain Memo 截图" width="480">

AI 时代的工作很碎：同时开着十几个 Claude Code / Codex 会话，每个都在推进一件事，人脑记不住哪些做完了、哪些卡着、哪些等自己拍板。这个备忘录让 AI 在干活时顺手记下来，你只需要看。

- **数据是纯 Markdown**：一周一个文件，放在 `~/human-brain-memo/weeks/`，顶层只有 `memo.md` 和 `config.json`。任何能写文件的 AI 都能维护，不需要 API、插件或额外权限。
- **桌面小窗**：可置顶，菜单栏只有一个图标，鼠标移上去显示今天未完成和等你介入的数量。文件一改，窗口 1 秒内刷新。
- **按天组织**：待排 + 周一到周日。没做完的事项每天自动顺延到今天，并标出拖了几天。
- **指挥中心**：状态只有未开始 / 进行中 / 已完成 / 放弃。AI 卡住等你时举手 🙋。
- **三层分类**：类别（如 `fix:`）、标记（任意 emoji）、标签（`#web`），全由你自己定义，都和状态分开。可以按标记和标签筛选。
- **安静**：彩色只留给状态图标和等你介入的 🙋，标签、日期这些附属信息都是灰色小字。

## 安装

需要 macOS 14+ 和 Xcode 命令行工具。

```bash
git clone https://github.com/jhuanxx44/human-brain-memo.git
cd human-brain-memo
./build.sh            # 编译并安装到 ~/Applications/Memo.app
open ~/Applications/Memo.app
```

首次启动会在 `~/human-brain-memo/` 生成 `memo.md` 和 `config.json`。右键菜单栏图标可以打开它们，也可以设置开机启动。窗口里按 ⌘, 直接打开 `config.json`。旧版放在顶层的周文件会自动挪进 `weeks/`；`weeks/` 里已有同名文件时按事项合并，原件备份在 `weeks/.merged/`。

## 让 AI 维护它

在全局的 `~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 或任何 agent 的全局说明里加一句：

```markdown
做我关心的工作时，按 `~/human-brain-memo/memo.md` 的说明维护 `~/human-brain-memo/` 里的备忘录。
```

`memo.md` 是唯一的说明文件：前半写你的要求（什么该记、用哪些类别和标签），最后是 App 依赖的文件格式。要求部分随便改，AI 会照着做。

## 文件格式

```markdown
# 2026-W52

## 待排
- [ ] 还没排到哪天的事 #work ^k3p

## 周三 12-23
- [~] feature: 🚩 AI 正在做的功能 #work @claude ↩12-22 ^d4m
    详细说明缩进 4 个空格，可以多行。
- [!] fix: 等你拍板的 bug #work @codex ^e7q
    要你做：选方案 A 还是 B。
- [~] feature: 你自己在做的事 #work ^m2c
- [x] fix: 修好的 bug #work ^e9x
```

| 写法 | 含义 |
|---|---|
| `[ ]` `[~]` `[x]` `[-]` | 未开始、进行中（人或 AI 在做）、已完成、放弃 |
| `[!]` | 进行中且等你介入：要你决定、审阅、登录或给数据。窗口里显示 🙋。旧版的 `[>]` 按进行中读 |
| `fix:` | 类别。默认没有，先在 config.json 的 `kinds` 里定义才会识别 |
| `🚩` | 标记：另一层分类，写在标题开头，可在 config.json 里自定义。和状态无关 |
| `#work` | 标签（`#` 后紧跟数字的不算） |
| `@claude` | 哪个 AI 加的 |
| `↩12-22` | App 顺延时记下的起始日期 |
| `^d4m` | 事项 ID，由 App 自动补 |
| `曾用名：…` | 写在说明行。在窗口里改标题时 App 自动追加旧名，AI 下次按旧名也能找到这一条 |

状态图标：空圆未开始、蓝色半圆进行中、绿色勾完成、斜线放弃。点图标在 未开始 → 进行中 → 已完成 之间切换，⌥ 点击直接放弃，右键可以选任意状态。等你介入的事项标题后有一个带光环的 🙋，鼠标移上去会出现叉号，点叉号放下手，状态回到进行中。

窗口里点标题文字直接编辑，点行里其他地方展开说明。本周超过一半事项都带的标签，行里不重复显示，在顶栏的标签菜单里仍可筛选。顺延 3 天以上才显示「↩N天」，5 天以上变红。窗口里的每次修改都会先从磁盘重新读文件，所以不会覆盖 AI 刚写进去的内容。右键可以删除事项，删掉的进回收站：最后一个「添加」那行右侧有个浅色垃圾桶，点开可以逐条恢复（最多留 200 条，存在 `weeks/.trash.json`）。恢复时放回原来的节，未完成且原来在今天以前的放到今天。AI 直接改文件删掉的不进回收站。窗口里改错了可以点撤销；如果之后 AI 又改过这个文件，撤销会取消，不会把 AI 的新内容抹掉。文件里 App 不认识的内容（段落、代码块、自定义标题）原样留在原位。文件不是合法 UTF-8 时 App 只提示，不写入。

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
| `language` | 界面语言：`zh` 中文（默认）或 `en` 英文。也决定 App 写入周文件时的节标题（`## 待排` / `## Backlog`）和曾用名前缀。读取时两种都认。切到英文后删掉 `memo.md`，会重新生成英文版 |
| `font.family` | 字体名，留空用系统字体 |
| `font.size` | 正文字号（8–40），其他文字等比缩放 |
| `theme.background` | 窗口背景，`#RRGGBB` 或 `#RRGGBBAA`。窗口固定浅色，不跟随系统深色模式 |
| `theme.tag` | 筛选里选中标记时的颜色 |
| `kinds` | 类别，默认为空（不分类）。顺序就是窗口里分组的顺序。上面的 feature / fix 只是示例 |
| `marks` | 标记分类。`mark` 可以是任何 emoji 或不含空格的词（如 `P0`），分几种都行；置空数组则不用标记。同一类别里，带标记的按数组顺序排在前面 |
| `views` | 顶栏显示哪些视图、什么顺序：`today` 今天、`week` 本周、`project` 按标签分组 |
| `show.filterBar` | 顶栏的标签菜单和标记筛选 |
| `show.kindHeaders` | 类别小标题 |
| `show.tags` / `show.agents` | 事项后面的 `#标签` / `@AI`。`@AI` 默认不显示 |
| `show.carryOver` | 顺延天数「↩N天」 |
| `show.progress` | 每节右上角的完成数 |
| `show.waitingPulse` | 🙋 的光环动画。系统开了「减少动态效果」时始终不动 |
| `show.weekends` | 本周视图是否总显示周六周日（有事项的日子始终显示） |

类别、标记和标签的**用法**（每个类别什么意思、谁来加标记、有哪些标签）写在 `memo.md` 里给 AI 看；`config.json` 只管窗口怎么显示。

## 开发

```bash
swift test                         # 解析、往返序列化、顺延、标签识别
MEMO_DIR=/tmp/memo-dev swift run   # 用临时目录调试，不碰真实数据
```

- `Sources/MemoCore/`：数据模型、Markdown 解析和序列化、顺延，不依赖 UI
- `Sources/Memo/`：SwiftUI 窗口、菜单栏、文件监听、配置

## 已知不足

- 只支持 macOS
- 没有全局快捷键，不支持拖拽排序
- Codex 的 workspace-write 沙箱默认写不了 `~/human-brain-memo`，需要把它加进 `writable_roots`

## License

MIT
