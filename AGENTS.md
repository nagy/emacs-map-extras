# AGENTS.md — emacs-map-extras

## Purpose

`map-extras.el`: single-file Emacs Lisp package that extends `map.el` to treat
Emacs Lisp objects as maps.  Emacs 27.1 or newer.

## Build and test

- `nix flake check` — the gate.
- `nix develop` — Emacs with `ts` on the load path, plus the formatter.
- `nix fmt` — formatter.

## Rules

- Optional dependencies (`ts`, and the rest) load with `(when (require 'lib nil t)
  ...)` around the methods, plus `declare-function` for each accessor.
- Name each `ert-deftest` with the package prefix,
  `map-extras-<unit>-<behavior>`.
- New test files are picked up automatically; do not hardcode test file names
  in `flake.nix`.

## Conventions

- Lexical binding, `;;;` section headers.
- Prefix internals with `map-extras--`.

## Testing

- ERT tests live in `test/`, one `<unit>-test.el` per source file.

## Workflow

- Open recommendations live in git-bug (embedded tracker, `refs/bugs/*`), not in
  an Org file. Use `nix-shell -p git-bug --run 'git-bug bug'` to list them. See
  the "Tracker conventions and sync" issue.
