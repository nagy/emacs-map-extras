# AGENTS.md — emacs-map-extras

## Purpose

`map-extras.el`: single-file Emacs Lisp package that extends `map.el` to treat
Emacs Lisp objects as maps: buffers, windows, processes, markers, URLs
(`url-parse`), timestamps (`ts`), plus EIEIO and struct helpers
(`map-extras-define-for-struct`, `map-extras-transformer`). Emacs 27.1 or newer.

## Build and test

- `nix flake check` — the gate. `flake.nix` takes the house Emacs build from
  the `common` flake input: the package build byte-compiles with warnings as
  errors, byte-compiles and runs `test/*-test.el` under ERT, and `checks.lint`
  gates package-lint and checkdoc over `*.el test/*.el`. Test files follow the
  same header, docstring and prefix rules as the package.
- `nix develop` — Emacs with `ts` on the load path, plus the formatter.
- `nix fmt` — the house treefmt settings; only nixfmt matches a file here,
  because Elisp has no formatter in this stack and checkdoc plus package-lint
  guard its style.

## Rules

- Optional dependencies (`ts`, and the rest) load with `(when (require 'lib nil t)
  ...)` around the methods, plus `declare-function` for each accessor. Do not use
  `with-eval-after-load`: package-lint rejects it in packages, and that warning
  fails `checks.lint`.
- Name each `ert-deftest` with the package prefix,
  `map-extras-<unit>-<behavior>`.
- The ERT phase, supplied by the `common` flake module, loads `test/*-test.el`
  through a `failglob` glob, so a new test file needs no flake edit. Do not
  hardcode test file names there.

## Conventions

- Lexical binding, `;;;` section headers.
- Prefix internals with `map-extras--`.

## Testing

- ERT tests live in `test/`, one `<unit>-test.el` per source file.
- Shared fixtures go in `map-extras-test-helper.el`.

## Workflow

- Open recommendations live in git-bug (embedded tracker, `refs/bugs/*`), not in
  an Org file. Use `nix-shell -p git-bug --run 'git-bug bug'` to list them. See
  the "Tracker conventions and sync" issue.
