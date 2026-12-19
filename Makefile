EMACS ?= emacs
# Directory with libtree-sitter-jsonnet; empty means the default places.
JSONNET_TS_GRAMMAR_DIR ?=
export JSONNET_TS_GRAMMAR_DIR

.PHONY: all compile test clean

all: compile test

compile:
	$(EMACS) -Q --batch -L . \
	  --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile jsonnet-ts-mode.el

test:
	$(EMACS) -Q --batch -L . -L test \
	  -l test/jsonnet-ts-mode-tests.el \
	  -f ert-run-tests-batch-and-exit

clean:
	rm -f *.elc test/*.elc
