;;; magit-spice.el --- Git Spice stacks in Magit -*- lexical-binding: t; -*-

(require 'magit)
(require 'json)

(defvar-local magit-spice--program nil)

(defun magit-spice--executable ()
  "Find Git Spice on the repository host, avoiding Ghostscript's gs."
  (or magit-spice--program
      (setq magit-spice--program
            (or (executable-find "git-spice" t)
                (cl-find-if
                 (lambda (path)
                   (and path
                        (with-temp-buffer
                          (and (zerop (process-file path nil t nil "--version"))
                               (goto-char (point-min))
                               (looking-at "git-spice ")))))
                 (list (executable-find "gs" t)
                       (unless (file-remote-p default-directory)
                         (let ((file (expand-file-name "~/.nix-profile/bin/gs")))
                           (and (file-executable-p file) file)))))))
      (user-error "Cannot find git-spice or gs on the repository host")))

(defun magit-spice--run (&rest args)
  (apply #'magit-start-process (magit-spice--executable) nil "--no-prompt" args))

(defun magit-spice--branches ()
  (let ((program (magit-spice--executable)))
    (with-temp-buffer
      (unless (equal 0 (process-file program nil '(t nil) nil "log" "short"
                                     "--all" "--json" "--no-prompt"
                                     "--no-cr-status" "--no-cr-comments"))
        (error "Git Spice could not list branches"))
      (goto-char (point-min))
      (let (rows)
        (while (re-search-forward "^{" nil t)
          (backward-char)
          (push (json-parse-buffer :object-type 'alist :array-type 'list
                                   :false-object nil) rows))
        rows))))

(defun magit-spice--at-point ()
  (when (magit-section-match 'spice-branch)
    (oref (magit-current-section) value)))

(defun magit-spice-checkout ()
  "Check out the branch at point."
  (interactive)
  (magit-spice--run "branch" "checkout" "--"
                    (or (magit-spice--at-point) (user-error "Select a branch"))))

(defvar-keymap magit-spice-branch-section-map
  "RET" #'magit-spice-checkout)

(defvar-local magit-spice--ci nil "Last manual CI results, keyed by PR URL.")
(defvar-local magit-spice--checking nil)

(defun magit-spice--ci-indicator (output)
  "Summarize the buckets from gh pr checks, including its no-checks error."
  (let* ((checks (ignore-errors (json-parse-string output :object-type 'alist)))
         (states (and (vectorp checks)
                      (mapcar (lambda (check) (alist-get 'bucket check)) checks)))
         (result
          (cond ((or (member "fail" states) (member "cancel" states)) '("✗" error))
                ((member "pending" states) '("◷" warning))
                ((or (string-prefix-p "no checks reported on " output)
                     (and (vectorp checks) (not (remove "skipping" states)))) '("–" magit-dimmed))
                ((and states (not (remove "pass" (remove "skipping" states))))
                 '("✓" success))
                (t '("?" magit-dimmed)))))
    (propertize (concat "  " (car result)) 'font-lock-face (cadr result)
                'magit-spice-checks (and (vectorp checks) checks))))

(defun magit-spice--change ()
  (unless (magit-spice--at-point) (user-error "Select a branch under Stacks"))
  (or (get-text-property (oref (magit-current-section) start) 'magit-spice-change)
      (user-error "No PR on this branch")))

(defun magit-spice--gh ()
  (or (executable-find "gh" t)
      (unless (file-remote-p default-directory)
        (let ((path (expand-file-name "~/.nix-profile/bin/gh")))
          (and (file-executable-p path) path)))
      (user-error "Cannot find gh on the repository host")))

(defvar-local magit-spice--pr-url nil)

(defun magit-spice-edit-summary ()
  "Edit the description of the PR at point without checking it out."
  (interactive)
  (require 'markdown-mode)
  (let* ((url (alist-get 'url (magit-spice--change)))
         (name (format "*PR summary: %s*" url)))
    (unless (and url (string-match-p "/pull/[0-9]+/?\\'" url))
      (user-error "Select a GitHub PR"))
    (unless (get-buffer name)
      (let ((body (with-temp-buffer
                    (unless (equal 0 (process-file (magit-spice--gh) nil t nil
                                                   "pr" "view" url "--json" "body"))
                      (user-error "%s" (string-trim (buffer-string))))
                    (alist-get 'body (json-parse-string (buffer-string) :object-type 'alist)))))
        (with-current-buffer (get-buffer-create name)
          (markdown-mode)
          (setq magit-spice--pr-url url
                header-line-format " C-c C-c publish PR description    C-c C-k cancel")
          (use-local-map (copy-keymap (current-local-map)))
          (local-set-key (kbd "C-c C-c") #'magit-spice-publish-summary)
          (local-set-key (kbd "C-c C-k") #'kill-current-buffer)
          (insert (or body ""))
          (goto-char (point-min))
          (set-buffer-modified-p nil))))
    (pop-to-buffer name)))

(defun magit-spice-publish-summary ()
  "Publish this buffer as the PR description, retaining edits on failure."
  (interactive)
  (unless magit-spice--pr-url (user-error "No PR associated with this buffer"))
  (let ((url magit-spice--pr-url)
        (file (make-nearby-temp-file "spice-pr-")))
    (unwind-protect
        (progn
          (let ((coding-system-for-write 'utf-8-unix))
            (save-restriction (widen) (write-region nil nil file nil 'silent)))
          (with-temp-buffer
            (unless (equal 0 (process-file (magit-spice--gh) file t nil
                                           "pr" "edit" url "--body-file" "-"))
              (user-error "%s" (string-trim (buffer-string))))))
      (delete-file file))
    (kill-current-buffer)
    (message "Updated %s" url)))

(defun magit-spice-failures ()
  "Choose a failed or cancelled check on the PR at point and open its logs."
  (interactive)
  (let* ((change (magit-spice--change))
         (url (alist-get 'url change))
         (indicator (cdr (assoc url magit-spice--ci)))
         (checks (and indicator (get-text-property 0 'magit-spice-checks indicator)))
         (choices
          (cl-loop for check across (or checks [])
                   for bucket = (alist-get 'bucket check)
                   when (member bucket '("fail" "cancel"))
                   collect
                   (let ((label (string-join
                                 (seq-filter (lambda (s) (and s (not (string-blank-p s))))
                                             (list (alist-get 'workflow check)
                                                   (alist-get 'name check)
                                                   (when (equal bucket "cancel") "Cancelled")
                                                   (alist-get 'description check))) " · ")))
                     (cons (string-clean-whitespace label) (alist-get 'link check))))))
    (unless (or checks (equal indicator "  –"))
      (user-error "CI details unavailable. Refresh with C-c s c"))
    (unless choices (user-error "No failed or cancelled checks on this PR"))
    (let* ((items (seq-map-indexed
                   (lambda (item i) (cons (format "%d. %s" (1+ i) (car item)) (cdr item)))
                   choices))
           (prompt (format "Failed checks for %s: " (alist-get 'id change)))
           (link (cdr (assoc (completing-read prompt items nil t) items))))
      (browse-url (if (and link (string-match-p "\\`https?://" link))
                      link (concat (string-remove-suffix "/" url) "/checks"))))))

(defun magit-spice--check-pr (gh url callback)
  "Run CALLBACK with the indicator for URL in the originating buffer."
  (let ((status (current-buffer)) (out (generate-new-buffer " *spice-ci*"))
        (process-connection-type nil))
    (condition-case err
        (let ((proc (start-file-process "spice-ci" out gh "pr" "checks"
                                        url "--json" "bucket,name,workflow,description,link")))
          (set-process-query-on-exit-flag proc nil)
          (set-process-sentinel
           proc (lambda (p _)
                  (when (memq (process-status p) '(exit signal))
                    (let ((text (with-current-buffer out (buffer-string))))
                      (kill-buffer out)
                      (when (buffer-live-p status)
                        (with-current-buffer status
                          (funcall callback (magit-spice--ci-indicator text)))))))))
      (error (kill-buffer out)
             (setq magit-spice--checking nil)
             (message "CI refresh failed: %s" (error-message-string err))))))

(defun magit-spice-refresh-ci ()
  "Fetch GitHub checks asynchronously, one PR at a time."
  (interactive)
  (when magit-spice--checking (user-error "CI refresh already running"))
  (let ((urls (delete-dups
               (cl-loop for row in (magit-spice--branches)
                        for url = (alist-get 'url (alist-get 'change row))
                        when (and url (string-match-p "/pull/[0-9]+/?\\'" url))
                        collect url)))
        (gh (magit-spice--gh))
        results)
    (unless urls (user-error "No GitHub PRs in these stacks"))
    (message "Checking CI for %d PRs…" (length urls))
    (setq magit-spice--checking t)
    (cl-labels ((next ()
                  (if-let* ((url (pop urls)))
                      (magit-spice--check-pr
                       gh url (lambda (indicator)
                                (push (cons url indicator) results)
                                (next)))
                    (setq magit-spice--checking nil magit-spice--ci results)
                    (magit-refresh)
                    (message "CI refresh complete"))))
      (next))))

(defconst magit-spice--stack-faces
  [font-lock-function-name-face font-lock-keyword-face
   font-lock-type-face font-lock-string-face]
  "Theme faces to cycle through for stacks branching off trunk.")

(defun magit-spice--insert-node (row index active prefix edge &optional stack-face)
  (let* ((name (alist-get 'name row))
         (current (alist-get 'current row))
         (change (alist-get 'id (alist-get 'change row)))
         (children (alist-get 'ups row))
         (collapsed (and children edge (not (member name active)))))
    (magit-insert-section branch (spice-branch name collapsed)
      ;; A checkout can move HEAD into a previously folded subtree.
      (when (member name active) (oset branch hidden nil))
      (magit-insert-heading
        (concat prefix (when edge (propertize edge 'font-lock-face stack-face))
                (propertize name 'font-lock-face (cond (current '(:inherit success :weight bold))
                                             (stack-face stack-face)
                                             (t 'magit-branch-local)))
                (when change (concat "  " (propertize change 'font-lock-face 'magit-dimmed)))
                (cdr (assoc (alist-get 'url (alist-get 'change row)) magit-spice--ci))
                (when current (propertize "  ← HEAD" 'font-lock-face 'success))))
      (put-text-property (oref branch start) (point) 'magit-spice-change
                         (alist-get 'change row))
      (cl-loop for (child . rest) on children
               for i from 0
               for sub = (gethash (alist-get 'name child) index)
               when sub do
               (magit-spice--insert-node
                sub index active
                (concat prefix (when edge (if (equal edge "├─ ")
                                             (propertize "│  " 'font-lock-face stack-face)
                                           "   ")))
                (if rest "├─ " "└─ ")
                (or stack-face (aref magit-spice--stack-faces
                                     (mod i (length magit-spice--stack-faces)))))))))

(defun magit-spice-insert-stacks ()
  "Show tracked branches only in repositories initialized with Git Spice."
  (when (magit-ref-exists-p "refs/spice/data")
    (let* ((rows (condition-case err (magit-spice--branches)
                   (error (message "Stacks: %s" (error-message-string err)) nil)))
           (index (make-hash-table :test #'equal))
           roots active current)
      (dolist (row rows)
        (puthash (alist-get 'name row) row index)
        (unless (alist-get 'down row) (push row roots))
        (when (alist-get 'current row) (setq current row)))
      (while current
        (push (alist-get 'name current) active)
        (setq current (gethash (alist-get 'name (alist-get 'down current)) index)))
      (when roots
        (magit-insert-section (spice-stacks)
          (magit-insert-heading "Stacks")
          (dolist (root roots)
            (magit-spice--insert-node root index active "" nil))
          (insert "\n"))))))

(defun magit-spice-create (&optional commit)
  "Create above the selected branch, or HEAD.  With COMMIT include staged changes."
  (interactive "P")
  (let* ((base (or (magit-spice--at-point) (magit-get-current-branch)
                   (user-error "Select a base branch")))
         (name (read-string (format "New branch above %s: " base))))
    (unless (and (not (string-prefix-p "-" name))
                 (magit-git-success "check-ref-format" (concat "refs/heads/" name)))
      (user-error "Invalid branch name"))
    (apply #'magit-spice--run "branch" "create" name "--target" base
           (if commit
               (progn
                 (unless (magit-anything-staged-p) (user-error "Nothing staged"))
                 (let ((msg (read-string "Commit staged changes with message: ")))
                   (when (string-blank-p msg) (user-error "Empty commit message"))
                   (list "--message" msg)))
             '("--no-commit")))))

(defun magit-spice-create-staged ()
  "Create a stacked branch and commit the index."
  (interactive)
  (magit-spice-create t))

(defun magit-spice--submit (scope)
  (let* ((args (transient-args 'magit-spice-submit))
         (branch (or (magit-get-current-branch) (user-error "Detached HEAD")))
         (draft (member "--draft" args)))
    (when (yes-or-no-p (format "Submit %s from %s (%s)? " scope branch
                               (if draft "draft" "ready for review")))
      (apply #'magit-spice--run scope "submit" "--fill"
             (if draft "--draft" "--no-draft") (when (member "--web" args) '("--web"))))))

(transient-define-prefix magit-spice-submit ()
  "Submit from the checked-out branch using commit messages for PR details."
  ["Use commit messages for PR details"
   ("-d" "Draft" "--draft")
   ("-w" "Open in browser" "--web")]
  ["Submit from HEAD"
   ("s" "Current branch" (lambda () (interactive) (magit-spice--submit "branch")))
   ("S" "Entire stack" (lambda () (interactive) (magit-spice--submit "stack")))
   ("D" "Downstack" (lambda () (interactive) (magit-spice--submit "downstack")))])

(defun magit-spice--onto (scope)
  "Move the checked-out branch to a new base, including children for upstack SCOPE."
  (let* ((current (or (magit-get-current-branch) (user-error "Detached HEAD")))
         (bases (remove current (mapcar (lambda (row) (alist-get 'name row))
                                        (magit-spice--branches))))
         (base (completing-read (format "New base for %s: " current) bases nil t)))
    (unless (member base bases) (user-error "Select a tracked base"))
    (when (yes-or-no-p
           (if (equal scope "branch")
               (format "Move %s onto %s and leave its children on the old base? " current base)
             (format "Move %s and its upstack onto %s? " current base)))
      (magit-spice--run scope "onto" "--" base))))

(transient-define-prefix magit-spice-rebase ()
  "Rebase with Git Spice from the checked-out branch."
  [["Restack from HEAD"
    ("b" "Current branch" (lambda () (interactive) (magit-spice--run "branch" "restack")))
    ("u" "Current and above" (lambda () (interactive) (magit-spice--run "upstack" "restack")))
    ("U" "Above only" (lambda () (interactive) (magit-spice--run "upstack" "restack" "--skip-start")))
    ("d" "Current and below" (lambda () (interactive) (magit-spice--run "downstack" "restack")))
    ("r" "Entire stack" (lambda () (interactive) (magit-spice--run "stack" "restack")))]
   ["Move onto another base"
    ("o" "Current branch only" (lambda () (interactive) (magit-spice--onto "branch")))
    ("O" "Current and above" (lambda () (interactive) (magit-spice--onto "upstack")))]
   ["Repository"
    ("s" "Sync trunk" (lambda () (interactive)
                        (when (yes-or-no-p "Sync trunk and delete branches for merged PRs? ")
                          (magit-spice--run "repo" "sync"))))
    ("R" "Restack all branches" (lambda () (interactive)
                                  (when (yes-or-no-p "Restack all tracked branches in this repository? ")
                                    (magit-spice--run "repo" "restack"))))]]
  ["Interrupted rebase"
   ("c" "Continue without editing message" (lambda () (interactive)
                                             (magit-spice--run "rebase" "continue" "--no-edit")))
   ("a" "Abort" (lambda () (interactive)
                  (when (yes-or-no-p "Abort the rebase and discard conflict resolutions? ")
                    (magit-spice--run "rebase" "abort"))))])

(transient-define-prefix magit-spice ()
  "Work with Git Spice stacks."
  [["Above branch at point or HEAD"
    ("b" "Create branch" magit-spice-create)
    ("B" "Create and commit staged" magit-spice-create-staged)]
   ["Current branch"
    ("s" "Submit…" magit-spice-submit)
    ("r" "Restack stack" (lambda () (interactive) (magit-spice--run "stack" "restack")))
    ("R" "Rebase and sync…" magit-spice-rebase)
    ("n" "Up" (lambda () (interactive) (magit-spice--run "up")))
    ("p" "Down" (lambda () (interactive) (magit-spice--run "down")))]
   ["Pull requests"
    ("e" "Edit description at point" magit-spice-edit-summary)
    ("c" "Refresh all stacks" magit-spice-refresh-ci)
    ("f" "Failed checks at point" magit-spice-failures)]])

(magit-add-section-hook 'magit-status-sections-hook #'magit-spice-insert-stacks
                        #'magit-insert-staged-changes)
(keymap-set magit-status-mode-map "C-c s" #'magit-spice)

(provide 'magit-spice)
;;; magit-spice.el ends here
