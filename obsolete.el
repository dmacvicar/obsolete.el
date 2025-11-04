;;; obsolete.el --- Helpers for tracking obsolete Emacs configuration -*- lexical-binding: t; -*-

;; Copyright (C) 2025 Duncan Mac-Vicar P.

;; Author: Duncan Mac-Vicar P.
;; Version: 0.1
;; Package-Requires: ((emacs "26.1"))
;; Keywords: convenience, lisp
;; URL: https://github.com/dmacvicar/obsolete.el
;; License: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;;; Commentary:
;;
;; Lightweight helpers for discovering obsolete pieces of an Emacs setup.
;; Currently the package focuses on customized variables via Customize and
;; themes, exposing structured data, a simple pretty printer, and an optional
;; tabulated view with navigation to the corresponding configuration entry.
;;
;; You can keep using `list-customized-obsolete-variables' in your init; it is
;; provided as an alias for `obsolete-list-customized-variables'.
;;
;;; Code:

(require 'tabulated-list)

(defgroup obsolete nil
  "Helpers for tracking obsolete Emacs configuration."
  :group 'applications
  :prefix "obsolete-")

(defcustom obsolete-var-report-buffer "*Obsolete Customizations*"
  "Name of the buffer used by `obsolete-report-customized-variables'."
  :type 'string
  :group 'obsolete)

(defcustom obsolete-report-table-buffer "*Obsolete Customizations: Table*"
  "Name of the buffer used by `obsolete-report-customized-variables-table'."
  :type 'string
  :group 'obsolete)

(defcustom obsolete-extra-search-files nil
  "Additional files to scan when looking for obsolete settings.
Each entry must be a readable file.  These are searched after the core
locations (e.g. `custom-file' and `user-init-file')."
  :type '(repeat file)
  :group 'obsolete)

(defconst obsolete--location-missing-display "—")

(defun obsolete--entry-get (entry prop)
  "Return PROP from ENTRY plist, ignoring the leading symbol."
  (plist-get (cdr entry) prop))

(defun obsolete--add-file-entry (entry collection)
  "Insert ENTRY into COLLECTION when not already present.
Entries are compared by filesystem path."
  (if (null entry)
      collection
    (let ((file (plist-get entry :file))
          (found nil))
      (dolist (existing collection)
        (when (and (plist-get existing :file)
                   (string= (plist-get existing :file) file))
          (setq found t)))
      (if found collection (cons entry collection)))))

(defun obsolete--make-file-entry (file type label)
  "Return a plist describing FILE for location searches.
TYPE is a symbol describing the source (e.g. `custom-file').
LABEL is used for display purposes."
  (when (and file (file-readable-p (expand-file-name file)))
    (list :file (expand-file-name file)
          :type type
          :label (or label (abbreviate-file-name file)))))

(defun obsolete--candidate-files ()
  "Return a list of plists describing files to inspect for locations."
  (let (result)
    (setq result (obsolete--add-file-entry
                  (when (boundp 'custom-file)
                    (obsolete--make-file-entry custom-file 'custom-file
                                               "custom-file"))
                  result))
    (setq result (obsolete--add-file-entry
                  (when (boundp 'user-init-file)
                    (obsolete--make-file-entry user-init-file 'user-init
                                               "user-init"))
                  result))
    (setq result (obsolete--add-file-entry
                  (when (boundp 'early-init-file)
                    (obsolete--make-file-entry early-init-file 'early-init
                                               "early-init"))
                  result))
    (dolist (file obsolete-extra-search-files)
      (setq result
            (obsolete--add-file-entry
             (obsolete--make-file-entry file 'extra nil)
             result)))
    (nreverse result)))

(defun obsolete--symbol-regexp (symbol)
  "Return a regexp that searches for SYMBOL as a distinct token."
  (format "\\_<%s\\_>" (regexp-quote (symbol-name symbol))))

(defun obsolete--search-symbol-in-file (symbol file type label)
  "Search FILE for SYMBOL and return location data if found.
TYPE and LABEL describe the source for display purposes."
  (when file
    (let ((regexp (obsolete--symbol-regexp symbol)))
      (when (file-readable-p file)
        (with-temp-buffer
          (insert-file-contents file)
          (goto-char (point-min))
          (when (re-search-forward regexp nil t)
            (let* ((pos (match-beginning 0))
                   (line (line-number-at-pos pos)))
              (list :file file
                    :type type
                    :line line
                    :search regexp
                    :label (or label (abbreviate-file-name file))))))))))

(defun obsolete--search-symbol-in-files (symbol entries)
  "Search ENTRIES for SYMBOL, returning the first location plist found."
  (catch 'found
    (dolist (entry entries)
      (let* ((file (plist-get entry :file))
             (type (plist-get entry :type))
             (label (plist-get entry :label))
             (loc (obsolete--search-symbol-in-file symbol file type label)))
        (when loc
          (throw 'found loc))))
    nil))

(defun obsolete--find-theme-location (symbol themes)
  "Try to find SYMBOL within the definition of THEMES.
Return a location plist or nil."
  (catch 'found
    (dolist (theme themes)
      (let* ((theme-name (symbol-name theme))
             (file (and theme-name (locate-library theme-name))))
        (when file
          (let ((loc (obsolete--search-symbol-in-file
                      symbol file 'theme theme-name)))
            (when loc
              (throw 'found loc))))))
    nil))

(defun obsolete--format-location (location)
  "Return a user-facing string describing LOCATION."
  (if (not location)
      obsolete--location-missing-display
    (let ((label (plist-get location :label))
          (line (plist-get location :line)))
      (cond
       ((and label line) (format "%s:%d" label line))
       (label label)
       (t obsolete--location-missing-display)))))

(defun obsolete--parse-obsolete-info (symbol info)
  "Return a plist describing INFO taken from `byte-obsolete-variable' on SYMBOL."
  (when (and (listp info) (>= (length info) 3))
    (let* ((current (nth 0 info))
           (access (nth 1 info))
           (since (nth 2 info))
           (doc (get symbol 'obsolete-variable-docstring))
           (message (cond
                     ((stringp current) current)
                     (doc doc)
                     (t nil)))
           (replacement (and (not (stringp current)) current)))
      (list :replacement replacement
            :access-type access
            :since since
            :message message))))

(defun obsolete--collect-location (symbol source themes)
  "Determine a location plist for SYMBOL given SOURCE and THEMES.
SOURCE is either `custom' or `theme'. THEMES is a list of symbols."
  (let ((files (obsolete--candidate-files)))
    (or (and (eq source 'custom)
             (obsolete--search-symbol-in-files symbol files))
        (and (eq source 'theme)
             (obsolete--find-theme-location symbol themes))
        (obsolete--search-symbol-in-files symbol files))))

;;;###autoload
(defun obsolete-list-customized-variables ()
  "Return a list describing obsolete variables customized by the user.
Each element is a list of the form (SYMBOL :value VALUE
:obsolete-info OBSOLETE-DATA :custom-source SOURCE ...).

The VALUE entry is `:unbound' for variables whose defining library has not
been loaded yet.  SOURCE is either `theme' or `custom'."
  (let (result)
    (mapatoms
     (lambda (sym)
       (let* ((info (get sym 'byte-obsolete-variable))
              (saved (get sym 'saved-value))
              (themes-raw (get sym 'theme-value))
              (themes (mapcar #'car themes-raw))
              (source (cond
                       (themes 'theme)
                       (saved 'custom)))
              (metadata (obsolete--parse-obsolete-info sym info)))
         (when (and source info)
           (let ((location (obsolete--collect-location sym source themes)))
             (push (append (list sym
                                 :value (if (boundp sym)
                                            (symbol-value sym)
                                          :unbound)
                                 :obsolete-info info
                                 :custom-source source
                                 :themes themes
                                 :location location)
                           metadata)
                   result))))))
    (nreverse result)))

;;;###autoload
(defun obsolete-report-customized-variables (&optional buffer)
  "Show a pretty-printed report of obsolete customized variables.
The output is displayed in BUFFER, which defaults to
`obsolete-var-report-buffer'.  When no obsolete customized variables exist,
inform the user via the echo area."
  (interactive)
  (let* ((data (obsolete-list-customized-variables))
         (buffer-name (or buffer obsolete-var-report-buffer)))
    (if (null data)
        (message "No customized obsolete variables found.")
      (with-current-buffer (get-buffer-create buffer-name)
        (let ((inhibit-read-only t))
          (erase-buffer)
          (pp data (current-buffer))
          (goto-char (point-min))
          (special-mode)))
      (display-buffer buffer-name))))

(defvar-local obsolete-report--data nil
  "Cached data for the current obsolete report buffer.")

(defvar-local obsolete-report--index nil
  "Hash table mapping symbols to report entries.")

(defvar obsolete-report-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map tabulated-list-mode-map)
    (define-key map (kbd "RET") #'obsolete-report-visit-location)
    map)
  "Keymap used in `obsolete-report-mode'.")

(defvar obsolete-report-location-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1] #'obsolete-report-visit-location-click)
    (define-key map [mouse-2] #'obsolete-report-visit-location-click)
    map)
  "Keymap for navigating from the location column.")

(define-derived-mode obsolete-report-mode tabulated-list-mode "Obsolete-Report"
  "Major mode for browsing obsolete customization entries."
  (setq tabulated-list-format
        [("Variable" 24 t)
         ("Source" 12 t)
         ("Replacement" 20 t)
         ("Since" 10 t)
         ("Reason" 40 nil)
         ("Location" 32 nil)])
  (setq tabulated-list-padding 2)
  (setq tabulated-list-sort-key '("Variable"))
  (add-hook 'tabulated-list-revert-hook #'obsolete-report-refresh nil t)
  (tabulated-list-init-header))

(defun obsolete-report--source-string (entry)
  "Return a human-readable string for the source of ENTRY."
  (let ((source (obsolete--entry-get entry :custom-source))
        (themes (obsolete--entry-get entry :themes)))
    (if (eq source 'theme)
        (format "theme:%s"
                (if themes
                    (symbol-name (car themes))
                  "unknown"))
      "custom")))

(defun obsolete-report--replacement-string (entry)
  "Return a display string for the replacement described in ENTRY."
  (let ((repl (obsolete--entry-get entry :replacement)))
    (cond
     ((null repl) obsolete--location-missing-display)
     ((symbolp repl) (symbol-name repl))
     (t (format "%s" repl)))))

(defun obsolete-report--since-string (entry)
  "Return a string describing when ENTRY became obsolete."
  (let ((since (obsolete--entry-get entry :since)))
    (if since
        (format "%s" since)
      obsolete--location-missing-display)))

(defun obsolete-report--reason-string (entry)
  "Return the reason/message for ENTRY."
  (let ((msg (obsolete--entry-get entry :message)))
    (cond
     ((stringp msg) msg)
     ((null msg) "")
     (t (format "%s" msg)))))

(defun obsolete-report--build-entries ()
  "Construct `tabulated-list-entries' from `obsolete-report--data'."
  (setq obsolete-report--index (make-hash-table :test #'eq))
  (mapcar
   (lambda (entry)
     (let* ((symbol (car entry))
            (symbol-name (symbol-name symbol))
            (source (obsolete-report--source-string entry))
            (repl (obsolete-report--replacement-string entry))
            (since (obsolete-report--since-string entry))
            (reason (obsolete-report--reason-string entry))
            (loc-raw (obsolete--entry-get entry :location))
            (location (propertize (obsolete--format-location loc-raw)
                                  'obsolete-symbol symbol
                                  'obsolete-location loc-raw
                                  'help-echo "mouse-1: visit location"
                                  'mouse-face 'highlight
                                  'follow-link t
                                  'keymap obsolete-report-location-map))
            (vector (vector (propertize symbol-name 'obsolete-symbol symbol)
                            source
                            repl
                            since
                            reason
                            location)))
       (puthash symbol entry obsolete-report--index)
       (list symbol vector)))
   obsolete-report--data))

(defun obsolete-report-refresh ()
  "Refresh the current obsolete report buffer."
  (setq obsolete-report--data (obsolete-list-customized-variables))
  (setq tabulated-list-entries (obsolete-report--build-entries))
  (tabulated-list-print t))

(defun obsolete-report-visit-location ()
  "Jump to the location associated with the entry at point."
  (interactive)
  (let* ((symbol (get-text-property (point) 'obsolete-symbol))
         (entry (and symbol (gethash symbol obsolete-report--index))))
    (unless entry
      (user-error "No entry on this line"))
    (let ((loc (or (get-text-property (point) 'obsolete-location)
                   (obsolete--entry-get entry :location))))
      (unless loc
        (user-error "No location found. Adjust `obsolete-extra-search-files'?"))
      (obsolete--open-location loc symbol))))

(defun obsolete-report-visit-location-click (event)
  "Handle mouse EVENT to visit an obsolete customization location."
  (interactive "e")
  (let ((pos (posn-point (event-end event))))
    (when pos
      (goto-char pos)
      (obsolete-report-visit-location))))

(defun obsolete--open-location (location symbol)
  "Visit LOCATION for SYMBOL, returning non-nil on success."
  (let ((file (plist-get location :file))
        (line (plist-get location :line))
        (search (plist-get location :search)))
    (if (not (and file (file-readable-p file)))
        (user-error "Cannot read file for %s" symbol)
      (find-file-other-window file)
      (when line
        (goto-char (point-min))
        (forward-line (max 0 (1- line))))
      (when search
        (let ((case-fold-search nil))
          (re-search-forward search nil t)))
      (recenter)
      t)))

;;;###autoload
(defun obsolete-report-customized-variables-table ()
  "Display obsolete customized variables in a tabulated report."
  (interactive)
  (let ((buffer (get-buffer-create obsolete-report-table-buffer)))
    (with-current-buffer buffer
      (obsolete-report-mode)
      (obsolete-report-refresh))
    (display-buffer buffer)))

;;;###autoload
(defalias 'list-customized-obsolete-variables #'obsolete-list-customized-variables)

(provide 'obsolete)

;;; obsolete.el ends here
