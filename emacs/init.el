;;; init.el --- terminal Emacs, close to stock -*- lexical-binding: t -*-

;; Customize writes to its own untracked file, not to this one.
(setq custom-file (locate-user-emacs-file "custom.el"))
(load custom-file 'noerror)

(setq inhibit-startup-screen t)
(menu-bar-mode -1)
(column-number-mode 1)

;; Backups in one place, as mg's ~/.mg.d, instead of file~ beside each file.
(setq backup-directory-alist
      `(("." . ,(locate-user-emacs-file "backups/"))))

;; Ctrl+H deletes back, as in readline and mg; help stays on F1.
(define-key key-translation-map (kbd "C-h") (kbd "DEL"))
