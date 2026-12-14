;;; transient-keymap-fix-tests.el --- Prefix key tests -*- lexical-binding: t; -*-

(require 'ert)
(require 'transient-keymap-fix)

(ert-deftest transient-keymap-fix-nested-suffixes ()
  (let ((transient--transient-map (make-sparse-keymap))
        (transient-keymap-fix--char-cache (make-hash-table :test 'eq))
        (transient-keymap-fix-translate-function
         (lambda (c) (alist-get c '((?u . ?г) (?i . ?ш) (?x . ?ч) (?K . ?Л)) c))))
    (dolist (keys '("ui" "xx" "KK" "-ui"))
      (define-key transient--transient-map keys #'ignore))
    (transient-keymap-fix--setup-advice)
    (dolist (keys '("гш" "гi" "uш" "ui" "чч" "ЛЛ" "-гш"))
      (should (eq (lookup-key transient--transient-map keys) #'ignore)))
    (setq transient--transient-map (make-sparse-keymap))
    (define-key transient--transient-map "ui" #'next-line)
    (transient-keymap-fix--post-command)
    (should (eq (lookup-key transient--transient-map "гш") #'next-line))))

(ert-deftest transient-keymap-fix-preserves-bindings-and-parents ()
  (let ((transient--transient-map (make-sparse-keymap))
        (transient-keymap-fix--char-cache (make-hash-table :test 'eq))
        (transient-keymap-fix-translate-function
         (lambda (c) (alist-get c '((?u . ?г) (?i . ?ш)) c)))
        (parent (make-sparse-keymap)))
    (define-key parent "i" #'forward-char)
    (set-keymap-parent transient--transient-map parent)
    (define-key transient--transient-map "ui" #'ignore)
    (define-key transient--transient-map "uш" #'backward-char)
    (define-key transient--transient-map "x" transient--transient-map)
    (dotimes (_ 2) (transient-keymap-fix--patch-map))
    (should (eq (lookup-key transient--transient-map "гш") #'backward-char))
    (should (eq (lookup-key transient--transient-map "гi") #'ignore))
    (should-not (lookup-key parent "ш"))))

;;; transient-keymap-fix-tests.el ends here
