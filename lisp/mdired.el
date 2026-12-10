;;; mdired.el --- SIMD-style commands for marked Dired items -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Charles Y. Choi

;; Author: Charles Y. Choi <kickingvegas@gmail.com>
;; URL: https://github.com/kickingvegas/mdired
;; Keywords: tools
;; Package-Version: 1.0.3-rc.1
;; Package-Requires: ((emacs "30.1"))

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; mdired is an Elisp package that provides commands for running SIMD-style
;; operations on marked Dired items.

;; Please be advised: mdired can make irreversible changes to the file system if
;; no prior checkpoint (typically via a source code management or backup tool)
;; is available. Exercise caution.

;; INSTALL

;; If manually installed then ensure that mdired.el is in `load-path'.

;; If installed via `package-install', then all mdired commands are auto-loaded.

;;; Code:
(require 'seq)
(require 'dired)
(require 'compile)

(defgroup mdired nil
  "Group settings for mdired, SIMD-style commands for marked Dired items."
  :group 'convenience)

(defcustom mdired-ignore-errors nil
  "If non-nil, ignore errors raised when iterating through marked Dired items.

By default, mdired commands will stop forward iteration though remaining
marked Dired items if an error is raised. This behavior can be
overridden by setting this variable to a non-nil value. If non-nil,
iteration occurs through all marked Dired items, regardless if an error
occurs for any item."
  :type 'boolean
  :group 'mdired)

;;;###autoload (autoload 'mdired-do-command "mdired" nil '(dired-mode))
(defun mdired-do-command (command)
  "Run Elisp COMMAND on marked Dired items.

For all marked Dired items, call `find-file' and then run COMMAND on
each item in sequential fashion. After this command has been run, any
buffers that are modified will remain open and unsaved.

COMMAND may be an interactive command or a named keyboard macro.

Note: `mdired-do-command' does not check if a marked Dired item is a
file or directory. The marked Dired item should handle COMMAND
gracefully.

How errors are handled by this command is controlled by the variable
`mdired-ignore-errors'."
  (interactive "CRun on marked files M-x " dired-mode)
  (save-window-excursion
    (mapc (lambda (filename)
            (find-file filename)
            (if mdired-ignore-errors
                (ignore-errors
                  (call-interactively command))
              (call-interactively command)))
          (dired-get-marked-files))))

;;;###autoload (autoload 'mdired-copy "mdired" nil '(dired-mode))
(defun mdired-copy (&optional arg)
  "Copy current Dired item to marked Dired items with overwrite policy ARG.

For all marked Dired items, copy the current Dired item to it. If the
marked item is a directory, the current item is copied into it. If the
marked item is a file, the current Dired item will write over it per the
policy determined via the command prefix ARG.

If no command prefix \\[universal-argument] is set, then the user will
be prompted to select an overwrite policy as described in `copy-file'.
The options provided are:

  - never : do not overwrite marked file
  - overwrite : overwrite marked file
  - ask : prompt user if marked file should be overwritten.

If the command prefix \\[universal-argument] is set, then marked files
will be overwritten without prompt.

How errors are handled by this command is controlled by the variable
`mdired-ignore-errors'."
  (interactive "P" dired-mode)
  (let* ((arg (if (not arg)
                  (completing-read "Overwrite Policy: "
                                   '("never" "overwrite" "ask")
                                   nil nil "ask")
                "overwrite"))
         (ok-flag (cond
                   ((string-equal "never" arg) nil)
                   ((string-equal "overwrite" arg) t)
                   ((string-equal "ask" arg) 1)))
         (source (dired-get-filename))
         (targets (dired-get-marked-files)))

    (if (member source targets)
        (error "Source ‘%s’ cannot be a target" source)
      (mapc (lambda (target)
              (let ((target (if (and (file-directory-p target)
                                     (not (string-equal (substring target -1) "/")))
                                (concat target "/")
                              target)))
                (if mdired-ignore-errors
                    (ignore-errors
                      (copy-file source target ok-flag))
                  (copy-file source target ok-flag))))
            targets))))

(defun mdired-directory-p (targets)
  "Predicate if all elements in TARGETS are directories."
  (let ((tests (mapcar (lambda (target)
                          (file-directory-p target))
                        targets)))
    (seq-reduce (lambda (a b)
                  (and a b))
                tests t)))

;;;###autoload (autoload 'mdired-compile "mdired" nil '(dired-mode))
(defun mdired-compile ()
  "Run `compile' on marked Dired directories.

For all marked directories, run `compile' on each directory, with output
placed in a uniquely named buffer of the form

  \"*compilation - %s*\"

where \"%s\" is the name of the marked directory.

`mdired-compile' pre-checks that all marked items are directories and
will not execute if not true.

Refer to Info node `(emacs)Compilation' for detail on `compile'."
  (interactive nil dired-mode eshell-mode)

  (let ((buf (dired-noselect default-directory)))
    (with-current-buffer buf
      (let* ((command (compilation-read-command (eval compile-command)))
             (targets (dired-get-marked-files)))

        (if (mdired-directory-p targets)
            (mapc (lambda (target)
                    (let ((new-name (format "*compilation - %s*" (file-name-nondirectory
                                                                  (directory-file-name target))))
                          (default-directory target))
                      (compilation-start command nil (lambda (_mode)
                                                       new-name))))
                  targets)
          (error "ERROR: All marked files must be directories")))
      )))

;;;###autoload (autoload 'mdired-byte-recompile "mdired" nil '(dired-mode))
(defun mdired-byte-recompile ()
  "Byte recompile marked Elisp files or directories.

For all marked items, run either `byte-recompile-directory' if the item
is a directory, or `byte-recompile-file' if the item is an Elisp file."
  (interactive nil dired-mode eshell-mode)

  (let ((buf (dired-noselect default-directory)))
    (with-current-buffer buf
      (let ((targets (dired-get-marked-files)))
        (mapc (lambda (target)
                (cond
                 ((file-directory-p target)
                  (let* ((default-directory target))
                    (byte-recompile-directory target)))

                 ((string-equal (file-name-extension target) "el")
                  (byte-recompile-file target))

                 (t
                  (error "Invalid target for byte-compilation: %s" target))))
              targets)
        nil))))


(defun mdired--get-marked (mfilter &optional path)
  "List of marked items in PATH filtered by MFILTER.

- MFILTER: filter to apply to marked items
- PATH : directory path

If this command is run interactively, then a comma joined string of the
marked items are stored in the `kill-ring', otherwise a list of the
basenames of the marked items is returned.

If PATH is nil or a blank string, then the current directory is used."

  (let* ((path (if (or (not path)
                       (string-equal path ""))
                   default-directory
                 path))
         (buf (dired-noselect path)))

    (if buf
        (with-current-buffer buf
          (let ((targets (funcall mfilter (dired-get-marked-files))))
            (if (called-interactively-p 'any)
                (let ((output (string-join targets ", ")))
                  (kill-new output)
                  (message "%s" output))
              targets)))
      (user-error "“%s” is not a directory path" path))))


;;;###autoload (autoload 'mdired-basenames "mdired" nil '(eshell-mode))
(defun mdired-basenames (targets)
  "Get basenames of TARGETS.

- TARGETS: list of marked items

Return list of basenames for all marked items."

  (mapcar (lambda (p)
            (car (last (file-name-split p))))
          targets))

;;;###autoload (autoload 'mdired-get-marked-items "mdired" nil t)
(defun mdired-get-marked-items (&optional path)
  "List of marked items in PATH.

- PATH : directory path

If this command is run interactively, then a comma joined string of the
marked items are stored in the `kill-ring'.

If PATH is nil or a blank string, then the current directory is used."

  (interactive "DDirectory: ")
  (mdired--get-marked #'identity path))

;;;###autoload (autoload 'mdired-get-marked-dirs "mdired" nil t)
(defun mdired-get-marked-dirs (&optional path)
  "List of marked directories in PATH.

- PATH : directory path

If this command is run interactively, then a comma joined string of the
marked directories are stored in the `kill-ring'.

If PATH is nil or a blank string, then the current directory is used."

  (interactive "DDirectory: ")
  (mdired--get-marked (lambda (targets)
                        (seq-filter (lambda (e)
                                      (file-directory-p e))
                                    targets))
                      path))

;;;###autoload (autoload 'mdired-get-marked-files "mdired" nil t)
(defun mdired-get-marked-files (&optional path)
  "List of marked files in PATH.

- PATH : directory path

If this command is run interactively, then a comma joined string of the
marked files are stored in the `kill-ring'.

If PATH is nil or a blank string, then the current directory is used."

  (interactive "DDirectory: ")
  (mdired--get-marked (lambda (targets)
                        (seq-filter (lambda (e)
                                      (file-regular-p e))
                                    targets))
                      path))

;;;###autoload (autoload 'mdired-count "mdired" nil t)
(defun mdired-count (&optional path)
  "Get count of marked items at PATH."
  (interactive "DDirectory: ")

  (let* ((path (if (or (not path)
                       (string-equal path ""))
                   "."
                 path))
         (buf (dired-noselect path)))

    (with-current-buffer buf
      (let* ((targets (dired-get-marked-files))
             (count (length targets)))

        (if (called-interactively-p 'any)
            (message "Marked Items: %d" count)
          count)))))

;;;###autoload (autoload 'mdired-mark "mdired" nil '(eshell-mode))
(defun mdired-mark (&rest pat)
  "Mark Dired item(s) with glob PAT.

This command is intended to be used in `eshell-mode'."
  (interactive "sGlob: " eshell-mode)
  (let* ((glob-targets (flatten-tree pat))
         (targets (mapcar (lambda (x)
                            (expand-file-name (file-name-concat default-directory x)))
                          glob-targets))
         (buf (dired-noselect default-directory)))

    (mapc (lambda (filename)
            (with-current-buffer buf
              (when (dired-goto-file filename)
                (dired-mark 1))))
          targets)
    nil))

;;;###autoload (autoload 'mdired-unmark "mdired" nil '(eshell-mode))
(defun mdired-unmark (&rest pat)
  "Unmark Dired item(s) with glob PAT.

This command is intended to be used in `eshell-mode'."

  (interactive "sGlob: " eshell-mode)
  (let* ((glob-targets (flatten-tree pat))
         (targets (mapcar (lambda (x)
                            (expand-file-name (file-name-concat default-directory x)))
                          glob-targets))
         (buf (dired-noselect default-directory)))

    (mapc (lambda (filename)
            (with-current-buffer buf
              (when (dired-goto-file filename)
                (dired-unmark 1))))
          targets)
    nil))

;; (defun mdired-mark-file (file)
;;   (interactive "fFile: ")

;;   (let* ((filename (file-name-concat default-directory file))
;;          (buf (dired-noselect ".")))
;;     (message "File: %s" filename)

;;     (with-current-buffer buf
;;       (when (dired-goto-file filename)
;;         (dired-mark 1)))))

;; (defun mdired-unmark-file (file)
;;   (interactive "fFile: ")

;;   (let* ((filename (file-name-concat default-directory file))
;;          (buf (dired-noselect ".")))
;;     (message "File: %s" filename)

;;     (with-current-buffer buf
;;       (when (dired-goto-file filename)
;;         (dired-unmark 1)))))

(provide 'mdired)
;;; mdired.el ends here
