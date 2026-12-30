{
  description = "straps-eyecandy: a home screen, menu, buttons and colors for people new to straps and vim";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    straps.url = "git+https://github.com/ducharmemp/straps";
    straps.inputs.nixpkgs.follows = "nixpkgs";
    straps-render = { url = "github:ducharmemp/straps-render.nvim"; flake = false; };
    neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";
  };

  outputs = { self, nixpkgs, straps, straps-render, ... }@inputs:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      nightlyPackages = system: inputs.neovim-nightly-overlay.inputs.nixpkgs.legacyPackages.${system}.extend (_: _: {
        neovim-unwrapped = inputs.neovim-nightly-overlay.packages.${system}.default;
      });

      mkRenderer = pkgs: pkgs.vimUtils.buildVimPlugin {
        pname = "straps-render.nvim";
        version = straps-render.shortRev or "dev";
        src = straps-render;
      };
      mkEyecandy = pkgs: pkgs.vimUtils.buildVimPlugin {
        pname = "straps-eyecandy";
        version = self.shortRev or self.dirtyShortRev or "dev";
        src = self;
        dependencies = [ (mkRenderer pkgs) ];
        meta = {
          description = "Beginner-friendly interface for straps.nvim sessions";
          license = nixpkgs.lib.licenses.mit;
        };
      };

      mkTrynix = pkgs: pkgs.wrapNeovimUnstable pkgs.neovim-unwrapped {
        plugins = [ straps.packages.${pkgs.stdenv.hostPlatform.system}.default (mkEyecandy pkgs) ];
        waylandSupport = false;
        luaRcContent = ''require("straps").setup({}) require("straps-render").setup() require("straps_eyecandy").setup({})'';
        wrapperArgs = [ "--prefix" "PATH" ":" (nixpkgs.lib.makeBinPath [ pkgs.curl pkgs.ripgrep ]) ];
      };
    in
    {
      packages = forAllSystems (pkgs: rec {
        straps-eyecandy = mkEyecandy pkgs;
        trynix = mkTrynix pkgs;
        default = straps-eyecandy;
      });

      overlays.default = final: prev: {
        vimPlugins = prev.vimPlugins // { straps-eyecandy = mkEyecandy final; };
      };


      nixvimModules = rec {
        straps-eyecandy = { lib, config, pkgs, ... }:
          let
            cfg = config.plugins.straps-eyecandy;
          in
          {
            options.plugins.straps-eyecandy = {
              enable = lib.mkEnableOption "straps-eyecandy, a beginner-friendly straps interface";
              package = lib.mkOption {
                type = lib.types.package;
                default = mkEyecandy pkgs;
                defaultText = lib.literalExpression ''straps-eyecandy.packages.''${system}.default'';
                description = "The straps-eyecandy plugin package.";
              };
              settings = lib.mkOption {
                type = with lib.types; attrsOf anything;
                default = { };
                example = { home = false; };
                description = ''
                  Passed verbatim to require("straps_eyecandy").setup(). See the
                  defaults table in lua/straps_eyecandy/config.lua for every key.
                '';
              };
            };
            config = lib.mkIf cfg.enable {
              extraPlugins = [ cfg.package ];
              extraConfigLua = lib.mkAfter ''
                local renderer = require("straps-render")
                if not renderer.ready() then renderer.setup() end
                require("straps_eyecandy").setup(${lib.generators.toLua { } cfg.settings})
              '';
            };
          };
        default = straps-eyecandy;
      };

      checks = nixpkgs.lib.genAttrs systems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          mkTests = pkgs: pkgs.stdenvNoCC.mkDerivation {
            name = "straps-eyecandy-tests";
            src = self;
            nativeBuildInputs = [
              pkgs.neovim pkgs.curl pkgs.git
              pkgs.luajitPackages.busted pkgs.luajitPackages.nlua
            ];
            dontBuild = true;
            doCheck = true;
            checkPhase = ''
              export HOME=$TMPDIR
              export XDG_DATA_HOME=$TMPDIR/data XDG_STATE_HOME=$TMPDIR/state XDG_CACHE_HOME=$TMPDIR/cache
              export STRAPS_ROOT=${straps}
              export STRAPS_RENDER_ROOT=${straps-render}
              fail=0
              for t in tests/*_spec.lua; do
                echo "== $t"
                busted "$t" || fail=1
              done
              [ "$fail" = 0 ]
            '';
            installPhase = "touch $out";
          };
        in
        {
          tests = mkTests pkgs;
        }
        // nixpkgs.lib.optionalAttrs (inputs.neovim-nightly-overlay.packages ? ${system}) {
          tests-nightly = mkTests (nightlyPackages system);
        });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.neovim pkgs.curl pkgs.git
            pkgs.luajitPackages.busted pkgs.luajitPackages.nlua
          ];
          shellHook = ''
            export STRAPS_ROOT=''${STRAPS_ROOT:-${straps}}
            export STRAPS_RENDER_ROOT=''${STRAPS_RENDER_ROOT:-${straps-render}}
          '';
        };
      });
    };
}
