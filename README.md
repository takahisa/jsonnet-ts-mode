# jsonnet-ts-mode

[![CI](https://github.com/takahisa/jsonnet-ts-mode/actions/workflows/ci.yml/badge.svg)](https://github.com/takahisa/jsonnet-ts-mode/actions/workflows/ci.yml)

A major mode for editing [Jsonnet](https://jsonnet.org/) in Emacs, powered by tree-sitter.
It uses the [sourcegraph/tree-sitter-jsonnet](https://github.com/sourcegraph/tree-sitter-jsonnet) grammar.

## Features

- Syntax highlighting in 4 levels
- Indentation that follows the `jsonnetfmt` layout, also while you type unfinished code
- Imenu and defun navigation for `local` bindings and object fields
- Comment commands for `//`, `#` and `/* */` comments
- Formatting with `jsonnetfmt`, with a variable for each of its options
- Formatting on save
- Per-project settings in `.dir-locals.el`

## Requirements

- Emacs 29.1 or later, built with tree-sitter support
- A C compiler and Git, to build the grammar
- `jsonnetfmt`, only for formatting. It comes with both the Go and the C++
  versions of Jsonnet.

## Installation

### Emacs 30 or later

```elisp
(use-package jsonnet-ts-mode
  :vc (:url "https://github.com/takahisa/jsonnet-ts-mode" :rev :newest)
  :config
  (unless (treesit-language-available-p 'jsonnet)
    (jsonnet-ts-mode-install-grammar)))
```

### Emacs 29

```elisp
(unless (package-installed-p 'jsonnet-ts-mode)
  (package-vc-install "https://github.com/takahisa/jsonnet-ts-mode"))

(use-package jsonnet-ts-mode
  :config
  (unless (treesit-language-available-p 'jsonnet)
    (jsonnet-ts-mode-install-grammar)))
```

### From a local copy

```elisp
(add-to-list 'load-path "/path/to/jsonnet-ts-mode")
(require 'jsonnet-ts-mode)
```

### The grammar

The `:config` code above builds the grammar the first time the package loads.
You can also build it yourself, once:

```
M-x jsonnet-ts-mode-install-grammar
```

Files that end in `.jsonnet` or `.libsonnet` open in `jsonnet-ts-mode`.

## Usage

| Key | Command | Description |
| --- | --- | --- |
| `C-c C-f` | `jsonnet-ts-mode-format-buffer` | Format the buffer with `jsonnetfmt` |
| `C-c C-t` | `jsonnet-ts-mode-format-check` | Check whether the buffer is formatted (`jsonnetfmt --test`) |
| `C-M-a` / `C-M-e` | `beginning-of-defun` / `end-of-defun` | Move to the start or end of a binding or field |
| `M-;` | `comment-dwim` | Comment or uncomment code |
| | `imenu` | Jump to a `local` binding or a field |

To change how much is highlighted, set `treesit-font-lock-level`
(1 is the least and 4 is the most; the Emacs default is 3).

## Formatting with jsonnetfmt

`jsonnet-ts-mode-format-buffer` formats the whole buffer.
If `jsonnetfmt` fails, for example because of a syntax error, the buffer does not change.

### Options

Each `jsonnetfmt` option has a variable. When the value is `nil`, the mode does not
pass the option, so `jsonnetfmt` uses its own default.

| Variable | Values | `jsonnetfmt` option |
| --- | --- | --- |
| `jsonnet-ts-mode-indent-offset` | number (default `2`) | `--indent` |
| `jsonnet-ts-mode-jsonnetfmt-string-style` | `nil`, `double`, `single`, `leave` | `--string-style` |
| `jsonnet-ts-mode-jsonnetfmt-comment-style` | `nil`, `hash`, `slash`, `leave` | `--comment-style` |
| `jsonnet-ts-mode-jsonnetfmt-max-blank-lines` | `nil`, number | `--max-blank-lines` |
| `jsonnet-ts-mode-jsonnetfmt-pad-arrays` | `nil`, `t`, `off` | `--[no-]pad-arrays` |
| `jsonnet-ts-mode-jsonnetfmt-pad-objects` | `nil`, `t`, `off` | `--[no-]pad-objects` |
| `jsonnet-ts-mode-jsonnetfmt-sort-imports` | `nil`, `t`, `off` | `--[no-]sort-imports` |
| `jsonnet-ts-mode-jsonnetfmt-use-implicit-plus` | `nil`, `t`, `off` | `--[no-]use-implicit-plus` |
| `jsonnet-ts-mode-jsonnetfmt-pretty-field-names` | `nil`, `t`, `off` | `--[no-]pretty-field-names` |

The mode also follows two of these options while you edit:

- `jsonnet-ts-mode-indent-offset` sets the indentation width for both the mode and
  `jsonnetfmt`, so the two always agree.
- When `jsonnet-ts-mode-jsonnetfmt-comment-style` is `hash`, comment commands insert `#`.
  Otherwise they insert `//`.

Two more variables control how `jsonnetfmt` runs:

| Variable | Default | Description |
| --- | --- | --- |
| `jsonnet-ts-mode-jsonnetfmt-command` | `"jsonnetfmt"` | The program to run |
| `jsonnet-ts-mode-jsonnetfmt-args` | `()` | Extra arguments. They come after all other options, so they win |

### Formatting on save

To format every Jsonnet buffer before it is saved, set `jsonnet-ts-mode-format-on-save`
to `t`. To do it in one buffer only, turn on `jsonnet-ts-mode-format-on-save-mode`.

If `jsonnetfmt` fails, Emacs still saves the buffer, without formatting, and shows the
reason in the echo area.

### Per-project settings

You can set all the variables in the options table, and `jsonnet-ts-mode-format-on-save`,
in `.dir-locals.el`. Emacs does not ask before it uses them.
This is useful when your CI runs `jsonnetfmt --test` with special options:

```elisp
((jsonnet-ts-mode . ((jsonnet-ts-mode-indent-offset . 4)
                     (jsonnet-ts-mode-jsonnetfmt-string-style . double)
                     (jsonnet-ts-mode-jsonnetfmt-pad-arrays . t)
                     (jsonnet-ts-mode-format-on-save . t))))
```

`jsonnet-ts-mode-jsonnetfmt-command` and `jsonnet-ts-mode-jsonnetfmt-args` are not safe
in `.dir-locals.el`, because they decide which program runs and with which arguments.
Emacs asks before it uses them.

## Other settings

| Variable | Default | Description |
| --- | --- | --- |
| `jsonnet-ts-mode-grammar-url` | `https://github.com/sourcegraph/tree-sitter-jsonnet` | Git repository of the grammar |

## Limitations

- Inside `/* */` comments and `|||` text blocks, the mode keeps the current indentation.
- `jsonnetfmt` lines up some lines with an earlier item, for example the arguments
  in `f(1,` and the next line. The mode does the same for complete code, but
  not always while you type: right after `RET` in unfinished code, a new line
  can get a different column. Once the code is complete, `TAB` or formatting
  moves it to the `jsonnetfmt` column, and it stays there.
- `jsonnetfmt` can only format a whole file, so you cannot format a region.

## Development

To byte-compile the package and run the ERT tests:

```
make compile
make test
```

The tests need the Jsonnet grammar. If it is not in the default place,
set `JSONNET_TS_GRAMMAR_DIR` to the directory that contains it:

```
make test JSONNET_TS_GRAMMAR_DIR=/path/to/grammar/dir
```

Without the grammar, the tests that need it are skipped.
The formatting tests also need `jsonnetfmt`.
To fail instead of skipping, set `JSONNET_TS_REQUIRE_ALL=1`.

### CI

GitHub Actions runs the tests on Emacs 29.1, 29.4, 30.2, 31.1 and the
development snapshot. CI uses a fixed commit of the grammar and fixed
versions of Go and `jsonnetfmt`; see `.github/workflows/ci.yml`.

The actions are locked to exact commits in `.github/workflows/actions.lock`
with [gh-actions-lock](https://github.com/github/gh-actions-lock), and the
`verify-lockfile` workflow checks the lockfile. After you add a workflow or
change a `uses:` line, update the lockfile:

```
gh extension install github/gh-actions-lock
gh actions-lock
```

Dependabot proposes action updates once a week, together with the lockfile.
It does not update `GRAMMAR_REV`, `JSONNETFMT_VERSION` or `GO_VERSION` in
`ci.yml`, so update them by hand.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
