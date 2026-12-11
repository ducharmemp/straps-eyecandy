# straps-eyecandy

straps-eyecandy makes [straps.nvim](https://github.com/ducharmemp/straps) usable by someone who does not know vim. The screen shows what each key does, and the mouse works.

![The home screen, with a menu to start a chat, take the tour, sign in or quit](doc/images/home.png)

![A chat in which Cinch reads two files, edits one and runs the test](doc/images/transcript.png)

- **Home screen:** opens when Neovim starts without a file. Start a chat, return to one, or take the tour.
- **Statusline buttons:** show whether you are typing, waiting or needed, with buttons for what you can do next. During a run, they also show what Cinch is doing and for how long.
- **Menu:** press F2 or click `[Menu F2]`. Actions list their vim key or command.
- **Colors:** each speaker's header is a strap that runs between two hues, and file, command, web and subagent tools each have their own hue. All hues come from your colorscheme.
- **Tour:** `:StrapsTour` teaches six actions in a practice buffer and sends nothing.

## Setup

Requires Neovim 0.11 or newer and straps.nvim.

```lua
require("straps").setup()
require("straps_eyecandy").setup()
```

With lazy.nvim, put those two lines in the plugin's `config` function; otherwise, put them in `~/.config/nvim/init.lua`. To give Cinch a model, choose "Sign in" on the home screen or run `:StrapsLogin`.

Run `:checkhealth straps_eyecandy` to check the result.

Each option is `true` by default. Set one to `false` to turn off that feature:

| Option | Feature |
| --- | --- |
| `headers` | Strap-shaped headers |
| `colors` | Header gradients, tool colors and filled statusline labels |
| `statusline` | Statusline buttons |
| `keys` | The keys below |
| `home` | The home screen at startup; `:StrapsHome` still opens it |
| `animate` | The moving mark during a run, and the header effects below (which also need `headers`) |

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

## Custom statuslines

The plugin leaves a custom statusline alone. Add its buttons with:

```vim
%{%v:lua.require'straps_eyecandy'.statusline()%}
```

## Tests

```sh
export STRAPS_ROOT=/path/to/straps
nix shell nixpkgs#luajitPackages.busted nixpkgs#luajitPackages.nlua -c sh -c 'for t in tests/*_spec.lua; do busted "$t" </dev/null || exit 1; done'
```

## License

MIT. See [LICENSE](LICENSE).
