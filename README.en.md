# human-brain-memo

[中文](README.md) | English

A macOS desk memo that you and your AI agents maintain together.

<img src="docs/screenshot-en.png" alt="Human Brain Memo screenshot" width="480">

Work in the AI era is fragmented. You have a dozen Claude Code or Codex sessions open, each pushing one thing forward, and your brain can't keep track of what's done, what's stuck, and what's waiting on you. This memo has the agents note it down as they work, so you only have to look.

- **Plain Markdown data**: one file per week in `~/human-brain-memo/weeks/`. The top level holds only `memo.md` and `config.json`. Any AI that can write files can maintain it. No API, plugin, or extra permissions.
- **Small desktop window**: can stay on top. The menu bar shows just an icon; hover it to see how many items are open today and how many need you. When a file changes, the window refreshes within a second.
- **Organized by day**: a backlog plus Monday to Sunday. Unfinished items move to today automatically each day, with how long they've been carried over.
- **Command center**: just four statuses, not started / in progress / done / dropped. When an agent is stuck waiting on you it raises a hand 🙋.
- **Three ways to group**: kinds (like `fix:`), marks (any emoji), and tags (`#web`). You define all of them, and all are separate from status. Filter by mark or tag.
- **Quiet**: color is reserved for status icons and 🙋. Tags, dates and other details are small gray text.

## Install

Requires macOS 14+ and the Xcode command line tools.

```bash
git clone https://github.com/jhuanxx44/human-brain-memo.git
cd human-brain-memo
./build.sh            # builds and installs to ~/Applications/Memo.app
open ~/Applications/Memo.app
```

For English, set `"language": "en"` in `~/human-brain-memo/config.json`, then delete `memo.md` there so the app regenerates it in English. The app creates both files on first launch. Right-click the menu bar icon to open them or to turn on launch at login. Press ⌘, in the window to open `config.json`. Week files left at the top level by older versions are moved into `weeks/` automatically. If `weeks/` already has that file, the two are merged item by item and the original is kept in `weeks/.merged/`.

## Let your AI maintain it

Add one line to your global `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, or any agent's global instructions:

```markdown
When working on things I care about, maintain the memo in `~/human-brain-memo/` following `~/human-brain-memo/memo.md`.
```

`memo.md` is the only instruction file. The first part is your preferences (what to record, which kinds and tags to use). The last part is the file format the app depends on. Change the preferences freely and the agents will follow them.

## File format

```markdown
# 2026-W52

## Backlog
- [ ] Something not scheduled yet #work ^k3p

## Wed 12-23
- [~] feature: 🚩 A feature an AI is building #work @claude ↩12-22 ^d4m
    Notes are indented 4 spaces and can span several lines.
- [!] fix: A bug waiting on your call #work @codex ^e7q
    Needs you: pick option A or B.
- [~] feature: Something you're doing yourself #work ^m2c
- [x] fix: A fixed bug #work ^e9x
```

| Syntax | Meaning |
|---|---|
| `[ ]` `[~]` `[x]` `[-]` | Not started, in progress (you or an AI), done, dropped |
| `[!]` | In progress and needs you: a decision, review, login, or data. Shown as 🙋 in the window. The old `[>]` is read as in progress |
| `fix:` | Kind. None by default; only kinds defined in `kinds` in config.json are recognized |
| `🚩` | Mark: another layer of grouping, at the start of the title, defined in config.json. Unrelated to status |
| `#work` | Tag (`#` followed by a digit is not a tag) |
| `@claude` | Which AI added it |
| `↩12-22` | The date an item was first carried over from, written by the app |
| `^d4m` | Item ID, filled in by the app |
| `Formerly: …` | A notes line. When you rename an item in the window, the app adds the old title, so agents can still find it by the old name |

Status icons: empty circle is not started, blue half circle is in progress, green check is done, slashed circle is dropped. Click the icon to cycle not started → in progress → done. ⌥-click to drop. Right-click to pick any status. Items that need you show a pulsing 🙋 after the title. Hover over it to reveal an ✕, and click the ✕ to lower the hand and return the item to in progress.

Click a title to edit it. Click elsewhere on a row to show its notes. Tags carried by more than half of this week's items aren't repeated on every row, but you can still filter by them from the tag menu in the toolbar. "↩Nd" shows after 3 days of carry-over and turns red after 5. Every change in the window rereads the file from disk first, so it never overwrites what an agent just wrote. Right-click an item to delete it. Deleted items go to the trash: a faint trash can at the right end of the last "Add" row. Open it to restore items one by one (it keeps up to 200, stored in `weeks/.trash.json`). Restored items go back to their original section; unfinished ones from an earlier day go to today. Items an AI deletes by editing the file don't go to the trash. Undo is in the toolbar. If an agent changed the file after your edit, undo is cancelled instead of wiping the agent's changes. Content the app doesn't recognize (paragraphs, code blocks, custom headings) stays where it was. If a file isn't valid UTF-8, the app warns and doesn't write to it.

## Configuration: `~/human-brain-memo/config.json`

Every field is optional and falls back to its default. Changes apply within a second of saving. If the JSON is invalid, the window shows an error at the bottom and keeps using the last good config.

```json
{
  "language": "en",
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
    { "mark": "🔥", "label": "Urgent" },
    { "mark": "🚩", "label": "Key" }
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

| Field | Effect |
|---|---|
| `language` | UI language: `zh` Chinese (default) or `en` English. Also decides the section headers (`## Backlog` / `## 待排`) and the former-name prefix the app writes. Both are accepted when reading. After switching, delete `memo.md` to get the English version |
| `font.family` | Font name. Empty means the system font |
| `font.size` | Body text size (8–40). Other text scales with it |
| `theme.background` | Window background, `#RRGGBB` or `#RRGGBBAA`. The window is always light and ignores system dark mode |
| `theme.tag` | Color of a selected mark filter |
| `kinds` | Kinds. Empty by default (no grouping). Order is the grouping order in the window. feature / fix above are only an example |
| `marks` | Marks. `mark` can be any emoji or a word without spaces (like `P0`), as many as you like. An empty array turns marks off. Within a kind, marked items sort first, in this order |
| `views` | Which views appear in the toolbar and in what order: `today`, `week`, `project` (grouped by tag) |
| `show.filterBar` | The tag menu and mark filters in the toolbar |
| `show.kindHeaders` | Kind subheadings |
| `show.tags` / `show.agents` | `#tags` / `@AI` after each item. `@AI` is hidden by default |
| `show.carryOver` | The carry-over count "↩Nd" |
| `show.progress` | Done count at the top right of each section |
| `show.waitingPulse` | The pulse around 🙋. Always still when the system's Reduce Motion is on |
| `show.weekends` | Whether the week view always shows Saturday and Sunday (days with items always show) |

How kinds, marks and tags are **used** (what each kind means, who adds marks, which tags exist) goes in `memo.md` for the agents. `config.json` only controls how the window looks.

## Development

```bash
swift test                         # parsing, round-trip serialization, carry-over, tag rules
MEMO_DIR=/tmp/memo-dev swift run   # debug against a temp folder, leaving real data alone
```

- `Sources/MemoCore/`: data model, Markdown parsing and serialization, carry-over. No UI dependencies
- `Sources/Memo/`: SwiftUI window, menu bar, file watching, config

## Known gaps

- macOS only
- No global shortcut, no drag-to-reorder
- Codex's workspace-write sandbox can't write `~/human-brain-memo` by default; add it to `writable_roots`

## License

MIT
