# jsonnet-ts-mode

A major mode for editing [Jsonnet](https://jsonnet.org/) in Emacs, powered by tree-sitter.

It uses the [sourcegraph/tree-sitter-jsonnet](https://github.com/sourcegraph/tree-sitter-jsonnet) grammar.

## Features

- Syntax highlighting (4 levels, see `treesit-font-lock-level`)
- Indentation
- Imenu for `local` bindings and object fields
- Defun navigation (`C-M-a` / `C-M-e`) over bindings and fields
- Comment commands for `//`, `#` and `/* */`
- Formatting with `jsonnetfmt` (`C-c C-f`), with all `jsonnetfmt` options
- Formatting on save
- Check whether a buffer is formatted (`C-c C-t`)

## Requirements

- Emacs 29.1 or later, built with tree-sitter support
- A C compiler (to build the grammar)
- `jsonnetfmt` (optional, for formatting)

## Installation

### Emacs 30 or later (`use-package` with `:vc`)

```elisp
(use-package jsonnet-ts-mode
  :vc (:url "https://github.com/takahisa/jsonnet-ts-mode" :rev :newest)
  :mode "\\.\\(?:jsonnet\\|libsonnet\\)\\'"
  :config
  (unless (treesit-language-available-p 'jsonnet)
    (jsonnet-ts-mode-install-grammar)))
```

### Emacs 29

```elisp
(unless (package-installed-p 'jsonnet-ts-mode)
  (package-vc-install "https://github.com/takahisa/jsonnet-ts-mode"))

(use-package jsonnet-ts-mode
  :mode "\\.\\(?:jsonnet\\|libsonnet\\)\\'"
  :config
  (unless (treesit-language-available-p 'jsonnet)
    (jsonnet-ts-mode-install-grammar)))
```

### Grammar

The grammar is built automatically by the `:config` above.
You can also build it by hand with:

```
M-x jsonnet-ts-mode-install-grammar
```

## Customization

| Variable | Default | Description |
| --- | --- | --- |
| `jsonnet-ts-mode-indent-offset` | `2` | Indentation width. Also passed to `jsonnetfmt` as `--indent` |
| `jsonnet-ts-mode-grammar-url` | sourcegraph/tree-sitter-jsonnet | Grammar repository |
| `jsonnet-ts-mode-jsonnetfmt-command` | `"jsonnetfmt"` | Formatter command |
| `jsonnet-ts-mode-jsonnetfmt-args` | `()` | Extra formatter arguments. They come last, so they win |
| `jsonnet-ts-mode-format-on-save` | `nil` | Format with `jsonnetfmt` before saving |

## Formatting with jsonnetfmt

`C-c C-f` (`jsonnet-ts-mode-format-buffer`) formats the whole buffer.
If `jsonnetfmt` fails, for example because of a syntax error, the buffer is not changed.
`C-c C-t` (`jsonnet-ts-mode-format-check`) tells you whether the buffer is already formatted
(`jsonnetfmt --test`).

### Options

Each `jsonnetfmt` option has a variable. `nil` means that the flag is not passed,
so `jsonnetfmt` uses its own default.

| Variable | Values | `jsonnetfmt` option |
| --- | --- | --- |
| `jsonnet-ts-mode-indent-offset` | number | `--indent` |
| `jsonnet-ts-mode-jsonnetfmt-string-style` | `nil`, `double`, `single`, `leave` | `--string-style` |
| `jsonnet-ts-mode-jsonnetfmt-comment-style` | `nil`, `hash`, `slash`, `leave` | `--comment-style` |
| `jsonnet-ts-mode-jsonnetfmt-max-blank-lines` | `nil`, number | `--max-blank-lines` |
| `jsonnet-ts-mode-jsonnetfmt-pad-arrays` | `nil`, `t`, `off` | `--[no-]pad-arrays` |
| `jsonnet-ts-mode-jsonnetfmt-pad-objects` | `nil`, `t`, `off` | `--[no-]pad-objects` |
| `jsonnet-ts-mode-jsonnetfmt-sort-imports` | `nil`, `t`, `off` | `--[no-]sort-imports` |
| `jsonnet-ts-mode-jsonnetfmt-use-implicit-plus` | `nil`, `t`, `off` | `--[no-]use-implicit-plus` |
| `jsonnet-ts-mode-jsonnetfmt-pretty-field-names` | `nil`, `t`, `off` | `--[no-]pretty-field-names` |

The mode follows two of these options while you edit:

- The indentation uses the same width as `jsonnetfmt`.
- With `jsonnet-ts-mode-jsonnetfmt-comment-style` set to `hash`, comment commands
  such as `M-;` insert `#`. Otherwise they insert `//`.

### Per-project settings

The variables in the table above and `jsonnet-ts-mode-format-on-save` are safe
as directory variables. To match the options that your CI passes to
`jsonnetfmt --test`, put them in `.dir-locals.el`:

```elisp
((jsonnet-ts-mode . ((jsonnet-ts-mode-indent-offset . 4)
                     (jsonnet-ts-mode-jsonnetfmt-string-style . double)
                     (jsonnet-ts-mode-jsonnetfmt-pad-arrays . t)
                     (jsonnet-ts-mode-format-on-save . t))))
```

`jsonnet-ts-mode-jsonnetfmt-command` and `jsonnet-ts-mode-jsonnetfmt-args` are not
safe as directory variables, because they decide which program runs and how.

### Formatting on save

Set `jsonnet-ts-mode-format-on-save` to `t` to format every Jsonnet buffer before
it is saved, or turn on `jsonnet-ts-mode-format-on-save-mode` in one buffer.
If `jsonnetfmt` fails, the buffer is saved without formatting and the reason
is shown in the echo area.

## Limitations

Inside `/* */` comments and `|||` text blocks, the current indentation is kept as it is.

`jsonnetfmt` can only format a whole file, so there is no command to format a region.

## Development

Byte-compile and run the ERT tests with:

```
make compile
make test
```

The tests need the Jsonnet grammar. If it is not in the default place,
set `JSONNET_TS_GRAMMAR_DIR` to the directory that holds it:

```
make test JSONNET_TS_GRAMMAR_DIR=/path/to/grammar/dir
```

Without the grammar, the tests that need it are skipped.
`jsonnetfmt` is needed only for the formatting tests.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
