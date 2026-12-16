{
  description = "Treat Emacs Lisp objects as maps (map.el protocol via cl-defmethod)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      # One nixpkgs closure: the formatter shares our package set.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    /**
      The house Emacs package build, ERT run, lint gate, dev shell and
      formatter. Required: the harness lives there, never in this file, so a
      fix in the part reaches every package on its next `nix flake update`.
    */
    common.url = "github:nagy/common";
  };

  outputs =
    inputs@{
      flake-parts,
      treefmt-nix,
      common,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        treefmt-nix.flakeModule
        common.flakeModules.treefmt
        common.flakeModules.emacs
      ];

      /**
        Elisp is arch-independent, so one system is enough. Add
        `aarch64-linux` only when a consumer actually needs it.
      */
      systems = [ "x86_64-linux" ];

      perSystem =
        { pkgs, ... }:
        {
          /**
            Everything the two imported parts build hangs off this option:
            `packages.<name>`, `checks.<name>`, `checks.lint`,
            `devShells.<name>` and `devShells.default`. Do not hand-roll a
            `melpaBuild`, a `checkPhase` or a lint gate next to it.

            Version, description, licence, homepage and maintainers are read
            from the header of `mainFile` (= `<name>.el`). None of them is
            repeated here, and none of them is set in `meta` unless the header
            cannot carry it.
          */
          nagy.emacs = {
            enable = true;
            src = ./.;
            name = "map-extras";

            # `ts' methods byte-compile and the suite drives them, but the
            # installed package must not depend on it: the layer is optional.
            buildRequires = [ pkgs.emacsPackages.ts ];

            # ERT loads a test file, it does not compile it, so a warning-only
            # defect in the suite would only fire on the line that runs.
            tests.byteCompile = true;

            meta.longDescription = ''
              More configuration for the built-in map.el.  Adds the
              map.el generic functions `mapp', `map-do', `map-elt' and
              `map-put!' to buffers, overlays, windows, frames,
              processes, threads, keymaps, char-tables, markers, `url'
              objects and `ts' timestamps, plus an EIEIO object helper.

              Lookups default to `eq' for symbol and integer keys;
              char-table keys are characters or ranges and are
              dispatched directly.  Pass TESTFN explicitly for any
              other key type.  The package also defines
              `map-extras-transformer', a map that translates keys
              before it reaches an underlying map.
            '';
          };
        };
    };
}
