;;; user-eshell-tests.el --- Tests for user-eshell prompt and Eat integration -*- lexical-binding: t -*-

;;; Commentary:
;;
;; Regression tests covering `user-eshell' loading before `eat',
;; external command execution under `eat-eshell-mode', OSC title
;; forwarding, and prompt generation.
;;
;;; Code:

(require 'ert)

(defconst user-eshell-test--root
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))

(add-to-list 'load-path (expand-file-name "user-lisp/user-eshell" user-eshell-test--root))

(unless (fboundp 'eat-eshell-mode)
  (let ((eat-dir (expand-file-name "var/elpaca/builds/eat" user-eshell-test--root)))
    (when (file-directory-p eat-dir)
      (add-to-list 'load-path eat-dir)
      (load (expand-file-name "eat-autoloads" eat-dir) nil t))))

(unless (fboundp 'setup)
  (defmacro setup (_name &rest body)
    (cons 'progn
          (seq-filter (lambda (form)
                        (not (memq (car-safe form) '(:install :setopt))))
                      body))))

;; Load `user-eshell' before `eat' is loaded to mirror real startup order.
(require 'user-eshell)

(defvar eshell-directory-name)
(defvar eshell-save-history-on-exit)
(defvar eshell-last-command-name)

(ert-deftest user-eshell-eat-external-command-runs-without-setf-error ()
  "External commands under `eat-eshell-mode' must complete before next prompt."
  (skip-unless (fboundp 'eat-eshell-mode))
  (require 'eshell)
  (let* ((tmp-eshell-dir (make-temp-file "user-eshell-test-" t))
         (eshell-directory-name tmp-eshell-dir)
         (eshell-save-history-on-exit nil)
         (seen-osc nil)
         (buf nil)
         (title-spy (lambda (&rest _)
                      (when (and (eq (current-buffer) buf)
                                 user-eshell--osc-title)
                        (push user-eshell--osc-title seen-osc)))))
    (unwind-protect
        (progn
          (setq buf (generate-new-buffer "*eshell-test*"))
          (add-function :after (symbol-function 'user-eshell--update-title) title-spy)
          (with-current-buffer buf
            (let ((default-directory user-eshell-test--root))
              (eshell-mode)
              (should (bound-and-true-p eat-eshell-mode))
              (goto-char (point-max))
              (insert "sh -c 'sleep 0.05; printf \"\\033]2;test-osc-title\\007\"; echo ok-output'")
              (eshell-send-input)
              (let ((deadline (+ (float-time) 5.0)))
                (while (and (< (float-time) deadline)
                            (or (eshell-head-process)
                                (bound-and-true-p eat-terminal)))
                  (accept-process-output nil 0.02)))
              (accept-process-output nil 0.05)
              (should-not (eshell-head-process))
              (should-not (bound-and-true-p eat-terminal))
              (let ((content (buffer-string)))
                (should-not (string-match-p "Symbol.*void" content))
                (should-not (string-match-p "eat-term-parameter" content))
                (let ((out-pos (string-match "ok-output" content))
                      (last-prompt-pos (string-match "^[λ#] \\'" content)))
                  (should out-pos)
                  (should last-prompt-pos)
                  (should (< out-pos last-prompt-pos))))
              (should (member "test-osc-title" seen-osc))
              (should-not user-eshell--osc-title)
              (should-not user-eshell--running-command))))
      (remove-function (symbol-function 'user-eshell--update-title) title-spy)
      (when (buffer-live-p buf)
        (let ((kill-buffer-query-functions nil))
          (kill-buffer buf)))
      (delete-directory tmp-eshell-dir t))))

(ert-deftest user-eshell-prepare-command-handles-string-and-non-string ()
  "Preparing a command records its basename and ignores non-string names."
  (let* ((tmp-eshell-dir (make-temp-file "user-eshell-test-" t))
         (eshell-directory-name tmp-eshell-dir)
         (eshell-save-history-on-exit nil)
         buf)
    (unwind-protect
        (progn
          (setq buf (generate-new-buffer "*eshell-test*"))
          (with-current-buffer buf
            (let ((default-directory user-eshell-test--root))
              (eshell-mode)
              (setq user-eshell--running-command nil)
              (let ((eshell-last-command-name 123))
                (user-eshell--on-prepare-command)
                (should-not user-eshell--running-command))
              (let ((eshell-last-command-name "/usr/bin/du"))
                (user-eshell--on-prepare-command)
                (should (equal user-eshell--running-command "du"))))))
      (when (buffer-live-p buf)
        (let ((kill-buffer-query-functions nil))
          (kill-buffer buf)))
      (delete-directory tmp-eshell-dir t))))

(ert-deftest user-eshell-prompt-renders-expected-segments ()
  "Prompt renders two lines and second line matches `eshell-prompt-regexp'."
  (let* ((default-directory user-eshell-test--root)
         (eshell-last-command-status 0)
         (prompt (user-eshell-prompt))
         (lines (split-string (substring-no-properties prompt) "\n")))
    (should (= (length lines) 2))
    (should (string-match-p (regexp-quote (user-login-name)) (nth 0 lines)))
    (should (string-match-p eshell-prompt-regexp (nth 1 lines)))))

;;; user-eshell-tests.el ends here
