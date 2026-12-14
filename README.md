# straps-eyecandy

straps-eyecandy makes [straps.nvim](https://github.com/ducharmemp/straps) usable by someone who does not know vim. The screen shows what each key does, and the mouse works.

![The home screen, with a menu to start a chat, take the tour, sign in or quit](doc/images/home.png)

![A chat in which Cinch reads two files, edits one and runs the test](doc/images/transcript.png)

- **Home screen:** opens when Neovim starts without a file. Start a chat, return to one, or take the tour.
- **Statusline buttons:** show whether you are typing, waiting or needed, with buttons for what you can do next. During a run, they also show what Cinch is doing and for how long.
- **Menu:** press F2 or click `[Menu F2]`. Actions list their vim key or command.
- **Colors:** each speaker's header is a strap that runs between two hues, and file, command, web and subagent tools each have their own hue. All hues come from your colorscheme.
- **Tour:** `:StrapsTour` teaches six actions in a practice buffer and sends nothing.
- **Tree tab:** `:StrapsTree` opens a tab with a chat, its live subagents in their own panes, and a timeline of what each one did and when.
- **Tabline:** every top-level chat with its state and how many of the chat and its subagents are running.
- **Agents list:** `:StrapsAgents` draws its rows with the same straps and brackets as a chat.

## Setup

Use Neovim 0.12 with `straps.nvim` and `straps-render.nvim`. EyeCandy requires core's `straps.ui.add_decorator` and the renderer's `ready()` function, and the tree tab's timeline needs core's `straps.ui.progress_info`. Use the local checkouts until both repositories publish those changes.

```lua
require("straps").setup()
require("straps-render").setup()
require("straps_eyecandy").setup()
```

With lazy.nvim, put the setup calls in the plugin's `config` function. Otherwise, put them in `~/.config/nvim/init.lua`. If straps-suite configures core and the renderer, call only EyeCandy's setup afterward. Remove `straps` from other Markdown renderers' file types. To give Cinch a model, choose "Sign in" on the home screen or run `:StrapsLogin`.

Run `:checkhealth straps_eyecandy` to check the result.

Each option is `true` by default. Set one to `false` to turn off that feature:

| Option | Feature |
| --- | --- |
| `headers` | Strap-shaped headers |
| `colors` | Header gradients, tool colors, filled statusline labels, and separate lane colors in the tree tab's timeline and `:StrapsAgents` |
| `statusline` | Statusline buttons |
| `keys` | The keys below |
| `home` | The home screen at startup; `:StrapsHome` still opens it |
| `animate` | The moving mark during a run, and the header effects below (which also need `headers`). With `animate` off, the tree tab's timeline redraws on its half-second check and when a run starts or ends, running rows in `:StrapsAgents` show a still glyph, and the tabline redraws only on straps events, when you switch buffers or tabs, when a buffer is wiped and when a chat is renamed |
| `tree` | `:StrapsTree`, its timeline, and `D` in `:StrapsAgents` |
| `tabline` | The tabline, when you have not set your own |
| `agents` | The `:StrapsAgents` styling |

## Header effects

Cinch's newest header and your message header show what Cinch is doing. When several effects apply to one header, the plugin picks one at random and keeps it until the list of possible effects changes. A chat with less than 52 columns for text gets plain headers. The `⟧` buckle stays open during a run, and flashes when it closes.

| Effect | Looks like | Meaning |
| --- | --- | --- |
| Ratchet | `⟦ Cinch   ═╪═╪═╪══` | One notch per finished tool call since your message, as many as fit. |
| Slack and taut | `⟦ Cinch   ═▔▔▔══▁▁▁══` | Cinch is thinking. The strap wobbles, then twangs tight at the first word or tool call. |
| Strain | `⟦ Cinch   ═≈═≈≈══` | A tool call has run for five seconds. It shakes more until 30 seconds. |
| Stitches | `⟦ Cinch ⟧══╳  ╳══╫╫══` | A call failed or was denied. It is sewn up once the same tool succeeds. |
| Braid | `⟦ Cinch ⟧═╳═─═╳═─` | Subagents are running, in different colors when your colorscheme has enough. |
| Tug of war | `⟦ you ⟧━━━◆═══⟦ Cinch ⟧` | Cinch needs your permission. It gets impatient, then naps. Say yes and Cinch wins; say no and you win. Core's modal prompts and policy consent requests show no winner. |
| Sag | `⟦ you ⟧ … ━━▂▂▁▁▂▂━━` | Your message has been empty for 30 seconds. |

## Keys in a chat

| Key | Action |
| --- | --- |
| `Ctrl-S` | Send your message and stop typing |
| `F2` | Open the menu |
| `i a o I A O` | In old messages, jump to your message and type there |
| `u` | Undo, unless that would shorten the conversation above your message |

The plugin keeps keys that you or straps mapped before the chat opened. `F2` also opens the menu outside a chat.

With `keys` on, typing never edits old messages: the first key you press there goes to your message. This includes keys you mapped yourself in insert mode. Normal-mode edits and pastes can still change old messages. `u` brings back text you deleted, and "Edit an old message" lets `u` remove text you added. To type in old messages, choose "Edit an old message" in the menu.

## The tree tab

`:StrapsTree` opens a new tab for the top-level chat above the chat in the current window, with every subagent under it. Run it again to return to that tab. In `:StrapsAgents`, `D` opens the tree tab that holds the agent under the cursor. `D` needs the `tree` option, and core's key legend does not list it.

```
 fix the parser  ⟦ tree: fix the parser ⟧                                                    ◆ fix the parser 2/3   2/3
straps Sonnet 5 — balanced (default)                 ● running ┃▸ system prompt · 412 lines····························
▸ system prompt · 692 lines····································┃
━━━━⟦ you ⟧━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━           ┃▸ bash··················································
                                                               ┃▸ read_file·············································
════⟦ Cinch ⟧ 1 call ═══════════════════════════════           ┃━━━━⟦ you ⟧ type your message here · F2 menu ━━━━━━━━━━━
                                                               ┃ ⟦ WORKING ⟧ ━━━◆━━━━━━ [Stop] [Add a note] [Menu F2]
▸ spawn························································┃▸ system prompt · 388 lines····························
════⟦ Cinch   1 call ═══════════════════════════════           ┃
                                                               ┃════⟦ Cinch ⟧ 2 calls ══════════════════════════════
▸ eval_lua·····················································┃
━━━━⟦ you ⟧ type your message here · F2 menu ━━━━━━━━━━━━━━━━━━┃▸ read_file·············································
                                                               ┃
 ⟦ WORKING ⟧ ━━━◆━━━━━━ [Stop] [Add a note] [Menu F2]            ⟦ COMMANDS ⟧ [Send Enter] [Menu F2] press i to type
━━⟦ timeline ⟧
                   │0s           │10s           │20s          │30s           │40s
⟦ fix the parser ⟧ ████▆▆▆▆░░░░░░░░░░███▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆ eval_lua 40s
 ⟦ read the tes… ⟧   █████▆▆▆▆▆▆▆▆▆▆     ⟧                                                      done 13s
 ⟦ patch lexer.… ⟧      █████▆▆▆▆▆▆▆▆▆╳███▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆▆ read_file 38s
straps://tree/2/timeline
```

**Layout.** The chat takes the left column and its subagents share a right column, when the screen has room for two 56-column chats and at least 8 rows beside the timeline. Otherwise each subagent gets a pane under the chat of `winminheight` rows (at least one) plus a winbar row, which `session_winbar = false` drops unless a `winbar` is set. The tree tab picks the layout when it opens and shows up to four subagents.

**Pane reuse.** When no room is left, a subagent that needs you takes the pane of one that has finished, or of a running one when no finished pane exists, and a running subagent takes a finished one's pane. The tree tab does not reuse the pane you are in or a pane whose window has `winfixbuf`. When a subagent that needs you or is running has no pane, the timeline title counts it as `+N not shown`, unless you closed its pane. If you close a subagent's pane, it stays closed until that subagent runs again or needs you. A pane you close while its subagent needs you opens again at once. Layout changes never move the cursor.

**Small screens.** When the screen has too few rows, or the screen becomes too narrow for a side-by-side tree tab's two 56-column chats, the tree tab keeps the chat, the timeline and the pane you are in, and closes the other panes.

**When straps stops managing the tab.** Wiping the top-level chat closes the timeline; straps stops managing the tree tab and leaves the tab and its other windows open for you to close. When the chat's window closes or moves to another tab, or "Start a new chat" replaces it, straps closes the timeline, stops managing the tree tab and leaves the panes open. If you close only the timeline, `:StrapsTree` opens it again.

**Timeline.** Each row is one chat. `█` is the model writing, `▆` is a tool call in that tool's color, `░` is time spent waiting on you, `╳` is a failed, denied or cancelled call (a call that straps never started after you stopped the run shows `╳` at the moment of the stop), and `⟧` marks where a run ended. Press `Enter` on a mark, or double-click it, to jump to that turn or tool call in the chat's pane. The timeline records runs that start after setup, and it keeps the newest 4000 model turns, tool calls and waits per chat. When a chat has no timing, its row says `no timing: hook removed` when `hook.on_progress` is removed, and `no timing: hook skips` when your hook has a different source and no event has arrived in this Neovim, and `no timing recorded in this Neovim` otherwise, such as for a chat whose runs all came before setup. The timeline buffer's filetype is `strapstimeline`; a `FileType strapstimeline` autocommand can change its keys and window options. During a run, the tree tab redraws the timeline when an event arrives or the bars move one column, and at least once a second. A layout pass that fails runs again every 5 seconds until it succeeds.

**Resizing.** `<C-w>_` and `:resize` work until the tree tab sets the sizes again, which it does when:
- a run of the top-level chat or one of its subagents starts or ends;
- a subagent starts or stops needing you;
- a window opens or closes in the tab;
- a tab opens or closes;
- the screen size or the `showtabline`, `laststatus`, `cmdheight`, `winheight`, `winminheight` or `winbar` option changes;
- you enter one of the tree tab's windows while the tab has more panes than fit;
- you run `:StrapsTree` again.

`<C-w>=` leaves the timeline's height alone. A `winheight` larger than the chat's height, or a `winwidth` that leaves the chat under 56 columns, resizes the tree tab's windows when you enter one, until the tree tab sets the sizes again.

**Windows the tree tab did not open.** While a split you or straps opened is in the tree tab, such as a location list or a question, the tree tab changes no sizes and opens no pane. The same holds while the chat window shows anything other than the top-level chat, or a pane shows anything other than one of the top-level chat's subagents, such as the top-level chat or a file you opened there with `:e`, or while you have moved one of the tree tab's windows out of the column or row the tree tab put it in, such as a pane moved with `<C-w>J`. Close a moved pane to end that freeze; that subagent's pane then reopens in place when there is room. Closing the moved chat window makes straps stop managing the tree tab, as described above. Close a moved timeline to end that freeze, then run `:StrapsTree` to reopen it. While the chat window shows something other than the chat, `:StrapsTree` from the chat opens a new tree tab and leaves the old tab as it is. A frozen tree tab still gives an existing pane to a subagent that needs you or is running, by the reuse rules above. Floating windows do not count.

**Limits.**
- When one batch of calls holds a denied call and a failed call with the same tool name, the timeline can draw the bar on the wrong one of the two.
- A turn that leaves no block, such as a reply with only hidden thinking, has no mark to jump to. `Enter` on it says so.
- The bar for the last call in a batch includes the time straps spends waiting for diagnostics after it.
- In a parallel batch, a call's bar runs from the start of the batch to its end, and a denied call there draws a bar ending in `╳`, because straps reports the call before it asks for permission.
- The timeline's marks are ambiguous-width characters. With `ambiwidth=double`, rows overflow the window and their colors shift, and the tree tab keeps your `fillchars` because Neovim rejects its window borders. While a tree tab is open, Neovim rejects `:set ambiwidth=double` with E835; close the tree tab first. In `:StrapsAgents` with `ambiwidth=double`, the context gauge takes more cells than 8 and the heading strap can end one cell short.
- Each agent keeps the lane color it first got until its top-level chat is wiped or its file renamed. Lane colors repeat once the colorscheme's distinct header colors run out: as early as the second row with `termguicolors` off, and with as few as two colors under some colorschemes with it on. A lane whose source color repeats or matches a state color is skipped, so a link you set on that `StrapsEyecandyLane` group does not show.
- The tree tab checks for an ended wait every half second, and on each redraw of a chat's statusline, so a wait's end can be drawn up to half a second late. Two waits with no check between them draw as one. When no tree tab holds the chat and its statusline is not on screen, a wait is drawn ending at the next event straps reports.
- If you redefine `hook.on_progress`, forward each event to `require('straps_eyecandy.statusline').progress(ctx.bufnr, ev)`, or the timeline records nothing.

### Core behavior with a pane

Each subagent pane is a full chat window, so straps treats that subagent the way it treats any chat you have open, the same as a chat you open with `Enter` in `:StrapsAgents`. Opening a pane adds the subagent's message area and leaves the buffer unmodified.
- **Findings:** `set_findings` fills the location list of the pane, or of another window showing that subagent. With `open = true`, straps opens the list under that window. When another subagent takes a pane, a location list you built in that window stays.
- **Since you left:** the `── since you left ──` divider marks what arrives after you leave a pane you entered.
- **Width:** a narrow pane narrows the waiting line and headers in that subagent's other windows.
- **Winbar:** a pane shows the session winbar until you enter it and leave it; after that, its chat text fills that row, as in any straps split.

## Tabline

When you have not set `tabline`, the plugin shows the tabs on the left. The plugin also takes the tabline back whenever `tabline` becomes empty, so set the `tabline = false` option to keep Neovim's built-in tabline. The right side shows each top-level chat, with the running/total count for the chat and its subagents and a glyph:

| Glyph | Meaning |
| --- | --- |
| `◆` filled in the NEEDS YOU label's colors (`StrapsEyecandyNeeds`), or bold in DiagnosticWarn's color when that fill has less than 1.5:1 contrast with the tabline | The chat or one of its subagents needs you |
| `◆` in `Keyword`'s color, or `DiagnosticHint`'s | The chat or one of its subagents is running |
| `∙` in `Comment`'s color | No run of the top-level chat has ended in this Neovim |
| `⟧` in `DiagnosticOk`'s color | The top-level chat's last run finished |
| `⟧` in `Comment`'s color | You stopped the top-level chat's last run |
| `⟧` in `DiagnosticError`'s color | The top-level chat's last run ended any other way: it failed, stalled, returned a blank reply or hit a limit |

With `termguicolors` on, any other glyph whose color has less than 3:1 contrast with the `TabLine` background is mixed toward black or white until it reaches 3:1. The `StrapsEyecandyTab*` groups copy the state colors when the colorscheme, `background` or `termguicolors` changes. The numbers at the far right are the running/total counts across every chat. When the chats do not fit, `+N` counts the ones left out, and the plugin drops the totals only when `+N` has no room. When the tabs do not fit, the plugin shortens their labels in the middle to no fewer than 12 cells, and with too many tabs `<N` and `N>` count the tabs left out on each side of the current one. Click a chat to switch to its tree tab. When it has no tree tab, straps focuses a window in this tab that shows the chat, or opens the chat in the current window. It opens a new tab instead when you are in a tree tab, in a floating or quickfix window, in a window with `winfixbuf`, or when changing the buffer would unload, delete or wipe the current one or need `!` to abandon its changes. Neovim's default `showtabline` is 1, which shows the tabline only with two or more tabs; 2 always shows it.

## Agents list

With `agents` on, `:StrapsAgents` draws each live agent's row over core's text: each section heading as a strap, tree guides by depth, each title in `⟦ ⟧`, a context gauge such as `═══╸      50%` when the window has at least 60 text columns, and the state. Saved session rows and the key legend keep core's text. A closed fold ends with the number of rows it hides. Search matches and the cursor column follow core's text under the drawing, so a match can highlight cells that do not line up with the drawn title. The animation of running rows uses Neovim's experimental `nvim__redraw`. When you redefine `fn.agents_render`, the plugin leaves the list alone.

## Custom statuslines

The plugin leaves a custom statusline alone. Add its buttons with:

```vim
%{%v:lua.require'straps_eyecandy'.statusline()%}
```

## Tests

```sh
export STRAPS_ROOT=/path/to/straps
export STRAPS_RENDER_ROOT=/path/to/straps-render.nvim
nix shell nixpkgs#luajitPackages.busted nixpkgs#luajitPackages.nlua -c sh -c 'for t in tests/*_spec.lua; do busted "$t" </dev/null || exit 1; done'
```

## License

MIT. See [LICENSE](LICENSE).
