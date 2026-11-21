# AGENTS.md — emacs-map-extras

## Purpose

`map-extras.el`: single-file Emacs Lisp package that extends `map.el` to treat
Emacs Lisp objects as maps: buffers, windows, processes, markers, URLs
(`url-parse`), timestamps (`ts`), plus EIEIO and struct helpers
(`map-extras-define-for-struct`, `map-extras-transformer`). Emacs 27.1 or newer.

## Build and test

- `emacs --batch -L . -f batch-byte-compile map-extras.el && rm -f
  map-extras.elc` — byte-compile before committing.
- `checks.lint` — package-lint and checkdoc over `*.el test/*.el`. Test files
  follow the same header, docstring and prefix rules as the package.

## Rules

- Optional dependencies (`ts`, and the rest) load with `(when (require 'lib nil t)
  ...)` around the methods, plus `declare-function` for each accessor. Do not use
  `with-eval-after-load`: package-lint rejects it in packages, and that warning
  fails `checks.lint`.
- Name each `ert-deftest` with the package prefix,
  `map-extras-<unit>-<behavior>`.
- The flake `checkPhase` loads `test/*-test.el` through a `failglob` glob, so a
  new test file needs no flake edit. Do not hardcode test file names there.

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
