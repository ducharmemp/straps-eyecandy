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

`tests/bench_critter.lua` measures the work per second of Cinch and the headers. The cost figures in `:help straps-eyecandy-critter` are the median of five runs at 100x40.

## Documentation

Behavior changes go in `doc/straps-eyecandy.txt` in the same change. Change `README.md` only when the change alters the pitch, the requirements, the install steps, the quick start, the headline features or a data disclosure; the README holds no full option reference, limits or edge cases.
