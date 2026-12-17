;; -*- mode: emacs-lisp; lexical-binding: t -*-

;; Install use-package support.
(elpaca elpaca-use-package
  ;; Enable use-package :ensure support for Elpaca.
  (elpaca-use-package-mode))

(use-package emacs
  :bind (("M-o" . other-window)
         ;; Scrolls one line without moving cursor.
         ("M-n" . scroll-up-line)
         ("M-p" . scroll-down-line)
         ("C-c C-c" . compile)
         ("C-x v" . shrink-window))
  :config
  ;; Some nice defaults.
  (setq
   ;; No splash screen.
   inhibit-startup-screen t
   ;; No reminder for scratch buffer.
   initial-scratch-message nil
   ;; No dings!
   ring-bell-function 'ignore
   ;; Let C-k delete the whole line.
   kill-whole-line t
   ;; Search is case sensitive.
   case-fold-search nil
   ;; I dunno how to fix the warnings with native-comp :]
   native-comp-async-report-warnings-errors 'silent
   ;; Sets CMD to Meta on Mac. Saves my fingers.
   mac-command-modifier 'meta
   ;; Accept `y` or `n` instead of yes or no.
   use-short-answers t)

  ;; Keep editing guides out of Magit, agent shells and command output.
  (setq-default fill-column 80)
  (dolist (hook '(prog-mode-hook text-mode-hook conf-mode-hook))
    (add-hook hook #'display-line-numbers-mode)
    (add-hook hook #'display-fill-column-indicator-mode))
  ;; Ensure files are always updated after git
  (global-auto-revert-mode t)

  ;; Get rid of top ui for more screen space.
  (tooltip-mode -1)
  (tool-bar-mode -1)
  (menu-bar-mode -1)
  (scroll-bar-mode -1)

  ;; Default indentation: no tabs, 4-char indents. The setq-default is needed
  ;; because these become buffer-local when set.
  (setq-default indent-tabs-mode nil
                tab-width 4)
  (setq indent-line-function 'insert-tab)

  ;; Smooth scrolling.
  (pixel-scroll-precision-mode)

  ;; Mode line luxuries.
  (column-number-mode)
  (display-time-mode)

  ;; Maximize window on startup.
  (add-hook 'window-setup-hook 'toggle-frame-maximized t)

  ;; Lets you highlight and delete.
  (delete-selection-mode t)

  (setq compilation-scroll-output t)

  ;; Proper shell when executing commands with either shell-command or compile.
  (setq shell-file-name "zsh"
        shell-command-switch "-ic")

  ;; Get rid of trailing whitespace.
  (add-hook 'before-save-hook #'delete-trailing-whitespace)
  (setq require-final-newline t)

  ;; Control font size?
  (set-face-attribute 'default nil :height 180)
  (set-frame-font "Comic Mono" nil t)

  ;; Get rid of backups and autosaves.
  (setq
   make-backup-files nil
   auto-save-default nil
   create-lockfiles nil)

  ;; Custom theme.
  (setq modus-themes-common-palette-overrides
        '((border-mode-line-active unspecified)
          (border-mode-line-inactive unspecified)))

  (setq modus-vivendi-tinted-palette-overrides
        '((bg-main "#181818")
          (fringe "#181818")
          (bg-line-number-inactive unspecified "#181818")))
  (load-theme 'modus-vivendi-tinted t))

(use-package shell-maker
  :defer t
  :ensure (:host github :repo "xenodium/shell-maker"))

(use-package acp
  :defer t
  :ensure (:host github :repo "xenodium/acp.el"))

(defun my/agent-ask-region (instruction)
  "Send INSTRUCTION about the selected region to this project's agent shell."
  (unless (use-region-p) (user-error "Select a region first"))
  (unless buffer-file-name (user-error "Buffer is not visiting a file"))
  (let ((text (format "%s\n\n%s lines %d-%d"
                      instruction
                      buffer-file-name
                      (line-number-at-pos (region-beginning))
                      (line-number-at-pos (max (region-beginning)
                                               (1- (region-end)))))))
    (deactivate-mark)
    (require 'agent-shell)
    (agent-shell-insert :text text
                        :submit t
                        :shell-buffer (agent-shell--shell-buffer))))

(defun my/agent-explain-region ()
  "Ask the agent to explain the selected region."
  (interactive)
  (my/agent-ask-region "Explain what this code does:"))

(defun my/agent-refactor-region (how)
  "Ask the agent to refactor the selected region according to HOW."
  (interactive "sRefactor how? ")
  (my/agent-ask-region (format "Refactor this code: %s" how)))

;; This is for managing agent sessions. Pick project first which then lets me
;; pick the correct agent session.
(defun my/pick (prompt choices)
  "Read one of CHOICES with PROMPT, without asking when there is only one."
  (if (cdr choices)
      (completing-read prompt choices nil t)
    (car choices)))

(defun my/agent-switch-session ()
  "Switch to an agent session, choosing its project first."
  (interactive)
  (require 'agent-shell)
  (let* ((by-project (or (seq-group-by
                          (lambda (buffer)
                            (abbreviate-file-name
                             (buffer-local-value 'default-directory buffer)))
                          (agent-shell-buffers))
                         (user-error "No agent sessions")))
         (project (my/pick "Project: " (mapcar #'car by-project)))
         (sessions (mapcar #'buffer-name
                           (alist-get project by-project nil nil #'equal))))
    (switch-to-buffer (my/pick (format "Session in %s: " project) sessions))))

(defun my/agent-new-codex-yolo ()
  "Start a fresh Codex shell without approval prompts or sandboxing."
  (interactive)
  (require 'agent-shell)
  (let ((config (agent-shell-openai-make-codex-config)))
    (setf (alist-get :default-session-mode-id config)
          (lambda () "agent-full-access"))
    (agent-shell-start :config config)))

(use-package agent-shell
  :ensure (:host github :repo "xenodium/agent-shell")
  :preface
  ;; Free the old single-command binding when reloading this config.
  (when (eq (global-key-binding (kbd "C-c a n")) 'agent-shell-new-shell)
    (keymap-global-unset "C-c a n"))
  :custom
  ;; Name shells "project [status] title" so they sort and filter by project.
  (agent-shell-buffer-name-format
   (lambda (_agent-name project-name)
     (if (derived-mode-p 'agent-shell-mode)
         (string-trim
          (format "%s [%s] %s" project-name
                  (agent-shell-status)
                  (or (agent-shell-session-title) "")))
       project-name)))
  :bind (("C-c a a" . agent-shell-toggle)
         ("C-c a n n" . agent-shell-new-shell)
         ("C-c a n c" . my/agent-new-codex-yolo)
         ;; Pick a project, then a session in it.
         ("C-c a b" . my/agent-switch-session)
         ("C-c a w" . agent-shell-new-worktree-shell)
         ;; Send region or error at point, then type the question.
         ("C-c a s" . agent-shell-send-dwim)
         ("C-c a f" . agent-shell-send-file)
         ("C-c a c" . agent-shell-prompt-compose)
         ("C-c a e" . my/agent-explain-region)
         ("C-c a r" . my/agent-refactor-region)
         ;; Scroll by line like everywhere else, and move prompt history to
         ;; M-j (next) and M-k (previous).
         :map agent-shell-mode-map
         ("M-n" . scroll-up-line)
         ("M-p" . scroll-down-line)
         ("M-j" . comint-next-input)
         ("M-k" . comint-previous-input)))

;; Colours in compilation buffers.
(use-package ansi-color
  :hook (compilation-filter . ansi-color-compilation-filter))

;; My dotfiles (including this directory) live in a bare repo at ~/.mycfg with
;; ~ as the work tree, so magit can't discover it on its own.
(defconst my/dotfiles-git-args
  (list (concat "--git-dir=" (expand-file-name "~/.mycfg"))
        (concat "--work-tree=" (expand-file-name "~")))
  "Git arguments that point at the bare dotfiles repo.")

(defun my/magit-status ()
  "Like `magit-status', but use the ~/.mycfg bare repo outside a normal repo."
  (interactive)
  (require 'magit)
  (setq magit-git-global-arguments
        (seq-difference magit-git-global-arguments my/dotfiles-git-args))
  (if (locate-dominating-file default-directory ".git")
      (call-interactively #'magit-status)
    (setq magit-git-global-arguments
          (append my/dotfiles-git-args magit-git-global-arguments))
    (magit-status-setup-buffer (expand-file-name "~/"))))

(autoload 'magit-ai-review-open (expand-file-name "lisp/magit-ai-review" user-emacs-directory) nil t)
(keymap-global-set "C-c p r" #'magit-ai-review-open)

(use-package magit
  :ensure t
  :bind (("C-x g" . my/magit-status)
         ;; Scroll by line, like everywhere else, instead of jumping between
         ;; sibling sections.
         :map magit-mode-map
         ("M-n" . scroll-up-line)
         ("M-p" . scroll-down-line))
  :custom
  ;; Open the status buffer in the current window instead of splitting.
  (magit-display-buffer-function
   #'magit-display-buffer-same-window-except-diff-v1)
  ;; Highlight the exact words that changed within each hunk line.
  (magit-diff-refine-hunk 'all)
  :config
  (require 'magit-spice (expand-file-name "lisp/magit-spice" user-emacs-directory))

  ;; Some macos specific optimization. Apparently, the /usr/bin/git binary
  ;; on macOS is a shim binary which almost doubles the cost of each git call!
  (when (eq system-type 'darwin)
    (let ((git "/Library/Developer/CommandLineTools/usr/bin/git"))
      (when (file-executable-p git)
        (setq magit-git-executable git))))
  ;; Needed so staging hunks doesn't hang over TRAMP connections that use
  ;; `tramp-direct-async-process' (enabled in the tramp block below).  This is
  ;; a plain defvar, so it has to be set with setq rather than :custom.
  (setq magit-tramp-pipe-stty-settings 'pty))

(use-package diff-hl
  :ensure t
  :hook (magit-post-refresh . diff-hl-magit-post-refresh)
  ;; The default keys live under C-x v, which I use for `shrink-window'.
  :custom
  ;; Never run it for files opened over TRAMP.
  (diff-hl-disable-on-remote t)
  :bind (("C-c d" . global-diff-hl-mode) ;; toggle everywhere
         :map diff-hl-mode-map
              ("C-c ]" . diff-hl-next-hunk)
              ("C-c [" . diff-hl-previous-hunk)
              ("C-c =" . diff-hl-show-hunk)))

(use-package vertico
  :ensure t
  :init
  (vertico-mode))

;; Configure directory extension.
(use-package vertico-directory
  :after vertico
  :ensure nil
  ;; More convenient directory navigation commands
  :bind (:map vertico-map
              ("RET" . vertico-directory-enter)
              ("DEL" . vertico-directory-delete-char)
              ("M-DEL" . vertico-directory-delete-word))
  ;; Tidy shadowed file names
  :hook (rfn-eshadow-update-overlay . vertico-directory-tidy))

(use-package orderless
  :ensure t
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

(use-package consult
  :ensure t
  :bind (;; C-c bindings in `mode-specific-map'
         ("C-c M-x" . consult-mode-command)
         ("C-c h" . consult-history)
         ("C-c k" . consult-kmacro)
         ("C-c m" . consult-man)
         ("C-c i" . consult-info)
         ([remap Info-search] . consult-info)
         ;; C-x bindings in `ctl-x-map'
         ("C-x M-:" . consult-complex-command)     ;; orig. repeat-complex-command
         ("C-x b" . consult-buffer)                ;; orig. switch-to-buffer
         ("C-x 4 b" . consult-buffer-other-window) ;; orig. switch-to-buffer-other-window
         ("C-x 5 b" . consult-buffer-other-frame)  ;; orig. switch-to-buffer-other-frame
         ("C-x t b" . consult-buffer-other-tab)    ;; orig. switch-to-buffer-other-tab
         ("C-x r b" . consult-bookmark)            ;; orig. bookmark-jump
         ("C-x p b" . consult-project-buffer)      ;; orig. project-switch-to-buffer
         ;; Custom M-# bindings for fast register access
         ("M-#" . consult-register-load)
         ("M-'" . consult-register-store)          ;; orig. abbrev-prefix-mark (unrelated)
         ("C-M-#" . consult-register)
         ;; Other custom bindings
         ("M-y" . consult-yank-pop)                ;; orig. yank-pop
         ;; M-g bindings in `goto-map'
         ("M-g e" . consult-compile-error)
         ("M-g f" . consult-flymake)
         ("M-g g" . consult-goto-line)             ;; orig. goto-line
         ("M-g M-g" . consult-goto-line)           ;; orig. goto-line
         ("M-g o" . consult-outline)
         ("M-g m" . consult-mark)
         ("M-g k" . consult-global-mark)
         ("M-g i" . consult-imenu)
         ("M-g I" . consult-imenu-multi)
         ;; M-s bindings in `search-map'
         ("M-s f" . consult-fd)
         ("M-s c" . consult-locate)
         ("M-s g" . consult-grep)
         ("M-s G" . consult-git-grep)
         ("M-s r" . consult-ripgrep)
         ("M-s l" . consult-line)
         ("M-s L" . consult-line-multi)
         ("M-s k" . consult-keep-lines)
         ("M-s u" . consult-focus-lines)
         ;; Isearch integration
         ("M-s e" . consult-isearch-history)
         :map isearch-mode-map
         ("M-e" . consult-isearch-history)         ;; orig. isearch-edit-string
         ("M-s e" . consult-isearch-history)       ;; orig. isearch-edit-string
         ("M-s l" . consult-line)                  ;; needed by consult-line to detect isearch
         ("M-s L" . consult-line-multi)            ;; needed by consult-line to detect isearch
         ;; Minibuffer history
         :map minibuffer-local-map
         ("M-s" . consult-history)                 ;; orig. next-matching-history-element
         ("M-r" . consult-history))                ;; orig. previous-matching-history-element

  ;; Preview at point in the *Completions* buffer.
  :hook (completion-list-mode . consult-preview-at-point-mode)

  :init
  ;; Nicer register preview window.
  (advice-add #'register-preview :override #'consult-register-window)
  (setq register-preview-delay 0.5)

  ;; Use Consult to select xref locations with preview
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)

  :config
  ;; Debounce previews for the commands where they are expensive.
  (consult-customize
   consult-theme :preview-key '(:debounce 0.2 any)
   consult-ripgrep consult-git-grep consult-grep consult-man
   consult-bookmark consult-recent-file consult-xref
   consult-source-bookmark consult-source-file-register
   consult-source-recent-file consult-source-project-recent-file
   :preview-key '(:debounce 0.4 any))

  (setq consult-narrow-key "<"))

(use-package embark
  :ensure t
  :bind
  (("C-." . embark-act)
   ("C-;" . embark-export)
   ("C-h B" . embark-bindings)) ;; alternative for `describe-bindings'

  :init
  ;; Replace the key help with a completing-read interface
  (setq prefix-help-command #'embark-prefix-help-command)

  :config
  ;; Hide the mode line of the Embark live/completions buffers
  (add-to-list 'display-buffer-alist
               '("\\`\\*Embark Collect \\(Live\\|Completions\\)\\*"
                 nil
                 (window-parameters (mode-line-format . none)))))

(use-package embark-consult
  :ensure t
  :hook
  (embark-collect-mode . consult-preview-at-point-mode))

(use-package wgrep
  :defer t
  :ensure t)

(use-package envrc
  :ensure t
  :custom
  (envrc-async t)
  :config
  (require 'worktree-direnv (expand-file-name "lisp/worktree-direnv" user-emacs-directory))
  (envrc-global-mode 1))

(use-package bazel
  :ensure t
  :mode (("\\.star\\'" . bazel-mode)
         ("\\.bazel\\'" . bazel-mode)))

(use-package c-ts-mode
  :init
  ;; Override the default c/c++ modes that emacs comes with.
  (add-to-list 'major-mode-remap-alist '(c-mode . c-ts-mode))
  (add-to-list 'major-mode-remap-alist '(c++-mode . c++-ts-mode))
  (add-to-list 'major-mode-remap-alist '(c-or-c++-mode . c-or-c++-ts-mode))
  :custom
  ;; 2 space indentation makes me want to die.
  (c-ts-mode-indent-offset 4)
  (c-ts-mode-indent-style 'linux))

(use-package go-ts-mode
  :mode "\\.go\\'"
  :custom
  (go-ts-mode-indent-offset 4)
  :hook (go-ts-mode . (lambda () (electric-indent-local-mode -1))))

(use-package nix-mode
  :ensure t
  :mode "\\.nix\\'")

(use-package haskell-mode
  :defer t
  :ensure t)

(use-package rust-mode
  :defer t
  :ensure t)

(use-package htmlize
  :defer t
  :ensure t)

(use-package csv-mode
  :defer t
  :ensure t)

(use-package tramp
  :defer t
  :config
  (setq remote-file-name-inhibit-locks t
        remote-file-name-inhibit-auto-save-visited t
        remote-file-name-inhibit-auto-save t
        tramp-use-scp-direct-remote-copying t
        tramp-copy-size-limit (* 1024 1024) ;; 1MB
        tramp-verbose 2
        ;; Prefer ssh over scp for file operations — fewer connection setups.
        tramp-default-method "ssh"
        ;; Use ssh controlmaster multiplexing (reuses connections).
        tramp-ssh-controlmaster-options
        (concat "-o ControlMaster=auto "
                "-o ControlPath=~/.ssh/cm-%%r@%%h:%%p "
                "-o ControlPersist=10m ")
        ;; Don't let vc-mode check remote files on every open.
        vc-ignore-dir-regexp
        (format "%s\\|%s" vc-ignore-dir-regexp tramp-file-name-regexp))

  (connection-local-set-profile-variables
   'remote-direct-async-process
   '((tramp-direct-async-process . t)))

  (connection-local-set-profiles
   '(:application tramp :protocol "ssh")
   'remote-direct-async-process)

  (connection-local-set-profiles
   '(:application tramp :protocol "scp")
   'remote-direct-async-process))

(use-package ox-rss
  :after ox
  :ensure t)

(use-package markdown-mode
  :defer t
  :ensure t)

(use-package protobuf-mode
  :defer t
  :ensure (protobuf-mode :host github
                         :repo "protocolbuffers/protobuf"
                         :files ("editors/protobuf-mode.el")))

;; For my org mode blogging :]
(add-hook 'org-mode-hook #'auto-fill-mode)
(setq org-capture-templates
      '(("b" "Blog Post" plain
         (file (lambda ()
                 (let ((name (read-string "Post title: ")))
                   (setq post-title name)
                   (expand-file-name (format "%s-%s.org"
                                             (format-time-string "%Y-%m-%d")
                                             (replace-regexp-in-string " " "-" (downcase name)))
                                     "~/code/cleinad.com/drafts/"))))
         "#+TITLE: %((lambda() post-title))\n#+DATE: %t\n#+FILETAGS: :%^{Tags}:\n\n%?"
         :jump-to-captured t)))

(defun cleinad/publish-local ()
  (interactive)
  (load-file "~/code/cleinad.com/blog.el")
  (org-publish "cleinad.com" t))

(defun cleinad/publish-site ()
  (interactive)
  (let* ((local-path "~/code/cleinad.com/html")
         (server (getenv "SERVER"))
         (port (getenv "PORT"))
         (scp-cmd (format "scp -P %s -r %s %s:/var/www/cleinad.com/" port local-path server)))

    (when (file-directory-p local-path)
      (message "Deleting html directory...")
      (delete-directory local-path t))

    (cleinad/publish-local)

    (message "Syncing to server...")

    (if (= 0 (shell-command scp-cmd))
        (message "Update successful!")
      (error "Failed to sync!"))))
