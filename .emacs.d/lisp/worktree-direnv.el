;;; worktree-direnv.el --- Reuse approved Nix environments -*- lexical-binding: t; -*-

(require 'envrc)
(require 'json)

(defun worktree-direnv--contents (root name)
  "Read a small regular file without following a symlink or running file hooks."
  (let ((file (expand-file-name name root)))
    (when (and (not (file-symlink-p file)) (file-regular-p file)
               (< (file-attribute-size (file-attributes file)) (* 1024 1024)))
      (with-temp-buffer
        (set-buffer-multibyte nil)
        (insert-file-contents-literally file)
        (buffer-string)))))

(defun worktree-direnv--unapproved-p (root)
  "Only consider an RC awaiting approval, never one explicitly denied."
  (let ((default-directory root))
    (with-temp-buffer
      (when (eq 0 (process-file envrc-direnv-executable
                                nil t nil "status" "--json"))
        (goto-char (point-min))
        (let* ((data (json-parse-buffer :object-type 'alist))
               (rc (alist-get 'foundRC (alist-get 'state data))))
          (and (eq 1 (alist-get 'allowed rc))
               (file-equal-p (alist-get 'path rc) (expand-file-name ".envrc" root))))))))

(defun worktree-direnv--main (directory)
  "Find the main checkout for a linked worktree with identical flake inputs."
  (when-let* ((root (locate-dominating-file directory ".envrc"))
              (gitfile (worktree-direnv--contents root ".git"))
              ((string-prefix-p "gitdir: " gitfile))
              (rc (worktree-direnv--contents root ".envrc"))
              ((equal (string-trim rc) "use flake"))
              (admin (file-name-as-directory
                      (expand-file-name (string-trim (substring gitfile 8)) root)))
              ((string-suffix-p "/.git/worktrees/" (file-name-directory (directory-file-name admin))))
              (main (expand-file-name "../../../" admin))
              (backlink (worktree-direnv--contents admin "gitdir"))
              ((file-equal-p (expand-file-name (string-trim backlink) admin)
                             (expand-file-name ".git" root)))
              ((equal rc (worktree-direnv--contents main ".envrc")))
              ((seq-every-p
                (lambda (name)
                  (let ((data (worktree-direnv--contents root name)))
                    (and data (equal data (worktree-direnv--contents main name)))))
                '("flake.nix" "flake.lock")))
              ((worktree-direnv--unapproved-p root)))
    main))

(defvar worktree-direnv--target nil)

(defun worktree-direnv--export (original)
  "Start the export in the approved checkout only on an envrc cache miss."
  (let* ((main (unless (file-remote-p default-directory)
                 (ignore-errors (worktree-direnv--main default-directory))))
         (worktree-direnv--target (and main default-directory))
         (default-directory (or main default-directory)))
    (funcall original)))

(defun worktree-direnv--status (original status)
  "Route startup status to the worktree buffers, not the main checkout.
The async sentinel runs after the export binding has already unwound."
  (let ((default-directory (or worktree-direnv--target default-directory)))
    (funcall original status)))

;; Leave envrc's cache key, reload and explicit allow/deny commands untouched.
(advice-add 'envrc--direnv-export :around #'worktree-direnv--export)
(advice-add 'envrc--direnv-set-status :around #'worktree-direnv--status)
(provide 'worktree-direnv)
;;; worktree-direnv.el ends here
