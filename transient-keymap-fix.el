;;; transient-keymap-fix.el --- Non-Latin keyboard layout support for transient menus -*- lexical-binding: t -*-

;; Copyright (C) 2026 Dmitry Dubina

;; Author: Dmitry Dubina <dmitryd.prog@gmail.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "28.1") (transient "0.4.0"))
;; Keywords: transient, keyboard, i18n, input-method, russian
;; Homepage: https://github.com/demoj1/transient-keymap-fix
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; This package fixes a fundamental incompatibility between non-Latin OS-level
;; keyboard layouts (Russian, Ukrainian, etc.) and Emacs's transient menus
;; (used by Magit and other packages).
;;
;; == The Problem ==
;;
;; When a transient menu is open (e.g. Magit's main dispatch), it uses
;; `overriding-terminal-local-map' to intercept all keystrokes.  The
;; `reverse-im' package works by modifying `function-key-map' to translate
;; Cyrillic characters to Latin ones, but this translation is silently
;; skipped for keys that would otherwise go to `overriding-terminal-local-map'
;; — so pressing "л" (the physical "l" key in Russian) just closes the
;; transient instead of running its "l" binding.
;;
;; == Why naive advice doesn't work ==
;;
;; The obvious fix — advising `transient--make-transient-map' or
;; `transient--init-keymaps' — stopped working once transient gained a
;; native-compiled (.eln) build.  Natively-compiled functions call their
;; siblings inside the same compilation unit via *direct* C-level calls,
;; completely bypassing symbol lookup and therefore bypassing `advice-add'.
;;
;; == What this package does ==
;;
;; It hooks into `transient-setup', which IS called through normal symbol
;; lookup (from user-defined prefix commands), so advice reliably fires
;; there.  A lightweight `post-command-hook' handles the case where a
;; `:transient t' suffix triggers an internal keymap rebuild (also via
;; direct native calls that advice can't intercept).
;;
;; == Usage ==
;;
;; The package auto-detects `reverse-im' and uses it as the translation
;; backend.  You can also supply any custom translation function.
;;
;;   (require 'transient-keymap-fix)
;;   (transient-keymap-fix-mode 1)
;;
;; Or with use-package:
;;
;;   (use-package transient-keymap-fix
;;     :after (transient reverse-im)
;;     :config (transient-keymap-fix-mode 1))
;;
;; For a custom translation table instead of reverse-im:
;;
;;   (setq transient-keymap-fix-translate-function
;;         (let ((table '((?a . ?а) (?b . ?б) ...))) ; latin -> your-script
;;           (lambda (char)
;;             (or (cdr (assq char table)) char))))
;;   (transient-keymap-fix-mode 1)

;;; Code:

(require 'transient)

(defgroup transient-keymap-fix nil
  "Non-Latin keyboard layout support for transient menus."
  :group 'transient
  :prefix "transient-keymap-fix-"
  :link '(url-link "https://github.com/demoj1/transient-keymap-fix"))

;;; Customization

(defcustom transient-keymap-fix-translate-function
  #'transient-keymap-fix--auto-translate
  "Function called to translate a Latin character to its non-Latin equivalent.

The function receives one argument — a character code (integer) in the
Latin a-z / A-Z range — and should return either the corresponding
non-Latin character code for the active layout, or the original character
if no translation exists.

The default value, `transient-keymap-fix--auto-translate', uses
`reverse-im' when it is loaded, and falls back to returning the character
unchanged when `reverse-im' is not available.

Example — hardcoded Russian ЙЦУКЕН table (no reverse-im dependency):

  (setq transient-keymap-fix-translate-function
        (let ((ru-table
               \\='((?q . ?й) (?w . ?ц) (?e . ?у) (?r . ?к) (?t . ?е)
                 (?y . ?н) (?u . ?г) (?i . ?ш) (?o . ?щ) (?p . ?з)
                 (?a . ?ф) (?s . ?ы) (?d . ?в) (?f . ?а) (?g . ?п)
                 (?h . ?р) (?j . ?о) (?k . ?л) (?l . ?д) (?\; . ?ж)
                 (?z . ?я) (?x . ?ч) (?c . ?с) (?v . ?м) (?b . ?и)
                 (?n . ?т) (?m . ?ь)
                 (?Q . ?Й) (?W . ?Ц) (?E . ?У) (?R . ?К) (?T . ?Е)
                 (?Y . ?Н) (?U . ?Г) (?I . ?Ш) (?O . ?Щ) (?P . ?З)
                 (?A . ?Ф) (?S . ?Ы) (?D . ?В) (?F . ?А) (?G . ?П)
                 (?H . ?Р) (?J . ?О) (?K . ?Л) (?L . ?Д)
                 (?Z . ?Я) (?X . ?Ч) (?C . ?С) (?V . ?М) (?B . ?И)
                 (?N . ?Т) (?M . ?Ь))))
          (lambda (char)
            (or (cdr (assq char ru-table)) char))))
"
  :type 'function
  :group 'transient-keymap-fix)

(defcustom transient-keymap-fix-latin-ranges '((65 . 90) (97 . 122)
                                                (96 . 96) (126 . 126))
  "List of (FROM . TO) character code ranges considered \"Latin keys\".

Only characters in these ranges found as direct bindings in the transient
keymap will have non-Latin equivalents added.

The default covers standard ASCII a-z (97–122) and A-Z (65–90), plus the
backtick ` (96) and tilde ~ (126): on the Russian ЙЦУКЕН layout these
physical keys emit ё/Ё, so a transient binding on ` or ~ would otherwise be
unreachable from that layout.  If your transient uses bindings outside these
ranges that you also want translated, add the appropriate range here."
  :type '(repeat (cons (integer :tag "From char code")
                       (integer :tag "To char code")))
  :group 'transient-keymap-fix)

;;; Internal state

(defvar transient-keymap-fix--char-cache (make-hash-table :test 'eq)
  "Cache of (latin-char . translated-char) pairs to avoid repeated lookups.")

;;; Translation helpers

(defun transient-keymap-fix--auto-translate (char)
  "Translate CHAR using `reverse-im' if available, otherwise return CHAR unchanged."
  (if (fboundp 'reverse-im--translate-char)
      (reverse-im--translate-char char)
    char))

(defun transient-keymap-fix--translate (char)
  "Return the non-Latin equivalent of Latin CHAR, using the cache."
  (or (gethash char transient-keymap-fix--char-cache)
      (let ((result (funcall transient-keymap-fix-translate-function char)))
        (puthash char result transient-keymap-fix--char-cache)
        result)))

(defun transient-keymap-fix--latin-p (char)
  "Return non-nil if CHAR falls within `transient-keymap-fix-latin-ranges'."
  (cl-some (lambda (range)
              (and (>= char (car range)) (<= char (cdr range))))
            transient-keymap-fix-latin-ranges))

;;; Core logic

(defun transient-keymap-fix--patch-map ()
  "Add non-Latin key bindings to the currently active transient keymap.

Iterates over every direct binding in `transient--transient-map'.  For
each Latin character key found, computes its non-Latin equivalent via
`transient-keymap-fix-translate-function' and adds the extra binding.
Already-present non-Latin bindings are left untouched."
  (when (keymapp transient--transient-map)
    (map-keymap-internal
     (lambda (key cmd)
       (when (and (characterp key) (transient-keymap-fix--latin-p key))
         (let ((alt (transient-keymap-fix--translate key)))
           (when (and alt
                      (not (eq alt key))
                      ;; Don't clobber an existing explicit binding.
                      (not (lookup-key transient--transient-map (vector alt))))
             (define-key transient--transient-map (vector alt) cmd)))))
     transient--transient-map)))

;;; Hooks and advice

(defun transient-keymap-fix--setup-advice (&rest _)
  "Advice for `transient-setup' that patches the keymap after setup."
  (transient-keymap-fix--patch-map))

(defun transient-keymap-fix--post-command ()
  "Post-command hook that re-patches the keymap after a potential refresh.

Transient can internally rebuild its keymap (via `transient--refresh-transient')
when a suffix with `:transient t' is invoked.  That rebuild path goes through
natively-compiled code that bypasses all advice.  This hook re-adds the
non-Latin bindings on every command while a transient is active, which is
cheap enough to be imperceptible."
  (when transient--transient-map
    (transient-keymap-fix--patch-map)))

;;; Minor mode

;;;###autoload
(define-minor-mode transient-keymap-fix-mode
  "Global minor mode that adds non-Latin key support to transient menus.

When enabled, every transient menu will accept key presses from the active
non-Latin OS keyboard layout (e.g. Russian ЙЦУКЕН) in addition to the
standard Latin bindings.

By default, translations are sourced from `reverse-im' when that package
is loaded.  See `transient-keymap-fix-translate-function' to supply a
custom translation table."
  :global t
  :lighter nil
  :group 'transient-keymap-fix
  (if transient-keymap-fix-mode
      (progn
        (clrhash transient-keymap-fix--char-cache)
        (advice-add 'transient-setup :after #'transient-keymap-fix--setup-advice)
        (add-hook 'post-command-hook #'transient-keymap-fix--post-command t))
    (advice-remove 'transient-setup #'transient-keymap-fix--setup-advice)
    (remove-hook 'post-command-hook #'transient-keymap-fix--post-command)))

(provide 'transient-keymap-fix)

;;; transient-keymap-fix.el ends here
