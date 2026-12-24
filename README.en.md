# human-brain-memo

[中文](README.md) | English

A macOS desk memo that you and your AI agents maintain together.

<img src="docs/screenshot-en.png" alt="Human Brain Memo screenshot" width="480">

Work in the AI era is fragmented. You have a dozen Claude Code or Codex sessions open, each pushing one thing forward, and your brain can't keep track of what's done, what's stuck, and what's waiting on you. This memo has the agents note it down as they work, so you only have to look.

- **Plain Markdown data**: one file per week in `~/human-brain-memo/weeks/`. The top level holds only `memo.md` and `config.json`. Any AI that can write files can maintain it. No API, plugin, or extra permissions.
- **Command center**: an agent marks an item in progress when it starts. When it's stuck on a decision, a review, or a login, it raises a hand 🙋 and writes what it needs from you. A glance at the window shows what's waiting on you.
- **Organized by day**: a backlog plus Monday to Sunday. Unfinished items carry over to today, showing how long they've been carried.
- **Three ways to group**: kinds (like `fix:`), marks (any emoji), and tags (`#web`). You define all of them, and all are separate from status. Filter by mark or tag.
- **Small desktop window**: can stay on top. The menu bar shows just an icon. Left-click it to show or hide the window; hover it to see how many items are open today and how many need you. When a file changes, the window refreshes within a second.
- **Quiet**: color is reserved for status icons and 🙋. Tags, dates and other details are small gray text.

## Install

Requires macOS 14+ and the Xcode command line tools.

```bash
git clone https://github.com/jhuanxx44/human-brain-memo.git
cd human-brain-memo
./build.sh                                   # builds and installs to ~/Applications/Human Brain Memo.app
open ~/Applications/"Human Brain Memo.app"
```

On first launch the app creates `memo.md` and `config.json` in `~/human-brain-memo/`. Right-click the menu bar icon to open them or to turn on launch at login. Press ⌘, in the window to open `config.json`. Press ⌃⌥M anywhere to show or hide the window.

`build.sh` also installs a launchd job, `~/Library/LaunchAgents/io.github.jhuanxx44.human-brain-memo.rollover.plist`. It runs carry-over every day at 00:05, at login, and on wake if the Mac slept through 00:05, so items move to today even when the app isn't open. Errors go to `~/Library/Logs/human-brain-memo-rollover.log`. To remove it:

```bash
launchctl bootout gui/$(id -u)/io.github.jhuanxx44.human-brain-memo.rollover
rm ~/Library/LaunchAgents/io.github.jhuanxx44.human-brain-memo.rollover.plist
```

If your data lives elsewhere, install with `MEMO_DIR=/your/folder ./build.sh` and the launchd job will use that path.

For English, set `"language": "en"` in `config.json`, then delete `memo.md` so the app regenerates it in English.

## Let your AI maintain it

Add this to your global `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, or any agent's global instructions:

```markdown
# Work memo

`~/human-brain-memo/` is my work memo. Its rules are in `~/human-brain-memo/memo.md`; read them before editing.

When working on things I care about, update the matching item at these three moments:

- Starting work: mark it `[~]`. If there's no matching item, add one following memo.md.
- Stopping to wait for me (a decision, review, login, or data): mark it `[!]` and make the first notes line "Needs you: …".
- Done: mark it `[x]`, and add a notes line with the result or output path if there is one.
```

`memo.md` is the only instruction file. The first part is your preferences (what to record, which kinds and tags to use). The last part is the file format the app depends on. Change the preferences freely and the agents will follow them.

Codex's workspace-write sandbox can't write `~/human-brain-memo` by default. Allow it in `~/.codex/config.toml` (use your own path):

```toml
[sandbox_workspace_write]
writable_roots = ["/Users/<your-username>/human-brain-memo"]
```

## File format

```markdown
# 2026-W52

## Backlog
- [ ] Something not scheduled yet #work ^k3p

## Wed 12-23
- [~] 🚩 Something an AI is working on #work @claude ↩12-22 ^d4m
    Notes are indented 4 spaces and can span several lines.
- [!] Something waiting on your call #work @codex ^e7q
    Needs you: pick option A or B.
- [~] Something you're doing yourself #work ^m2c
- [x] Something finished #work ^e9x
```

| Syntax | Meaning |
|---|---|
| `[ ]` `[~]` `[x]` `[-]` | Not started, in progress (you or an AI), done, dropped |
| `[!]` | In progress and needs you: a decision, review, login, or data. Shown as 🙋 in the window. The old `[>]` is read as in progress |
| `🚩` | Mark: another layer of grouping, at the start of the title, defined in config.json. Unrelated to status |
| `fix:` | Kind, at the very start of the title. None by default; only kinds defined in `kinds` in config.json are recognized |
| `#work` | Tag (`#` followed by a digit is not a tag) |
| `@claude` | Which AI added it |
| `↩12-22` | The date an item was first carried over from, written by the app |
| `^d4m` | Item ID, filled in by the app |
| `Formerly: …` | A notes line. When you rename an item in the window, the app adds the old title, so agents can still find it by the old name |

## Using the window

