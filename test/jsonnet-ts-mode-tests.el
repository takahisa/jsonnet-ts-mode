;;; jsonnet-ts-mode-tests.el --- Tests for jsonnet-ts-mode  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Run with:
;;
;;   make test
;;
;; The tests need the Jsonnet grammar.  Set JSONNET_TS_GRAMMAR_DIR to
;; the directory that holds it, or install it in the usual place with
;; `jsonnet-ts-mode-install-grammar'.  Without the grammar, the tests
;; are skipped.

;;; Code:

(require 'ert)
(require 'imenu)
(require 'elec-pair)
(require 'jsonnet-ts-mode)

(defconst jsonnet-ts-mode-tests--dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of this file.")

(let ((dir (getenv "JSONNET_TS_GRAMMAR_DIR")))
  (when (and dir (not (string-empty-p dir)))
    (add-to-list 'treesit-extra-load-path (expand-file-name dir))))

(defun jsonnet-ts-mode-tests--resource (name)
  "Return the absolute file name of the test resource NAME."
  (expand-file-name (concat "resources/" name) jsonnet-ts-mode-tests--dir))

(defmacro jsonnet-ts-mode-tests--with-buffer (text &rest body)
  "Run BODY in a `jsonnet-ts-mode' buffer that contains TEXT.
If TEXT contains \"<point>\", point is put there and the marker is removed.
Otherwise point is at the start of the buffer."
  (declare (indent 1) (debug t))
  `(progn
     (skip-unless (treesit-ready-p 'jsonnet t))
     (with-temp-buffer
       (insert ,text)
       (let ((treesit-font-lock-level 4))
         (jsonnet-ts-mode))
       (goto-char (point-min))
       (when (search-forward "<point>" nil t)
         (replace-match ""))
       ,@body)))

(defun jsonnet-ts-mode-tests--face-at (string &optional nth)
  "Return the face of the NTH match (default 1) of STRING in the buffer."
  (font-lock-ensure)
  (save-excursion
    (goto-char (point-min))
    (search-forward string nil nil (or nth 1))
    (get-text-property (match-beginning 0) 'face)))

(defmacro jsonnet-ts-mode-tests--with-default-options (&rest body)
  "Run BODY with every jsonnetfmt option at its default value."
  (declare (indent 0) (debug t))
  `(let ((jsonnet-ts-mode-indent-offset 2)
         (jsonnet-ts-mode-jsonnetfmt-args nil)
         (jsonnet-ts-mode-jsonnetfmt-string-style nil)
         (jsonnet-ts-mode-jsonnetfmt-comment-style nil)
         (jsonnet-ts-mode-jsonnetfmt-max-blank-lines nil)
         (jsonnet-ts-mode-jsonnetfmt-pad-arrays nil)
         (jsonnet-ts-mode-jsonnetfmt-pad-objects nil)
         (jsonnet-ts-mode-jsonnetfmt-sort-imports nil)
         (jsonnet-ts-mode-jsonnetfmt-use-implicit-plus nil)
         (jsonnet-ts-mode-jsonnetfmt-pretty-field-names nil)
         (jsonnet-ts-mode-format-on-save nil))
     ,@body))

