;;; jsonnet-ts-mode.el --- Tree-sitter support for Jsonnet  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 takahisa

;; Author: takahisa
;; Maintainer: takahisa
;; URL: https://github.com/takahisa/jsonnet-ts-mode
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages, tools
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; A major mode for editing Jsonnet files, powered by tree-sitter.
;;
;; It uses the grammar from
;; https://github.com/sourcegraph/tree-sitter-jsonnet
;;
;; Install the grammar once with:
;;
;;   M-x jsonnet-ts-mode-install-grammar
;;
;; Features:
;; - Syntax highlighting (4 levels, see `treesit-font-lock-level')
;; - Indentation
;; - Imenu (local bindings and object fields)
;; - Defun navigation (C-M-a / C-M-e) over bindings and fields
;; - Comment commands for //, # and /* */ comments
;; - Formatting with jsonnetfmt (`jsonnet-ts-mode-format-buffer'), with
;;   options from `jsonnet-ts-mode-jsonnetfmt-*' and the indentation width
;; - Formatting on save (`jsonnet-ts-mode-format-on-save')

;;; Code:

(require 'treesit)
(eval-when-compile (require 'rx))
(require 'subr-x)

(declare-function treesit-parser-create "treesit.c")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-start "treesit.c")
(declare-function treesit-node-parent "treesit.c")
(declare-function treesit-node-child "treesit.c")
(declare-function treesit-node-children "treesit.c")

;;; Customization

(defgroup jsonnet-ts nil
  "Major mode for editing Jsonnet files with tree-sitter."
  :group 'languages
  :prefix "jsonnet-ts-mode-")

(defcustom jsonnet-ts-mode-indent-offset 2
  "Number of spaces for each indentation step in `jsonnet-ts-mode'."
  :type 'integer
  :safe #'integerp)

(defcustom jsonnet-ts-mode-grammar-url
  "https://github.com/sourcegraph/tree-sitter-jsonnet"
  "Git repository of the Jsonnet tree-sitter grammar."
  :type 'string)

(defcustom jsonnet-ts-mode-jsonnetfmt-command "jsonnetfmt"
  "Command used by `jsonnet-ts-mode-format-buffer'."
  :type 'string)

(defcustom jsonnet-ts-mode-jsonnetfmt-args '()
  "Extra arguments passed to jsonnetfmt.
They come after the options made from the other jsonnetfmt
variables, so they win when both set the same option."
  :type '(repeat string))

;;;; jsonnetfmt options
;;
;; nil means "do not pass the flag", so jsonnetfmt uses its own default.
;; The indentation width always comes from `jsonnet-ts-mode-indent-offset'.

(defun jsonnet-ts-mode--toggle-safe-p (value)
  "Return non-nil if VALUE is a valid on/off jsonnetfmt option value."
  (memq value '(nil t off)))

(defun jsonnet-ts-mode--string-style-safe-p (value)
  "Return non-nil if VALUE is a valid string style."
  (memq value '(nil double single leave)))

(defun jsonnet-ts-mode--comment-style-safe-p (value)
  "Return non-nil if VALUE is a valid comment style."
  (memq value '(nil hash slash leave)))

(defun jsonnet-ts-mode--max-blank-lines-safe-p (value)
  "Return non-nil if VALUE is a valid maximum number of blank lines."
  (or (null value) (natnump value)))

(defconst jsonnet-ts-mode--toggle-type
  '(choice (const :tag "jsonnetfmt default" nil)
           (const :tag "On" t)
           (const :tag "Off" off))
  "Customization type for on/off jsonnetfmt options.")

(defcustom jsonnet-ts-mode-jsonnetfmt-string-style nil
  "Quote style that jsonnetfmt enforces (--string-style).
nil uses the jsonnetfmt default, which is `single'."
  :type '(choice (const :tag "jsonnetfmt default" nil)
                 (const :tag "Double quotes" double)
                 (const :tag "Single quotes" single)
                 (const :tag "Leave as is" leave))
  :safe #'jsonnet-ts-mode--string-style-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-comment-style nil
  "Line comment style that jsonnetfmt enforces (--comment-style).
nil uses the jsonnetfmt default, which is `slash' (//).
This also sets the comment that \\[comment-dwim] inserts: `hash'
inserts #, and any other value inserts //."
  :type '(choice (const :tag "jsonnetfmt default" nil)
                 (const :tag "Hash (#)" hash)
                 (const :tag "Slash (//)" slash)
                 (const :tag "Leave as is" leave))
  :safe #'jsonnet-ts-mode--comment-style-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-max-blank-lines nil
  "Maximum number of blank lines in a row (--max-blank-lines).
nil uses the jsonnetfmt default, which is 2.  0 means no change."
  :type '(choice (const :tag "jsonnetfmt default" nil)
                 (natnum :tag "Lines"))
  :safe #'jsonnet-ts-mode--max-blank-lines-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-pad-arrays nil
  "Whether jsonnetfmt writes [ 1, 2 ] instead of [1, 2] (--pad-arrays).
nil uses the jsonnetfmt default, which is off."
  :type jsonnet-ts-mode--toggle-type
  :safe #'jsonnet-ts-mode--toggle-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-pad-objects nil
  "Whether jsonnetfmt writes { x: 1 } instead of {x: 1} (--pad-objects).
nil uses the jsonnetfmt default, which is on."
  :type jsonnet-ts-mode--toggle-type
  :safe #'jsonnet-ts-mode--toggle-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-sort-imports nil
  "Whether jsonnetfmt sorts imports (--sort-imports).
nil uses the jsonnetfmt default, which is on."
  :type jsonnet-ts-mode--toggle-type
  :safe #'jsonnet-ts-mode--toggle-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-use-implicit-plus nil
  "Whether jsonnetfmt removes plus signs that are not needed.
This is the --use-implicit-plus option.  nil uses the jsonnetfmt
default, which is on."
  :type jsonnet-ts-mode--toggle-type
  :safe #'jsonnet-ts-mode--toggle-safe-p)

(defcustom jsonnet-ts-mode-jsonnetfmt-pretty-field-names nil
  "Whether jsonnetfmt uses syntax sugar for fields and indexing.
This is the --pretty-field-names option.  nil uses the jsonnetfmt
default, which is on."
  :type jsonnet-ts-mode--toggle-type
  :safe #'jsonnet-ts-mode--toggle-safe-p)

(defcustom jsonnet-ts-mode-format-on-save nil
  "Non-nil means format Jsonnet buffers with jsonnetfmt before saving.
It turns on `jsonnet-ts-mode-format-on-save-mode' in new buffers.
It can also be set in .dir-locals.el."
  :type 'boolean
  :safe #'booleanp)

;;; Grammar installation

(defun jsonnet-ts-mode--register-grammar ()
  "Add the Jsonnet grammar to `treesit-language-source-alist'."
  (unless (assq 'jsonnet treesit-language-source-alist)
    (add-to-list 'treesit-language-source-alist
                 (list 'jsonnet jsonnet-ts-mode-grammar-url))))

;;;###autoload
(defun jsonnet-ts-mode-install-grammar ()
  "Download and build the Jsonnet tree-sitter grammar."
  (interactive)
  (jsonnet-ts-mode--register-grammar)
  (treesit-install-language-grammar 'jsonnet))

;;; Syntax table

(defvar jsonnet-ts-mode--syntax-table
  (let ((table (make-syntax-table)))
    (modify-syntax-entry ?_ "_" table)
    (modify-syntax-entry ?$ "_" table)
    (modify-syntax-entry ?+ "." table)
    (modify-syntax-entry ?- "." table)
    (modify-syntax-entry ?= "." table)
    (modify-syntax-entry ?% "." table)
    (modify-syntax-entry ?< "." table)
    (modify-syntax-entry ?> "." table)
    (modify-syntax-entry ?& "." table)
    (modify-syntax-entry ?| "." table)
    (modify-syntax-entry ?^ "." table)
    (modify-syntax-entry ?~ "." table)
    (modify-syntax-entry ?! "." table)
    (modify-syntax-entry ?@ "'" table)
    (modify-syntax-entry ?\' "\"" table)
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?\\ "\\" table)
    ;; Comments: // ... and # ... (style b), /* ... */ (style a).
    (modify-syntax-entry ?/ ". 124b" table)
    (modify-syntax-entry ?* ". 23" table)
    (modify-syntax-entry ?# "< b" table)
    (modify-syntax-entry ?\n "> b" table)
    table)
  "Syntax table for `jsonnet-ts-mode'.")

;;; Indentation

(defconst jsonnet-ts-mode--open-brackets '("{" "[" "("))
(defconst jsonnet-ts-mode--close-brackets '("}" "]" ")"))

(defun jsonnet-ts-mode--enclosing-open-bracket (parent bol)
  "Return the open bracket node that encloses BOL.
Search PARENT and its ancestors for an open bracket that starts
before BOL and is not closed before BOL."
  (let ((node parent)
        result)
    (while (and node (not result))
      (let (open)
        (dolist (child (treesit-node-children node))
          (let ((type (treesit-node-type child)))
            (when (< (treesit-node-start child) bol)
              (cond
               ((member type jsonnet-ts-mode--open-brackets)
                (setq open child))
               ((member type jsonnet-ts-mode--close-brackets)
                (setq open nil))))))
        (if open
            (setq result open)
          (setq node (treesit-node-parent node)))))
    result))

(defun jsonnet-ts-mode--in-bracket-p (_node parent bol &rest _)
  "Return non-nil if BOL is inside a bracket that encloses PARENT."
  (jsonnet-ts-mode--enclosing-open-bracket parent bol))

(defun jsonnet-ts-mode--closing-bracket-p (node &rest _)
  "Return non-nil if NODE is a closing bracket."
  (and node (member (treesit-node-type node) jsonnet-ts-mode--close-brackets)))

(defun jsonnet-ts-mode--bracket-anchor (_node parent bol &rest _)
  "Return the indentation position of the line with the open bracket.
The bracket is the one that encloses BOL, found from PARENT."
  (when-let* ((open (jsonnet-ts-mode--enclosing-open-bracket parent bol)))
    (save-excursion
      (goto-char (treesit-node-start open))
      (back-to-indentation)
      (point))))

(defconst jsonnet-ts-mode--continuation-token-regexp
  (rx bos (or ":" "::" ":::" "+:" "+::" "+:::" "="
              "+" "-" "*" "/" "%" "<<" ">>" "<" "<=" ">" ">=" "==" "!="
              "&" "^" "|" "&&" "||"
              "if" "then" "else" "assert" "error" "in" "for" "import"
              "importstr" "importbin")
      eos)
  "Regexp for tokens that expect more code after them.")

(defun jsonnet-ts-mode--incomplete-continuation-pos (bol)
  "Return the start of the line before BOL if that line is incomplete.
A line is incomplete when it ends with a token that expects more
code, such as `:', `=' or `+', and the parse tree has nothing after
that token.  This happens while the user is still typing."
  (save-excursion
    (goto-char bol)
    (forward-line 0)
    (skip-chars-backward " \t\n")
    (unless (bobp)
      (let* ((end (point))
             (leaf (treesit-node-at (1- end))))
        (when (and leaf (= (treesit-node-end leaf) end)
                   (not (equal (treesit-node-type leaf) "comment"))
                   (string-match-p jsonnet-ts-mode--continuation-token-regexp
                                   (treesit-node-text leaf t)))
          ;; Operators are wrapped in a named node, e.g. (additive "+").
          (let ((node leaf))
            (while (and (treesit-node-parent node)
                        (not (equal (treesit-node-type node) "ERROR"))
                        (= (treesit-node-start (treesit-node-parent node))
                           (treesit-node-start node))
                        (= (treesit-node-end (treesit-node-parent node))
                           (treesit-node-end node)))
              (setq node (treesit-node-parent node)))
            (let ((next (treesit-node-next-sibling node)))
              (when (or (null next)
                        (treesit-node-check next 'missing)
                        (equal (treesit-node-type node) "ERROR"))
                (back-to-indentation)
                (point)))))))))

(defun jsonnet-ts-mode--incomplete-continuation-p (_node _parent bol &rest _)
  "Return non-nil if the line before BOL ends with an unfinished expression."
  (jsonnet-ts-mode--incomplete-continuation-pos bol))

(defun jsonnet-ts-mode--incomplete-continuation-anchor (_node _parent bol &rest _)
  "Return the indentation position of the unfinished line before BOL."
  (jsonnet-ts-mode--incomplete-continuation-pos bol))

;; jsonnetfmt lines up some continuation lines with a column instead of
;; indenting them one step.  These rules do the same, so that the mode
;; does not move lines that jsonnetfmt has placed.

(defun jsonnet-ts-mode--same-line-p (pos1 pos2)
  "Return non-nil if POS1 and POS2 are on the same line."
  (= (line-number-at-pos pos1) (line-number-at-pos pos2)))

(defun jsonnet-ts-mode--first-named-child-after (parent type)
  "Return the first named child of PARENT after its child of TYPE.
Return nil if PARENT has no child of TYPE."
  (let ((found nil) (result nil))
    (dolist (child (treesit-node-children parent))
      (cond
       (result)
       ((equal (treesit-node-type child) type) (setq found t))
       ((and found (treesit-node-check child 'named)) (setq result child))))
    result))

(defun jsonnet-ts-mode--align-position (node parent)
  "Return the position that NODE lines up with, as jsonnetfmt does, or nil.
PARENT is the parent of NODE.  jsonnetfmt lines up some
continuation lines with an earlier item instead of indenting them
one step:

  f(1,            local f(x,       local a = 1,
    2)                    y) = x;        b = 2;

  assert c :      x[0:
         \='msg\='      1]

Arguments and parameters line up only when the first one is on
the same line as the open parenthesis.  In a slice, the later
parts line up with the end of the first index."
  (when (and node
             (not (member (treesit-node-type node)
                          jsonnet-ts-mode--close-brackets)))
    (let* ((first (pcase (treesit-node-type parent)
                    ((or "args" "params")
                     (let ((open (treesit-node-prev-sibling parent)))
                       (and open (equal (treesit-node-type open) "(")
                            (jsonnet-ts-mode--same-line-p
                             (treesit-node-start open)
                             (treesit-node-start parent))
                            (treesit-node-child parent 0 t))))
                    ;; Only later binds line up; the body after `;' does not.
                    ("local_bind"
                     (and (equal (treesit-node-type node) "bind")
                          (jsonnet-ts-mode--first-named-child-after
                           parent "local")))
                    ("assert" (treesit-node-child parent 0 t))
                    ;; Only the later parts of a slice, not `:' itself.
                    ("indexing"
                     (and (treesit-node-check node 'named)
                          (jsonnet-ts-mode--first-named-child-after
                           parent "["))))))
      (when (and first (not (treesit-node-eq first node)))
        (if (equal (treesit-node-type parent) "indexing")
            (treesit-node-end first)
          (treesit-node-start first))))))

(defun jsonnet-ts-mode--aligned-p (node parent &rest _)
  "Return non-nil if NODE lines up with an earlier item.
See `jsonnet-ts-mode--align-position' for NODE and PARENT."
  (jsonnet-ts-mode--align-position node parent))

(defun jsonnet-ts-mode--aligned-anchor (node parent &rest _)
  "Return the position that NODE lines up with.
See `jsonnet-ts-mode--align-position' for NODE and PARENT."
  (jsonnet-ts-mode--align-position node parent))

;; While the user types, the new line is empty and the code before it
;; is often unfinished, so the rules above have no node to work with.
;; These functions find the column from the last token before the line.

(defconst jsonnet-ts-mode--binary-operator-types
  '("additive" "multiplicative" "bitshift" "comparison" "equality"
    "bitand" "bitxor" "bitor" "and" "or")
  "Node types that hold a binary operator token.")

(defconst jsonnet-ts-mode--operand-types
  '("binary" "unary" "functioncall" "fieldaccess" "fieldaccess_super"
    "indexing" "indexing_super" "implicit_plus" "parenthesis" "string"
    "object" "array" "forloop" "objforloop" "import" "importstr")
  "Node types that start where their first token starts.
An operand that ends with one of these nodes starts where the
node starts.")

(defconst jsonnet-ts-mode--binary-operator-regexp
  (rx bos (or "+" "-" "*" "/" "%" "<<" ">>" "<" "<=" ">" ">=" "==" "!="
              "&" "^" "|" "&&" "||")
      eos)
  "Regexp for binary operator tokens.")

(defun jsonnet-ts-mode--binary-operator-p (token)
  "Return the node of the binary operator TOKEN, or nil.
In a good tree the operator is a node such as `additive' or `and',
or a token wrapped in one; return that node.  In a broken tree it
can also be a bare token in an ERROR node; return the token."
  (let ((parent (treesit-node-parent token)))
    (cond
     ;; Some operators, such as `&&' (`and'), are a named leaf.
     ((member (treesit-node-type token) jsonnet-ts-mode--binary-operator-types)
      token)
     ((and (member (treesit-node-type parent)
                   jsonnet-ts-mode--binary-operator-types)
           (= (treesit-node-start parent) (treesit-node-start token)))
      parent)
     ((and (equal (treesit-node-type parent) "ERROR")
           (string-match-p jsonnet-ts-mode--binary-operator-regexp
                           (treesit-node-text token t)))
      token))))

(defun jsonnet-ts-mode--slice-colon-position (token)
  "Return where a line after the slice colon TOKEN lines up, or nil.
jsonnetfmt lines up the later parts of a slice with the end of
the first index, that is with the first `:' inside the `['."
  (when-let* (((equal (treesit-node-text token t) ":"))
              (open (save-excursion
                      (nth 1 (syntax-ppss (treesit-node-start token)))))
              ((eq (char-after open) ?\[))
              ;; `x[...]' indexes; a `[' after an operator starts an array.
              (before (jsonnet-ts-mode--token-before open))
              ((not (string-match-p (rx bos (or "(" "[" "{" "," ":" ";" "="))
                                    (treesit-node-text before t)))))
    (save-excursion
      (goto-char (1+ open))
      (let ((depth (car (syntax-ppss))) (found nil))
        (while (and (not found)
                    (re-search-forward ":" (treesit-node-end token) t))
          (let ((state (save-excursion (syntax-ppss (match-beginning 0)))))
            (when (and (= (car state) depth)
                       (not (nth 8 state)))
              (setq found (match-beginning 0)))))
        found))))

(defun jsonnet-ts-mode--token-before (pos)
  "Return the last token before POS that is not a comment, or nil.
The token always starts before POS, so callers that step back
token by token always make progress."
  (save-excursion
    (goto-char pos)
    (let (token (done nil))
      (while (not done)
        (skip-chars-backward " \t\n")
        (setq token (and (not (bobp)) (treesit-node-at (1- (point)))))
        (cond
         ((null token) (setq done t))
         ((equal (treesit-node-type token) "comment")
          (goto-char (treesit-node-start token)))
         ;; A zero-width node, such as a MISSING one, is no token.
         ((or (>= (treesit-node-start token) (point))
              (= (treesit-node-start token) (treesit-node-end token)))
          (backward-char 1))
         (t (setq done t))))
      token)))

(defun jsonnet-ts-mode--expression-ending-with (token)
  "Return the largest expression that ends with TOKEN.
Only climb through nodes in `jsonnet-ts-mode--operand-types', so
that the result is an operand and not, for example, a whole
conditional or field."
  (let ((node token) parent)
    (while (and (setq parent (treesit-node-parent node))
                (= (treesit-node-end parent) (treesit-node-end node))
                (member (treesit-node-type parent)
                        jsonnet-ts-mode--operand-types))
      (setq node parent))
    node))

(defun jsonnet-ts-mode--matching-open (token)
  "Return the position of the bracket that the closing TOKEN matches.
Use the syntax table, which works even where the parse tree is
broken.  Return nil if there is no match."
  (ignore-errors (scan-lists (treesit-node-end token) -1 0)))

(defun jsonnet-ts-mode--operand-start (token)
  "Return the start of the operand that ends with TOKEN.
For example, for the `)' of `a.b(1)' return the start of `a'.
Where the parse tree is broken, the operand may be flat tokens in
an ERROR node, so also step back over brackets and `.' by hand."
  (let ((node (jsonnet-ts-mode--expression-ending-with token)))
    (if (member (treesit-node-type node) '(")" "]"))
        ;; The tree has no node for the call or index: step back over it.
        (let ((open (jsonnet-ts-mode--matching-open node)))
          (if-let* ((open)
                    (callee (jsonnet-ts-mode--token-before open))
                    ((not (string-match-p
                           (rx bos (or "(" "[" "{" "," ":" ";" "=") eos)
                           (treesit-node-text callee t))))
                    ((not (member (treesit-node-type
                                   (treesit-node-parent callee))
                                  jsonnet-ts-mode--binary-operator-types))))
              (jsonnet-ts-mode--operand-start callee)
            open))
      (let ((dot (jsonnet-ts-mode--token-before (treesit-node-start node))))
        (if (and dot (equal (treesit-node-text dot t) ".")
                 (jsonnet-ts-mode--token-before (treesit-node-start dot)))
            (jsonnet-ts-mode--operand-start
             (jsonnet-ts-mode--token-before (treesit-node-start dot)))
          (treesit-node-start node))))))

(defun jsonnet-ts-mode--line-indentation-pos (pos)
  "Return the position of the first non-blank character on the line of POS."
  (save-excursion
    (goto-char pos)
    (back-to-indentation)
    (point)))

(defun jsonnet-ts-mode--find-keyword-back (pos keywords counted)
  "Return the start of the nearest keyword in KEYWORDS before POS.
Step back token by token over balanced brackets.  Stop and return
nil at an unmatched open bracket, or at `,' or `;' when KEYWORDS
does not include it.  A token in COUNTED hides one later match,
so that, for example, the `if' of an inner `if ... else' is
skipped when looking for the `if' of an outer `else'."
  (let ((depth 0) (result nil) (done nil) token)
    (while (and (not done) (setq token (jsonnet-ts-mode--token-before pos)))
      (let ((text (treesit-node-text token t)))
        (cond
         ((member text '(")" "]" "}"))
          (setq pos (or (jsonnet-ts-mode--matching-open token)
                        (progn (setq done t) pos))))
         ((member text '("(" "[" "{" "," ";"))
          (setq done t))
         ((member text keywords)
          (if (> depth 0)
              (setq depth (1- depth) pos (treesit-node-start token))
            (setq result (treesit-node-start token) done t)))
         ((member text counted)
          (setq depth (1+ depth) pos (treesit-node-start token)))
         (t (setq pos (treesit-node-start token))))))
    result))

(defun jsonnet-ts-mode--then-else-position (bol)
  "Return where a line at BOL that starts with `then' or `else' goes.
jsonnetfmt puts `then' and `else' at the indentation of the line
that holds the matching `if'."
  (save-excursion
    (goto-char bol)
    (when-let* ((word (and (looking-at (rx (group (or "then" "else")) symbol-end))
                           (match-string 1)))
                (if-pos (jsonnet-ts-mode--find-keyword-back
                         bol '("if") (list word))))
      (jsonnet-ts-mode--line-indentation-pos if-pos))))

(defun jsonnet-ts-mode--then-else-p (_node _parent bol &rest _)
  "Return non-nil if the line at BOL starts with `then' or `else'."
  (jsonnet-ts-mode--then-else-position bol))

(defun jsonnet-ts-mode--then-else-anchor (_node _parent bol &rest _)
  "Return the position that the `then' or `else' at BOL lines up with."
  (jsonnet-ts-mode--then-else-position bol))

(defun jsonnet-ts-mode--function-params-close-p (token)
  "Return non-nil if TOKEN is the `)' after the parameters of `function'."
  (and (equal (treesit-node-text token t) ")")
       (when-let* ((open (jsonnet-ts-mode--matching-open token))
                   (keyword (jsonnet-ts-mode--token-before open)))
         (equal (treesit-node-text keyword t) "function"))))

(defun jsonnet-ts-mode--token-indent (bol)
  "Return (ANCHOR . OFFSET) for the line at BOL from the tokens before it.
This is for lines where the parse tree has no useful node: an
empty line, or a line in an ERROR node while the user types.  It
places the line where jsonnetfmt would put the next item."
  (let ((token (jsonnet-ts-mode--token-before bol)))
    (cond
     ((null token) (cons (point-min) 0))
     ;; `f(1,', `local a = 1,', `a: 1 +', `assert c :'.
     ((when-let* ((pos (jsonnet-ts-mode--typing-align-position bol)))
        (cons pos 0)))
     ;; `a:', `x =', `if c then', `function(x)', ...
     ((or (and (string-match-p jsonnet-ts-mode--continuation-token-regexp
                               (treesit-node-text token t))
               (not (jsonnet-ts-mode--binary-operator-p token)))
          (jsonnet-ts-mode--function-params-close-p token))
      (cons (jsonnet-ts-mode--line-indentation-pos (treesit-node-start token))
            jsonnet-ts-mode-indent-offset))
     ;; `local x = 1;' or `assert c;': the body goes at the same level.
     ((and (equal (treesit-node-text token t) ";")
           (when-let* ((start (jsonnet-ts-mode--find-keyword-back
                               (treesit-node-start token)
                               '("local" "assert") nil)))
             (cons (jsonnet-ts-mode--line-indentation-pos start) 0))))
     ;; Inside a bracket.
     ((when-let* ((open (save-excursion (nth 1 (syntax-ppss bol)))))
        (save-excursion
          (goto-char (1+ open))
          (skip-chars-forward " \t")
          (if (and (eq (char-after open) ?\() (not (eolp))
                   (not (looking-at-p (rx (or "//" "#" "/*")))))
              ;; jsonnetfmt lines up with the first item after `('.
              (cons (point) 0)
            (cons (jsonnet-ts-mode--line-indentation-pos open)
                  jsonnet-ts-mode-indent-offset)))))
     (t (cons (point-min) 0)))))

(defun jsonnet-ts-mode--token-indent-p (node parent _bol &rest _)
  "Return non-nil if the line should be indented from its tokens.
That is when the line is empty (NODE is nil) or NODE sits in an
ERROR node, so that PARENT says nothing useful."
  (or (null node)
      (equal (treesit-node-type node) "ERROR")
      (equal (treesit-node-type parent) "ERROR")))

(defun jsonnet-ts-mode--token-indent-anchor (_node _parent bol &rest _)
  "Return the anchor for the line at BOL, see `jsonnet-ts-mode--token-indent'."
  (car (jsonnet-ts-mode--token-indent bol)))

(defun jsonnet-ts-mode--token-indent-offset (_node _parent bol &rest _)
  "Return the offset for the line at BOL, see `jsonnet-ts-mode--token-indent'."
  (cdr (jsonnet-ts-mode--token-indent bol)))

(defun jsonnet-ts-mode--args-align-position (args)
  "Return the start of the first item of ARGS if jsonnetfmt aligns to it.
ARGS is an `args' or `params' node.  jsonnetfmt aligns when the
first item is on the same line as the open parenthesis."
  (let ((open (treesit-node-prev-sibling args)))
    (and open (equal (treesit-node-type open) "(")
         (jsonnet-ts-mode--same-line-p (treesit-node-start open)
                                       (treesit-node-start args))
         (treesit-node-start (treesit-node-child args 0 t)))))

(defun jsonnet-ts-mode--typing-align-position (bol)
  "Return the column position for a new line at BOL, or nil.
Use it while the user types: it looks at the last token before
BOL and finds what jsonnetfmt would line the new line up with."
  (when-let* ((token (jsonnet-ts-mode--token-before bol)))
    (let ((text (treesit-node-text token t))
          (parent (treesit-node-parent token)))
      (cond
       ;; `f(1,' or `local a = 1,'.
       ((equal text ",")
        (pcase (treesit-node-type parent)
          ((or "args" "params")
           (jsonnet-ts-mode--args-align-position parent))
          ((or "local_bind" "ERROR")
           (let ((before (treesit-node-prev-sibling token)))
             (when-let* (((equal (treesit-node-type before) "bind"))
                         (first (jsonnet-ts-mode--first-named-child-after
                                 parent "local")))
               (treesit-node-start first))))))
       ;; `a: 1 +': line up with the left operand.
       ((jsonnet-ts-mode--binary-operator-p token)
        (when-let* ((before (jsonnet-ts-mode--token-before
                             (treesit-node-start
                              (jsonnet-ts-mode--binary-operator-p token)))))
          (jsonnet-ts-mode--operand-start before)))
       ;; `x[0:': line up with the end of the first index.
       ((jsonnet-ts-mode--slice-colon-position token))
       ;; `assert c :': line up with the condition.
       ((equal text ":")
        (when-let* ((before (jsonnet-ts-mode--token-before
                             (treesit-node-start token)))
                    (condition (jsonnet-ts-mode--operand-start before))
                    (keyword (jsonnet-ts-mode--token-before condition))
                    ((equal (treesit-node-text keyword t) "assert")))
          condition))))))

(defun jsonnet-ts-mode--aligned-close-position (node)
  "Return where a `)' NODE at the start of a line lines up, or nil.
jsonnetfmt never leaves `)' at the start of a line after aligned
arguments.  When the user types `f(1,' and RET and an electric
pair puts `)' on the new line, the next argument goes before the
`)', so line it up with the first argument."
  (when (and node (equal (treesit-node-type node) ")"))
    (let ((args (treesit-node-prev-sibling node t)))
      (and args (member (treesit-node-type args) '("args" "params"))
           (jsonnet-ts-mode--args-align-position args)))))

(defun jsonnet-ts-mode--aligned-close-p (node &rest _)
  "Return non-nil if the `)' NODE lines up with the first argument."
  (jsonnet-ts-mode--aligned-close-position node))

(defun jsonnet-ts-mode--aligned-close-anchor (node &rest _)
  "Return the position that the `)' NODE lines up with."
  (jsonnet-ts-mode--aligned-close-position node))

(defun jsonnet-ts-mode--outermost-binary (node)
  "Return the outermost `binary' node of the chain that contains NODE.
NODE must be a `binary' node."
  (let ((parent (treesit-node-parent node)))
    (while (and parent (equal (treesit-node-type parent) "binary"))
      (setq node parent
            parent (treesit-node-parent node)))
    node))

(defun jsonnet-ts-mode--binary-anchor (_node parent &rest _)
  "Return the start of the binary expression that PARENT belongs to.
jsonnetfmt aligns the lines of a binary expression with its first
operand, as in a: 1 +\n     2."
  (treesit-node-start (jsonnet-ts-mode--outermost-binary parent)))

(defvar jsonnet-ts-mode--indent-rules
  `((jsonnet
     ;; Keep the indentation inside strings and text blocks (|||).
     ((parent-is ,(rx bos (or "string" "string_content") eos)) no-indent 0)
     ;; Keep the indentation inside /* ... */ comments.
     ((parent-is ,(rx bos "comment" eos)) no-indent 0)
     ;; `f(1,\n)' while typing: line up with the first argument.
     (jsonnet-ts-mode--aligned-close-p jsonnet-ts-mode--aligned-close-anchor 0)
     ;; Closing brackets line up with the line of the open bracket.
     (jsonnet-ts-mode--closing-bracket-p jsonnet-ts-mode--bracket-anchor 0)
     ;; `then' and `else' line up with the line of the matching `if'.
     (jsonnet-ts-mode--then-else-p jsonnet-ts-mode--then-else-anchor 0)
     ;; An empty line, or a line in broken code while the user types:
     ;; use the tokens before the line.
     (jsonnet-ts-mode--token-indent-p
      jsonnet-ts-mode--token-indent-anchor
      jsonnet-ts-mode--token-indent-offset)
     ;; The line before is unfinished (`a:', `x =', ...).
     (jsonnet-ts-mode--incomplete-continuation-p
      jsonnet-ts-mode--incomplete-continuation-anchor
      jsonnet-ts-mode-indent-offset)
     ((parent-is ,(rx bos "document" eos)) column-0 0)
     ;; `f(1,\n2)', `local a = 1,\nb = 2', ...: line up with the first item.
     (jsonnet-ts-mode--aligned-p jsonnet-ts-mode--aligned-anchor 0)
     ;; `a +\nb': operands line up with the first operand.
     ((parent-is ,(rx bos "binary" eos)) jsonnet-ts-mode--binary-anchor 0)
     ;; The body after `local x = ...;' stays at the same level.
     ((parent-is ,(rx bos "local_bind" eos)) standalone-parent 0)
     ;; Continuation lines: `a:\n value', `x =\n value', ...
     ((parent-is ,(rx bos (or "field" "bind" "conditional"
                              "assert" "forspec" "ifspec" "compspec"
                              "anonymous_function" "named_argument")
                      eos))
      standalone-parent jsonnet-ts-mode-indent-offset)
     ;; Inside {...}, [...] and (...).
     (jsonnet-ts-mode--in-bracket-p
      jsonnet-ts-mode--bracket-anchor jsonnet-ts-mode-indent-offset)
     (catch-all standalone-parent 0)))
  "Tree-sitter indentation rules for `jsonnet-ts-mode'.")

;;; Font-lock

(defconst jsonnet-ts-mode--escape-regexp
  (rx "\\" (or (any "\"'\\/bfnrt")
                (seq "u" (= 4 hex-digit))))
  "Regexp for an escape sequence in a Jsonnet string.")

(defun jsonnet-ts-mode--fontify-escapes (node override start end &rest _)
  "Highlight escape sequences in NODE, a `string_content' node.
The grammar has no node for them, so search the text instead.
Verbatim strings (@'...') and text blocks (|||) have no escapes.
For OVERRIDE, START and END, see `treesit-font-lock-rules'."
  (let ((string-start (treesit-node-start (treesit-node-parent node))))
    (unless (save-excursion
              (goto-char string-start)
              (looking-at-p (rx (or "@" "|||"))))
      (save-excursion
        (goto-char (max start (treesit-node-start node)))
        (let ((limit (min end (treesit-node-end node))))
          (while (re-search-forward jsonnet-ts-mode--escape-regexp limit t)
            (treesit-fontify-with-override
             (match-beginning 0) (match-end 0)
             'font-lock-escape-face override start end)))))))

(defvar jsonnet-ts-mode--font-lock-settings
  (treesit-font-lock-rules
   :language 'jsonnet
   :feature 'comment
   '((comment) @font-lock-comment-face)

   :language 'jsonnet
   :feature 'string
   '((string) @font-lock-string-face)

   :language 'jsonnet
   :feature 'escape
   :override t
   '((string_content) @jsonnet-ts-mode--fontify-escapes)

   :language 'jsonnet
   :feature 'keyword
   '(["assert" "else" "error" "for" "function" "if" "import" "importstr"
      "in" "then"]
     @font-lock-keyword-face
     [(local) (tailstrict)] @font-lock-keyword-face)

   :language 'jsonnet
   :feature 'builtin
   '([(self) (super) (dollar)] @font-lock-builtin-face
     ((id) @font-lock-builtin-face
      (:equal "std" @font-lock-builtin-face)))

   :language 'jsonnet
   :feature 'constant
   '([(null) (true) (false)] @font-lock-constant-face)

   :language 'jsonnet
   :feature 'number
   '((number) @font-lock-number-face)

   :language 'jsonnet
   :feature 'definition
   '((bind function: (id) @font-lock-function-name-face)
     (bind :anchor (id) @font-lock-variable-name-face)
     (field function: (fieldname (id) @font-lock-function-name-face))
     ;; A computed field name such as [k] is an expression.
     (fieldname "[" (id) @font-lock-variable-use-face)
     (fieldname (id) @font-lock-property-name-face)
     (param identifier: (id) @font-lock-variable-name-face)
     (forspec :anchor (id) @font-lock-variable-name-face)
     (named_argument :anchor (id) @font-lock-variable-name-face))

   :language 'jsonnet
   :feature 'function
   '((functioncall :anchor (id) @font-lock-function-call-face)
     (functioncall :anchor (fieldaccess last: (id) @font-lock-function-call-face)))

   :language 'jsonnet
   :feature 'property
   '((fieldaccess last: (id) @font-lock-property-use-face)
     (fieldaccess_super (id) @font-lock-property-use-face))

   :language 'jsonnet
   :feature 'operator
   '([(unaryop) (multiplicative) (additive) (bitshift) (comparison)
      (equality) (bitand) (bitxor) (bitor) (and) (or) "="]
     @font-lock-operator-face)

   :language 'jsonnet
   :feature 'bracket
   '(["{" "}" "[" "]" "(" ")"] @font-lock-bracket-face)

   :language 'jsonnet
   :feature 'delimiter
   '(["," ";" "." ":" "::" ":::"] @font-lock-delimiter-face)

   :language 'jsonnet
   :feature 'variable
   '((id) @font-lock-variable-use-face)

   :language 'jsonnet
   :feature 'error
   :override t
   '((ERROR) @font-lock-warning-face))
  "Tree-sitter font-lock settings for `jsonnet-ts-mode'.")

(defvar jsonnet-ts-mode--font-lock-feature-list
  '((comment definition)
    (keyword string)
    (builtin constant escape number function)
    (bracket delimiter error operator property variable))
  "Font-lock features for `jsonnet-ts-mode', by level.")

;;; Imenu and navigation

(defun jsonnet-ts-mode--defun-name (node)
  "Return the name of NODE, a `bind' or `field' node."
  (pcase (treesit-node-type node)
    ("bind" (when-let* ((id (treesit-node-child node 0 t)))
              (treesit-node-text id t)))
    ("field" (when-let* ((name (treesit-node-child node 0 t)))
               (treesit-node-text name t)))))

;;; Formatting

(defun jsonnet-ts-mode--toggle-arg (name value)
  "Return the jsonnetfmt flag for option NAME with VALUE, as a list.
VALUE is nil (no flag), t (--NAME) or `off' (--no-NAME)."
  (pcase value
    ('nil nil)
    ('off (list (concat "--no-" name)))
    (_ (list (concat "--" name)))))

(defun jsonnet-ts-mode--jsonnetfmt-args ()
  "Return the command line options for jsonnetfmt.
They are made from `jsonnet-ts-mode-indent-offset' and the
`jsonnet-ts-mode-jsonnetfmt-*' variables of the current buffer.
`jsonnet-ts-mode-jsonnetfmt-args' comes last."
  (append
   (when (and (integerp jsonnet-ts-mode-indent-offset)
              (> jsonnet-ts-mode-indent-offset 0))
     (list "--indent" (number-to-string jsonnet-ts-mode-indent-offset)))
   (when-let* ((style (alist-get jsonnet-ts-mode-jsonnetfmt-string-style
                                 '((double . "d") (single . "s") (leave . "l")))))
     (list "--string-style" style))
   (when-let* ((style (alist-get jsonnet-ts-mode-jsonnetfmt-comment-style
                                 '((hash . "h") (slash . "s") (leave . "l")))))
     (list "--comment-style" style))
   (when (natnump jsonnet-ts-mode-jsonnetfmt-max-blank-lines)
     (list "--max-blank-lines"
           (number-to-string jsonnet-ts-mode-jsonnetfmt-max-blank-lines)))
   (jsonnet-ts-mode--toggle-arg "pad-arrays" jsonnet-ts-mode-jsonnetfmt-pad-arrays)
   (jsonnet-ts-mode--toggle-arg "pad-objects" jsonnet-ts-mode-jsonnetfmt-pad-objects)
   (jsonnet-ts-mode--toggle-arg "sort-imports" jsonnet-ts-mode-jsonnetfmt-sort-imports)
   (jsonnet-ts-mode--toggle-arg "use-implicit-plus"
                                jsonnet-ts-mode-jsonnetfmt-use-implicit-plus)
   (jsonnet-ts-mode--toggle-arg "pretty-field-names"
                                jsonnet-ts-mode-jsonnetfmt-pretty-field-names)
   jsonnet-ts-mode-jsonnetfmt-args))

(defun jsonnet-ts-mode--run-jsonnetfmt (out &rest extra-args)
  "Run jsonnetfmt on the current buffer and write the result to OUT.
EXTRA-ARGS come before the input file argument.  Return a cons
cell (STATUS . ERROR-TEXT), where STATUS is the exit code."
  (unless (executable-find jsonnet-ts-mode-jsonnetfmt-command)
    (user-error "Cannot find %s" jsonnet-ts-mode-jsonnetfmt-command))
  (let ((err (make-temp-file "jsonnetfmt-err"))
        ;; Send and read the text as UTF-8 whatever the buffer uses.
        (coding-system-for-read 'utf-8)
        (coding-system-for-write 'utf-8))
    (unwind-protect
        (let ((status (save-restriction
                        (widen)
                        (apply #'call-process-region (point-min) (point-max)
                               jsonnet-ts-mode-jsonnetfmt-command
                               nil (list out err) nil
                               (append (jsonnet-ts-mode--jsonnetfmt-args)
                                       extra-args '("-"))))))
          (cons status
                (with-temp-buffer
                  (insert-file-contents err)
                  (string-trim (buffer-string)))))
      (delete-file err))))

(defun jsonnet-ts-mode-format-buffer ()
  "Format the current buffer with jsonnetfmt.
The options come from `jsonnet-ts-mode-indent-offset' and the
`jsonnet-ts-mode-jsonnetfmt-*' variables.  If jsonnetfmt fails,
for example because of a syntax error, the buffer is not changed."
  (interactive)
  (let ((out (generate-new-buffer " *jsonnetfmt*")))
    (unwind-protect
        (pcase-let ((`(,status . ,err) (jsonnet-ts-mode--run-jsonnetfmt out)))
          (unless (eql status 0)
            (user-error "Formatting with jsonnetfmt failed: %s" err))
          (save-restriction
            (widen)
            (unless (zerop (compare-buffer-substrings
                            nil (point-min) (point-max) out nil nil))
              (if (>= emacs-major-version 31)
                  (replace-region-contents (point-min) (point-max) out)
                (with-no-warnings (replace-buffer-contents out))))))
      (kill-buffer out))))

(defun jsonnet-ts-mode-format-check ()
  "Check whether the current buffer is already formatted.
It runs jsonnetfmt --test with the same options as
`jsonnet-ts-mode-format-buffer'.  Return non-nil if the buffer is
formatted."
  (interactive)
  (pcase-let ((`(,status . ,err) (jsonnet-ts-mode--run-jsonnetfmt nil "--test")))
    (pcase status
      (0 (when (called-interactively-p 'interactive)
           (message "Buffer is formatted"))
         t)
      (2 (when (called-interactively-p 'interactive)
           (message "Buffer is not formatted; run %s"
                    (substitute-command-keys
                     "\\[jsonnet-ts-mode-format-buffer]")))
         nil)
      (_ (user-error "Checking with jsonnetfmt failed: %s" err)))))

(defun jsonnet-ts-mode--format-before-save ()
  "Format the buffer before saving.
If formatting fails, show the reason and save the buffer as it is."
  (condition-case err
      (jsonnet-ts-mode-format-buffer)
    (error (message "Saved without formatting: %s"
                    (error-message-string err)))))

;;;###autoload
(define-minor-mode jsonnet-ts-mode-format-on-save-mode
  "Format the buffer with jsonnetfmt each time it is saved.
If jsonnetfmt fails, for example because of a syntax error, the
buffer is saved without formatting.  To turn this mode on for
every Jsonnet buffer, set `jsonnet-ts-mode-format-on-save'."
  :lighter " Fmt"
  :group 'jsonnet-ts
  (if jsonnet-ts-mode-format-on-save-mode
      (add-hook 'before-save-hook #'jsonnet-ts-mode--format-before-save nil t)
    (remove-hook 'before-save-hook #'jsonnet-ts-mode--format-before-save t)))

(defun jsonnet-ts-mode--apply-local-settings ()
  "Apply the settings that may come from file or directory variables.
This sets the comment style and turns on formatting on save."
  (setq-local comment-start
              (if (eq jsonnet-ts-mode-jsonnetfmt-comment-style 'hash)
                  "# "
                "// "))
  ;; Follow the variable both ways, so .dir-locals.el can also turn
  ;; formatting on save off when it is on globally.
  (unless (eq (not jsonnet-ts-mode-format-on-save)
              (not jsonnet-ts-mode-format-on-save-mode))
    (jsonnet-ts-mode-format-on-save-mode
     (if jsonnet-ts-mode-format-on-save 1 -1))))

;;; Mode definition

(defvar jsonnet-ts-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-f") #'jsonnet-ts-mode-format-buffer)
    (define-key map (kbd "C-c C-t") #'jsonnet-ts-mode-format-check)
    map)
  "Keymap for `jsonnet-ts-mode'.")

;;;###autoload
(define-derived-mode jsonnet-ts-mode prog-mode "Jsonnet"
  "Major mode for editing Jsonnet files, powered by tree-sitter.

\\{jsonnet-ts-mode-map}"
  :group 'jsonnet-ts
  :syntax-table jsonnet-ts-mode--syntax-table

  ;; Comments.
  (setq-local comment-start "// ")
  (setq-local comment-end "")
  ;; Directory and file variables are set after the mode body runs,
  ;; so apply the settings that depend on them again at that point.
  (jsonnet-ts-mode--apply-local-settings)
  (add-hook 'hack-local-variables-hook
            #'jsonnet-ts-mode--apply-local-settings nil t)
  (setq-local comment-start-skip
              (rx (or (seq "/" (+ "/")) (seq "/" (+ "*")) (+ "#"))
                  (* (syntax whitespace))))
  (setq-local comment-end-skip
              (rx (* (syntax whitespace))
                  (group (or (syntax comment-end) (seq (+ "*") "/")))))

  ;; Indentation.
  (setq-local indent-tabs-mode nil)
  (setq-local electric-indent-chars
              (append "{}[]()" electric-indent-chars))

  (when (treesit-ready-p 'jsonnet)
    (treesit-parser-create 'jsonnet)

    (setq-local treesit-simple-indent-rules jsonnet-ts-mode--indent-rules)

    (setq-local treesit-font-lock-settings jsonnet-ts-mode--font-lock-settings)
    (setq-local treesit-font-lock-feature-list
                jsonnet-ts-mode--font-lock-feature-list)

    (setq-local treesit-defun-type-regexp (rx bos (or "bind" "field") eos))
    (setq-local treesit-defun-name-function #'jsonnet-ts-mode--defun-name)
    (setq-local treesit-simple-imenu-settings
                `(("Local" ,(rx bos "bind" eos) nil nil)
                  ("Field" ,(rx bos "field" eos) nil nil)))

    (treesit-major-mode-setup)))

;;;###autoload
(add-to-list 'auto-mode-alist
             '("\\.\\(?:jsonnet\\|libsonnet\\)\\'" . jsonnet-ts-mode))

(jsonnet-ts-mode--register-grammar)

(provide 'jsonnet-ts-mode)

;;; jsonnet-ts-mode.el ends here