- **Status**: empty circle is not started, blue half circle is in progress, green check is done, slashed circle is dropped. Click the icon to cycle not started → in progress → done. ⌥-click to drop. Right-click to pick any status.
- **🙋**: items that need you show a pulsing 🙋 after the title. Expand the notes to see what for. When you're done, hover over 🙋 and click the ✕ that appears to lower the hand; the item goes back to in progress.
- **Editing**: click a title to edit it. Click elsewhere on a row to show its notes.
- **Drag to reorder**: in the today and week views, drag a row up or down. This only changes its order in the file, and only within the same section, kind and mark. To change the day, kind or mark, use the right-click menu. The project view doesn't support dragging.
- **Carry-over**: unfinished items from earlier days move to today, and old weeks' backlog merges into this week's. This runs when the app starts, at midnight, and from the launchd job (see Install). Running it twice moves nothing twice. Anything missed while the Mac was off catches up at the next login. "↩Nd" shows after 3 days and turns red after 5.
- **Tags**: tags carried by more than half of this week's items aren't repeated on every row, but you can still filter by them from the tag menu in the toolbar.
- **Delete and trash**: right-click to delete. Deleted items go to the trash: a faint trash can at the right end of the last "Add" row. Open it to restore items one by one (it keeps up to 200, stored in `weeks/.trash.json`). Restored items go back to their original section; unfinished ones from an earlier day go to today.
- **Undo**: the undo button in the toolbar reverts your last change in the window.

## Editing alongside AIs

The app and several agents edit the same files at the same time. The app avoids overwriting their work like this:

- Every change in the window rereads the file first, and checks again just before writing. If the file changed, the change is redone on the new content.
- If the item you're changing was just deleted or re-IDed by an agent, nothing is written and the window says so.
- Notes lines an agent adds while you're editing the notes are kept when you save.
- Undo first checks the file is still what the app last wrote. If an agent changed it since, undo is cancelled rather than wiping the agent's changes.
- Content the app doesn't recognize (paragraphs, code blocks, custom headings, text after a section header) stays where it was.
- If a file isn't valid UTF-8, the app warns and doesn't write to it.
- Items an agent deletes by editing the file don't go to the trash.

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

| Field | Effect |
|---|---|
| `language` | UI language: `zh` Chinese (default) or `en` English. Also decides the headers of sections the app creates (`## Backlog` / `## 待排`) and the former-name prefix. Both are accepted when reading. After switching, delete `memo.md` to get the English version |
| `font.family` | Font name. Empty means the system font |
| `font.size` | Body text size (8–40). Other text scales with it |
| `theme.background` | Window background, `#RRGGBB` or `#RRGGBBAA`. The window is always light and ignores system dark mode |
| `theme.tag` | Color of a selected mark filter |
| `kinds` | Kinds. Empty by default (no grouping). Order is the grouping order in the window. feature / fix above are only an example |
| `marks` | Marks. `mark` can be any emoji or a word without spaces (like `P0`), as many as you like. An empty array turns marks off. Within a kind, marked items sort first, in this order |
| `views` | Which views appear in the toolbar and in what order: `today`, `week`, `project` (grouped by tag) |
| `hotkey` | Global shortcut to show or hide the window. Default `ctrl+option+m`. Modifiers are `cmd` `ctrl` `option` `shift` (or `⌘⌃⌥⇧`), with at least one of cmd, ctrl, option. The key can be a letter, digit, `space`, `f1`–`f12` or a common symbol. An empty string turns it off. If another app already uses it, the window shows a message at the bottom |
| `show.filterBar` | The tag menu and mark filters in the toolbar |
| `show.kindHeaders` | Kind subheadings |
| `show.tags` / `show.agents` | `#tags` / `@AI` after each item. `@AI` is hidden by default |
| `show.carryOver` | The carry-over count "↩Nd" |
| `show.progress` | Done count at the top right of each section |
| `show.waitingPulse` | The pulse around 🙋. Always still when the system's Reduce Motion is on |
| `show.weekends` | Whether the week view always shows Saturday and Sunday (days with items always show) |

How kinds, marks and tags are **used** (what each kind means, who adds marks, which tags exist) goes in `memo.md` for the agents. `config.json` only controls how the window looks.

## Upgrading from an older version

- Older versions installed as `~/Applications/Memo.app`. Running `./build.sh` again installs `Human Brain Memo.app` and removes the old one. If you had launch at login on, turn it on again from the right-click menu.
- Older versions kept week files at the top of `~/human-brain-memo/`. The new version moves them into `weeks/` on launch. If `weeks/` already has that file, the two are merged item by item and the original is kept in `weeks/.merged/`. `memo.md` is never rewritten automatically, so update the file path in it to `weeks/` yourself.

## Development

```bash
swift test                         # parsing, round-trip serialization, carry-over, tag rules
MEMO_DIR=/tmp/memo-dev swift run   # debug against a temp folder, leaving real data alone
```

- `Sources/MemoCore/`: data model, Markdown parsing and serialization, carry-over. No UI dependencies
- `Sources/Memo/`: SwiftUI window, menu bar, file watching, config, trash

## Known gaps

- macOS only
- Dragging only reorders within a group; it can't move items to another day or kind
- No carry-over while the Mac is off; it catches up at the next login

## License

MIT