(defun jsonnet-ts-mode-tests--file-text (file)
  "Return the content of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (buffer-string)))

(defun jsonnet-ts-mode-tests--flatten (text)
  "Remove the indentation of every line in TEXT."
  (replace-regexp-in-string "^[ \t]+" "" text))

;;; Requirements

(ert-deftest jsonnet-ts-mode-test-requirements ()
  "Fail when the grammar or jsonnetfmt is missing.
Without them, most tests are skipped, and a test run could pass
without testing anything.  This test runs only when the
environment variable JSONNET_TS_REQUIRE_ALL is set, as in CI."
  (skip-unless (getenv "JSONNET_TS_REQUIRE_ALL"))
  (should (treesit-language-available-p 'jsonnet))
  (should (executable-find jsonnet-ts-mode-jsonnetfmt-command)))

;;; Mode setup

(ert-deftest jsonnet-ts-mode-test-auto-mode ()
  (should (eq (assoc-default "foo.jsonnet" auto-mode-alist #'string-match)
              'jsonnet-ts-mode))
  (should (eq (assoc-default "foo.libsonnet" auto-mode-alist #'string-match)
              'jsonnet-ts-mode)))

(ert-deftest jsonnet-ts-mode-test-queries-compile ()
  "Every font-lock query is valid for the grammar."
  (skip-unless (treesit-ready-p 'jsonnet t))
  (dolist (setting jsonnet-ts-mode--font-lock-settings)
    (should (treesit-query-compile 'jsonnet (car setting) t))))

;;; Font-lock

(ert-deftest jsonnet-ts-mode-test-font-lock-comments ()
  (jsonnet-ts-mode-tests--with-buffer "// a\n# b\n/* c */ {}\n"
    (should (eq (jsonnet-ts-mode-tests--face-at "// a") 'font-lock-comment-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "# b") 'font-lock-comment-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "/* c */") 'font-lock-comment-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-keywords ()
  (jsonnet-ts-mode-tests--with-buffer
      "local x = import 'a.libsonnet';
{ a: if x then error 'e' else [i for i in x], b: f(1) tailstrict }"
    (dolist (kw '("local" "import" "if" "then" "error" "else" "for" " in "
                  "tailstrict"))
      (should (eq (jsonnet-ts-mode-tests--face-at (string-trim kw))
                  'font-lock-keyword-face)))))

(ert-deftest jsonnet-ts-mode-test-font-lock-literals ()
  (jsonnet-ts-mode-tests--with-buffer
      "{ s: 'a\\n', n: -1.5e3, t: true, f: false, z: null }"
    (should (eq (jsonnet-ts-mode-tests--face-at "'a") 'font-lock-string-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "\\n") 'font-lock-escape-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "1.5e3") 'font-lock-number-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "true") 'font-lock-constant-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "false") 'font-lock-constant-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "null") 'font-lock-constant-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-escapes ()
  (jsonnet-ts-mode-tests--with-buffer
      "[\"t\\ty\", 'q\\'', '\\u00e9', @'v\\n', \"\\\\\"]"
    (should (eq (jsonnet-ts-mode-tests--face-at "\\t") 'font-lock-escape-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "\\'") 'font-lock-escape-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "\\u00e9") 'font-lock-escape-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "\\\\") 'font-lock-escape-face))
    ;; No escapes in verbatim strings.
    (should (eq (jsonnet-ts-mode-tests--face-at "\\n") 'font-lock-string-face))
    ;; Plain text around an escape keeps the string face.
    (should (eq (jsonnet-ts-mode-tests--face-at "y\"") 'font-lock-string-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-text-block ()
  (jsonnet-ts-mode-tests--with-buffer "{\n  t: |||\n    hello\n  |||,\n}\n"
    (should (eq (jsonnet-ts-mode-tests--face-at "hello") 'font-lock-string-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-builtins ()
  (jsonnet-ts-mode-tests--with-buffer "{ a: std.length(self.b) + $.c + super.d }"
    (should (eq (jsonnet-ts-mode-tests--face-at "std") 'font-lock-builtin-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "self") 'font-lock-builtin-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "$") 'font-lock-builtin-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "super") 'font-lock-builtin-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-definitions ()
  (jsonnet-ts-mode-tests--with-buffer
      "local add(a, b=1) = a + b;
local v = 1;
{ name: v, fn(x):: x, [v]: 1, call: add(1, b=2), acc: v.prop }"
    (should (eq (jsonnet-ts-mode-tests--face-at "add") 'font-lock-function-name-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "a,") 'font-lock-variable-name-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "v =") 'font-lock-variable-name-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "name") 'font-lock-property-name-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "fn") 'font-lock-function-name-face))
    ;; A computed field name is an expression, not a property name.
    (should (eq (jsonnet-ts-mode-tests--face-at "v]") 'font-lock-variable-use-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "add" 2) 'font-lock-function-call-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "b=2") 'font-lock-variable-name-face))
    (should (eq (jsonnet-ts-mode-tests--face-at "prop") 'font-lock-property-use-face))))

(ert-deftest jsonnet-ts-mode-test-font-lock-method-call ()
  (jsonnet-ts-mode-tests--with-buffer "std.join(',', [])"
    (should (eq (jsonnet-ts-mode-tests--face-at "join") 'font-lock-function-call-face))))

;;; Indentation

;; The fixtures are jsonnetfmt output.  The mode must indent them the
;; same way, or each save with jsonnetfmt and each re-indent with the
;; mode would move the same lines back and forth.

(defconst jsonnet-ts-mode-tests--jsonnetfmt-fixtures
  '("indent.jsonnet" "align.jsonnet")
  "Test resources that are jsonnetfmt output with the default options.")

(defun jsonnet-ts-mode-tests--resource-text (name)
  "Return the content of the test resource NAME."
  (jsonnet-ts-mode-tests--file-text (jsonnet-ts-mode-tests--resource name)))

(ert-deftest jsonnet-ts-mode-test-indent-flattened-fixtures ()
  "Re-indenting a flattened fixture gives the jsonnetfmt layout back."
  (dolist (name jsonnet-ts-mode-tests--jsonnetfmt-fixtures)
    (let ((expected (jsonnet-ts-mode-tests--resource-text name)))
      (jsonnet-ts-mode-tests--with-buffer
          (jsonnet-ts-mode-tests--flatten expected)
        (indent-region (point-min) (point-max))
        (should (equal (list name (buffer-string)) (list name expected)))))))

(ert-deftest jsonnet-ts-mode-test-indent-keeps-jsonnetfmt-output ()
  "Re-indenting jsonnetfmt output changes nothing."
  (dolist (name jsonnet-ts-mode-tests--jsonnetfmt-fixtures)
    (let ((expected (jsonnet-ts-mode-tests--resource-text name)))
      (jsonnet-ts-mode-tests--with-buffer expected
        (indent-region (point-min) (point-max))
        (should (equal (list name (buffer-string)) (list name expected)))))))

(ert-deftest jsonnet-ts-mode-test-fixtures-are-jsonnetfmt-output ()
  "The fixtures are still what jsonnetfmt writes.
This fails when a new jsonnetfmt version changes its layout; then
the fixtures, and maybe the indentation rules, need an update."
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (dolist (name jsonnet-ts-mode-tests--jsonnetfmt-fixtures)
      (jsonnet-ts-mode-tests--with-buffer
          (jsonnet-ts-mode-tests--resource-text name)
        (should (equal (list name (jsonnet-ts-mode-format-check))
                       (list name t)))))))

(ert-deftest jsonnet-ts-mode-test-indent-agrees-with-jsonnetfmt ()
  "With other widths, re-indenting jsonnetfmt output changes nothing."
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (dolist (offset '(3 4))
      (dolist (name jsonnet-ts-mode-tests--jsonnetfmt-fixtures)
        (jsonnet-ts-mode-tests--with-buffer
            (jsonnet-ts-mode-tests--resource-text name)
          (setq-local jsonnet-ts-mode-indent-offset offset)
          (jsonnet-ts-mode-format-buffer)
          (let ((formatted (buffer-string)))
            (indent-region (point-min) (point-max))
            (should (equal (list name offset (buffer-string))
                           (list name offset formatted)))))))))

(ert-deftest jsonnet-ts-mode-test-indent-keeps-text-block ()
  "The content of a ||| text block keeps its indentation."
  (let ((text "{\n  t: |||\n    one\n        two\n  |||,\n}\n"))
    (jsonnet-ts-mode-tests--with-buffer text
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) text)))))

(defmacro jsonnet-ts-mode-tests--deftest-newline (name text column)
  "Define a test NAME: RET at \"<point>\" in TEXT indents to COLUMN."
  (declare (indent 1))
  `(ert-deftest ,(intern (format "jsonnet-ts-mode-test-newline-%s" name)) ()
     (jsonnet-ts-mode-tests--with-buffer ,text
       (newline-and-indent)
       (should (= (current-column) ,column)))))

(jsonnet-ts-mode-tests--deftest-newline object-member "{\n  a: 1,<point>\n}" 2)
(jsonnet-ts-mode-tests--deftest-newline nested-object "{\n  a: {\n    b: 1,<point>\n  },\n}" 4)
(jsonnet-ts-mode-tests--deftest-newline after-nested-object "{\n  a: {\n    b: 1,\n  },<point>\n}" 2)
(jsonnet-ts-mode-tests--deftest-newline unclosed-object "{\n  a: 1,<point>" 2)
(jsonnet-ts-mode-tests--deftest-newline unclosed-nested "{\n  a: {\n    b: 1,<point>" 4)
(jsonnet-ts-mode-tests--deftest-newline array "[\n  1,<point>\n]" 2)
(jsonnet-ts-mode-tests--deftest-newline call-args "f(\n  1,<point>\n)" 2)
(jsonnet-ts-mode-tests--deftest-newline comment-in-object "{\n  // hi<point>\n}" 2)
(jsonnet-ts-mode-tests--deftest-newline local-body "local x = 1;<point>" 0)
(jsonnet-ts-mode-tests--deftest-newline top-level-locals "local a = 1;\nlocal b = 2;<point>\n{}" 0)
;; Unfinished lines, while the user is typing.
(jsonnet-ts-mode-tests--deftest-newline field-colon "{\n  a:<point>\n}" 4)
(jsonnet-ts-mode-tests--deftest-newline local-equal "local x =<point>" 2)
(jsonnet-ts-mode-tests--deftest-newline local-function "local f(x) =<point>" 2)
(jsonnet-ts-mode-tests--deftest-newline binary-operator "{\n  a: 1 +<point>\n}" 5)
;; While typing, line up as jsonnetfmt does (see align.jsonnet).
(jsonnet-ts-mode-tests--deftest-newline aligned-args-electric-pair "f(1,<point>)" 2)
(jsonnet-ts-mode-tests--deftest-newline aligned-args-in-field "{\n  a: f(1,<point>),\n}" 7)
(jsonnet-ts-mode-tests--deftest-newline aligned-args-unclosed "f(1,<point>" 2)
(jsonnet-ts-mode-tests--deftest-newline aligned-params "local f(x,<point>) = x;\nf" 8)
(jsonnet-ts-mode-tests--deftest-newline aligned-local-binds "local a = 1,<point>\na" 6)
(jsonnet-ts-mode-tests--deftest-newline aligned-binary-second "{\n  a: 1 +\n     2 +<point>\n}" 5)
(jsonnet-ts-mode-tests--deftest-newline aligned-binary-local "local x = 1 +<point>" 10)
(jsonnet-ts-mode-tests--deftest-newline aligned-binary-unary "local b = !a &&<point>" 10)
(jsonnet-ts-mode-tests--deftest-newline aligned-binary-call "{\n  a: o.f(1) +<point>\n}" 5)
(jsonnet-ts-mode-tests--deftest-newline aligned-assert "{\n  assert true :<point>\n}" 9)
(jsonnet-ts-mode-tests--deftest-newline aligned-slice "x[0:<point>" 3)
(jsonnet-ts-mode-tests--deftest-newline function-body "{\n  f: function(x)<point>\n}" 4)

(defun jsonnet-ts-mode-tests--type (text pair)
  "Type TEXT into an empty `jsonnet-ts-mode' buffer as a user would.
Type the text of each line without its indentation, one character
at a time so that electric indentation runs, and RET between
lines.  With PAIR, turn on `electric-pair-local-mode'.  Return the
buffer text."
  (with-temp-buffer
    (let ((treesit-font-lock-level 4))
      (jsonnet-ts-mode))
    (electric-indent-local-mode 1)
    (when pair (electric-pair-local-mode 1))
    (let ((first t))
      (dolist (line (split-string (string-trim-right text "\n") "\n"))
        (unless first
          (let ((last-command-event ?\n))
            (call-interactively #'newline)))
        (setq first nil)
        (let ((chars (string-trim-left line)))
          ;; With electric pairs, the closer that a line starts with can
          ;; already wait after point, on the line below.  A user moves
          ;; onto it; then typing the closer skips over it.
          (when (and pair (> (length chars) 0)
                     (memq (aref chars 0) '(?\) ?\] ?\}))
                     (looking-at "[ \t\n]*\\([])}]\\)")
                     (eq (char-after (match-beginning 1)) (aref chars 0)))
            (delete-region (point) (match-beginning 1)))
          (dolist (c (string-to-list chars))
            (let ((last-command-event c))
              (call-interactively #'self-insert-command))))))
    ;; Closers that electric pairs inserted can be left over at the end.
    (delete-region (point) (point-max))
    (concat (buffer-string) "\n")))

(ert-deftest jsonnet-ts-mode-test-typing-gives-jsonnetfmt-layout ()
  "Typing a fixture line by line gives the jsonnetfmt layout.
The code is unfinished while it is typed, so this checks the
indentation of broken code, with and without electric pairs."
  (skip-unless (treesit-ready-p 'jsonnet t))
  (dolist (name jsonnet-ts-mode-tests--jsonnetfmt-fixtures)
    (let ((expected (jsonnet-ts-mode-tests--resource-text name)))
      (dolist (pair '(nil t))
        (should (equal (list name pair (jsonnet-ts-mode-tests--type expected pair))
                       (list name pair expected)))))))

(ert-deftest jsonnet-ts-mode-test-indent-closing-bracket ()
  (jsonnet-ts-mode-tests--with-buffer "{\n  a: [\n    1,\n        ],\n}"
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string) "{\n  a: [\n    1,\n  ],\n}"))))

(ert-deftest jsonnet-ts-mode-test-indent-offset ()
  (jsonnet-ts-mode-tests--with-buffer "{\na: {\nb: 1,\n},\n}"
    (setq-local jsonnet-ts-mode-indent-offset 4)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string) "{\n    a: {\n        b: 1,\n    },\n}"))))

;;; Comments

(ert-deftest jsonnet-ts-mode-test-comment-line ()
  (jsonnet-ts-mode-tests--with-buffer "{\n  <point>a: 1,\n}\n"
    (comment-line 1)
    (should (equal (buffer-string) "{\n  // a: 1,\n}\n"))
    (forward-line -1)
    (comment-line 1)
    (should (equal (buffer-string) "{\n  a: 1,\n}\n"))))

(ert-deftest jsonnet-ts-mode-test-syntax-comments ()
  (jsonnet-ts-mode-tests--with-buffer "# h<point>ash\n/* block */ {}\n"
    (should (nth 4 (syntax-ppss)))
    (search-forward "blo")
    (should (nth 4 (syntax-ppss)))))

;;; Imenu and navigation

(ert-deftest jsonnet-ts-mode-test-imenu ()
  (jsonnet-ts-mode-tests--with-buffer
      "local a = 1;\nlocal f(x) = x;\n{\n  b: 1,\n  c:: 2,\n}\n"
    (let ((index (funcall imenu-create-index-function)))
      (should (equal (mapcar #'car (cdr (assoc "Local" index))) '("a" "f")))
      (should (equal (mapcar #'car (cdr (assoc "Field" index))) '("b" "c"))))))

(ert-deftest jsonnet-ts-mode-test-beginning-of-defun ()
  (jsonnet-ts-mode-tests--with-buffer "{\n  a: 1,\n  b: <point>2,\n}\n"
    (beginning-of-defun)
    ;; Point goes to the start of the line that holds the field.
    (should (looking-at-p "  b: 2"))))

;;; Formatting

(ert-deftest jsonnet-ts-mode-test-format-buffer ()
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-buffer "{a:1,b:   [1,2]}\n"
    (jsonnet-ts-mode-format-buffer)
    (should (equal (buffer-string) "{ a: 1, b: [1, 2] }\n"))))

(ert-deftest jsonnet-ts-mode-test-format-buffer-error ()
  "A syntax error signals `user-error' and keeps the buffer."
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-buffer "{a:"
    (should-error (jsonnet-ts-mode-format-buffer) :type 'user-error)
    (should (equal (buffer-string) "{a:"))))

;;; jsonnetfmt options

(ert-deftest jsonnet-ts-mode-test-jsonnetfmt-args-default ()
  "By default, only the indentation width is passed."
  (jsonnet-ts-mode-tests--with-default-options
    (should (equal (jsonnet-ts-mode--jsonnetfmt-args) '("--indent" "2")))))

(ert-deftest jsonnet-ts-mode-test-jsonnetfmt-args-all ()
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-indent-offset 4)
          (jsonnet-ts-mode-jsonnetfmt-string-style 'double)
          (jsonnet-ts-mode-jsonnetfmt-comment-style 'hash)
          (jsonnet-ts-mode-jsonnetfmt-max-blank-lines 1)
          (jsonnet-ts-mode-jsonnetfmt-pad-arrays t)
          (jsonnet-ts-mode-jsonnetfmt-pad-objects 'off)
          (jsonnet-ts-mode-jsonnetfmt-sort-imports 'off)
          (jsonnet-ts-mode-jsonnetfmt-use-implicit-plus t)
          (jsonnet-ts-mode-jsonnetfmt-pretty-field-names 'off)
          (jsonnet-ts-mode-jsonnetfmt-args '("--string-style" "l")))
      (should (equal (jsonnet-ts-mode--jsonnetfmt-args)
                     '("--indent" "4"
                       "--string-style" "d"
                       "--comment-style" "h"
                       "--max-blank-lines" "1"
                       "--pad-arrays"
                       "--no-pad-objects"
                       "--no-sort-imports"
                       "--use-implicit-plus"
                       "--no-pretty-field-names"
                       ;; Extra arguments come last, so they win.
                       "--string-style" "l"))))))

(ert-deftest jsonnet-ts-mode-test-jsonnetfmt-args-other-styles ()
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-jsonnetfmt-string-style 'leave)
          (jsonnet-ts-mode-jsonnetfmt-comment-style 'slash)
          (jsonnet-ts-mode-jsonnetfmt-max-blank-lines 0))
      (should (equal (jsonnet-ts-mode--jsonnetfmt-args)
                     '("--indent" "2" "--string-style" "l"
                       "--comment-style" "s" "--max-blank-lines" "0"))))))

(ert-deftest jsonnet-ts-mode-test-jsonnetfmt-options-safe ()
  "The options can be set in .dir-locals.el without a prompt."
  (should (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-string-style 'double))
  (should (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-comment-style 'hash))
  (should (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-max-blank-lines 1))
  (should (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-pad-arrays 'off))
  (should (safe-local-variable-p 'jsonnet-ts-mode-format-on-save t))
  (should-not (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-string-style 'bad))
  (should-not (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-pad-arrays "yes"))
  (should-not (safe-local-variable-p 'jsonnet-ts-mode-jsonnetfmt-max-blank-lines -1)))

(ert-deftest jsonnet-ts-mode-test-format-with-options ()
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-jsonnetfmt-string-style 'double)
          (jsonnet-ts-mode-jsonnetfmt-comment-style 'hash)
          (jsonnet-ts-mode-jsonnetfmt-pad-arrays t)
          (jsonnet-ts-mode-jsonnetfmt-pad-objects 'off))
      (jsonnet-ts-mode-tests--with-buffer
          "// c\n{a: {b: 'x'}, l: [1, 2],\nc: 1}\n"
        (setq-local jsonnet-ts-mode-indent-offset 4)
        (jsonnet-ts-mode-format-buffer)
        (should (equal (buffer-string)
                       "# c\n{\n    a: {b: \"x\"},\n    l: [ 1, 2 ],\n    c: 1,\n}\n"))))))

(ert-deftest jsonnet-ts-mode-test-format-unchanged-buffer ()
  "Formatting a formatted buffer does not mark it as modified."
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-buffer "{ a: 1 }\n"
      (set-buffer-modified-p nil)
      (jsonnet-ts-mode-format-buffer)
      (should-not (buffer-modified-p)))))

(ert-deftest jsonnet-ts-mode-test-format-narrowed-buffer ()
  "The whole buffer is formatted, even when it is narrowed."
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-buffer "{a:1,\nb:2}\n"
      (narrow-to-region 1 6)
      (jsonnet-ts-mode-format-buffer)
      (widen)
      (should (equal (buffer-string) "{\n  a: 1,\n  b: 2,\n}\n")))))

(ert-deftest jsonnet-ts-mode-test-format-check ()
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-buffer "{ a: 'x' }\n"
      (should (jsonnet-ts-mode-format-check))
      ;; The same text is not formatted under other options.
      (let ((jsonnet-ts-mode-jsonnetfmt-string-style 'double))
        (should-not (jsonnet-ts-mode-format-check))))
    (jsonnet-ts-mode-tests--with-buffer "{a:"
      (should-error (jsonnet-ts-mode-format-check) :type 'user-error))))

;;; Comment style

(ert-deftest jsonnet-ts-mode-test-comment-style-hash ()
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-jsonnetfmt-comment-style 'hash))
      (jsonnet-ts-mode-tests--with-buffer "{\n  <point>a: 1,\n}\n"
        (comment-line 1)
        (should (equal (buffer-string) "{\n  # a: 1,\n}\n"))))))

(ert-deftest jsonnet-ts-mode-test-comment-style-default ()
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-jsonnetfmt-comment-style 'leave))
      (jsonnet-ts-mode-tests--with-buffer "{}"
        (should (equal comment-start "// "))))))

;;; Directory variables and format on save

(defmacro jsonnet-ts-mode-tests--with-project (dir-locals files &rest body)
  "Run BODY in a temporary directory with DIR-LOCALS and FILES.
DIR-LOCALS is the content of .dir-locals.el, or nil.  FILES is an
alist of (NAME . TEXT).  The directory is bound to `default-directory'."
  (declare (indent 2) (debug t))
  `(let* ((default-directory (file-name-as-directory
                              (make-temp-file "jsonnet-ts-test" t)))
          (enable-local-variables :safe))
     (unwind-protect
         (progn
           (when ,dir-locals
             (with-temp-file ".dir-locals.el"
               (prin1 ,dir-locals (current-buffer))))
           (dolist (file ,files)
             (with-temp-file (car file) (insert (cdr file))))
           ,@body)
       (dolist (buf (buffer-list))
         (when (and (buffer-file-name buf)
                    (file-in-directory-p (buffer-file-name buf)
                                         default-directory))
           (with-current-buffer buf (set-buffer-modified-p nil))
           (kill-buffer buf)))
       (delete-directory default-directory t))))

(ert-deftest jsonnet-ts-mode-test-dir-locals ()
  "Options in .dir-locals.el reach jsonnetfmt and the comment style."
  (skip-unless (treesit-ready-p 'jsonnet t))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-project
        '((jsonnet-ts-mode . ((jsonnet-ts-mode-indent-offset . 4)
                              (jsonnet-ts-mode-jsonnetfmt-comment-style . hash)
                              (jsonnet-ts-mode-format-on-save . t))))
        '(("a.jsonnet" . "{}\n"))
      (with-current-buffer (find-file-noselect "a.jsonnet")
        (should (eq major-mode 'jsonnet-ts-mode))
        (should (equal comment-start "# "))
        (should jsonnet-ts-mode-format-on-save-mode)
        (should (equal (jsonnet-ts-mode--jsonnetfmt-args)
                       '("--indent" "4" "--comment-style" "h")))))))

(ert-deftest jsonnet-ts-mode-test-dir-locals-turn-off-format-on-save ()
  "A project can turn off formatting on save that is on globally."
  (skip-unless (treesit-ready-p 'jsonnet t))
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-format-on-save t))
      (jsonnet-ts-mode-tests--with-project
          '((jsonnet-ts-mode . ((jsonnet-ts-mode-format-on-save . nil))))
          '(("a.jsonnet" . "{}\n"))
        (with-current-buffer (find-file-noselect "a.jsonnet")
          (should-not jsonnet-ts-mode-format-on-save-mode))))))

(ert-deftest jsonnet-ts-mode-test-format-on-save-default-off ()
  (skip-unless (treesit-ready-p 'jsonnet t))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-project nil '(("a.jsonnet" . "{a:1}\n"))
      (with-current-buffer (find-file-noselect "a.jsonnet")
        (should-not jsonnet-ts-mode-format-on-save-mode)
        (set-buffer-modified-p t)
        (save-buffer)
        (should (equal (jsonnet-ts-mode-tests--file-text "a.jsonnet") "{a:1}\n"))))))

(ert-deftest jsonnet-ts-mode-test-format-on-save ()
  (skip-unless (treesit-ready-p 'jsonnet t))
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (let ((jsonnet-ts-mode-format-on-save t))
      (jsonnet-ts-mode-tests--with-project nil '(("a.jsonnet" . "{a:1}\n"))
        (with-current-buffer (find-file-noselect "a.jsonnet")
          (should jsonnet-ts-mode-format-on-save-mode)
          (set-buffer-modified-p t)
          (save-buffer)
          (should (equal (jsonnet-ts-mode-tests--file-text "a.jsonnet")
                         "{ a: 1 }\n")))))))

(ert-deftest jsonnet-ts-mode-test-format-on-save-syntax-error ()
  "A syntax error does not stop the save."
  (skip-unless (treesit-ready-p 'jsonnet t))
  (skip-unless (executable-find jsonnet-ts-mode-jsonnetfmt-command))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-project nil '(("a.jsonnet" . "{}\n"))
      (with-current-buffer (find-file-noselect "a.jsonnet")
        (jsonnet-ts-mode-format-on-save-mode 1)
        (erase-buffer)
        (insert "{a:\n")
        (save-buffer)
        (should (equal (jsonnet-ts-mode-tests--file-text "a.jsonnet") "{a:\n"))
        (should-not (buffer-modified-p))))))

(ert-deftest jsonnet-ts-mode-test-format-on-save-mode-off ()
  (skip-unless (treesit-ready-p 'jsonnet t))
  (jsonnet-ts-mode-tests--with-default-options
    (jsonnet-ts-mode-tests--with-buffer "{}"
      (jsonnet-ts-mode-format-on-save-mode 1)
      (should (memq #'jsonnet-ts-mode--format-before-save before-save-hook))
      (jsonnet-ts-mode-format-on-save-mode -1)
      (should-not (memq #'jsonnet-ts-mode--format-before-save before-save-hook)))))

(provide 'jsonnet-ts-mode-tests)

;;; jsonnet-ts-mode-tests.el ends here
