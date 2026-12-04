;;; neoment-emoji.el --- Emoji table for reactions  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Douglas M.

;; This file is not part of GNU Emacs.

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

;; The emoji table shared by the reaction picker, the reaction popup
;; label and compose emoji completion.  It is built lazily from the
;; data Emacs uses for `C-x 8 e' (`emoji.el', CLDR names, CLDR group
;; order), so keys are the standard emoji strings, including variation
;; selectors and multi-code-point sequences.  When that data is not
;; available, single-code-point emoji from `ucs-names' are used
;; instead.  Labels look like "😄 :grinning_face_with_smiling_eyes:".

;;; Code:

(require 'cl-lib)
(require 'mule-util)

(declare-function emoji--init "emoji" (&optional force inhibit-adjust))
(defvar emoji--all-bases)

(defvar neoment-emoji--table nil
  "Cached list of (LABEL . EMOJI).")

(defun neoment-emoji-label-for (name emoji)
  "Return the label of the EMOJI string named NAME."
  (format "%s :%s:" emoji (replace-regexp-in-string
                           "[^a-z0-9]+" "_" (downcase name))))

(defun neoment-emoji--bases ()
  "Return the `C-x 8 e' emoji as a list of (NAME . EMOJI), or nil.
The list is in CLDR group order.  It is nil when `emoji.el' or its
data cannot be loaded."
  (when (and (require 'emoji nil t) (fboundp 'emoji--init))
    (condition-case nil
        (progn
          (emoji--init)
          (when (and (boundp 'emoji--all-bases)
                     (hash-table-p emoji--all-bases)
                     (> (hash-table-count emoji--all-bases) 0))
            (let ((entries nil))
              (maphash (lambda (name emoji)
                         (when (and (stringp name) (stringp emoji)
                                    (> (length emoji) 0))
                           (push (cons name emoji) entries)))
                       emoji--all-bases)
              (nreverse entries))))
      (error nil))))

(defun neoment-emoji--fallback ()
  "Return the single-code-point emoji of function `ucs-names' as (NAME . EMOJI).
The list is sorted by code point, with one entry per character."
  (let ((entries nil))
    (maphash (lambda (name char)
               (when (eq (aref char-script-table char) 'emoji)
                 (push (cons char name) entries)))
             (ucs-names))
    (mapcar (lambda (e) (cons (cdr e) (char-to-string (car e))))
            (cl-remove-duplicates
             (sort entries (lambda (a b) (< (car a) (car b))))
             :key #'car :from-end t))))

(defun neoment-emoji-list ()
  "Return the emoji table as a list of (LABEL . EMOJI).
In a graphic frame, emoji whose first character cannot be displayed
are left out."
  (or neoment-emoji--table
      (let ((graphic (display-graphic-p))
            (seen (make-hash-table :test #'equal))
            (table nil))
        (pcase-dolist (`(,name . ,emoji) (or (neoment-emoji--bases)
                                            (neoment-emoji--fallback)))
          (when (or (not graphic) (char-displayable-p (aref emoji 0)))
            (let ((label (neoment-emoji-label-for name emoji)))
              (unless (gethash label seen)
                (puthash label t seen)
                (push (cons label emoji) table)))))
        (setq neoment-emoji--table (nreverse table)))))

(defun neoment-emoji-label (key)
  "Return the label of the reaction KEY, or nil when it is not in the table."
  (car (rassoc key (neoment-emoji-list))))

(provide 'neoment-emoji)
;;; neoment-emoji.el ends here
