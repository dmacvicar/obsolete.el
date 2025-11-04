EMACS ?= emacs

.PHONY: all compile autoloads clean

all: compile autoloads

compile:
	$(EMACS) --batch -f batch-byte-compile obsolete.el

autoloads:
	$(EMACS) --batch --eval "(progn (require 'autoload) (let ((generated-autoload-file \"obsolete-autoloads.el\") (make-backup-files nil)) (update-directory-autoloads \".\")))"

clean:
	rm -f obsolete.elc obsolete-autoloads.el obsolete-autoloads.el~
