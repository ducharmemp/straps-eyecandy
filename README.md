# straps-eyecandy

Adds a home screen, menus, statusline buttons and mouse support, so you need less Vim knowledge to use Straps. An extension for [Straps](https://github.com/ducharmemp/straps).

![The home screen, with a menu to "Start a new chat", take the tour, sign in or quit](doc/images/home.png)

![A session in which the agent reads two files, edits one and runs the test](doc/images/transcript.png)

Cinch is the name Straps gives the agent, and the screens call a Straps session a "chat". The menu and the statusline buttons show what each key does.

- **Home screen:** opens when Neovim starts without a file. Start a session, return to one, sign in or take the tour. In a Neovim window with at least 36 rows and with `termguicolors` on, the logo is a turning 3D buckle. The last character of each recent chat's strap shows how the chat ended; `:help straps-eyecandy-home` lists the characters.
- **Statusline buttons:** show whether you are typing, Cinch is working, or Cinch needs your permission or an answer, with buttons for what you can do next. During a run, they also show what Cinch is doing and for how long.
- **Menu:** press F2 or click `[Menu F2]`. Most actions list their Vim key or command.
- **Colors:** each speaker's header is a strap. A strap is a line of box-drawing characters whose color shifts from one hue to another along the line. File, command, web and subagent tools each have their own hue, all taken from your colorscheme.
- **Tour:** `:StrapsTour` walks you through a practice chat. Type a message, find a reply and answer a permission request. The tour sends nothing and runs no commands. In a chat, press F2 and choose **Every key and command** to look up shortcuts.
- **Tree tab:** `:StrapsTree` opens a tab with a session, its live subagents in their own panes, and a timeline of what each one did and when.
- **Tabline:** the row of tabs at the top of the screen shows every top-level session with its state.
- **Agent dashboard:** `:StrapsAgents` draws its rows with the same straps as a session.
- **Cinch in the session:** with `critter = true`, a small buckle walks around in the session and shows what Cinch is doing. Off by default.

straps-eyecandy makes no network requests of its own. The extension adds nothing to what Straps sends to your session's provider; it sends nothing itself and costs nothing on its own. See `:help straps-eyecandy-data`; `:help straps-privacy` lists what Straps sends.

## Requirements

Neovim 0.12 or newer, a Straps version with `straps.ui.set_provider`, and [straps-render.nvim](https://github.com/ducharmemp/straps-render.nvim) set up before this extension.

## Install

Included in [straps-suite](https://github.com/ducharmemp/straps-suite) as `extensions.eyecandy`. straps-suite turns it on by default when `extensions.render` is on and calls its `setup()`; pass options in `extensions.eyecandy`.

Try it with the suite's `trynix`, a flake package that starts Neovim with straps-suite, which includes this extension. Without a key for TypeSafe, a third-party rating service, the suite's classifier denies every tool call it assesses; with a key it sends agent tool calls to TypeSafe, and some of them to Anthropic or OpenAI under your login. Enter the key with `read -rs TYPESAFE_API_KEY && export TYPESAFE_API_KEY` first. Then run `nix run github:ducharmemp/straps-suite#trynix`. This repository's own `trynix` pins an older Straps and fails at startup.

## Quick start

Start Neovim without a file. The home screen opens. Choose "Sign in" and a provider to give Cinch a model, then "Start a new chat". Press F2 at any time for the menu.

## Standalone install

lazy.nvim:

```lua
{
  'ducharmemp/straps-eyecandy',
  lazy = false,
  dependencies = {
    'ducharmemp/straps',
    { 'ducharmemp/straps-render.nvim', main = 'straps-render', opts = {} },
  },
  main = 'straps_eyecandy',
  opts = {},
}
```

Keep your Straps spec with its `setup()` call; lazy.nvim runs it before this extension's setup.

vim.pack (requires Neovim 0.12):

```lua
vim.pack.add({
  'https://github.com/ducharmemp/straps',
  'https://github.com/ducharmemp/straps-render.nvim',
  'https://github.com/ducharmemp/straps-eyecandy',
})
require('straps').setup()
require('straps-render').setup()
require('straps_eyecandy').setup()
```

After lazy.nvim or vim.pack installs the plugins, build the Straps tree-sitter parser, which straps-render.nvim needs (`:help straps-parser`). Skip this step if your Straps lazy.nvim spec has the `build` line from the [Straps README](https://github.com/ducharmemp/straps#install) or you install Straps' Nix package; both provide the parser. Otherwise:

1. Print the Straps plugin directory: `:echo globpath(&packpath, 'pack/*/*/straps')` (vim.pack) or `:echo stdpath('data') .. '/lazy/straps'` (lazy.nvim).
2. In that directory, run:
   ```sh
   mkdir -p parser
   cc -shared -fPIC -O2 -I tree-sitter-straps/src tree-sitter-straps/src/parser.c -o parser/straps.so
   ```
3. Restart Neovim. `:checkhealth straps` reports the parser as available. Repeat these steps after each Straps update, because the grammar can change.

Nixvim flake inputs:

```nix
{
  inputs.straps.url = "github:ducharmemp/straps";
  inputs.straps-eyecandy.url = "github:ducharmemp/straps-eyecandy";
}
```

Nixvim configuration (the eyecandy package brings straps-render.nvim and sets it up):

```nix
{
  imports = [
    inputs.straps.nixvimModules.default
    inputs.straps-eyecandy.nixvimModules.default
  ];
  plugins.straps.enable = true;
  plugins.straps-eyecandy.enable = true;
  plugins.straps-eyecandy.settings = { };
}
```

The module passes `plugins.straps-eyecandy.settings` to `require("straps_eyecandy").setup()`; see `:help straps-eyecandy-options`. If render-markdown.nvim is installed, remove `straps` from its `file_types`.

## Configuration

Every feature is on by default except `critter`. Set an option to `false` to turn it off. Set `critter` to `true` to turn it on; it also needs `headers` and `animate`.

```lua
require('straps_eyecandy').setup({ home = false, tabline = false, critter = true })
```

## Documentation

`:help straps-eyecandy` lists every option, the keys, the header effects that show what Cinch is doing, the tree tab and the colors. `:checkhealth straps_eyecandy` checks the setup.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for the test command.

## License

MIT. See [LICENSE](LICENSE).
