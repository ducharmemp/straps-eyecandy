# Contributing to straps-eyecandy

## Run the tests

1. Point the tests at Straps and straps-render.nvim checkouts:

   ```sh
   export STRAPS_ROOT=/path/to/straps
   export STRAPS_RENDER_ROOT=/path/to/straps-render.nvim
   export STRAPS_LAYOUT_ROOT=/path/to/straps-layout
   ```

   `STRAPS_LAYOUT_ROOT` is optional. Without it, `tests/tree_spec.lua` reports its agent view tests as one pending test. The flake does not set it.

2. From the repository root, run:

   ```sh
   nix shell nixpkgs#luajitPackages.busted nixpkgs#luajitPackages.nlua -c sh -c 'fail=0; for t in tests/*_spec.lua; do busted "$t" </dev/null || fail=1; done; exit $fail'
   ```

3. Check that every spec reports 0 failures. The loop runs every spec and exits with status 1 if any spec fails.

`nix develop --no-write-lock-file` gives a shell with the same tools and sets `STRAPS_ROOT` and `STRAPS_RENDER_ROOT` to the flake's pinned revisions when they are unset. `nix flake check --no-write-lock-file` runs every spec against those pinned revisions.

The `tests-nightly` check runs the same tests on the Neovim nightly that `flake.lock` pins, on every system except `x86_64-darwin`. A weekly CI run uses the newest nightly.

`tests/bench_critter.lua` measures the work per second of Cinch and the headers. The cost figures in `:help straps-eyecandy-critter` are the median of five runs at 100x40.

`tests/bench_headers.lua` shows a parent session in two tab pages, with four subagent sessions in splits of the second tab, two of them streaming. After a 4 s warm-up it measures 10 s and prints one line: CPU share, the share of time a 10 ms timer ran late, the longest stall, the `getwininfo` calls from `headers.lua` with their time and how many read a window of another tab, tree-sitter tree changes, and `redrawstatus` commands. It needs the variables from step 1 of "Run the tests" and a directory with a JSON tree-sitter parser and highlights query. Two more variables change what the two sessions stream: `STRAPS_BENCH_BLOCK_LINES=200` puts at least 200 lines of short Markdown nodes (whole copies of a 13-line passage with a paragraph, a heading, a list and a closed code block) in each streaming block before the warm-up, and `STRAPS_BENCH_FENCE=1` opens a fenced code block there, so the streamed text is one Markdown node that grows:

```sh
STRAPS_BENCH_JSON_RTP=/path/to/dir-with-parser-and-queries nvim -l tests/bench_headers.lua
```

The directory holds `parser/json.so` and `queries/json/highlights.scm`. Check that the line reports more than 0 `getwininfo` calls and 0 on another tab's windows. Compare figures as the median of five runs.

## Documentation

Behavior changes go in `doc/straps-eyecandy.txt` in the same change. Change `README.md` only when the change alters the pitch, the requirements, the install steps, the quick start, the headline features or a data disclosure; the README holds no full option reference, limits or edge cases.
