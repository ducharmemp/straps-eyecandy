# Contributing to straps-eyecandy

## Run the tests

1. Point the tests at Straps and straps-render.nvim checkouts:

   ```sh
   export STRAPS_ROOT=/path/to/straps
   export STRAPS_RENDER_ROOT=/path/to/straps-render.nvim
   ```

2. From the repository root, run:

   ```sh
   nix shell nixpkgs#luajitPackages.busted nixpkgs#luajitPackages.nlua -c sh -c 'fail=0; for t in tests/*_spec.lua; do busted "$t" </dev/null || fail=1; done; exit $fail'
   ```

3. Check that every spec reports 0 failures. The loop runs every spec and exits with status 1 if any spec fails.

`nix develop --no-write-lock-file` gives a shell with the same tools and sets `STRAPS_ROOT` and `STRAPS_RENDER_ROOT` to the flake's pinned revisions when they are unset. `nix flake check --no-write-lock-file` runs every spec against those pinned revisions.

Known issue: neither a current Straps checkout nor the flake's pinned Straps revision passes every spec.

- Against a current Straps checkout, `tests/timeline_spec.lua` reports 3 errors with `straps.registry.define: tool.pa: declare exactly one of capability or capability_resolver`. The fixture at `tests/timeline_spec.lua:841` defines tools without a `capability` field, and current Straps rejects them. The other specs pass.
- The flake's pinned Straps revision (`40d6c5aa`) has no decorator support. With the `nix develop` defaults, every spec except `tests/setup_spec.lua` fails in `setup()` with `straps_eyecandy: update straps.nvim for decorator support`. `nix flake check` runs the specs against the same revision, so it fails as well.

## Documentation

Behavior changes go in `doc/straps-eyecandy.txt` in the same change. Change `README.md` only when the change alters the pitch, the requirements, the install steps, the quick start, the headline features or a data disclosure; the README holds no full option reference, limits or edge cases.
