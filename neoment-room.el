;;; neoment-room.el --- Room and thread buffers  -*- lexical-binding: t; -*-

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

;; Room and thread buffers: a read-only timeline with time and sender
;; in a fixed 29-column left margin, date separators, rich replies,
;; reactions, the "New messages" marker, typing and tombstone notices.
;;
;; `neoment-room-render' is a pure function of the model.  Every
;; message line carries the `neoment-message' property (the message's
;; effective id); the margin anchor, separators and bubbles carry
;; `neoment-decoration' and are left out when copying.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'hl-line)
(require 'transient)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-echo)
(require 'neoment-encrypt)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-gap)
(require 'neoment-notify)
(require 'neoment-markdown)
(require 'neoment-rooms)
(require 'neoment-moderation)
(require 'neoment-image-packs)

;; The attachment commands live in neoment-media, which requires this
;; file.  Autoload them so their keys and `neoment-room-menu' work even
;; when neoment-media is not loaded yet.
(autoload 'neoment-room-open-attachment "neoment-media" nil t)
(autoload 'neoment-room-open-attachment-with "neoment-media" nil t)
(autoload 'neoment-room-save-attachment "neoment-media" nil t)
(autoload 'neoment-room-upload "neoment-media" nil t)
(autoload 'neoment-room-upload-clipboard-image "neoment-media" nil t)
(autoload 'neoment-room-toggle-image-zoom "neoment-media" nil t)
(autoload 'neoment-room-preview-link "neoment-media" nil t)
;; neoment-search requires this file too.
(autoload 'neoment-search "neoment-search" nil t)

(defconst neoment-room-name-width 19
  "Width of the sender name in the left margin.")

(defconst neoment-room-margin-width 29
  "Width of the left margin, which shows the time and sender.")

(defconst neoment-room-separator-width 60
  "Width of date separators and the unread marker.")

(defvar neoment-room-time-zone nil
  "Time zone used for message times, as for `format-time-string'.
nil means local time.")

(defvar neoment-room--skip-mark-read nil
  "Non-nil while a render must not mark the room as read.")

(defvar neoment-room-image-function nil
  "Function called to add inline images during a render.
It is called in the room buffer with no argument, after the text is
inserted and before point and window starts are restored.")

(defvar neoment-room-url-preview-lookup-function nil
  "Function returning the cached preview of a URL, or nil.
It is called with a URL during a render and must have no side effects:
it returns a plist (:title :description :site :image) only when a
preview of the URL is already known.  Set by `neoment-media'.")

;;;; Formatting helpers

(defun neoment-room-format-bytes (bytes)
  "Return BYTES as a human readable size."
  (if (or (not (numberp bytes)) (< bytes 0))
      "?.? B"
    (let ((units '("B" "KB" "MB" "GB" "TB"))
          (value (float bytes)))
      (while (and (>= value 1024) (cdr units))
        (setq value (/ value 1024) units (cdr units)))
      (format "%.2f %s" value (car units)))))

(defun neoment-room-format-duration (ms)
  "Return the duration MS (milliseconds) as mm:ss or hh:mm:ss."
  (if (or (not (numberp ms)) (< ms 0))
      "--:--"
    (let* ((seconds (floor ms 1000))
           (hours (floor seconds 3600))
           (minutes (% (floor seconds 60) 60))
           (seconds (% seconds 60)))
      (if (> hours 0)
          (format "%02d:%02d:%02d" hours minutes seconds)
        (format "%02d:%02d" minutes seconds)))))

(defun neoment-room-filename-p (mimetype text)
  "Return non-nil when TEXT looks like a file name matching MIMETYPE."
  (and (stringp mimetype) (stringp text)
       (string-match "\\`[^/]+/\\(.+\\)\\'" mimetype)
       (let ((subtype (match-string 1 mimetype))
             (parts (split-string text "\\.")))
         (and (> (length parts) 1)
              (not (string-empty-p (car (last parts))))
              (string-search (car (last parts)) subtype)
              t))))

(defun neoment-room--separator ()
  "Return the bubble field separator \" │ \"."
  (concat " " (neoment-icon 'vertical_bar) " "))

(defun neoment-room--rule (text)
  "Return TEXT centred in a rule of `─' as wide as the separators."
  (let* ((half (/ (- neoment-room-separator-width (string-width text)) 2.0)))
    (concat (make-string (max 0 (floor half)) ?─) text
            (make-string (max 0 (ceiling half)) ?─))))

(defun neoment-room--date (timestamp)
  "Return the date line text of TIMESTAMP (ms)."
  (format-time-string "%A %B %d, %Y" (/ timestamp 1000) neoment-room-time-zone))

(defun neoment-room--date-separator (timestamp)
  "Return the date separator for TIMESTAMP (ms), without newline."
  (propertize (neoment-room--rule (concat " " (neoment-room--date timestamp) " "))
              'face 'neoment-comment))

(defun neoment-room--unread-marker ()
  "Return the \"New messages\" line, without newline."
  (let ((icon (neoment-icon 'down_arrow_circle)))
    (propertize (neoment-room--rule (concat icon "  New messages " icon " "))
                'face 'neoment-separator)))

(defun neoment-room--sender-face (room sender)
  "Return the name face of SENDER in ROOM, assigning the next one."
  (let* ((table (neoment-room-sender-faces room))
         (index (or (gethash sender table)
                    (puthash sender (hash-table-count table) table))))
    (neoment-faces-user-face index)))

(defun neoment-room--pad-name (name)
  "Return NAME truncated and right-aligned in the name column.
Width is measured with `string-width', and truncation keeps whole
glyphs, so composed emoji are neither split nor miscounted."
  ;; Far more than 19 columns needs; bounds the cost of hostile names
  ;; made of thousands of zero-width characters.
  (when (> (length name) 200)
    (setq name (substring name 0 200)))
  (when (> (string-width name) neoment-room-name-width)
    ;; Walk composed glyphs by hand: `string-glyph-split' can loop
    ;; forever on an emoji sequence followed by more text.
    (let ((len (length name))
          (pos 0)
          (width 0))
      (catch 'full
        (while (< pos len)
          (let* ((comp (find-composition-internal pos (1+ pos) name nil))
                 (next (if (and comp (= (car comp) pos) (> (cadr comp) pos))
                           (cadr comp)
                         (1+ pos)))
                 (glyph-width (string-width name pos next)))
            (when (> (+ width glyph-width) neoment-room-name-width)
              (throw 'full nil))
            (setq width (+ width glyph-width)
                  pos next))))
      (setq name (substring name 0 pos))))
  (concat (make-string (max 0 (- neoment-room-name-width (string-width name))) ?\s)
          name))

(defun neoment-room--margin-string (room message)
  "Return the margin text of the first line of MESSAGE in ROOM.
It is the time, the padded sender name and a space, in the comment
face when MESSAGE was redacted."
  (let ((text (concat (format-time-string "%H:%M:%S"
                                          (/ (or (neoment-message-timestamp message) 0) 1000)
                                          neoment-room-time-zone)
                      " "
                      (propertize (neoment-room--pad-name
                                   (neoment-display-name (neoment-message-sender message)
                                                         (neoment-room-id room)))
                                  'face (neoment-room--sender-face
                                         room (neoment-message-sender message)))
                      " ")))
    (when (neoment-message-was-redacted message)
      (add-face-text-property 0 (length text) 'neoment-comment nil text))
    text))

(defun neoment-room--header (room message)
  "Return the start of the first line of MESSAGE in ROOM.
For a non-state message this is a one-character anchor that shows
the time and sender in the left margin; for a state message it is
the empty string."
  (if (neoment-message-is-state message)
      ""
    (propertize " " 'display `((margin left-margin)
                               ,(neoment-room--margin-string room message))
                'neoment-decoration t)))

(defun neoment-room--body-text (message)
  "Return the markdown body of MESSAGE."
  (string-replace
   "\0" ""
   (if (neoment-message-formatted-content message)
       (neoment-markdown-from-html (neoment-message-formatted-content message))
     (or (neoment-message-content message) ""))))

(defun neoment-room--attachment-parts (attachment body)
  "Return (NAME-PART . CAPTION) for ATTACHMENT with message BODY.
NAME-PART is the \": NAME\" shown in the bubble, or the empty string.
CAPTION is nil when there is none."
  (let* ((filename (let ((name (plist-get attachment :filename)))
                     ;; An empty filename counts as none, as in
                     ;; `neoment-room--compose-attachment'.
                     (and (stringp name) (not (string-empty-p name)) name)))
         (name-part "")
         (caption body))
    (cond
     (filename
      (setq name-part (concat ": " filename))
      (when (equal filename body) (setq caption nil)))
     ((neoment-room-filename-p (plist-get attachment :mimetype) body)
      (setq name-part (concat ": " body) caption nil)))
    (cons name-part (and caption (not (string-empty-p caption)) caption))))

(defun neoment-room--attachment-caption (attachment body)
  "Return the caption of ATTACHMENT with message BODY, or nil."
  (cdr (neoment-room--attachment-parts attachment body)))

(defun neoment-room--attachment-bubble (attachment body &optional extra)
  "Return (BUBBLE . CAPTION) for ATTACHMENT with message BODY.
CAPTION is nil when there is none.  EXTRA is other text on the
bubble's glyph row, measured with it, as in `neoment-faces-measured-bubble'."
  (let* ((parts (neoment-room--attachment-parts attachment body))
         (name-part (car parts))
         (caption (cdr parts)))
    (let* ((sep (neoment-room--separator))
           ;; The bubble takes one line.
           (name-part (replace-regexp-in-string "\n+" " " name-part))
           (size (neoment-room-format-bytes (plist-get attachment :size)))
           (duration (neoment-room-format-duration (plist-get attachment :duration)))
           (text
            (pcase (plist-get attachment :type)
              ('image (concat (neoment-icon 'image) "  Image" name-part))
              ('file (concat (neoment-icon 'file) "  File" name-part sep size))
              ('audio (concat (neoment-icon 'audio) "  Audio" name-part sep duration sep size))
              ('video (concat (neoment-icon 'video) "  Video" name-part sep duration sep size))
              ('location (concat (neoment-icon 'location) "  Location"))
              (_ (concat (neoment-icon 'file) "  File" name-part)))))
      (cons (propertize (neoment-faces-measured-bubble text nil extra) 'neoment-decoration t
                        'neoment-attachment t)
            caption))))

;;;; Markdown styling

(defconst neoment-room--link-regexp
  (concat "\\[\\([^]\n]*\\)\\]("
          "\\(<\\(?:[^<>\\\n]\\|\\\\[^\n]\\)*>"
          "\\|\\(?:[^() \t\n]\\|([^() \t\n]*)\\)+\\)"
          ")")
  "Regexp matching a markdown link.
Group 1 is the text, group 2 the destination: either within `<…>', with
backslash escapes, or bare with at most one level of balanced parentheses.")

(defconst neoment-room--spoiler-text-regexp "\\`Spoiler\\(?: for .*\\)?\\'"
  "Regexp matching the text of a spoiler link.")

(defun neoment-room--link-destination (raw)
  "Return the URL of the markdown link destination RAW.
A destination within `<…>' has the escapes `\\\\', `\\<' and `\\>'
undone, and `\\n' becomes a newline."
  (if (and (string-prefix-p "<" raw) (string-suffix-p ">" raw) (> (length raw) 1))
      (replace-regexp-in-string
       "\\\\\\([\\<>n]\\)"
       (lambda (m) (if (equal (match-string 1 m) "n") "\n" (match-string 1 m)))
       (substring raw 1 -1) t t)
    raw))

(defconst neoment-room--fence-regexp "^\\(```\\)[ \t]*\\([^`\n]*?\\)[ \t]*$"
  "Regexp matching the opening line of a fenced code block.")

(defconst neoment-room--fence-close-regexp "^\\(```\\)[ \t]*$"
  "Regexp matching the closing line of a fenced code block.")

(defconst neoment-room--inline-code-regexp
  "\\(`+\\)\\([^`\n]\\|[^`\n][^\n]*?[^`\n]\\)\\(\\1\\)\\(?:[^`]\\|\\'\\)"
  "Regexp matching inline code.
Group 1 is the opening run, group 2 the code and group 3 the closing
run, which must not be followed by another backtick.")

(defun neoment-room--emphasis-rule (marker exclude face intraword)
  "Return an emphasis rule as (OPEN-REGEXP CLOSE-REGEXP FACE).
MARKER is the marker text.  The emphasized text can't start or end with
whitespace or a character of EXCLUDE.  Unless INTRAWORD, the markers
can't touch a word character on their outer side."
  (let ((q (regexp-quote marker))
        (edge (format "[^%s \t\n]" exclude)))
    (list (concat (if intraword "" "\\(?:^\\|[^[:alnum:]_]\\)") "\\(" q "\\)" edge)
          (concat edge "\\(" q "\\)" (if intraword "" "\\(?:$\\|[^[:alnum:]_]\\)"))
          face)))

(defconst neoment-room--emphasis-rules
  (list (neoment-room--emphasis-rule "**" "" 'neoment-bold t)
        (neoment-room--emphasis-rule "__" "" 'neoment-bold nil)
        (neoment-room--emphasis-rule "~~" "" 'neoment-strike t)
        (neoment-room--emphasis-rule "*" "*" 'neoment-italic t)
        (neoment-room--emphasis-rule "_" "_" 'neoment-italic nil))
  "Emphasis rules as (OPEN-REGEXP CLOSE-REGEXP FACE), longest marker first.
Group 1 of each regexp is the marker.")

(defvar warning-minimum-level)
(defvar warning-minimum-log-level)

(defvar neoment-room-code-language-modes
  '(("elisp" . emacs-lisp-mode) ("emacs-lisp" . emacs-lisp-mode) ("el" . emacs-lisp-mode)
    ("lisp" . lisp-mode) ("scheme" . scheme-mode)
    ("js" . js-mode) ("javascript" . js-mode) ("jsx" . js-mode) ("json" . js-json-mode)
    ("ts" . typescript-ts-mode) ("typescript" . typescript-ts-mode)
    ("tsx" . tsx-ts-mode)
    ("sh" . sh-mode) ("bash" . sh-mode) ("shell" . sh-mode) ("zsh" . sh-mode)
    ("console" . sh-mode)
    ("py" . python-mode) ("python" . python-mode) ("rb" . ruby-mode) ("ruby" . ruby-mode)
    ("c" . c-mode) ("cpp" . c++-mode) ("c++" . c++-mode) ("h" . c-mode)
    ("java" . java-mode) ("cs" . csharp-mode) ("csharp" . csharp-mode)
    ("go" . go-mode) ("rs" . rust-mode) ("rust" . rust-mode) ("lua" . lua-mode)
    ("html" . mhtml-mode) ("xml" . nxml-mode) ("css" . css-mode) ("scss" . scss-mode)
    ("sql" . sql-mode) ("tex" . latex-mode) ("latex" . latex-mode)
    ("md" . markdown-mode) ("markdown" . markdown-mode)
    ("yml" . yaml-mode) ("yaml" . yaml-mode) ("toml" . conf-toml-mode)
    ("ini" . conf-mode) ("diff" . diff-mode) ("patch" . diff-mode)
    ("make" . makefile-mode) ("makefile" . makefile-mode)
    ("hs" . haskell-mode) ("ex" . elixir-mode) ("elixir" . elixir-mode)
    ("clj" . clojure-mode) ("clojure" . clojure-mode) ("nix" . nix-mode)
    ("kt" . kotlin-mode) ("kotlin" . kotlin-mode) ("swift" . swift-mode)
    ("php" . php-mode) ("perl" . perl-mode) ("pl" . perl-mode) ("ocaml" . tuareg-mode)
    ("zig" . zig-mode))
  "Alist from code block language names to major modes.
A language not listed uses `<language>-mode' when that is a major mode
named in `auto-mode-alist'.  Modes that are not defined are ignored.")

(defvar neoment-room--code-cache (make-hash-table :test #'equal)
  "Cache of code fontification, from (MODE . CODE) to face runs or :none.")

(defconst neoment-room--code-cache-size 256
  "Number of entries after which the code fontification cache is cleared.")

(defconst neoment-room--code-buffer " *neoment-code*"
  "Hidden buffer used to fontify code blocks.")

(defun neoment-room--code-mode (lang)
  "Return the major mode for the code block language LANG, or nil.
Only modes in `neoment-room-code-language-modes' or `auto-mode-alist'
are used, so a message can't run an arbitrary command."
  (unless (string-empty-p lang)
    (let ((mode (or (cdr (assoc-string lang neoment-room-code-language-modes t))
                    (let ((candidate (intern-soft (concat (downcase lang) "-mode"))))
                      (and candidate
                           (seq-some (lambda (entry)
                                       (eq (if (consp (cdr entry)) (cadr entry) (cdr entry))
                                           candidate))
                                     auto-mode-alist)
                           candidate)))))
      (and mode (fboundp mode) mode))))

(defun neoment-room--face-runs ()
  "Return the (START END FACE) runs of the current buffer, 0-based."
  (let ((pos (point-min))
        (runs nil))
    (while (< pos (point-max))
      (let ((next (next-property-change pos nil (point-max)))
            (face (or (get-text-property pos 'face)
                      (get-text-property pos 'font-lock-face))))
        (when face
          (push (list (- pos (point-min)) (- next (point-min)) face) runs))
        (setq pos next)))
    (nreverse runs)))

(defun neoment-room--fontify-code (mode code)
  "Return the face runs of CODE highlighted by MODE, or nil.
Runs are (START END FACE) with 0-based offsets.  Results are cached;
nil means MODE gave no faces or failed."
  (let* ((key (cons mode code))
         (cached (gethash key neoment-room--code-cache)))
    (unless cached
      (setq cached
            (or (condition-case nil
                    (let ((inhibit-message t)
                          (warning-minimum-level :emergency)
                          (warning-minimum-log-level :emergency))
                      (with-current-buffer (get-buffer-create neoment-room--code-buffer)
                        (let ((inhibit-read-only t))
                          (erase-buffer)
                          (unless (eq major-mode mode)
                            (delay-mode-hooks (funcall mode)))
                          (insert code)
                          (font-lock-ensure)
                          (neoment-room--face-runs))))
                  (error nil))
                :none))
      (when (>= (hash-table-count neoment-room--code-cache) neoment-room--code-cache-size)
        (clrhash neoment-room--code-cache))
      (puthash key cached neoment-room--code-cache))
    (and (listp cached) cached)))

(defun neoment-room--add-faces (start end face string)
  "Add FACE, a face or list of faces, between START and END of STRING."
  (dolist (f (reverse (if (and (consp face) (not (keywordp (car face)))) face (list face))))
    (add-face-text-property start end f nil string)))

(defun neoment-room--markup (start end string)
  "Make the markup between START and END of STRING hideable and protected."
  (when (< start end)
    (add-face-text-property start end 'neoment-markup nil string)
    (add-text-properties start end '(invisible neoment-markup neoment--protected t) string)))

(defun neoment-room--protected-p (start end string)
  "Return non-nil when STRING has protected text between START and END."
  (and (< start end) (text-property-not-all start end 'neoment--protected nil string)))

(defun neoment-room--style-code-block (start end lang string)
  "Highlight the code between START and END of STRING as language LANG."
  (when (< start end)
    (let* ((mode (neoment-room--code-mode lang))
           (runs (and mode (neoment-room--fontify-code
                            mode (substring-no-properties string start end)))))
      (if runs
          (pcase-dolist (`(,b ,e ,face) runs)
            (neoment-room--add-faces (+ start b) (+ start e) face string))
        (add-face-text-property start end 'neoment-code nil string)))))

(defun neoment-room--style-fences (string)
  "Style the fenced code blocks of STRING."
  (let ((pos 0))
    (while (string-match neoment-room--fence-regexp string pos)
      (let* ((open-beg (match-beginning 0))
             (ticks-end (match-end 1))
             (info-beg (match-beginning 2))
             (info-end (match-end 2))
             (code-beg (min (length string) (1+ (match-end 0))))
             (lang (car (save-match-data (split-string (match-string 2 string)))))
             (close (and (< code-beg (length string))
                         (string-match neoment-room--fence-close-regexp string code-beg)
                         (cons (match-beginning 1) (match-end 1))))
             (code-end (if close (max code-beg (1- (car close))) (length string)))
             (block-end (if close (cdr close) (length string))))
        (neoment-room--markup open-beg ticks-end string)
        (when (< info-beg info-end)
          (add-face-text-property info-beg info-end 'neoment-markup nil string))
        (neoment-room--style-code-block code-beg code-end (or lang "") string)
        (when close
          (neoment-room--markup (car close) (cdr close) string))
        (put-text-property open-beg block-end 'neoment--protected t string)
        (setq pos (max block-end (1+ open-beg)))))))

(defun neoment-room--style-inline-code (string)
  "Style the inline code of STRING."
  (let ((pos 0))
    (while (string-match neoment-room--inline-code-regexp string pos)
      (let ((mb (match-beginning 0)) (me (match-end 3))
            (cb (match-beginning 2)) (ce (match-end 2)))
        (if (neoment-room--protected-p mb me string)
            (setq pos (1+ mb))
          (add-face-text-property cb ce 'neoment-code nil string)
          (neoment-room--markup mb cb string)
          (neoment-room--markup ce me string)
          (put-text-property mb me 'neoment--protected t string)
          (setq pos me))))))

(defun neoment-room-open-link-at-mouse (event)
  "Open the link, attachment or emoticon clicked with EVENT."
  (interactive "e")
  (mouse-set-point event)
  (neoment-room-open-attachment))

(defvar-keymap neoment-room-link-map
  :doc "Keymap on link text in room buffers."
  "<mouse-1>" #'neoment-room-open-link-at-mouse)

(defconst neoment-room--mention-url-regexp
  "\\`https://matrix\\.to/#/@[^[:space:]]+:[^[:space:]]+\\'"
  "Regexp matching the URL of a user mention pill.")

(defun neoment-room--candidate-link-p (pos &optional object)
  "Return the URL of the link at POS in OBJECT when it is a message link.
OBJECT is a string, or the current buffer when nil.  Spoilers,
emoticons, mention pills, `mxc://' URLs and the links of a reply quote
are not message links: `o' does not offer them and they are never
previewed."
  (let ((url (get-text-property pos 'neoment-link object)))
    (and url
         (not (get-text-property pos 'neoment-spoiler object))
         (not (get-text-property pos 'neoment-emoticon object))
         (not (get-text-property pos 'neoment-reply-quote object))
         (not (neoment-events-mxc-p url))
         (not (string-match-p neoment-room--mention-url-regexp url))
         url)))

(defun neoment-room--style-links (string &optional spoilers-only)
  "Style the markdown links of STRING.
With SPOILERS-ONLY, style only the spoilers made by the converter, whose
destination is within `<…>'; this runs before inline code so that
backticks in a spoiler can't expose it."
  (let ((pos 0)
        (user (neoment-user-id)))
    (while (string-match neoment-room--link-regexp string pos)
      (let* ((mb (match-beginning 0)) (me (match-end 0))
             (tb (match-beginning 1)) (te (match-end 1))
             (text (match-string-no-properties 1 string))
             (raw (match-string-no-properties 2 string))
             (url (neoment-room--link-destination raw)))
        ;; Only the delimiters must be unclaimed: code inside the
        ;; destination, as in a spoiler, doesn't prevent the link.
        (if (or (and spoilers-only
                     (not (and (string-prefix-p "<" raw)
                               (string-match-p neoment-room--spoiler-text-regexp text))))
                (neoment-room--protected-p mb tb string)
                (neoment-room--protected-p te (+ te 2) string)
                (neoment-room--protected-p (1- me) me string))
            (setq pos (1+ mb))
          (let ((spoiler (string-match-p neoment-room--spoiler-text-regexp text))
                (face (cond
                       ((string-match-p neoment-room--mention-url-regexp url)
                        (if (and user (string-search user url))
                            'neoment-mention-user
                          'neoment-mention))
                       ((and (string-prefix-p "img:" text) (neoment-events-mxc-p url))
                        (put-text-property mb me 'neoment-emoticon
                                           (list :title (string-trim (substring text 4))
                                                 :url url)
                                           string)
                        'neoment-emoticon)
                       (t 'neoment-link))))
            (add-face-text-property tb te face nil string)
            (add-text-properties mb me (list 'neoment-link url 'keymap neoment-room-link-map)
                                 string)
            (put-text-property tb te 'mouse-face 'highlight string)
            (put-text-property mb me (if spoiler 'neoment-spoiler 'help-echo)
                               (if spoiler t url) string)
            (neoment-room--markup mb tb string)
            (neoment-room--markup te me string)
            (setq pos me)))))))

(defconst neoment-room--bare-url-whitespace
  " \t\n\r\f\v\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000"
  "The whitespace characters that end a bare URL, as a regexp class body.
They are explicit so the match does not depend on the syntax table.")

(defconst neoment-room--bare-url-scheme-regexp "https?://"
  "Regexp of the scheme that starts a bare URL in a message body.")

(defconst neoment-room--bare-url-rest-regexp
  (concat "[^" neoment-room--bare-url-whitespace "<>\"`]*")
  "Regexp of the rest of a bare URL, after its scheme.")

(defconst neoment-room--bare-url-trailing-chars
  (string-to-list ".,;:!?'*_~”’»›…。、，．！？：；")
  "Characters dropped from the end of a bare URL.")

(defun neoment-room--trim-bare-url (url)
  "Return URL without its trailing punctuation.
A trailing character of `neoment-room--bare-url-trailing-chars' is
dropped, and so is a trailing `)', `]' or `}' when URL has more of it
than of its opening character."
  (let ((end (length url))
        ;; (CLOSE CLOSE-COUNT . OPEN-COUNT); openers are never dropped.
        (counts (mapcar (lambda (pair)
                          (cons (car pair)
                                (cons (cl-count (car pair) url)
                                      (cl-count (cdr pair) url))))
                        '((?\) . ?\() (?\] . ?\[) (?\} . ?\{)))))
    (while (and (> end 0)
                (let* ((last (aref url (1- end)))
                       (count (cdr (assq last counts))))
                  (cond
                   ((memq last neoment-room--bare-url-trailing-chars) t)
                   ((and count (> (car count) (cdr count)))
                    (setcar count (1- (car count)))
                    t))))
      (setq end (1- end)))
    (substring url 0 end)))

(defun neoment-room--claimed-p (pos string)
  "Return non-nil when POS of STRING is protected or already a link."
  (or (get-text-property pos 'neoment--protected string)
      (get-text-property pos 'neoment-link string)))

(defun neoment-room--unclaimed-from (pos string limit)
  "Return the first position from POS to LIMIT of STRING that is not claimed.
Return LIMIT when there is none."
  (while (and (< pos limit) (neoment-room--claimed-p pos string))
    (setq pos (min (next-single-property-change pos 'neoment--protected string limit)
                   (next-single-property-change pos 'neoment-link string limit))))
  pos)

(defun neoment-room--claimed-from (pos string limit)
  "Return the first position from POS to LIMIT of STRING that is claimed.
Return LIMIT when there is none."
  (if (neoment-room--claimed-p pos string)
      pos
    (min (next-single-property-change pos 'neoment--protected string limit)
         (next-single-property-change pos 'neoment-link string limit))))

(defun neoment-room--style-bare-urls (string)
  "Make the bare http and https URLs of STRING links to themselves.
URLs in code or in a markdown link, which are already claimed, are left
alone.  The URLs are protected, so emphasis markers inside them are
ignored."
  (let ((pos 0)
        (len (length string))
        (case-fold-search nil))
    ;; Only the scheme is searched, and the rest of the URL is matched
    ;; once from there, so a long run without whitespace is not rescanned
    ;; for every scheme it holds.
    (while (and (< pos len)
                (string-match neoment-room--bare-url-scheme-regexp string pos))
      (let ((mb (match-beginning 0))
            (se (match-end 0)))
        (cond
         ((neoment-room--claimed-p mb string)
          (setq pos (neoment-room--unclaimed-from mb string len)))
         ((and (> mb 0)
               (string-match-p "[[:alnum:]]" (string (aref string (1- mb)))))
          (setq pos (1+ mb)))
         (t
          (setq pos (1+ mb))
          (string-match neoment-room--bare-url-rest-regexp string se)
          (let* ((end (neoment-room--claimed-from mb string (match-end 0)))
                 (url (neoment-room--trim-bare-url
                       (substring-no-properties string mb end)))
                 (e (+ mb (length url))))
            (when (string-match-p "://." url)
              (add-face-text-property mb e 'neoment-link nil string)
              (add-text-properties mb e (list 'neoment-link url
                                              'keymap neoment-room-link-map
                                              'help-echo url
                                              'mouse-face 'highlight
                                              'neoment--protected t)
                                   string)
              (setq pos e)))))))))

(defun neoment-room--style-headings (string)
  "Style the heading lines of STRING."
  (let ((pos 0))
    (while (string-match "^#\\{1,3\\} .*$" string pos)
      (let ((mb (match-beginning 0)) (me (match-end 0)))
        (unless (neoment-room--protected-p mb (1+ mb) string)
          (add-face-text-property mb me 'neoment-heading nil string))
        (setq pos (max me (1+ mb)))))))

(defun neoment-room--emphasis-closer (close-regexp string from)
  "Return (START . END) of the first free CLOSE-REGEXP in STRING after FROM.
Only the line of FROM is searched, and closers that are protected, such
as the markers of an inner emphasis, are skipped."
  (let ((line-end (or (string-search "\n" string from) (length string)))
        (pos from)
        (found nil))
    (while (and (not found)
                (string-match close-regexp string pos)
                (<= (match-end 1) line-end))
      (let ((cb (match-beginning 1)) (ce (match-end 1)))
        (if (neoment-room--protected-p cb ce string)
            (setq pos cb)
          (setq found (cons cb ce)))))
    found))

(defun neoment-room--style-emphasis (string)
  "Style the emphasis of STRING.
An emphasis can contain another one, as in \"*a **b** c*\"."
  (pcase-dolist (`(,open-regexp ,close-regexp ,face) neoment-room--emphasis-rules)
    (let ((pos 0))
      (while (and (< pos (length string)) (string-match open-regexp string pos))
        (let* ((ob (match-beginning 1)) (oe (match-end 1))
               (close (and (not (neoment-room--protected-p ob oe string))
                           (neoment-room--emphasis-closer close-regexp string oe))))
          ;; In "**a *b***" the bold takes the last two stars of the run,
          ;; leaving the first to close the inner italic.
          (when (and close
                     (= (- oe ob) 2)
                     (< (cdr close) (length string))
                     (eq (aref string (cdr close)) (aref string ob))
                     (string-search (string (aref string ob))
                                    (substring string oe (car close)))
                     (not (neoment-room--protected-p (cdr close) (1+ (cdr close)) string)))
            (setq close (cons (1+ (car close)) (1+ (cdr close)))))
          (if (not close)
              (setq pos (1+ ob))
            (add-face-text-property oe (car close) face nil string)
            (neoment-room--markup ob oe string)
            (neoment-room--markup (car close) (cdr close) string)
            (setq pos (cdr close))))))))

(defvar neoment-room--style-cache (make-hash-table :test #'equal)
  "Cache of styled bodies, from (USER-ID . BODY) to the styled string.")

(defconst neoment-room--style-cache-size 1024
  "Number of entries after which the styled body cache is cleared.")

(defun neoment-room--clear-style-caches (&rest _)
  "Clear the styled body and code caches.
Called when the language modes may have changed."
  (clrhash neoment-room--style-cache)
  (clrhash neoment-room--code-cache))

(add-variable-watcher 'neoment-room-code-language-modes #'neoment-room--clear-style-caches)

(defun neoment-room--clear-style-cache-after-load (&rest _)
  "Clear the styled body cache, as a loaded file may define a language mode."
  (clrhash neoment-room--style-cache))

(add-hook 'after-load-functions #'neoment-room--clear-style-cache-after-load)

(defun neoment-room--style-body (body)
  "Return the markdown BODY with faces, and its markup made hideable.
Markers stay in the text with the `invisible' property
`neoment-markup', so copying keeps the markdown.  Results are cached,
since every render restyles every message."
  (let* ((key (cons (neoment-user-id) (substring-no-properties body)))
         (cached (gethash key neoment-room--style-cache)))
    (unless cached
      (setq cached (copy-sequence body))
      (neoment-room--style-fences cached)
      (neoment-room--style-links cached t)
      (neoment-room--style-inline-code cached)
      (neoment-room--style-links cached)
      (neoment-room--style-bare-urls cached)
      (neoment-room--style-headings cached)
      (neoment-room--style-emphasis cached)
      (remove-text-properties 0 (length cached) '(neoment--protected nil) cached)
      (when (>= (hash-table-count neoment-room--style-cache)
                neoment-room--style-cache-size)
        (clrhash neoment-room--style-cache))
      (puthash key cached neoment-room--style-cache))
    (copy-sequence cached)))

(defun neoment-room--style-line (line)
  "Return the body LINE with the quote face added when it is a quote."
  (let ((line (copy-sequence line)))
    (when (string-prefix-p (neoment-icon 'vertical_bar_thick) line)
      (add-face-text-property 0 (length line) 'neoment-comment t line))
    line))

(defvar-keymap neoment-room-reaction-map
  :doc "Keymap on reaction bubbles in room buffers."
  "RET" #'neoment-room-toggle-reaction-at-point
  "<mouse-1>" #'neoment-room-toggle-reaction-at-point)

(defvar-keymap neoment-room-poll-answer-map
  :doc "Keymap on the answer lines of polls in room buffers."
  "RET" #'neoment-room-poll-vote
  "<mouse-1>" #'neoment-room-poll-vote)

(defvar-keymap neoment-room-upgrade-map
  :doc "Keymap on the tombstone notice and the predecessor line of room buffers."
  "RET" #'neoment-room-follow-upgrade-at-point)

(defvar-keymap neoment-room-pin-notice-map
  :doc "Keymap on the pin notices of room buffers that name one message."
  "RET" #'neoment-room-goto-pinned-at-point)

(defvar-keymap neoment-room-newer-map
  :doc "Keymap of the newer messages line of a detached window."
  "RET" #'neoment-room-load-newer)

(defvar-keymap neoment-room-gap-map
  :doc "Keymap on the missing messages line of room buffers."
  "RET" #'neoment-room-load-gap-at-point)

(defconst neoment-room--reaction-label-width 24
  "Maximum width of a custom reaction label.")

(defun neoment-room--shortcode-label (shortcode)
  "Return SHORTCODE with its leading and trailing `:' wrapped in `:'."
  (concat ":" (string-trim shortcode ":+" ":+") ":"))

(defun neoment-room--reaction-label (key shortcodes)
  "Return the label of the reaction KEY given the alist SHORTCODES.
A key that is not an mxc URI is its own label.  An mxc key shows its
shortcode wrapped in `:' and cut to `neoment-room--reaction-label-width'
characters, or the image icon when it has none."
  (if (not (neoment-events-mxc-p key))
      key
    (let ((shortcode (cdr (assoc key shortcodes))))
      (if (not shortcode)
          (neoment-icon 'image)
        (let ((label (neoment-room--shortcode-label shortcode)))
          (if (> (length label) neoment-room--reaction-label-width)
              (concat (substring label 0 (1- neoment-room--reaction-label-width)) "…")
            label))))))

(defvar neoment-room--read-only-render nil
  "Non-nil while rendering a timeline that cannot be written to.
Reaction bubbles then carry no `neoment-room-reaction-map'.")

(defun neoment-room--shown-reactions (message)
  "Return the reactions of MESSAGE without those of ignored users.
A reaction left with no sender is dropped."
  (let ((reactions (neoment-message-reactions message)))
    (if (not (neoment-ignored-users))
        reactions
      (delq nil
            (mapcar (lambda (pair)
                      (let ((entries (seq-remove
                                      (lambda (entry) (neoment-user-ignored-p (cdr entry)))
                                      (cdr pair))))
                        (and entries (cons (car pair) entries))))
                    reactions)))))

(defun neoment-room--reaction-line (message)
  "Return the reaction bubbles of MESSAGE, or nil.
The label of an mxc key carries the property `neoment-reaction-image',
whose value is the key, so an image can be drawn over it.  While
`neoment-room--read-only-render' is non-nil the bubbles have no keymap.
The whole line is measured once, so in a graphic frame the caps of
every bubble span the line's full height."
  (let ((user (neoment-user-id))
        (shortcodes (neoment-message-reaction-shortcodes message))
        (reactions (neoment-room--shown-reactions message)))
    (when reactions
      (let* ((items
              (mapcar
               (lambda (pair)
                 (let* ((key (car pair))
                        (entries (cdr pair))
                        (label (neoment-room--reaction-label key shortcodes)))
                   (list key entries
                         (concat (if (neoment-events-mxc-p key)
                                     (propertize label 'neoment-reaction-image key)
                                   label)
                                 (if (> (length entries) 1)
                                     (format " %d" (length entries))
                                   "")))))
               reactions))
             (window (neoment-faces-measure-window))
             (metrics (neoment-faces-row-metrics
                       (mapconcat #'caddr items "") window)))
        (mapconcat
         (pcase-lambda (`(,key ,entries ,content))
           (let* ((senders (mapcar #'cdr entries))
                  (shortcode (cdr (assoc key shortcodes)))
                  (bubble (neoment-faces-bubble content (member user senders)
                                                metrics window)))
             (setq bubble (propertize bubble 'neoment-decoration t
                                      'neoment-reaction
                                      (append (list :key key :senders senders)
                                              (and shortcode (list :shortcode shortcode)))))
             ;; The keymap covers the bubble's own characters only:
             ;; front-sticky so RET works on its first character,
             ;; rear-nonsticky so it does not leak past its end.
             (if neoment-room--read-only-render
                 bubble
               (propertize bubble 'keymap neoment-room-reaction-map
                           'front-sticky '(keymap)
                           'rear-nonsticky '(keymap)))))
         items "")))))

(defun neoment-room--thread-bubble (count)
  "Return the thread indicator bubble for COUNT replies."
  (propertize (neoment-faces-measured-bubble
               (format "%s %d %s" (neoment-icon 'reply) count
                       (if (= count 1) "reply" "replies")))
              'neoment-decoration t 'neoment-thread-indicator t))

;;;; Rendering

(defun neoment-room--visible-gaps (room thread-root-id)
  "Return the gaps of ROOM shown in the buffer, oldest first.
With THREAD-ROOT-ID, only those after the root of that thread."
  (let* ((root (and thread-root-id (neoment-room-get-message room thread-root-id)))
         (root-ts (and root (neoment-message-timestamp root))))
    (sort (seq-filter (lambda (gap)
                        (or (null root-ts) (> (neoment-gap-ts gap) root-ts)))
                      (neoment-room-gaps room))
          (lambda (a b) (< (neoment-gap-ts a) (neoment-gap-ts b))))))

(defun neoment-room--gap-line (gap)
  "Return the missing messages line of GAP, as (TEXT . PROPERTIES)."
  (cons (propertize (if (eq (neoment-gap-state gap) 'stopped)
                        "Messages are missing here. Press RET here to load them."
                      "Loading missing messages...")
                    'face 'neoment-comment)
        (list 'neoment-decoration t 'neoment-gap gap 'keymap neoment-room-gap-map)))

(defun neoment-room--newer-line ()
  "Return the newer messages line of a detached window, as (TEXT . PROPERTIES)."
  (cons (propertize (format (concat "Newer messages are not shown. Press RET here"
                                    " or %s to load them, or %s for the latest.")
                            (neoment-room--command-key 'neoment-room-load-newer)
                            (neoment-room--command-key 'neoment-room-goto-live))
                    'face 'neoment-comment)
        (list 'neoment-decoration t 'neoment-newer t 'keymap neoment-room-newer-map)))

(defun neoment-room--visible-messages (room thread-root-id)
  "Return the messages of ROOM shown in the buffer.
With THREAD-ROOT-ID, the root and the replies of that thread, thread-only
or not.  Without it, thread replies and thread-only messages are left
out, and while ROOM has a detached window, only the messages of that
window are kept, see `neoment-room-detached'."
  (let* ((messages (neoment-room-sorted-messages room))
         (window (and (not thread-root-id)
                      (neoment-room-detached room)
                      (neoment-segment-ids (neoment-room-detached room))))
         (shown (if thread-root-id
                    (let ((root (neoment-room-get-message room thread-root-id)))
                      (append (and root (list root))
                              (seq-filter (lambda (m) (equal (neoment-message-thread-root-id m)
                                                             thread-root-id))
                                          messages)))
                  (seq-remove (lambda (m) (or (neoment-message-thread-root-id m)
                                              (neoment-message-thread-only m)
                                              (and window
                                                   (not (gethash (neoment-message-effective-id m)
                                                                 window)))))
                              messages))))
    (if (neoment-ignored-users)
        (seq-remove (lambda (m) (neoment-user-ignored-p (neoment-message-sender m)))
                    shown)
      shown)))

(defun neoment-room--more-after-p (messages)
  "Return non-nil when MESSAGES has a visible non-state, non-redacted message."
  (seq-some (lambda (m) (not (or (neoment-message-was-redacted m)
                                 (neoment-message-is-state m))))
            messages))

(defun neoment-room--unread-anchor (room messages fully-read)
  "Return the message of MESSAGES that the unread marker follows, or nil.
FULLY-READ is the fully-read event id of ROOM.  A message whose effective
id is FULLY-READ wins; otherwise the last of MESSAGES whose timestamp is at
or before that of the FULLY-READ event, when that timestamp is known.
For the fully-read event of ROOM, the kept timestamp counts as known."
  (when fully-read
    (or (seq-find (lambda (m) (equal (neoment-message-effective-id m) fully-read))
                  messages)
        (let ((ts (if (equal fully-read (neoment-room-fully-read room))
                      (neoment-room-fully-read-timestamp room)
                    (neoment-room-event-timestamp room fully-read)))
              (anchor nil))
          (when (numberp ts)
            (dolist (m messages)
              (when (<= (or (neoment-message-timestamp m) 0) ts)
                (setq anchor m))))
          anchor))))

(defconst neoment-room--receipt-names-max 3
  "Most names shown on a read receipt line.")

(defun neoment-room--receipt-thread (thread-root-id)
  "Return the receipt thread key of a buffer showing THREAD-ROOT-ID.
That is the root id in a thread buffer, else \"main\"."
  (or thread-root-id "main"))

(defun neoment-room--last-at-or-before (timestamps ts)
  "Return the index of the last of the sorted vector TIMESTAMPS <= TS, or nil."
  (let ((lo 0) (hi (length timestamps)))
    ;; Find the first index whose timestamp is greater than TS.
    (while (< lo hi)
      (let ((mid (/ (+ lo hi) 2)))
        (if (<= (aref timestamps mid) ts)
            (setq lo (1+ mid))
          (setq hi mid))))
    (and (> lo 0) (1- lo))))

(defun neoment-room--event-timestamps (room)
  "Return a table from the id of every event ROOM knows to its timestamp.
It holds each message under its effective id, each edited message's
edit event id with the timestamp of that edit, the pending events and
the raw events, which win over the others like in
`neoment-room-event-timestamp'."
  (let ((table (make-hash-table :test 'equal)))
    (maphash (lambda (_key m)
               (let ((ts (neoment-message-timestamp m))
                     (effective (neoment-message-effective-id m))
                     (edit-ts (plist-get (neoment-message-edit-data m) :timestamp)))
                 (when (numberp ts)
                   (puthash effective ts table))
                 (when (and (numberp edit-ts)
                            (not (equal (neoment-message-id m) effective)))
                   (puthash (neoment-message-id m) edit-ts table))))
             (neoment-room-messages room))
    (maphash (lambda (_target events)
               (dolist (event events)
                 (let ((id (alist-get 'event_id event))
                       (ts (alist-get 'origin_server_ts event)))
                   (when (and id (numberp ts))
                     (puthash id ts table)))))
             (neoment-room-pending-events room))
    (maphash (lambda (id event)
               (let ((ts (alist-get 'origin_server_ts event)))
                 (when (numberp ts)
                   (puthash id ts table))))
             (neoment-room-events room))
    table))

(defun neoment-room--receipt-placement (room messages thread-key &optional window)
  "Return where the receipts of THREAD-KEY in ROOM land among MESSAGES.
MESSAGES are the shown messages, in timeline order.  The result is a
hash table from message to a list of (USER . RECEIPT), newest receipt
first.  A receipt lands on the message whose effective id is its event,
else on the last message at or before its event's timestamp, when
known.  An edit event is placed by its own timestamp, not on the
message it edits.  The event timestamp recorded with the receipt is
used first; the others are looked up once per call, only when needed.
The receipts of the current user and of ignored users are left out.
WINDOW, when non-nil, is the id table of the detached window shown:
only the receipts whose event is in it are placed."
  (let ((placement (make-hash-table :test 'eq))
        (users (neoment-room-thread-receipts room thread-key))
        (me (neoment-user-id)))
    (when (and users messages)
      (let* ((by-id (make-hash-table :test 'equal))
             (vec (vconcat messages))
             (timestamps (vconcat (mapcar (lambda (m) (or (neoment-message-timestamp m) 0))
                                          messages)))
             (first-ts (aref timestamps 0))
             (lookup nil))
        (dolist (m messages)
          (puthash (neoment-message-effective-id m) m by-id))
        (maphash
         (lambda (user receipt)
           (unless (or (equal user me) (neoment-user-ignored-p user)
                       (and window (not (gethash (plist-get receipt :event-id) window))))
             (let* ((id (plist-get receipt :event-id))
                    (target
                     (or (gethash id by-id)
                         (let ((ts (or (plist-get receipt :event-ts)
                                       (gethash id (or lookup
                                                       (setq lookup (neoment-room--event-timestamps
                                                                     room))))
                                       (neoment-room-remembered-event-timestamp room id))))
                           (when (and (numberp ts) (>= ts first-ts))
                             (let ((i (neoment-room--last-at-or-before timestamps ts)))
                               (and i (aref vec i))))))))
               (when target
                 (push (cons user receipt) (gethash target placement))))))
         users)
        (maphash (lambda (m readers)
                   (puthash m (sort readers
                                    (lambda (a b)
                                      (> (or (plist-get (cdr a) :ts) 0)
                                         (or (plist-get (cdr b) :ts) 0))))
                            placement))
                 placement)))
    placement))

(defun neoment-room--receipt-line (room readers)
  "Return the right-aligned `Read by' line of READERS in ROOM.
READERS is a list of (USER . RECEIPT), newest first."
  (let* ((names (mapcar (lambda (r) (neoment-display-name (car r) (neoment-room-id room)))
                        (seq-take readers neoment-room--receipt-names-max)))
         (more (- (length readers) neoment-room--receipt-names-max))
         (text (concat "Read by " (string-join names ", ")
                       (if (> more 0) (format " +%d" more) ""))))
    (concat (propertize " " 'display `(space :align-to (- right ,(1+ (string-width text)))))
            (propertize text 'face 'neoment-comment))))

(defun neoment-room--emote-prefix (room message &optional quote)
  "Return the decoration `* <name> ' that starts the emote MESSAGE in ROOM.
The name has the sender face of the margin.  When QUOTE is non-nil, the
name keeps the face the sender already has, and has none otherwise, so a
quote never assigns a face."
  (let* ((sender (neoment-message-sender message))
         (name (neoment-display-name sender (neoment-room-id room)))
         (index (and quote (gethash sender (neoment-room-sender-faces room))))
         (face (cond ((not quote) (neoment-room--sender-face room sender))
                     (index (neoment-faces-user-face index)))))
    (propertize (concat "* " (if face (propertize name 'face face) name) " ")
                'neoment-decoration t)))

(defun neoment-room--emote-p (message)
  "Return non-nil when MESSAGE shows an emote without attachment."
  (and (not (neoment-message-attachment message))
       (equal (neoment-message-msgtype message) "m.emote")))

(defconst neoment-room--quote-row-width 80
  "Columns of a quoted line counted as one row of the quote limit.")

(defvar-local neoment-room--expanded-quotes nil
  "Ids of the messages whose reply quote is shown in full.
They are effective ids, which edits do not change.")

(defun neoment-room--quote-text-lines (replied)
  "Return the styled, non-empty body lines of the message REPLIED.
With an attachment, they are the lines of its caption, if any."
  (let ((body (neoment-room--body-text replied))
        (attachment (neoment-message-attachment replied)))
    (when attachment
      (setq body (or (neoment-room--attachment-caption attachment body) "")))
    (split-string (neoment-room--styled-text replied body) "\n" t)))

(defun neoment-room--styled-text (message text)
  "Return TEXT, the body of MESSAGE, styled as markdown.
The text of an encrypted message has the face `neoment-undecryptable'."
  (if (neoment-message-undecryptable message)
      (propertize text 'face 'neoment-undecryptable)
    (neoment-room--style-body text)))

(defun neoment-room--char-columns (string pos)
  "Return the columns the character of the styled STRING at POS takes.
Hidden markup takes none."
  (if (and neoment-room-hide-markup
           (eq (get-text-property pos 'invisible string) 'neoment-markup))
      0
    (char-width (aref string pos))))

(defun neoment-room--truncate-quote (lines)
  "Return the styled LINES cut to `neoment-reply-quote-max-lines' rows.
Return nil when no visible text has to be left out.  Hidden markup takes
no columns, and lines without visible text take no rows and are dropped."
  (when neoment-reply-quote-max-lines
    (let ((rows (max 1 neoment-reply-quote-max-lines))
          (shown nil)
          (cut nil))
      (while (and lines (not cut))
        (let ((line (pop lines))
              (columns 0)
              (pos 0)
              (end nil)                 ; where the text stops fitting
              (visible nil))
          (while (and (not cut) (< pos (length line)))
            (let* ((char (aref line pos))
                   (width (neoment-room--char-columns line pos)))
              (setq columns (+ columns width))
              (when (and (not end) (> columns (* rows neoment-room--quote-row-width)))
                (setq end pos))
              ;; Blanks, no-break space included, are not visible text.
              (unless (or (zerop width)
                          (memq (get-char-code-property char 'general-category)
                                '(Zs Cc)))
                (setq visible t
                      cut end))
              (setq pos (1+ pos))))
          (when (and visible (> rows 0))
            (push (substring line 0 end) shown))
          (when visible
            (setq rows (- rows (ceiling columns neoment-room--quote-row-width))))))
      (when cut
        (setcar shown (concat (car shown) (propertize "…" 'neoment-decoration t)))
        (nreverse shown)))))

(defun neoment-room--visible-echoes (room thread-root-id)
  "Return the local echoes of ROOM shown in the buffer, in sending order.
With THREAD-ROOT-ID, those of that thread.  Otherwise those of the main
timeline and of the threads that have no buffer."
  (let ((room-id (neoment-room-id room)))
    (seq-filter (lambda (echo)
                  (let ((root-id (neoment-message-thread-root-id
                                  (neoment-echo-message echo))))
                    (or (equal root-id thread-root-id)
                        (and (not thread-root-id)
                             (not (neoment-room--find-buffer room-id root-id))))))
                (neoment-echo-in-room room-id))))

(defun neoment-room--mark-echo-lines (lines echo thread-root-id)
  "Return the message LINES of ECHO with the marks of its state.
THREAD-ROOT-ID is the thread of the buffer, if any."
  (let* ((state (neoment-echo-state echo))
         (last (car (last lines)))
         (mark (lambda (text)
                 (setcar last (concat (car last)
                                      (propertize text 'face 'neoment-comment
                                                  'neoment-decoration t))))))
    (when (eq state 'sending)
      (dolist (line lines)
        (add-face-text-property 0 (length (car line)) 'neoment-comment nil (car line))))
    (when (and (not thread-root-id)
               (neoment-message-thread-root-id (neoment-echo-message echo)))
      (funcall mark " (in thread)"))
    (when (eq state 'sending)
      (funcall mark " (sending...)"))
    (if (not (eq state 'failed))
        lines
      (append lines
              (list (list (propertize
                           (format "Not sent: %s. Press %s to send again or %s to discard."
                                   (string-remove-suffix "." (neoment-echo-error echo))
                                   (neoment-room--command-key 'neoment-room-send-again)
                                   (neoment-room--command-key
                                    'neoment-room-discard-unsent))
                           'face 'neoment-send-error)
                          'neoment-decoration t
                          'neoment-message (neoment-echo-txn-id echo)))))))

(declare-function neoment-media-url-previewable-p "neoment-media" (url))

(defconst neoment-room--url-preview-width 72
  "Columns a preview description is filled to before it is cut.")

(defun neoment-room-url-previews-allowed-p (room &optional message)
  "Return non-nil when the links of ROOM may be previewed.
That is when ROOM is known to be unencrypted, or when
`neoment-url-previews-in-encrypted-rooms' is non-nil.  When MESSAGE
shows something encrypted, its links count as those of an encrypted
room."
  (or neoment-url-previews-in-encrypted-rooms
      (and (eq (neoment-room-encryption room) 'unencrypted)
           (not (and message (neoment-message-encrypted message))))))

(defun neoment-room--url-preview-candidates (strings previewable)
  "Return the distinct link URLs of STRINGS that may be previewed, in order.
STRINGS are rendered lines; a link counts when it is a message link
\=(see `neoment-room--candidate-link-p') and PREVIEWABLE, a function,
accepts its URL."
  (let ((urls nil))
    (dolist (string strings)
      (let ((pos 0))
        (while (< pos (length string))
          (let ((url (neoment-room--candidate-link-p pos string))
                (next (or (next-single-property-change pos 'neoment-link string)
                          (length string))))
            (when (and url (funcall previewable url)
                       (not (member url urls)))
              (push (substring-no-properties url) urls))
            (setq pos next)))))
    (nreverse urls)))

(defun neoment-room--url-preview-description (text)
  "Return the lines of the description TEXT, cut to the allowed number.
TEXT is filled to `neoment-room--url-preview-width' columns and cut to
`neoment-url-preview-description-lines' lines; a cut ends in `…'."
  (let* ((max (max 0 neoment-url-preview-description-lines))
         (lines (with-temp-buffer
                  (insert text)
                  (let ((fill-column neoment-room--url-preview-width))
                    (fill-region (point-min) (point-max)))
                  (split-string (buffer-string) "\n" t "[ \t]+"))))
    (if (<= (length lines) max)
        lines
      (let ((shown (seq-take lines max)))
        (when shown
          (setcar (last shown) (concat (car (last shown)) "…")))
        shown))))

(defun neoment-room--url-preview-lines (room message lines props)
  "Return the preview block lines of MESSAGE in ROOM, or nil.
LINES are the rendered (TEXT . PROPERTIES) lines of the message so far,
whose links (not those of a reply quote) are looked up with
`neoment-room-url-preview-lookup-function', at most
`neoment-url-preview-max-per-message' of them.  Only with
`neoment-url-previews' on, in a joined room whose links may be
previewed, and not for state, redacted or unsent messages.  PROPS, the
message's properties, are added to each line with `neoment-decoration'
and `neoment-url-preview'."
  (when (and neoment-url-previews
             neoment-room-url-preview-lookup-function
             (not neoment-room--read-only-render)
             (not (neoment-message-is-state message))
             (not (neoment-message-was-redacted message))
             (not (neoment-echo-find (neoment-message-effective-id message)))
             (neoment-room-url-previews-allowed-p room message))
    (let ((urls (seq-take (neoment-room--url-preview-candidates
                           (mapcar #'car lines)
                           #'neoment-media-url-previewable-p)
                          (max 0 neoment-url-preview-max-per-message)))
          (bar (propertize "▎ " 'face 'neoment-url-preview))
          (line-props (append (list 'neoment-decoration t 'neoment-url-preview t)
                              props))
          (block nil))
      (dolist (url urls)
        (let* ((preview (funcall neoment-room-url-preview-lookup-function url))
               (title (plist-get preview :title))
               (description (plist-get preview :description)))
          (when title
            (push (cons (concat bar (propertize title 'face
                                                '(bold neoment-url-preview)))
                        line-props)
                  block))
          (when description
            (dolist (line (neoment-room--url-preview-description description))
              (push (cons (concat bar (propertize line 'face 'neoment-url-preview))
                          line-props)
                    block)))))
      (nreverse block))))

(defconst neoment-room--poll-answer-width 40
  "Columns an answer text of a poll with visible results is cut to.")

(defconst neoment-room--poll-bar-cells 10
  "Cells of the result bar of a poll answer.")

(defconst neoment-room--poll-relations-max-pages 20
  "Pages of a poll's relations loaded at most.")

(defun neoment-room--poll-end-valid-p (room message)
  "Return a function telling whether an end of the poll MESSAGE counts.
It is called with the end's sender: an end counts when it comes from
the poll's sender or from a member allowed to redact the poll in
ROOM, see `neoment-room-member-may-redact-p'."
  (let ((poll-sender (neoment-message-sender message)))
    (lambda (sender)
      (or (and (stringp sender) (equal sender poll-sender))
          (and room (neoment-room-member-may-redact-p room sender poll-sender))))))

(defun neoment-room--poll-tally (room message)
  "Return the tally of the poll MESSAGE of ROOM.
See `neoment-events-poll-tally'; ends count as
`neoment-room--poll-end-valid-p' says."
  (neoment-events-poll-tally (neoment-message-poll message)
                             (neoment-room--poll-end-valid-p room message)))

(defun neoment-room--half-up (numerator denominator)
  "Return NUMERATOR / DENOMINATOR rounded half up, 0 for a zero DENOMINATOR."
  (if (zerop denominator)
      0
    (/ (+ (* 2 numerator) denominator) (* 2 denominator))))

(defun neoment-room--poll-status (poll tally)
  "Return the status line text of POLL with TALLY."
  (let ((voters (plist-get tally :voters))
        (closed (plist-get tally :closed)))
    (concat (if closed "Ended · " "")
            (format "%d %s" voters (if (= voters 1) "vote" "votes"))
            (cond (closed " · Final results")
                  ((not (plist-get tally :visible)) " · Results when the poll ends"))
            (unless neoment-room--read-only-render
              (pcase (plist-get poll :relations)
                ('loaded "")
                ('failed " · Could not load all votes")
                (_ " · Results may be incomplete"))))))

(defun neoment-room--poll-lines (room message props)
  "Return the answer lines and the status line of the poll MESSAGE of ROOM.
Each is a (TEXT . PROPERTIES) pair with PROPS, the message's
properties.  An answer line's text carries `neoment-poll-answer', its
answer id, and, unless `neoment-room--read-only-render' is set,
`neoment-room-poll-answer-map'."
  (let* ((poll (neoment-message-poll message))
         (tally (neoment-room--poll-tally room message))
         (answers (plist-get poll :answers))
         (multiple (> (or (plist-get poll :max-selections) 1) 1))
         (visible (plist-get tally :visible))
         (voters (plist-get tally :voters))
         (width (and visible
                     (min neoment-room--poll-answer-width
                          (apply #'max (mapcar (lambda (a) (string-width (cdr a)))
                                               answers)))))
         (lines nil))
    (dolist (answer answers)
      (let* ((id (car answer))
             (own (member id (plist-get tally :own)))
             (marker (if multiple
                         (if own "[x]" "[ ]")
                       (if own "(•)" "( )")))
             (text (if width
                       (string-pad (truncate-string-to-width (cdr answer) width
                                                             nil nil "…")
                                   width)
                     (cdr answer)))
             (text-end (length (string-trim-right text)))
             (line (concat "  " marker " " text)))
        (let ((start (- (length line) (length text))))
          (when own
            (add-face-text-property start (+ start text-end) 'neoment-poll-selected
                                    nil line))
          (when (member id (plist-get tally :winners))
            (add-face-text-property start (+ start text-end) 'neoment-poll-winner
                                    nil line)))
        (when visible
          (let* ((count (or (cdr (assoc id (plist-get tally :counts))) 0))
                 (cells (neoment-room--half-up
                         (* neoment-room--poll-bar-cells count) voters)))
            (setq line
                  (concat line
                          (propertize
                           (concat "  "
                                   (propertize
                                    (concat (make-string cells ?█)
                                            (make-string (- neoment-room--poll-bar-cells
                                                            cells)
                                                         ?░))
                                    'face 'neoment-poll-bar)
                                   (format " %d (%d%%)" count
                                           (neoment-room--half-up (* 100 count) voters)))
                           'neoment-decoration t)))))
        (setq line (propertize line 'neoment-poll-answer id))
        ;; As on reaction bubbles: front-sticky so RET works on the
        ;; first character, rear-nonsticky so it does not leak past
        ;; the line's text.
        (unless neoment-room--read-only-render
          (setq line (propertize line 'keymap neoment-room-poll-answer-map
                                 'front-sticky '(keymap)
                                 'rear-nonsticky '(keymap))))
        (push (cons line props) lines)))
    (push (cons (propertize (neoment-room--poll-status poll tally)
                            'face 'neoment-poll-status)
                (append (list 'neoment-decoration t) props))
          lines)
    (nreverse lines)))

(defun neoment-room--poll-relation-event-p (event)
  "Return non-nil when EVENT is, or may be, a poll response or end.
What an encrypted one is shows once it is decrypted: it adds no message."
  (and (consp event)
       (or (neoment-events--encrypted-relation-p event)
           (member (alist-get 'type event)
                   (append neoment-events-poll-response-types
                           neoment-events-poll-end-types)))))

(defun neoment-room--set-poll-relations (message state)
  "Set the relations load state of the poll MESSAGE to STATE."
  (setf (neoment-message-poll message)
        (plist-put (neoment-message-poll message) :relations state)))

(defun neoment-room--ensure-poll-relations (room message)
  "Start loading the relations of the poll MESSAGE of ROOM, once.
Only for a writable render of a tracked room, and only while the load
state is nil: it becomes `loading', and the first page is requested
from the command loop, see `neoment-room--poll-relations-page'."
  (when-let* ((poll (neoment-message-poll message))
              ((not neoment-room--read-only-render))
              ((neoment-room-is-tracked room))
              ((null (plist-get poll :relations))))
    (neoment-room--set-poll-relations message 'loading)
    (neoment--defer #'neoment-room--poll-relations-page
                    neoment--client room message
                    (neoment-room-history-generation room) nil 1)))

(defun neoment-room--poll-relations-current-p (client room message generation)
  "Return non-nil when a relations load of the poll MESSAGE may go on.
CLIENT and GENERATION are the client and ROOM's history generation
when the load started.  The load stops when the client changed, ROOM
is gone or untracked, its history was reset, or it no longer stores
MESSAGE."
  (and (eq client neoment--client)
       (eq (neoment-has-room (neoment-room-id room)) room)
       (neoment-room-is-tracked room)
       (eql generation (neoment-room-history-generation room))
       (eq (neoment-room-get-message room (neoment-message-effective-id message))
           message)))

(defun neoment-room--apply-poll-relations (room message events)
  "Apply the poll relation EVENTS of the poll MESSAGE of ROOM as history.
When MESSAGE belongs to the detached window of ROOM, the events this
handles for the first time join the window's ids: they are held for the
window, not live, so a window page holding them does not make the
window join the live timeline (see `neoment-room--live-ids')."
  (let* ((segment (neoment-room-detached room))
         (new (and segment
                   (gethash (neoment-message-id message) (neoment-segment-ids segment))
                   (seq-remove (lambda (id) (or (not (stringp id))
                                                (neoment-events-known-p room id)))
                               (mapcar (lambda (event) (alist-get 'event_id event))
                                       events)))))
    (neoment-events-handle-multiple room events t)
    (dolist (id new)
      (when (gethash id (neoment-room-events room))
        (puthash id t (neoment-segment-ids segment))))))

(defun neoment-room--poll-relations-page (client room message generation from page)
  "Request page PAGE of the relations of the poll MESSAGE of ROOM.
FROM is the `next_batch' token of the previous page, nil for the
first.  CLIENT and GENERATION guard the load, see
`neoment-room--poll-relations-current-p'.  The poll responses and ends
of each page are applied as history; other events are skipped.  The
load ends `loaded', `partial' after
`neoment-room--poll-relations-max-pages' pages, or `failed', keeping
what was recorded, and the buffers of ROOM re-render."
  (when (neoment-room--poll-relations-current-p client room message generation)
    (let ((room-id (neoment-room-id room)))
      (neoment-api-relations
       room-id (neoment-message-effective-id message) "m.reference" from
       (lambda (result)
         (when (neoment-room--poll-relations-current-p client room message generation)
           (if (plist-get result :error)
               (neoment-room--set-poll-relations message 'failed)
             (let* ((data (plist-get result :ok))
                    (chunk (alist-get 'chunk data))
                    (token (alist-get 'next_batch data))
                    (more (and (stringp token) (not (string-empty-p token)))))
               (neoment-room--apply-poll-relations
                room message (seq-filter #'neoment-room--poll-relation-event-p
                                         (and (proper-list-p chunk) chunk)))
               (cond
                ((and more (< page neoment-room--poll-relations-max-pages))
                 (neoment-room--poll-relations-page client room message generation
                                                    token (1+ page)))
                (more (neoment-room--set-poll-relations message 'partial))
                (t (neoment-room--set-poll-relations message 'loaded)))))
           (neoment-room-refresh room-id)))))))

(defun neoment-room--message-lines (room message thread-root-id &optional readers)
  "Return the lines of MESSAGE in ROOM as (TEXT . PROPERTIES) pairs.
THREAD-ROOT-ID is the thread of the buffer, if any.  READERS, a list of
\(USER . RECEIPT) newest first, are named on a receipt line when
`neoment-show-read-receipts' is non-nil."
  (let* ((key (neoment-message-effective-id message))
         (pinned-id (and (neoment-message-is-state message)
                         (not neoment-room--read-only-render)
                         (neoment-message-pinned-id message)))
         (props (list 'neoment-message key))
         ;; A pin notice naming one message goes to it on `RET'.  Only
         ;; its body lines get the keymap, so its reaction bubbles keep
         ;; theirs.
         (body-props (and pinned-id
                          (list 'neoment-pinned-id pinned-id
                                'keymap neoment-room-pin-notice-map)))
         (body (neoment-room--body-text message))
         (attachment (neoment-message-attachment message))
         (quote-lines nil)
         (body-lines nil)
         (content-lines nil)
         (anchor nil))
    ;; Reply quote
    (let ((replied (neoment-room-replied-message room message))
          (bar (neoment-icon 'vertical_bar_thick)))
      (when replied
        (cond
         ((neoment-message-placeholder replied)
          (push (concat bar " …") quote-lines))
         ;; The quote of an ignored user's message hides its sender
         ;; and text.
         ((neoment-user-ignored-p (neoment-message-sender replied))
          (push (concat bar " Message from an ignored user") quote-lines))
         (t
          (push (concat bar " " (neoment-display-name (neoment-message-sender replied)
                                                       (neoment-room-id room))
                        ":")
                quote-lines)
          (let ((prefix (and (neoment-room--emote-p replied)
                             (neoment-room--emote-prefix room replied t)))
                (lines (neoment-room--quote-text-lines replied)))
            (when (neoment-message-attachment replied)
              (push (concat bar " " (car (neoment-room--attachment-bubble
                                          (neoment-message-attachment replied)
                                          (neoment-room--body-text replied))))
                    quote-lines))
            (dolist (line (or (and (not (member key neoment-room--expanded-quotes))
                                   (neoment-room--truncate-quote lines))
                              lines))
              (push (concat bar " " prefix line) quote-lines)
              (setq prefix nil)))))))
    ;; Attachment bubble and caption, or the body
    (if attachment
        ;; With no quote above it, the bubble shares its glyph row
        ;; with the margin anchor, so that text is measured too.
        (let ((bubble (neoment-room--attachment-bubble
                       attachment body
                       (and (null quote-lines)
                            (not (neoment-message-is-state message))
                            (neoment-room--margin-string room message)))))
          (push (car bubble) body-lines)
          (when (cdr bubble)
            (dolist (line (split-string (neoment-room--style-body (cdr bubble)) "\n"))
              (push line body-lines))))
      (dolist (line (split-string (neoment-room--styled-text message body) "\n"))
        (push line body-lines)))
    (setq body-lines (nreverse body-lines))
    (when (neoment-message-poll message)
      (setcar body-lines (concat (propertize (concat (neoment-icon 'poll) " ")
                                             'neoment-decoration t)
                                 (car body-lines))))
    (unless attachment
      (pcase (neoment-message-msgtype message)
        ("m.emote"
         ;; Style the line first, so a quote keeps its face after the prefix.
         (setcar body-lines (concat (neoment-room--emote-prefix room message)
                                    (neoment-room--style-line (car body-lines)))))
        ("m.notice"
         (setq body-lines
               (mapcar (lambda (line)
                         (let ((line (copy-sequence line)))
                           (add-face-text-property 0 (length line) 'neoment-notice t line)
                           line))
                       body-lines)))))
    ;; The bubble line, right after the quote, is where the inline image goes.
    (setq anchor (and attachment (length quote-lines)))
    ;; Mark the quote's text, so its links aren't taken as this message's.
    (setq content-lines (append (mapcar (lambda (line)
                                          (let ((line (copy-sequence line)))
                                            (put-text-property 0 (length line)
                                                               'neoment-reply-quote t line)
                                            line))
                                        (nreverse quote-lines))
                                body-lines))
    (let* ((first t)
           (index 0)
           (lines
            (mapcar
             (lambda (line)
               (let* ((line (if (string-blank-p line) "" line))
                      (styled (neoment-room--style-line line))
                      (text (concat (if first (neoment-room--header room message) "")
                                    styled)))
                 (when (and first (or (neoment-message-is-state message)
                                      (neoment-message-was-redacted message)))
                   (add-face-text-property 0 (length text) 'neoment-comment t text))
                 (prog1 (cons text (append (and first (list 'neoment-header t
                                                            'neoment-state
                                                            (neoment-message-is-state message)))
                                           (and (eql index anchor)
                                                (list 'neoment-image-anchor t))
                                           body-props
                                           props))
                   (setq first nil)
                   (cl-incf index))))
             content-lines)))
      ;; "(edited)" at the end of the last line
      (when (neoment-message-edit-data message)
        (let ((last (car (last lines))))
          (setcar last (concat (car last)
                               (propertize " (edited)" 'face 'neoment-comment
                                           'neoment-decoration t)))))
      ;; "(pinned)" after it
      (let ((pinned (neoment-room-pinned-events room)))
        (when (and pinned (or (member key pinned)
                              (member (neoment-message-id message) pinned)))
          (let ((last (car (last lines))))
            (setcar last (concat (car last)
                                 (propertize " (pinned)" 'face 'neoment-comment
                                             'neoment-decoration t))))))
      ;; Link previews, under the body (and under a poll's answers),
      ;; from the body only
      (let ((previews (neoment-room--url-preview-lines room message lines props)))
        (when (neoment-message-poll message)
          (neoment-room--ensure-poll-relations room message)
          (setq lines (append lines (neoment-room--poll-lines room message props))))
        (setq lines (append lines previews)))
      ;; Reactions
      (let ((reactions (neoment-room--reaction-line message)))
        (when reactions
          (setq lines (append lines (list (cons reactions props))))))
      ;; Thread indicator
      (let ((count (neoment-message-thread-replies-count message)))
        (when (and (not thread-root-id) count (> count 0))
          (setq lines (append lines
                              (list (cons (neoment-room--thread-bubble count) props))))))
      ;; Read receipts
      (when (and neoment-show-read-receipts readers)
        (setq lines (append lines
                            (list (cons (neoment-room--receipt-line room readers)
                                        (append (list 'neoment-decoration t) props))))))
      lines)))

(defun neoment-room--join-lines (lines)
  "Join LINES, a list of (TEXT . PROPERTIES), into the buffer text."
  (mapconcat
   (lambda (line)
     (let ((text (concat (car line) "\n")))
       (add-text-properties 0 (length text) (cdr line) text)
       text))
   lines ""))

(defun neoment-room-render (room-id &optional thread-root-id)
  "Return the timeline text of ROOM-ID.
With THREAD-ROOT-ID, render that thread instead."
  (neoment-room-render-room (neoment-get-room room-id) thread-root-id))

(defun neoment-room-render-room (room &optional thread-root-id read-only)
  "Return the timeline text of the room struct ROOM.
The local echoes come after the messages.  With THREAD-ROOT-ID, render
that thread instead.  With READ-ONLY, for a room the user has not
joined, leave out the unread marker, the read receipt lines, the typing
line and the read-only notice, and give the reaction bubbles no keymap.
While ROOM has a detached window, the room timeline shows only that
window, without local echoes, missing messages lines or typing line,
and ends with the newer messages line."
  (let* ((neoment-room--read-only-render read-only)
         (segment (and (not thread-root-id) (neoment-room-detached room)))
         (window (and segment (neoment-segment-ids segment)))
         (messages (neoment-room--visible-messages room thread-root-id))
         (echoes (and (not segment) (neoment-room--visible-echoes room thread-root-id)))
         (fully-read (neoment-room-fully-read room))
         (anchor (and (not read-only)
                      ;; In a window, only an event of the window places
                      ;; the marker.
                      (or (not window) (and fully-read (gethash fully-read window)))
                      (neoment-room--unread-anchor room messages fully-read)))
         (placement (and neoment-show-read-receipts
                         (not read-only)
                         (neoment-room--receipt-placement
                          room messages (neoment-room--receipt-thread thread-root-id)
                          window)))
         (gaps (and (not segment) (neoment-room--visible-gaps room thread-root-id)))
         (last-date nil)
         (lines nil))
    (when (or messages echoes)
      ;; Line 1 holds the date of the first message.
      (push (cons "" '(neoment-decoration t)) lines)
      (cl-loop
       for item in (append messages echoes)
       do (let* ((echo (and (neoment-echo-p item) item))
                 (message (if echo (neoment-echo-message echo) item))
                 (date (neoment-room--date (or (neoment-message-timestamp message) 0)))
                 (message-lines (neoment-room--message-lines
                                 room message thread-root-id
                                 (and placement (gethash message placement)))))
            (unless (equal date last-date)
              (let ((separator (neoment-room--date-separator
                                (or (neoment-message-timestamp message) 0))))
                (if (null last-date)
                    (setcar (car lines) separator)
                  (push (cons separator '(neoment-decoration t)) lines))))
            (setq last-date date)
            ;; A gap after the last message goes above the echoes, whose
            ;; timestamps are local.
            (while (and gaps (or echo
                                 (<= (neoment-gap-ts (car gaps))
                                     (or (neoment-message-timestamp message) 0))))
              (push (neoment-room--gap-line (pop gaps)) lines))
            (dolist (line (if echo
                              (neoment-room--mark-echo-lines message-lines echo
                                                             thread-root-id)
                            message-lines))
              (push line lines))
            (when (and (eq message anchor)
                       (neoment-room--more-after-p (cdr (memq message messages))))
              (push (cons (neoment-room--unread-marker) '(neoment-decoration t)) lines)))))
    (dolist (gap gaps)
      (push (neoment-room--gap-line gap) lines))
    ;; An empty thread buffer says whether its thread is still loading.
    (when (and thread-root-id (not (or messages echoes)))
      (let* ((entry (neoment-room--thread-entry room thread-root-id))
             (text (cond ((or (plist-get entry :loading) (plist-get entry :root-loading))
                          "Loading thread...")
                         ((plist-get entry :failed) "Could not load the thread"))))
        (when text
          (push (cons (propertize text 'face 'neoment-comment) '(neoment-decoration t))
                lines))))
    ;; Tombstone
    (let ((tombstone (neoment-room-tombstone room)))
      (when tombstone
        (push (cons "" '(neoment-tombstone t)) lines)
        (let* ((replacement (plist-get tombstone :replacement-room))
               ;; A preview (READ-ONLY) has no key to go to the new
               ;; room, so its notice does not name one.
               (text (cond
                      ((not replacement) (plist-get tombstone :body))
                      (read-only
                       (format "%s\nNew room: %s" (plist-get tombstone :body) replacement))
                      (t
                       (format "%s\nNew room: %s\nPress RET here or %s to go to the new room."
                               (plist-get tombstone :body) replacement
                               (neoment-room--command-key
                                'neoment-room-goto-replacement)))))
               (props (if (and replacement (not read-only))
                          (list 'neoment-tombstone t
                                'neoment-upgrade 'replacement
                                'keymap neoment-room-upgrade-map)
                        '(neoment-tombstone t))))
          (dolist (line (split-string text "\n" t))
            (push (cons (propertize line 'face 'neoment-tombstone) props)
                  lines)))))
    ;; Read-only notice, left out when the tombstone already tells the
    ;; user where to go.
    (unless (or read-only
                (neoment-room-tombstone room)
                (neoment-room-can-send-p room "m.room.message"))
      (push (cons "" '(neoment-decoration t)) lines)
      (push (cons (propertize neoment-no-post-permission-message
                              'face 'neoment-comment)
                  '(neoment-decoration t))
            lines))
    ;; Typing
    (let ((typing (and (not read-only) (not segment)
                       (seq-remove (lambda (id)
                                     (or (equal id (neoment-user-id))
                                         (neoment-user-ignored-p id)))
                                   (neoment-room-typing room)))))
      (when typing
        (push (cons (propertize (concat "Typing: "
                                        (mapconcat (lambda (id)
                                                     (neoment-display-name
                                                      id (neoment-room-id room)))
                                                   typing ", "))
                                'face 'neoment-comment)
                    '(neoment-decoration t))
              lines)))
    ;; The last line of a detached window.
    (when segment
      (push (cons "" '(neoment-decoration t neoment-newer t)) lines)
      (push (neoment-room--newer-line) lines))
    ;; Predecessor line, added last so that the first date separator
    ;; above still went to line 1 of the messages.  Its lines have the
    ;; `neoment-predecessor' property, so that re-renders leave them
    ;; out of line numbers (see `neoment-room--uncounted-line-p').  The
    ;; blank line after it is left out when the next line is already
    ;; blank, or when there is no next line.
    (when (and (not read-only) (not thread-root-id) (neoment-room-predecessor room)
               ;; A window shows it only once it reached the room's start.
               (or (not segment) (eq (neoment-segment-back-token segment) 'end)))
      (let ((top (car (last lines))))
        (setq lines (append lines
                            (and top (not (equal (car top) ""))
                                 (list (cons "" '(neoment-decoration t
                                                  neoment-predecessor t))))
                            (list (cons (propertize
                                         (format (concat "This room continues an older room."
                                                         " Press RET here or %s to open it.")
                                                 (neoment-room--command-key
                                                  'neoment-room-goto-predecessor))
                                         'face 'neoment-comment)
                                        (list 'neoment-decoration t
                                              'neoment-predecessor t
                                              'neoment-upgrade 'predecessor
                                              'keymap neoment-room-upgrade-map)))))))
    (string-remove-suffix "\n" (neoment-room--join-lines (nreverse lines)))))

(defun neoment-room--command-key (command)
  "Return the current key of COMMAND in `neoment-room-mode-map', as text."
  (substring-no-properties
   (substitute-command-keys
    (format "\\<neoment-room-mode-map>\\[%s]" command))))

;;;; Buffer

(defvar-local neoment-room--image-heights nil
  "Alist from message key to the max height of its inline image.
The height is a fraction of the usable height of the window (see
`neoment-media--usable-height'); a missing entry means the default
size.")

(defun neoment-room--image-position (key)
  "Return the position of the image character of KEY's inline image, or nil."
  (let ((pos (point-min))
        (found nil))
    (while (and (not found) (< pos (point-max)))
      (let ((next (or (next-single-property-change pos 'neoment-image) (point-max))))
        (when (equal (get-text-property pos 'neoment-image) key)
          (setq found (1- next)))
        (setq pos next)))
    found))

(defun neoment-room-buffer-name (room-id)
  "Return the buffer name of ROOM-ID."
  (format "*neoment-room: %s*" (neoment-room-display-name-with-space room-id)))

(defun neoment-room-thread-buffer-name (room-id author)
  "Return the buffer name of a thread in ROOM-ID started by AUTHOR.
AUTHOR is nil when the thread root is not loaded yet."
  (format "*neoment-thread: %s in %s*"
          (if (or (null author) (string-empty-p author)) "unknown author" author)
          (neoment-room-display-name room-id)))

(defun neoment-room-buffers (room-id)
  "Return the live room and thread buffers of ROOM-ID."
  (seq-filter (lambda (buffer)
                (and (eq (buffer-local-value 'major-mode buffer) 'neoment-room-mode)
                     (equal (buffer-local-value 'neoment--room-id buffer) room-id)))
              (buffer-list)))

(defun neoment-room-kill-buffers (room-id)
  "Kill every live room and thread buffer of ROOM-ID."
  (dolist (buffer (neoment-room-buffers room-id))
    (when (buffer-live-p buffer) (kill-buffer buffer))))

(add-hook 'neoment-client-room-removed-functions #'neoment-room-kill-buffers)

(defun neoment-room--find-buffer (room-id &optional thread-root-id)
  "Return the buffer of ROOM-ID (or its thread THREAD-ROOT-ID), or nil."
  (seq-find (lambda (buffer)
              (equal (buffer-local-value 'neoment--thread-root-id buffer) thread-root-id))
            (neoment-room-buffers room-id)))

(defun neoment-room--filter-substring (beg end &optional delete)
  "Return the text between BEG and END without decoration.
DELETE is passed on to `buffer-substring--filter'."
  (let ((text (buffer-substring--filter beg end delete))
        (result nil)
        (pos 0))
    (while (< pos (length text))
      (let ((next (or (next-single-property-change pos 'neoment-decoration text)
                      (length text))))
        (unless (get-text-property pos 'neoment-decoration text)
          (push (substring text pos next) result))
        (setq pos next)))
    (apply #'concat (nreverse result))))

(defun neoment-room--header-line ()
  "Return the header line of the current room buffer."
  (let* ((room (neoment-get-room neoment--room-id))
         (name (concat (neoment-room-display-name neoment--room-id)
                       (and (neoment-room-encrypted-p room) " [encrypted]")
                       (and (neoment-room-call-active-p room)
                            " [call in progress]"))))
    (if neoment--thread-root-id
        (concat "🧵 Thread in " name)
      (let ((topic (neoment-room-topic room)))
        (concat (if (and topic (not (string-empty-p topic)))
                    (concat name " - " (replace-regexp-in-string "\n" " " topic))
                  name)
                (and (neoment-room-detached room)
                     (format " [older messages; %s for the latest]"
                             (neoment-room--command-key 'neoment-room-goto-live))))))))

(defun neoment-room-open-call ()
  "Open the call of the current room in a browser.
The URL is `neoment-call-url-format' with the URL-encoded room id.  It
opens whether or not a call is active, so a call can be started there."
  (interactive nil neoment-room-mode)
  (neoment-rooms--browse-call neoment--room-id))

(defvar-keymap neoment-room-mode-map
  :doc "Keymap of `neoment-room-mode'."
  :parent special-mode-map
  "RET" #'neoment-room-compose
  "r" #'neoment-room-reply
  "e" #'neoment-room-edit
  "t" #'neoment-room-open-thread
  "n" #'neoment-room-next-message
  "p" #'neoment-room-previous-message
  "a" #'neoment-room-react-emoji
  "A" #'neoment-room-react-text
  "d" #'neoment-room-redact
  "w" #'neoment-room-forward
  "R" #'neoment-room-goto-replied
  "m" #'neoment-room-set-read-marker
  "V" #'neoment-room-show-event
  "W" #'neoment-room-show-read-receipts
  "TAB" #'neoment-room-toggle-reply-quote
  "x" #'neoment-room-toggle-pin
  "v" #'neoment-room-list-pinned
  "Q" #'neoment-room-poll-vote
  "M-t" #'neoment-room-list-threads
  "y" #'neoment-room-send-again
  "k" #'neoment-room-discard-unsent
  "!" #'neoment-room-report
  "P" #'neoment-room-load-previous
  ">" #'neoment-room-load-newer
  "." #'neoment-room-goto-live
  "j" #'neoment-room-jump-to-date
  "L" #'neoment-room-leave
  "o" #'neoment-room-open-attachment
  "s" #'neoment-room-save-attachment
  "u" #'neoment-room-upload
  "S" #'neoment-room-send-sticker
  "U" #'neoment-room-upload-clipboard-image
  "z" #'neoment-room-toggle-image-zoom
  "O" #'neoment-room-open-attachment-with
  "b" #'neoment-room-preview-link
  "i" #'neoment-room-show-info
  "N" #'neoment-room-notification-settings
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "q" #'neoment-room-quit
  "g" #'revert-buffer
  "/" #'neoment-search
  "?" #'describe-mode
  "I" #'neoment-room-invite
  "K" #'neoment-room-kick
  "B" #'neoment-room-ban
  "+" #'neoment-room-set-power-level
  "h" #'neoment-room-ignore-user
  "]" #'neoment-room-goto-replacement
  "[" #'neoment-room-goto-predecessor
  "Z" #'neoment-room-open-call
  "M" #'neoment-room-menu)

(transient-define-prefix neoment-room-address-menu ()
  "Menu of the address commands of the room buffer's room."
  ["Addresses"
   ("a" "Add an address" neoment-room-add-address)
   ("D" "Remove an address" neoment-room-remove-address)
   ("m" "Set the main address" neoment-room-set-main-address
    :inapt-if-not neoment-room--may-set-addresses-p)
   ("p" "Set the alternative addresses" neoment-room-set-alt-addresses
    :inapt-if-not neoment-room--may-set-addresses-p)
   ("v" "Toggle the room directory" neoment-room-toggle-directory)])

(transient-define-prefix neoment-room-report-menu ()
  "Menu of the commands reporting to the homeserver admins."
  ["Report to your homeserver admins"
   ("m" "Report the message" neoment-room-report)
   ("r" "Report the room" neoment-room-report-room)
   ("u" "Report a user" neoment-room-report-user)])

;;;###autoload (autoload 'neoment-room-menu "neoment-room" nil t)
(transient-define-prefix neoment-room-menu ()
  "Menu of the room buffer commands, under their usual keys."
  [["Message"
    ("RET" "Compose" neoment-room-compose)
    ("r" "Reply" neoment-room-reply)
    ("e" "Edit" neoment-room-edit)
    ("t" "Thread" neoment-room-open-thread)
    ("a" "React with emoji" neoment-room-react-emoji)
    ("A" "React with text" neoment-room-react-text)
    ("d" "Redact" neoment-room-redact)
    ("w" "Forward" neoment-room-forward)
    ("R" "Go to replied message" neoment-room-goto-replied)
    ("m" "Set read marker" neoment-room-set-read-marker)
    ("V" "Show event" neoment-room-show-event)
    ("W" "Who read" neoment-room-show-read-receipts)
    ("TAB" "Toggle reply quote" neoment-room-toggle-reply-quote)
    ("x" "Pin or unpin" neoment-room-toggle-pin :inapt-if-not neoment-room--may-pin-p)
    ("y" "Send again" neoment-room-send-again
     :inapt-if-not neoment-room--menu-unsent-p)
    ("k" "Discard unsent" neoment-room-discard-unsent
     :inapt-if-not neoment-room--menu-unsent-p)
    ("!" "Report message" neoment-room-report)
    ("b" "Preview link" neoment-room-preview-link)
    ("Q" "Vote in poll" neoment-room-poll-vote)
    ("M-q" "End poll" neoment-room-poll-end
     :inapt-if-not neoment-room--may-end-poll-p)]
   ["Navigate"
    ("n" "Next message" neoment-room-next-message)
    ("p" "Previous message" neoment-room-previous-message)
    ("P" "Load previous messages" neoment-room-load-previous)
    (">" "Load newer messages" neoment-room-load-newer
     :inapt-if-not neoment-room--detached-p)
    ("." "Go to latest messages" neoment-room-goto-live)
    ("j" "Jump to date" neoment-room-jump-to-date)
    ("v" "Pinned messages" neoment-room-list-pinned)
    ("M-t" "List threads" neoment-room-list-threads)
    ("/" "Search messages" neoment-search)]
   ["Attachments"
    ("o" "Open" neoment-room-open-attachment)
    ("O" "Open with" neoment-room-open-attachment-with)
    ("s" "Save" neoment-room-save-attachment)
    ("u" "Upload file" neoment-room-upload)
    ("U" "Upload clipboard image" neoment-room-upload-clipboard-image)
    ("S" "Send sticker" neoment-room-send-sticker)
    ("z" "Toggle image zoom" neoment-room-toggle-image-zoom)]]
  [["Room"
    ("i" "Info" neoment-room-show-info)
    ("N" "Notification settings" neoment-room-notification-settings)
    ("L" "Leave" neoment-room-leave)
    ("@" "My profile here" neoment-room-my-profile-menu)
    ("]" "Go to new room" neoment-room-goto-replacement
     :inapt-if-not neoment-room--may-goto-replacement-p)
    ("[" "Go to old room" neoment-room-goto-predecessor
     :inapt-if-not neoment-room--may-goto-predecessor-p)
    ("Z" "Open call in browser" neoment-room-open-call)
    ("g" "Refresh" revert-buffer)
    ("q" "Quit" neoment-room-quit)
    ("?" "Describe mode" describe-mode)]
   ["Moderation"
    ("I" "Invite" neoment-room-invite :inapt-if-not neoment-room--may-invite-p)
    ("K" "Kick" neoment-room-kick :inapt-if-not neoment-room--may-kick-p)
    ("B" "Ban" neoment-room-ban :inapt-if-not neoment-room--may-ban-p)
    ("+" "Set power level" neoment-room-set-power-level
     :inapt-if-not neoment-room--may-set-level-p)
    ("X" "Unban" neoment-room-unban :inapt-if-not neoment-room--may-unban-p)
    ("h" "Ignore user" neoment-room-ignore-user)
    ("Y" "Unignore a user" neoment-unignore-user)
    ("&" "Report" neoment-room-report-menu)]
   ["Room settings"
    ("E" "Set name" neoment-room-set-name :inapt-if-not neoment-room--may-set-name-p)
    ("T" "Set topic" neoment-room-set-topic
     :inapt-if-not neoment-room--may-set-topic-p)
    ("c" "Set avatar" neoment-room-set-avatar
     :inapt-if-not neoment-room--may-set-avatar-p)
    ("C" "Set avatar from clipboard" neoment-room-set-avatar-from-clipboard
     :inapt-if-not neoment-room--may-set-avatar-p)
    ("D" "Remove avatar" neoment-room-remove-avatar
     :inapt-if-not neoment-room--may-set-avatar-p)
    ("J" "Change who can join" neoment-room-set-join-rule
     :inapt-if-not neoment-room--may-set-join-rule-p)
    ("H" "Set history visibility" neoment-room-set-history-visibility
     :inapt-if-not neoment-room--may-set-history-visibility-p)
    ("G" "Set guest access" neoment-room-toggle-guest-access
     :inapt-if-not neoment-room--may-set-guest-access-p)
    ("=" "Permissions" neoment-room-set-required-level
     :inapt-if-not neoment-room--may-set-required-level-p)
    ("%" "Toggle read-only" neoment-room-toggle-read-only
     :inapt-if-not neoment-room--may-set-required-level-p)
    ("#" "Addresses" neoment-room-address-menu)
    ("^" "Upgrade room" neoment-room-upgrade
     :inapt-if-not neoment-room--may-upgrade-p)]
   ["Rooms"
    ("f" "Pick a room" neoment-pick-room)
    ("F" "Pick an open room" neoment-pick-open-room)
    ("l" "Toggle room list" neoment-toggle-rooms-list)]
   ["Player"
    ("M" "Audio player menu" neoment-player-menu)]])

(defun neoment-room--sync-invisibility ()
  "Hide or show markdown markup as `neoment-room-hide-markup' says."
  (if neoment-room-hide-markup
      (add-to-invisibility-spec 'neoment-markup)
    (remove-from-invisibility-spec 'neoment-markup)))

(defun neoment-room--setup-display ()
  "Set up the display of a buffer showing a room timeline.
Shared by `neoment-room-mode' and `neoment-preview-mode'."
  (setq-local buffer-undo-list t
              truncate-lines nil
              filter-buffer-substring-function #'neoment-room--filter-substring
              left-margin-width neoment-room-margin-width
              left-fringe-width 1
              ;; Both fringes use the `fringe' face, which is remapped to
              ;; the bar colour, so hide the right one.
              right-fringe-width 0
              ;; Without a right fringe, Emacs marks wrapped rows with a
              ;; backslash in the last column; show a space there instead.
              buffer-display-table (let ((table (if standard-display-table
                                                    (copy-sequence standard-display-table)
                                                  (make-display-table))))
                                     (set-display-table-slot table 'wrap ?\s)
                                     table)
              ;; A one-space gap between the fringe bar and the text on
              ;; every screen row; not buffer text, so copies skip it.
              line-prefix " "
              wrap-prefix " ")
  (face-remap-add-relative 'fringe 'neoment-room-bar)
  (add-hook 'text-scale-mode-hook #'neoment-room--text-scaled nil t)
  (add-hook 'window-buffer-change-functions #'neoment-room--window-shown nil t)
  (neoment-room--sync-invisibility)
  (when (fboundp 'display-line-numbers-mode)
    (display-line-numbers-mode -1))
  (visual-line-mode 1)
  (hl-line-mode 1))

(define-derived-mode neoment-room-mode special-mode "Neoment Room"
  "Major mode for Neoment room and thread buffers.

Going to a message the room does not hold, such as the parent of a
reply, a pinned message, a search result, a date or a permalink, loads
the messages around it, and the room buffer shows them instead of the
latest messages; its header line then says older messages are shown.
\\[neoment-room-load-previous] loads older and \\[neoment-room-load-newer] newer messages
of them, and \\[neoment-room-goto-live] shows the latest messages
again.  Meanwhile the room is not marked as read, except with
\\[neoment-room-set-read-marker].  Where the latest messages are shown,
\\[neoment-room-load-newer] moves point to the end of the buffer.

\\{neoment-room-mode-map}"
  (neoment-room--setup-display)
  (setq-local revert-buffer-function (lambda (&rest _) (neoment-room-render-buffer))
              header-line-format '(:eval (neoment-room--header-line)))
  (add-hook 'kill-buffer-hook #'neoment-room--on-kill nil t))

(defun neoment-room--margin-columns (window)
  "Return the left margin width WINDOW needs for the time and sender.
Margin widths count the frame's canonical columns, but the margin text
uses the default face of WINDOW's buffer, with that buffer's face
remapping, which text scaling may have enlarged."
  (with-current-buffer (window-buffer window)
    (ceiling (* neoment-room-margin-width (window-font-width window))
             (frame-char-width (window-frame window)))))

(defun neoment-room--scale-margin ()
  "Fit the left margin of every window showing the buffer to its font.
The buffer-local width, used by windows shown later, follows the
selected window, or the first window showing the buffer."
  (let ((windows (get-buffer-window-list nil nil t)))
    (dolist (window windows)
      (set-window-margins window (neoment-room--margin-columns window)
                          (cdr (window-margins window))))
    (setq left-margin-width
          (let ((window (if (memq (selected-window) windows)
                            (selected-window)
                          (car windows))))
            (if window
                (neoment-room--margin-columns window)
              neoment-room-margin-width)))))

(defvar neoment-room--render-function)

(defun neoment-room--text-scaled ()
  "Follow a `text-scale-mode' change of the current room buffer.
Fit the margin to the new font at once.  When a graphic window shows
reaction, attachment or thread indicator bubbles, schedule a
re-render, so their cap images are measured at the new size; repeated
scale steps cause one render, and point and window starts are kept."
  (neoment-room--scale-margin)
  (let ((window (neoment-faces-measure-window)))
    (when (and window (display-graphic-p (window-frame window))
               (seq-some (lambda (prop)
                           (text-property-not-all (point-min) (point-max) prop nil))
                         '(neoment-reaction neoment-attachment
                                            neoment-thread-indicator)))
      (neoment-ui-schedule (current-buffer) neoment-room--render-function))))

(defun neoment-room--window-shown (window)
  "Fit the margin of WINDOW, which now shows a scaled room buffer.
The buffer may have been scaled while not shown, or in a frame with
another font."
  (with-current-buffer (window-buffer window)
    (when (bound-and-true-p text-scale-mode)
      (neoment-room--scale-margin))))

(defun neoment-room--skip-anchor ()
  "Move point past the margin anchor when it is on one.
The anchor is drawn in the margin, so the cursor would not move on the
first `forward-char' from it."
  (when (and (< (1+ (point)) (point-max))
             (get-text-property (point) 'neoment-decoration)
             (eq (car-safe (car-safe (get-text-property (point) 'display))) 'margin))
    (forward-char 1)))

(defvar-local neoment-room--event-buffer-p nil
  "Non-nil in a buffer showing the JSON of an event.")

(defun neoment-room--on-kill ()
  "Stop tracking the room when its last room or thread buffer is killed.
Killing the room buffer drops the window of older messages it shows.
The room stays tracked while another room or thread buffer of it is live.
Refresh the room list once the buffer is gone when a room buffer was
killed, since the list shows open room buffers, or when the room was
untracked.  The other buffers of the room are rendered again when a
thread buffer was killed, as the room buffer then shows its local echoes."
  (when (and neoment--room-id
             (neoment-has-room neoment--room-id))
    ;; The window shown by the room buffer goes with it.
    (unless neoment--thread-root-id
      (neoment-room--drop-window (neoment-get-room neoment--room-id)))
    (let* ((buffer (current-buffer))
           (last (not (seq-some (lambda (other) (not (eq other buffer)))
                                (neoment-room-buffers neoment--room-id)))))
      (when last
        (neoment-room-set-tracked (neoment-get-room neoment--room-id) nil))
      (when (and neoment--thread-root-id (not last))
        (neoment-room-refresh neoment--room-id))
      (when (or last (not neoment--thread-root-id))
        (run-at-time 0 nil (lambda ()
                             (unless (buffer-live-p buffer)
                               (neoment-rooms-refresh))))))))

;;;; Position-preserving render

(defun neoment-room--uncounted-text-p (pos)
  "Return non-nil when the text at POS is not counted in anchor offsets.
That is the text of inline images and of link preview blocks, which can
appear after a render."
  (or (get-text-property pos 'neoment-image)
      (get-text-property pos 'neoment-url-preview)))

(defun neoment-room--text-length (start end)
  "Return the number of characters between START and END.
The text of inline images and link preview blocks is left out, see
`neoment-room--uncounted-text-p'."
  (let ((count 0)
        (pos start))
    (while (< pos end)
      (let ((next (min (next-single-property-change pos 'neoment-image nil end)
                       (next-single-property-change pos 'neoment-url-preview nil end))))
        (unless (neoment-room--uncounted-text-p pos)
          (setq count (+ count (- next pos))))
        (setq pos next)))
    count))

(defun neoment-room--uncounted-line-p ()
  "Return non-nil when the line at point is left out of line numbers.
Those are inline image lines, link preview lines, and the predecessor
lines at the top of the buffer, which can come and go between renders."
  (let ((bol (line-beginning-position)))
    (or (neoment-room--uncounted-text-p bol)
        (get-text-property bol 'neoment-predecessor))))

(defun neoment-room--text-line-number (pos)
  "Return the line number of POS, leaving out uncounted lines.
See `neoment-room--uncounted-line-p'.  The first counted line is 1; a
position on an uncounted line gets the number of the counted line
before it, or 0 when there is none."
  (save-excursion
    (goto-char pos)
    (let ((target (line-beginning-position))
          (line 0))
      (goto-char (point-min))
      (while (progn
               (unless (neoment-room--uncounted-line-p)
                 (setq line (1+ line)))
               (and (< (point) target) (zerop (forward-line 1)))))
      line)))

(defun neoment-room--text-line-position (line)
  "Return the start of LINE, counted as `neoment-room--text-line-number' does.
LINE 0 is `point-min'; a LINE past the last line is `point-max'."
  (save-excursion
    (goto-char (point-min))
    (let ((remaining line))
      (while (and (> remaining 0)
                  (progn
                    (unless (neoment-room--uncounted-line-p)
                      (setq remaining (1- remaining)))
                    (> remaining 0))
                  (zerop (forward-line 1)))))
    (point)))

(defun neoment-room--url-preview-block-start (pos)
  "Return the start of the link preview block holding POS.
POS must be on link preview text."
  (if (and (> pos (point-min)) (get-text-property (1- pos) 'neoment-url-preview))
      (or (previous-single-property-change pos 'neoment-url-preview) (point-min))
    pos))

(defun neoment-room--poll-answer-on-line (pos)
  "Return the poll answer id of the line holding POS, or nil.
The `neoment-poll-answer' property covers the line's text, not its
newline, so POS at the end of the line counts too."
  (save-excursion
    (goto-char pos)
    (when-let* ((at (text-property-not-all (line-beginning-position) (line-end-position)
                                           'neoment-poll-answer nil)))
      (get-text-property at 'neoment-poll-answer))))

(defun neoment-room--poll-answer-position (start end answer column)
  "Return the position of COLUMN on the line of the poll ANSWER, or nil.
The line is searched between START and END, the bounds of the poll
message; COLUMN is limited to the end of the line."
  (let ((pos start)
        (found nil))
    (while (and (not found) pos (< pos end))
      (if (equal (get-text-property pos 'neoment-poll-answer) answer)
          (setq found pos)
        (setq pos (next-single-property-change pos 'neoment-poll-answer nil end))))
    (when found
      (save-excursion
        (goto-char found)
        (min (+ (line-beginning-position) column) (line-end-position))))))

(defun neoment-room--position-anchor (pos)
  "Return (KEY OFFSET FLAG LINE . COLUMN) locating POS by its message.
LINE leaves out uncounted lines, see `neoment-room--text-line-number',
and COLUMN counts the characters of the line before POS.
OFFSET counts the characters of the message before POS, leaving out
inline image and link preview text.  FLAG is t when POS is on an image
line, (url-preview . BLOCK-OFFSET) when POS is on a link preview block,
BLOCK-OFFSET counting the characters of the block before POS,
\(poll-answer ANSWER-ID . COLUMN) when POS is on the line of a poll
answer, whose length changes with the results, COLUMN counting the
characters of the line before POS, and nil otherwise.

For a POS off any message, return (nil GAP ABOVE DISTANCE LINE . COLUMN).
GAP is the gap whose line POS is on.  ABOVE is the key of the nearest
message above.  DISTANCE is the number of lines from the last line of
that message, or 0 at the end of the buffer after it.  On a line below
every message and gap line, such as the typing line, ABOVE is t and
DISTANCE counts from the lowest of those."
  (let ((key (get-text-property pos 'neoment-message))
        (line (cons (neoment-room--text-line-number pos)
                    (save-excursion
                      (goto-char pos)
                      (- pos (line-beginning-position))))))
    (if key
        (let ((start (or (previous-single-property-change (1+ pos) 'neoment-message)
                         (point-min))))
          (while (and (> start (point-min))
                      (equal (get-text-property (1- start) 'neoment-message) key))
            (setq start (or (previous-single-property-change start 'neoment-message)
                            (point-min))))
          `(,key ,(neoment-room--text-length start pos)
                 ,(cond
                   ((get-text-property pos 'neoment-url-preview)
                    (cons 'url-preview
                          (- pos (neoment-room--url-preview-block-start pos))))
                   ((when-let* ((answer (neoment-room--poll-answer-on-line pos)))
                      `(poll-answer ,answer . ,(cdr line))))
                   ((save-excursion
                      (goto-char pos)
                      (get-text-property (line-beginning-position) 'neoment-image))
                    t))
                 . ,line))
      (let* ((bol (- pos (cdr line)))
             (gap (get-text-property bol 'neoment-gap))
             (tail (neoment-room--tail-start))
             (below (and tail (< tail (point-max)) (>= pos tail)))
             (end (if below tail (neoment-room--property-end 'neoment-message pos)))
             (lines (cond ((null end) nil)
                          ((= end (point-max)) 0)
                          (t (1+ (count-lines end bol)))))
             (above (or below
                        (and end (get-text-property (1- end) 'neoment-message)))))
        `(nil ,gap ,above ,lines . ,line)))))

(defun neoment-room--message-position (key)
  "Return the first position whose `neoment-message' is `equal' to KEY, or nil.
Ids are compared by value: handling an edit stores a new string for the
message's effective id."
  (let ((pos (point-min))
        (found nil))
    (while (and (not found) (< pos (point-max)))
      (if (equal (get-text-property pos 'neoment-message) key)
          (setq found pos)
        (setq pos (or (next-single-property-change pos 'neoment-message)
                      (point-max)))))
    found))

(defun neoment-room--anchor-message-position (key)
  "Return the first position of the message with KEY, or nil.
A local echo that is gone is found as the message replacing it."
  (or (neoment-room--message-position key)
      (when-let* ((replacement (neoment-echo-replacement key)))
        (neoment-room--message-position replacement))))

(defun neoment-room--property-end (property pos)
  "Return the end of the last text before POS with PROPERTY, or nil.
For a message or gap line, that is the position after its last newline,
or `point-max'."
  (while (and (> pos (point-min)) (not (get-text-property (1- pos) property)))
    (setq pos (or (previous-single-property-change pos property) (point-min))))
  (and (> pos (point-min)) pos))

(defun neoment-room--tail-start ()
  "Return the position below every message and gap line, or nil without any."
  (let ((message-end (neoment-room--property-end 'neoment-message (point-max)))
        (gap-end (neoment-room--property-end 'neoment-gap (point-max))))
    (if (and message-end gap-end)
        (max message-end gap-end)
      (or message-end gap-end))))

(defun neoment-room--message-end (key)
  "Return the end of the message with KEY, or nil.
With KEY t, return `neoment-room--tail-start'."
  (if (eq key t)
      (neoment-room--tail-start)
    (when-let* ((pos (neoment-room--anchor-message-position key)))
      (let ((shown (get-text-property pos 'neoment-message)))
        (while (equal (get-text-property pos 'neoment-message) shown)
          (setq pos (or (next-single-property-change pos 'neoment-message)
                        (point-max)))))
      pos)))

(defun neoment-room--line-anchor-position (gap above distance line)
  "Return the position of an anchor off any message.
See `neoment-room--position-anchor' for GAP, ABOVE and DISTANCE.  When
the line of GAP is gone, the message above counts.  LINE is the
\(LINE . COLUMN) used when neither is shown."
  (let ((start (and gap (text-property-any (point-min) (point-max) 'neoment-gap gap)))
        (end (and above (neoment-room--message-end above))))
    (save-excursion
      (goto-char (or start end (neoment-room--text-line-position (car line))))
      (if (and end (not start) (or (zerop distance) (not (bolp))))
          ;; The end of the message's last line, also when nothing
          ;; follows the message any more.
          (if (and (bolp) (not (eobp))) (1- (point)) (point))
        (when (and end (not start))
          (forward-line (1- distance)))
        (min (+ (point) (cdr line)) (line-end-position))))))

(defun neoment-room--anchor-position (anchor)
  "Return the buffer position of ANCHOR, see `neoment-room--position-anchor'.
An anchor on an image line resolves to that image when it is shown,
one on a link preview block to the same place in the block when the
message still shows one, and one on a poll answer line to the same
column of that answer's line.  Otherwise the counted offset is used; when it
runs out at a link preview block, the position after the block is used,
since the block's text was not counted.  An anchor on a local echo that
is gone resolves to the message replacing it.  An anchor on a message
that is not shown anymore resolves to its line."
  (pcase anchor
    (`(nil ,gap ,above ,distance . ,line)
     (neoment-room--line-anchor-position gap above distance line))
    (`(,key ,offset ,flag . ,line)
     (let* ((pos (neoment-room--anchor-message-position key))
            (end (and pos (or (next-single-property-change pos 'neoment-message)
                              (point-max))))
            (block (and pos (eq (car-safe flag) 'url-preview)
                        (text-property-not-all pos end 'neoment-url-preview nil))))
       (cond
        ((null pos) (neoment-room--line-anchor-position nil nil nil line))
        ((and (eq flag t) (neoment-room--image-position key)))
        ((and (eq (car-safe flag) 'poll-answer)
              (neoment-room--poll-answer-position pos end (cadr flag) (cddr flag))))
        (block
         (let ((block-end (or (next-single-property-change block 'neoment-url-preview nil end)
                              end)))
           (min (+ block (cdr flag)) (1- block-end))))
        (t
         (let ((target pos)
               (remaining offset))
           (while (and (> remaining 0) (< target end))
             (unless (neoment-room--uncounted-text-p target)
               (setq remaining (1- remaining)))
             (setq target (1+ target)))
           ;; Block text sits after the newline of the body, so an offset
           ;; running out there means the text after the block, unless
           ;; the anchor was on a block that is gone.
           (unless (eq (car-safe flag) 'url-preview)
             (while (and (< target end)
                         (get-text-property target 'neoment-url-preview))
               (setq target (1+ target))))
           (min target (max pos (1- end))))))))))

(defun neoment-room--start-position (anchor)
  "Return the window start position of ANCHOR.
An anchor on an image line or a link preview block starts at a line
start, whether the image or block is still shown or not.  So does one
at the end of the buffer, which would leave the window blank."
  (let ((pos (neoment-room--anchor-position anchor)))
    (if (or (= pos (point-max))
            (get-text-property pos 'neoment-image)
            (and (car anchor) (nth 2 anchor)))
        (save-excursion (goto-char pos) (line-beginning-position))
      pos)))

(defun neoment-room--rerender (text)
  "Replace the current buffer's text with TEXT, keeping point and window starts.
Point and the window starts stay on the same message text, and cached
inline images are placed through `neoment-room-image-function'."
  (let* ((windows (get-buffer-window-list (current-buffer) nil t))
         (point-anchor (neoment-room--position-anchor (point)))
         (window-anchors
          (mapcar (lambda (w)
                    (list w (neoment-room--position-anchor (window-point w))
                          (neoment-room--position-anchor (window-start w))))
                  windows))
         (inhibit-read-only t))
    (neoment-room--sync-invisibility)
    (erase-buffer)
    (insert text)
    ;; Cached images are placed now, so anchors can land on them.
    (when neoment-room-image-function
      (with-demoted-errors "neoment: inline images failed: %S"
        (funcall neoment-room-image-function)))
    (goto-char (neoment-room--anchor-position point-anchor))
    (pcase-dolist (`(,w ,pt ,start) window-anchors)
      (set-window-start w (neoment-room--start-position start) t)
      (set-window-point w (neoment-room--anchor-position pt)))))

(defun neoment-room-render-buffer ()
  "Re-render the current room buffer, keeping point and window starts."
  (when (and neoment--room-id (neoment-has-room neoment--room-id))
    (let ((neoment--bubble-edges (neoment-faces-buffer-bubble-edges)))
      (when (and (eq (current-buffer) (window-buffer (selected-window)))
                 (not neoment-room--skip-mark-read))
        (neoment-room--mark-buffer-read))
      (neoment-room--rerender
       (neoment-room-render neoment--room-id neoment--thread-root-id)))))

(defun neoment-room-refresh (room-id)
  "Schedule a re-render of every buffer of ROOM-ID."
  (dolist (buffer (neoment-room-buffers room-id))
    (neoment-ui-schedule buffer #'neoment-room-render-buffer)))

(defun neoment-room-refresh-all ()
  "Schedule a re-render of every room buffer and the room list."
  (dolist (buffer (buffer-list))
    (when (eq (buffer-local-value 'major-mode buffer) 'neoment-room-mode)
      (neoment-ui-schedule buffer #'neoment-room-render-buffer)))
  (neoment-rooms-schedule-refresh))

(defun neoment-room--ignored-users-changed (_old _new)
  "Re-render every room and thread buffer and the room list.
Run when the ignored users change, so an ignored user's content
disappears and an unignored user's content held locally comes back."
  (neoment-room-refresh-all))

(add-hook 'neoment-client-ignored-users-changed-functions
          #'neoment-room--ignored-users-changed)

;;;; Read marking

(defun neoment-room--read-receipt-key ()
  "Return the read marker key of the receipt `neoment-read-receipt-type' sends.
That is `:read-private' for `private', else `:read'."
  (if (eq neoment-read-receipt-type 'private) :read-private :read))

(defun neoment-room--read-receipt-type ()
  "Return the receipt type string `neoment-read-receipt-type' sends."
  (if (eq neoment-read-receipt-type 'private) "m.read.private" "m.read"))

(defun neoment-room--read-held-p (room key newest-ts newest-id)
  "Return non-nil when ROOM's read marker hold for KEY covers the newest message.
KEY is \"main\" for the room timeline or a thread root id.  NEWEST-TS
and NEWEST-ID are the timestamp and event id of the newest message.
A hold, set by `neoment-room-set-read-marker', covers it when
NEWEST-TS is a number lower than the hold's timestamp, or equal to it
with NEWEST-ID being the hold's event id.  When NEWEST-TS is any other
number the hold is removed and nil returned, so a newer message with
the same timestamp ends the hold.  When NEWEST-TS is not a number, nil
is returned and the hold kept."
  (let* ((holds (neoment-room-read-holds room))
         (held (gethash key holds)))
    (when (and held (numberp newest-ts))
      (if (or (< newest-ts (car held))
              (and (= newest-ts (car held))
                   (equal newest-id (cdr held))))
          t
        (remhash key holds)
        nil))))

(defun neoment-room--set-read-hold (room key timestamp event-id)
  "Record ROOM's read marker hold for KEY at TIMESTAMP and EVENT-ID.
When TIMESTAMP is not a number, remove the hold for KEY instead."
  (if (numberp timestamp)
      (puthash key (cons timestamp event-id) (neoment-room-read-holds room))
    (remhash key (neoment-room-read-holds room))))

(defun neoment-room--remove-read-hold (room-id key)
  "Remove the read marker hold for KEY of ROOM-ID, if the room is known."
  (when-let* ((room (neoment-has-room room-id)))
    (remhash key (neoment-room-read-holds room))))

(defun neoment-room--newest-thread-reply (room root-id)
  "Return the newest reply of ROOM's ROOT-ID thread, or nil.
The root is excluded by its id, whether or not it is loaded."
  (car (last (seq-remove (lambda (m)
                           (equal (neoment-message-effective-id m) root-id))
                         (neoment-room--visible-messages room root-id)))))

(defun neoment-room-mark-read (room-id)
  "Mark ROOM-ID as read, updating the local state before the server.
The read markers are not sent while the read marker hold set by
`neoment-room-set-read-marker' covers the timestamp of the room's
unread activity, see `neoment-room--read-held-p'.  The marked unread
flag is cleared regardless."
  (let ((room (neoment-has-room room-id)))
    (when room
      (when (eq (neoment-room-unread room) t)
        ;; The flag is not restored on failure: this runs after every
        ;; update of a visible buffer, so it would retry on each sync.
        (setf (neoment-room-unread room) nil)
        (neoment-api-set-room-account-data
         room-id "m.marked_unread" '((unread . :false))
         (lambda (result)
           (if (plist-get result :error)
               (neoment-notify--error
                (format "Failed to mark room '%s' as read: %s"
                        (neoment-room-display-name room-id)
                        (neoment-http-error-message (plist-get result :error))))
             (neoment-rooms-schedule-refresh)))))
      (let ((event-id (plist-get (neoment-room-last-activity room) :event-id)))
        (when (and event-id
                   (neoment-room-unread-p room)
                   (not (let ((activity (neoment-room-unread-activity room)))
                          (neoment-room--read-held-p
                           room "main" (plist-get activity :timestamp)
                           (plist-get activity :event-id)))))
          (neoment-api-set-read-markers
           room-id (list (neoment-room--read-receipt-key) event-id
                         :fully-read event-id)
           (lambda (_) (neoment-room-refresh room-id)))
          (neoment-rooms-schedule-refresh))))))

(defun neoment-room-mark-thread-read (room-id root-id)
  "Send a threaded read receipt for the newest reply of ROOM-ID's ROOT-ID.
Nothing is sent when the thread has no reply, when the user's receipt
for the thread is already on the newest one, or while the read marker
hold set by `neoment-room-set-read-marker' covers the newest reply's
timestamp, so a receipt moved back with it stays until a newer reply
arrives, see `neoment-room--read-held-p'.
The room's read receipt, fully read marker and unread state do not
change."
  (let ((room (neoment-has-room room-id)))
    (when room
      (let* ((newest (neoment-room--newest-thread-reply room root-id))
             (id (and newest (neoment-message-effective-id newest)))
             (users (neoment-room-thread-receipts room root-id))
             (own (and users (gethash (neoment-user-id) users)))
             (newest-ts (and newest (neoment-message-timestamp newest))))
        (when (and id
                   (not (equal id (plist-get own :event-id)))
                   (not (neoment-room--read-held-p room root-id newest-ts id)))
          (neoment-api-send-receipt
           room-id (neoment-room--read-receipt-type) id root-id
           (lambda (result)
             (when (plist-get result :error)
               (neoment-notify--error
                (format "Failed to mark the thread in '%s' as read: %s"
                        (neoment-room-display-name room-id)
                        (neoment-http-error-message (plist-get result :error))))))))))))

(defun neoment-room--detached-p ()
  "Return non-nil when the current buffer is a room buffer showing a window.
See `neoment-room-detached'."
  (and (eq major-mode 'neoment-room-mode)
       neoment--room-id
       (not neoment--thread-root-id)
       (when-let* ((room (neoment-has-room neoment--room-id)))
         (neoment-room-detached room))
       t))

(defun neoment-room--mark-buffer-read ()
  "Mark the room or thread of the current buffer as read.
A room buffer showing a detached window marks nothing: the user is not
reading the newest messages."
  (cond
   (neoment--thread-root-id
    (neoment-room-mark-thread-read neoment--room-id neoment--thread-root-id))
   ((not (neoment-room--detached-p))
    (neoment-room-mark-read neoment--room-id))))

(defun neoment-room--on-window-change (&optional _frame)
  "Mark the room or thread of the selected window as read."
  (let ((buffer (window-buffer (selected-window))))
    (when (and (eq (buffer-local-value 'major-mode buffer) 'neoment-room-mode)
               (buffer-local-value 'neoment--room-id buffer))
      (with-current-buffer buffer
        (neoment-room--mark-buffer-read)))))

(add-hook 'window-selection-change-functions #'neoment-room--on-window-change)
(add-hook 'window-buffer-change-functions #'neoment-room--on-window-change)

;;;; History

(defvar-local neoment-room--first-load nil
  "Non-nil while the first messages of the room of the buffer are loading.")

(defun neoment-room-load-history (room-id &optional callback)
  "Load the previous page of ROOM-ID's history.
CALLBACK, if non-nil, is called with (:ok nil) or (:error ERR)."
  (neoment-room--fetch-history (neoment-get-room room-id) callback))

(defun neoment-room--fetch-history (room callback &optional first-query limit)
  "Load the previous page of the history of the room struct ROOM.
ROOM need not be a joined room.  CALLBACK, if non-nil, is called with
\(:ok nil) or (:error ERR).  FIRST-QUERY, an alist of query parameters,
replaces the `from' parameter, for the first page of a room with no
token yet.  LIMIT is the number of events asked for, 20 by default.
A page that arrives after ROOM stopped being tracked (its history
generation changed) is ignored: nothing in ROOM changes, and CALLBACK
gets (:ok nil).  Errors are passed to CALLBACK unchanged."
  (if (eq (neoment-room-prev-batch room) 'end)
      (progn
        (neoment-notify--message "No more messages to load")
        (when callback (funcall callback (list :error (list :error "No more messages to load")))))
    (let ((client neoment--client)
          (generation (neoment-room-history-generation room))
          ;; History loaded from the current sync token covers the gaps
          ;; recorded up to now.
          (covered (and (not first-query)
                        (null (neoment-room-prev-batch room))
                        (neoment-room-gaps room)))
          (buffers (and (not first-query)
                        (null (neoment-room-prev-batch room))
                        (neoment-room-buffers (neoment-room-id room)))))
      (dolist (buffer buffers)
        (with-current-buffer buffer (setq neoment-room--first-load t)))
      (neoment-api-request
       'get (neoment-api-room-path (neoment-room-id room) "messages")
       :query `((limit . ,(number-to-string (or limit 20))) (dir . "b")
                ,@(or first-query
                      `((from . ,(or (neoment-room-prev-batch room)
                                     (neoment-client-sync-token client))))))
       :callback
       (lambda (result)
         (dolist (buffer buffers)
           (when (buffer-live-p buffer)
             (with-current-buffer buffer (setq neoment-room--first-load nil))))
         (let ((data (plist-get result :ok)))
           (cond
            ((plist-get result :error)
             (when callback (funcall callback result)))
            ;; Requested before the room stopped being tracked.
            ((/= generation (neoment-room-history-generation room))
             (when callback (funcall callback (list :ok nil))))
            (t
             (setf (neoment-room-prev-batch room) (or (alist-get 'end data) 'end))
             (setf (neoment-room-gaps room)
                   (seq-difference (neoment-room-gaps room) covered #'eq))
             (let ((chunk (alist-get 'chunk data)))
               (if (and (null chunk) (alist-get 'end data))
                   (neoment-room--fetch-history room callback nil limit)
                 (let ((neoment-events--segment 'live))
                   (neoment-events-handle-history-page room data))
                 (neoment-room--note-page room (neoment-events-timeline-ids chunk) 'live)
                 (neoment-gap-note-history room chunk)
                 (neoment-gap-fill)
                 (when callback (funcall callback (list :ok nil)))))))))))))

(defun neoment-room-load-gap-at-point ()
  "Load more of the messages missing at the line at point.
Anywhere else, compose a message."
  (interactive)
  ;; The line's own property: the keymap is rear-sticky, so it is also
  ;; active at the start of the line after it.
  (let ((gap (get-text-property (line-beginning-position) 'neoment-gap))
        (room (neoment-room--buffer-room)))
    (if (and gap room)
        (neoment-gap-load-more room gap)
      (neoment-room-compose))))

(defun neoment-room-load-more (room-id &optional buffer callback)
  "Load more history for ROOM-ID, showing progress, and re-render BUFFER.
CALLBACK, if non-nil, is called with no arguments after the re-render,
or when there is no more history; not when the load fails."
  (let* ((room (neoment-get-room room-id))
         (first-page (null (neoment-room-prev-batch room))))
    (unless (eq (neoment-room-prev-batch room) 'end)
      (neoment-notify--message "Loading more messages..."))
    (neoment-room-load-history
     room-id
     (lambda (result)
       (let ((err (plist-get result :error)))
         (cond
          ((and err (equal (plist-get err :error) "No more messages to load"))
           (when callback (funcall callback)))
          (err
           (neoment-notify--error
            (concat "Error loading more messages: " (neoment-http-error-message err))))
          (t
           (neoment-notify--message "Messages loaded")
           (dolist (buf (if buffer (list buffer) (neoment-room-buffers room-id)))
             (when (buffer-live-p buf)
               (with-current-buffer buf
                 (neoment-room-render-buffer)
                 (when first-page
                   (let ((window (get-buffer-window buf)))
                     (when window
                       (set-window-point window (point-max))
                       (goto-char (point-max))))))))
           (when callback (funcall callback)))))))))

;;;; Detached windows

;; The room buffer can show a window of the timeline loaded around an
;; event (`neoment-room-detached') instead of the live timeline.  Sync,
;; missing messages pages and live history pages keep feeding the live
;; timeline meanwhile; see `neoment-room--note-page' for how the two
;; join again.

(defconst neoment-room--context-limit 20
  "Number of events asked for around the event a window is loaded at.")

(defvar neoment-room--jumps (make-hash-table :test 'equal)
  "Room id -> number of the latest window requested for that room.
A window answer whose number is not the latest one is ignored.")

(defun neoment-room--cancel-jump (room-id)
  "Make the window requested for ROOM-ID, if any, ignored when it arrives.
For when the user moved on: the room buffer must not switch to it.
Return the new number of the latest window, see `neoment-room--jumps'."
  (puthash room-id (1+ (gethash room-id neoment-room--jumps 0))
           neoment-room--jumps))

(defun neoment-room--drop-window (room)
  "Drop the detached window of ROOM, forgetting what only the window holds.
The messages of the window are removed, so loading them again applies
them again; a message of a thread whose thread buffer is open stays,
marked thread-only, so only that buffer shows it.  The raw events of
the window go too, except the reactions, edits and redactions of a
message that stays, so they are not applied twice.  A message of the
window that stays is one of an open thread, so these are held only for
a thread (see `neoment-room--thread-only-p') and do not count as live.
A reaction, edit or redaction from outside the
window of a removed message is kept pending, so it is applied again
when the message is loaded again.  Nothing happens without a window."
  (when-let* ((segment (neoment-room-detached room)))
    (let* ((room-id (neoment-room-id room))
           (ids (neoment-segment-ids segment))
           (events (neoment-room-events room))
           (removed (make-hash-table :test 'equal))
           (dropped nil)
           (pending nil))
      (maphash (lambda (_key message)
                 (let ((id (neoment-message-effective-id message)))
                   (when (gethash id ids)
                     (if (neoment-room--find-buffer
                          room-id (or (neoment-message-thread-root-id message) id))
                         (setf (neoment-message-thread-only message) t)
                       (push message dropped)
                       (puthash id t removed)
                       (puthash (neoment-message-id message) t removed)))))
               (neoment-room-messages room))
      ;; The window's own events, unless they apply to what stays.
      (maphash (lambda (id _)
                 (when-let* ((event (gethash id events)))
                   (let ((target (neoment-room--relation-target event)))
                     (unless (or (and target (not (gethash target removed)))
                                 (when-let* ((message (neoment-room-get-message room id)))
                                   (not (gethash id removed))))
                       (remhash id events)))))
               ids)
      ;; The events from outside the window that apply to what goes.
      (maphash (lambda (_id event)
                 (let ((target (neoment-room--relation-target event)))
                   (when (and target (gethash target removed))
                     (push (cons target event) pending))))
               events)
      (pcase-dolist (`(,target . ,event) pending)
        (neoment-events--add-pending room target event))
      (neoment-room--removing-messages room dropped)
      (dolist (message dropped)
        (remhash (neoment-message-effective-id message) (neoment-room-messages room)))
      (setf (neoment-room-detached room) nil))))

(defun neoment-room--origin-position (key)
  "Return where the mark goes for the message KEY, or nil when not shown.
That is the first character of its header line after the margin anchor."
  (when-let* ((pos (and key (neoment-room--shown-message-position key))))
    (save-excursion
      (goto-char pos)
      (neoment-room--skip-anchor)
      (point))))

(defun neoment-room--goto-end (&optional mark)
  "Move point to the end of the current buffer, the mark at MARK if non-nil.
The point of every window showing the buffer moves too."
  (when mark (push-mark mark t))
  (goto-char (point-max))
  (dolist (window (get-buffer-window-list nil nil t))
    (set-window-point window (point-max))))

(defun neoment-room-show-live (room-id)
  "Show the live timeline in the room buffer of ROOM-ID, point at the end.
The detached window of ROOM-ID is dropped, and the mark is set on the
message point was on when the window was opened, when it is shown.
A window still loading for ROOM-ID is not shown when it arrives.
Nothing else happens when the room has no window."
  (neoment-room--cancel-jump room-id)
  (when-let* ((room (neoment-has-room room-id))
              (segment (neoment-room-detached room)))
    (let ((origin (neoment-segment-origin segment)))
      (neoment-room--drop-window room)
      (if-let* ((buffer (neoment-room--find-buffer room-id)))
          (with-current-buffer buffer
            (neoment-room-render-buffer)
            (neoment-room--goto-end (neoment-room--origin-position origin)))
        (neoment-client-mark-room-changed room-id)))))

(defun neoment-room--context-failed (err &optional prefix)
  "Show that loading the window of an event failed with ERR.
With PREFIX, every error is shown after it.  Otherwise an event the
server will not show has its own message."
  (neoment-notify--error
   (cond
    (prefix (concat prefix (neoment-http-error-message err)))
    ((or (member (plist-get err :errcode) '("M_NOT_FOUND" "M_FORBIDDEN"))
         (and (null (plist-get err :errcode))
              (memql (plist-get err :status) '(403 404))))
     "The message could not be found or you cannot see it")
    (t (concat "Error loading the message: " (neoment-http-error-message err))))))

(defun neoment-room--thread-root-of (event)
  "Return the thread root id of EVENT when it is a thread reply, or nil."
  (let ((relates (neoment-events--get event 'content 'm.relates_to)))
    (and (consp relates)
         (equal (alist-get 'rel_type relates) "m.thread")
         (neoment-events--event-id-p (alist-get 'event_id relates))
         (alist-get 'event_id relates))))

(defun neoment-room--fetch-context (buffer event-id options)
  "Load the window of the room of BUFFER around EVENT-ID and show it.
OPTIONS is the plist of `neoment-room--goto-event-in'.  The answer is
ignored when the room stopped being tracked, BUFFER was killed or a
newer window was requested for the room meanwhile.  A failure leaves
BUFFER unchanged."
  (let* ((room (with-current-buffer buffer (neoment-room--buffer-room)))
         (room-id (neoment-room-id room))
         (generation (neoment-room-history-generation room))
         (jump (neoment-room--cancel-jump room-id)))
    (neoment-api-room-context
     room-id event-id neoment-room--context-limit
     (lambda (result)
       (when (and (eql generation (neoment-room-history-generation room))
                  (neoment-room-is-tracked room)
                  (eq (neoment-has-room room-id) room)
                  (buffer-live-p buffer)
                  (eql jump (gethash room-id neoment-room--jumps)))
         (with-current-buffer buffer
           (if-let* ((err (plist-get result :error)))
               (neoment-room--context-failed err (plist-get options :error-prefix))
             (neoment-room--apply-context room event-id (plist-get result :ok)
                                          options))))))))

(defun neoment-room--apply-context (room event-id data options)
  "Show DATA, the window of ROOM around EVENT-ID, in the current buffer.
OPTIONS is the plist of `neoment-room--goto-event-in'.  A thread reply
opens its thread instead, applying nothing, when OPTIONS allow it.
Otherwise the events are applied as history, any older window is
dropped and the new one is shown, unless it joined the live timeline."
  (let* ((event (alist-get 'event data))
         (root (and (consp event) (plist-get options :threads)
                    (neoment-room--thread-root-of event))))
    (cond
     ((not (consp event))
      (neoment-room--context-failed (list :error "No event in the answer")
                                    (plist-get options :error-prefix)))
     (root
      (neoment-room--goto-thread-reply (neoment-room-id room) root event-id
                                       (plist-get options :what)))
     (t
      (let* ((old (neoment-room-detached room))
             (end (alist-get 'end data))
             (segment (neoment-segment--create
                       :anchor event-id
                       :origin (if old (neoment-segment-origin old)
                                 (plist-get options :origin))
                       :back-token (or (alist-get 'start data) 'end)
                       :forward-token end))
             ;; Newest first, as a /messages page backwards.
             (chunk (append (reverse (alist-get 'events_after data))
                            (list event)
                            (alist-get 'events_before data)))
             (ids (neoment-events-timeline-ids chunk)))
        (neoment-room--drop-window room)
        (let ((live (neoment-room--live-ids room segment ids)))
          (let ((neoment-events--segment segment))
            (neoment-events-handle-history-page
             room `((chunk . ,chunk) (state . ,(alist-get 'state data)))))
          (unless (neoment-room--note-page room ids segment live (null end))
            (setf (neoment-room-detached room) segment)))
        (neoment-room--render-current)
        (let ((changed (or old (neoment-room-detached room))))
          (funcall (plist-get options :place) changed
                   (and changed
                        (neoment-room--origin-position (neoment-segment-origin segment))))))))))

(defun neoment-room--paginate (room segment dir &optional callback)
  "Load the next page of the window SEGMENT of ROOM in DIR, \"b\" or \"f\".
A backward page is added above the window and a forward page below it;
a forward page that reaches the live end joins the live timeline.  The
room buffer is rendered once the page is applied, and CALLBACK, if
non-nil, is called with no arguments then."
  (let ((back (equal dir "b")))
    (cond
     ((neoment-segment-loading segment)
      (neoment-notify--message "Already loading"))
     ((and back (eq (neoment-segment-back-token segment) 'end))
      (neoment-notify--message "No more messages to load"))
     (t
      (setf (neoment-segment-loading segment) (if back 'back 'forward))
      (neoment-notify--message (if back "Loading more messages..."
                                 "Loading newer messages..."))
      (neoment-room--paginate-request room segment dir callback)))))

(defun neoment-room--paginate-request (room segment dir callback)
  "Request the next page of the window SEGMENT of ROOM in DIR.
See `neoment-room--paginate' for CALLBACK.  A page that arrives once
SEGMENT is not the window of ROOM any more is ignored."
  (let* ((back (equal dir "b"))
         (token (if back (neoment-segment-back-token segment)
                  (neoment-segment-forward-token segment)))
         (generation (neoment-room-history-generation room))
         (room-id (neoment-room-id room)))
    (neoment-api-request
     'get (neoment-api-room-path room-id "messages")
     :query `((limit . "20") (dir . ,dir) (from . ,token))
     :callback
     (lambda (result)
       (when (and (eql generation (neoment-room-history-generation room))
                  (eq (neoment-room-detached room) segment))
         (let* ((err (plist-get result :error))
                (data (plist-get result :ok))
                (chunk (seq-filter #'consp (alist-get 'chunk data)))
                (end (alist-get 'end data)))
           (cond
            (err
             (setf (neoment-segment-loading segment) nil)
             (neoment-notify--error
              (concat (if back "Error loading more messages: "
                        "Error loading newer messages: ")
                      (neoment-http-error-message err))))
            ;; An empty page with a new token: the next one.
            ((and (null chunk) end (not (equal end token)))
             (if back
                 (setf (neoment-segment-back-token segment) end)
               (setf (neoment-segment-forward-token segment) end))
             (neoment-room--paginate-request room segment dir callback))
            (t
             (setf (neoment-segment-loading segment) nil)
             (if back
                 (setf (neoment-segment-back-token segment) (or end 'end))
               (when end (setf (neoment-segment-forward-token segment) end)))
             (let* ((ids (neoment-events-timeline-ids chunk))
                    (live (neoment-room--live-ids room segment ids)))
               (let ((neoment-events--segment segment))
                 (neoment-events-handle-history-page room data))
               (neoment-room--note-page room ids segment live
                                        (and (not back)
                                             (or (null end) (equal end token)))))
             (neoment-notify--message "Messages loaded")
             (when-let* ((buffer (neoment-room--find-buffer room-id)))
               (with-current-buffer buffer
                 (neoment-room-render-buffer)))
             (when callback (funcall callback))))))))))

(defun neoment-room-load-newer ()
  "Load newer messages of the older messages the room buffer shows.
Once they reach the latest messages, the room buffer shows the latest
messages again.  Where the room buffer shows the latest messages, and
in a thread buffer, move point to the end of the buffer instead."
  (interactive nil neoment-room-mode)
  (if (neoment-room--detached-p)
      (let ((room (neoment-get-room neoment--room-id)))
        (neoment-room--paginate room (neoment-room-detached room) "f"))
    (call-interactively #'end-of-buffer)))

(defun neoment-room-goto-live ()
  "Show the latest messages in the room buffer, point at the end.
When the room buffer shows older messages, they are forgotten and the
mark is set on the message point was on before they were shown, so
\\[universal-argument] \\[set-mark-command] goes back there.  Otherwise
only move point to the end of the buffer.  Older messages still loading
are not shown when they arrive."
  (interactive nil neoment-room-mode)
  (neoment-room--ensure-room-buffer)
  (neoment-room--cancel-jump neoment--room-id)
  (if (neoment-room--detached-p)
      (neoment-room-show-live neoment--room-id)
    (neoment-room--goto-end)))

;;;; Going to an event

(defun neoment-room--place-at-event (event-id ts what mark)
  "Move point to the shown message EVENT-ID, else the nearest to TS.
See `neoment-room--goto-nearest-message'; a shown state notice is
moved to too.  The mark is set at MARK, or where point was when nil.
Show `Found WHAT' when point moved."
  (let ((pos (neoment-room--shown-message-position event-id)))
    (when (if pos
              (progn (neoment-room--move-to pos mark) t)
            (neoment-room--goto-nearest-message event-id ts mark))
      (neoment-notify--message (format "Found %s" what)))))

(defun neoment-room--goto-event-in (buffer event-id options)
  "Move point to EVENT-ID in the room BUFFER, made current.
OPTIONS is a plist:
  :what         names the event in messages.
  :place        function called in BUFFER once the event's messages are
                shown, with VIEW-CHANGED, non-nil when BUFFER switched
                between the live timeline and a window, and MARK, where
                the mark goes in that case, or nil.
  :origin       key of the message the jump started from, kept as the
                window's origin.
  :threads      non-nil to go to a thread reply in its thread buffer.
  :error-prefix see `neoment-room--context-failed'.
A shown event is moved to at once.  An event the room holds but does
not show here is placed in the timeline that holds it.  Either way, a
window still loading for an earlier jump is not shown when it arrives.
Any other event is loaded with its window, see
`neoment-room--fetch-context'."
  (set-buffer buffer)
  (let* ((room (neoment-room--buffer-room))
         (segment (neoment-room-detached room))
         (message (neoment-room-find-message room event-id))
         (raw (gethash event-id (neoment-room-events room)))
         (root (and message (plist-get options :threads)
                    (neoment-message-thread-root-id message)))
         (place (plist-get options :place)))
    ;; A local answer supersedes a pending one; a new request does too.
    (neoment-room--cancel-jump (neoment-room-id room))
    (cond
     ((neoment-room--shown-message-position event-id)
      (funcall place nil nil))
     (root
      (neoment-room--goto-thread-reply (neoment-room-id room) root event-id
                                       (plist-get options :what)))
     ;; Held by the room, yet not shown: a reaction, a hidden message,
     ;; or a message of the live timeline while a window is shown.
     ((and (or message raw)
           (not (and message (neoment-message-thread-only message)))
           (not (neoment-room--thread-only-p room event-id)))
      (if (and segment (not (gethash event-id (neoment-segment-ids segment))))
          (let ((origin (neoment-segment-origin segment)))
            (neoment-room--drop-window room)
            (neoment-room--render-current)
            (funcall place t (neoment-room--origin-position origin)))
        (funcall place nil nil)))
     (t (neoment-room--fetch-context buffer event-id options)))))

(cl-defun neoment-room--goto-event (room-id event-id &key what message)
  "Go to the event EVENT-ID of the joined room ROOM-ID.
WHAT names the event in messages, and defaults to \"message\".
MESSAGE, when the caller has it, is the event's message: one from an
ignored user is refused, and a thread reply opens in its thread buffer.
Otherwise the room buffer is selected, opened when needed (see
`neoment-room--show-room-buffer'), and point moves to the event, whose
window is loaded when the room buffer does not show it (see
`neoment-room--goto-event-in')."
  (let ((what (or what "message")))
    (cond
     ((and message (neoment-user-ignored-p (neoment-message-sender message)))
      (neoment-notify--error (format "The %s is from an ignored user" what)))
     ((and message (neoment-message-thread-root-id message))
      (neoment-room--goto-thread-reply
       room-id (neoment-message-thread-root-id message) event-id what))
     (t
      (neoment-room--show-room-buffer
       room-id
       (lambda (buffer)
         (let ((origin (and (not (neoment-room--detached-p))
                            (get-text-property (line-beginning-position)
                                               'neoment-message))))
           (neoment-room--goto-event-in
            buffer event-id
            (list :what what :origin origin :threads t
                  :place (lambda (_changed mark)
                           (neoment-room--place-at-event
                            event-id (neoment-room-event-timestamp
                                      (neoment-room--buffer-room) event-id)
                            what mark))))))
       what)))))

(defun neoment-room--when-room-exists (room-id function)
  "Call FUNCTION once the joined room ROOM-ID exists in the client.
At once when it does, else after the sync that adds it."
  (if (neoment-has-room room-id)
      (funcall function)
    (let ((client neoment--client)
          (hook nil))
      (setq hook (lambda (_rooms)
                   (cond
                    ((not (eq client neoment--client))
                     (remove-hook 'neoment-sync-after-functions hook))
                    ((neoment-has-room room-id)
                     (remove-hook 'neoment-sync-after-functions hook)
                     (funcall function)))))
      (add-hook 'neoment-sync-after-functions hook))))

(defun neoment-room--open-or-goto (room-id event-id)
  "Go to EVENT-ID of the joined room ROOM-ID, or open it without EVENT-ID.
For callbacks of server replies: nothing opens while the minibuffer is
busy, see `neoment-rooms-open-room-when-free'."
  (cond
   ((active-minibuffer-window)
    (neoment-rooms-open-room-when-free room-id))
   (event-id (neoment-room--goto-event room-id event-id))
   (t (neoment-rooms-open-room room-id))))

(defun neoment-room-join-and-goto (target event-id via)
  "Offer to join the room TARGET, then go to its event EVENT-ID.
TARGET is a room id or alias.  The join goes through the servers VIA;
once the room exists, point moves to EVENT-ID in its buffer, or, when
EVENT-ID is nil, the room opens.  Join errors are shown as when joining
a room by id."
  (when (eq (car (read-multiple-choice "Do you want to join this room?"
                                       '((?j "Join") (?c "Cancel"))))
            ?j)
    (neoment-api-join
     target via
     (lambda (result)
       (let ((err (plist-get result :error)))
         (cond
          ((null err)
           (neoment-notify--message (concat "Successfully joined room " target))
           (let ((room-id (or (plist-get result :ok) target)))
             (neoment-room--when-room-exists
              room-id (lambda () (neoment-room--open-or-goto room-id event-id)))))
          ((equal (plist-get err :errcode) "M_FORBIDDEN")
           (neoment-room--offer-knock target err via))
          (t (neoment-room--join-failed target err))))))))

(defun neoment-room-goto-event (room-id event-id &optional via)
  "Go to the event EVENT-ID of the room ROOM-ID, in its room buffer.
The room buffer is opened or selected.  An event it shows is moved to
at once; a thread reply opens in its thread buffer; any other event is
loaded with the messages around it, which the room buffer then shows
instead of the latest messages (\\<neoment-room-mode-map>\\[neoment-room-goto-live] goes back).
When the user is not in ROOM-ID, offer to join it through the servers
VIA first."
  (if (neoment-has-room room-id)
      (neoment-room--goto-event room-id event-id)
    (neoment-room-join-and-goto room-id event-id via)))

;;;; Thread history

(defun neoment-room--unsupported-endpoint-p (err)
  "Return non-nil when ERR says the server does not have the endpoint.
That is the errcode `M_UNRECOGNIZED' with any status, or the status 404
or 405 without an errcode.  A 404 `M_NOT_FOUND' is not one: it is how a
server reports an event it will not show."
  (or (equal (plist-get err :errcode) "M_UNRECOGNIZED")
      (and (memql (plist-get err :status) '(404 405))
           (null (plist-get err :errcode)))))

(defun neoment-room--thread-entry (room root-id)
  "Return the thread history entry of ROOM's thread ROOT-ID, or nil.
See the `thread-batches' slot of `neoment-room'."
  (gethash root-id (neoment-room-thread-batches room)))

(defun neoment-room--update-thread-entry (batches root-id &rest props)
  "Set PROPS, a plist, in the entry of ROOT-ID in the table BATCHES."
  (let ((entry (copy-sequence (gethash root-id batches))))
    (while props
      (setq entry (plist-put entry (pop props) (pop props))))
    (puthash root-id entry batches)))

(defun neoment-room--thread-request-room (client room-id batches)
  "Return the joined room ROOM-ID when a thread response may still apply.
CLIENT and BATCHES are the client and the room's `thread-batches' table
when the request was sent.  Return nil when the client changed, or the
room is gone, untracked or had its messages cleared since."
  (when-let* (((eq client neoment--client))
              (room (neoment-has-room room-id))
              ((neoment-room-is-tracked room))
              ((eq batches (neoment-room-thread-batches room))))
    room))

(defun neoment-room--thread-error (batches root-id err)
  "Record in BATCHES that a request of the thread ROOT-ID failed with ERR.
An endpoint the server does not have marks the thread unsupported,
which is said once per thread; other errors mark it failed and are
shown."
  (if (neoment-room--unsupported-endpoint-p err)
      (progn
        (unless (plist-get (gethash root-id batches) :unsupported)
          (neoment-notify--message "This server does not support thread history" 'warn))
        (neoment-room--update-thread-entry batches root-id :unsupported t))
    (neoment-notify--error
     (concat "Error loading the thread: " (neoment-http-error-message err)))
    (neoment-room--update-thread-entry batches root-id :failed t)))

(defun neoment-room--apply-thread-events (room events)
  "Apply EVENTS, loaded only for a thread, to ROOM as thread-only history."
  (let ((neoment-events--thread-page t))
    (neoment-events-handle-multiple room events t)))

(defun neoment-room--fetch-thread (room root-id callback)
  "Load the next page of the replies of ROOM's thread ROOT-ID.
The first page is loaded when the thread has no `next_batch' token yet.
The replies are stored as thread-only history, the token (or `end' when
there is none) is remembered, and the buffers of ROOM re-render.
CALLBACK, if non-nil, is then called with (:ok DATA) or (:error ERR);
errors are shown here, see `neoment-room--thread-error'.  A response
that arrives after the client changed, or after ROOM was untracked or
its messages cleared, changes nothing, shows nothing and does not call
CALLBACK."
  (let* ((client neoment--client)
         (room-id (neoment-room-id room))
         (batches (neoment-room-thread-batches room))
         (next (plist-get (gethash root-id batches) :next)))
    (neoment-room--update-thread-entry batches root-id :loading t)
    (neoment-api-thread-replies
     room-id root-id (and (stringp next) next)
     (lambda (result)
       (when-let* ((room (neoment-room--thread-request-room client room-id batches)))
         (neoment-room--update-thread-entry batches root-id :loading nil)
         (if-let* ((err (plist-get result :error)))
             (neoment-room--thread-error batches root-id err)
           (let* ((data (plist-get result :ok))
                  (token (alist-get 'next_batch data))
                  (chunk (alist-get 'chunk data)))
             (neoment-room--update-thread-entry
              batches root-id :failed nil
              :next (if (and (stringp token) (not (string-empty-p token))) token 'end))
             (neoment-room--apply-thread-events room (and (listp chunk) chunk))))
         (neoment-room-refresh room-id)
         (when callback (funcall callback result)))))))

(defun neoment-room--fetch-thread-root (room root-id root-event callback)
  "Store the root ROOT-ID of a thread of ROOM as a thread-only message.
ROOT-EVENT, the root event of a thread list entry, is stored at once
when non-nil; otherwise the event is fetched.  CALLBACK, if non-nil, is
called with no arguments once the root is stored or its request failed
\(the error is shown).  A response that arrives after the client
changed, or after ROOM was untracked or its messages cleared, changes
nothing, shows nothing and does not call CALLBACK."
  (if root-event
      (progn
        (neoment-room--apply-thread-events room (list root-event))
        (when callback (funcall callback)))
    (let ((client neoment--client)
          (room-id (neoment-room-id room))
          (batches (neoment-room-thread-batches room)))
      (neoment-room--update-thread-entry batches root-id :root-loading t)
      (neoment-api-request
       'get (neoment-api-room-path room-id "event" root-id)
       :callback
       (lambda (result)
         (when-let* ((room (neoment-room--thread-request-room client room-id batches)))
           (neoment-room--update-thread-entry batches root-id :root-loading nil)
           (let ((data (plist-get result :ok)))
             (cond
              ((plist-get result :error)
               (neoment-room--thread-error batches root-id (plist-get result :error)))
              ((consp data)
               (neoment-room--apply-thread-events room (list data)))))
           (neoment-room-refresh room-id)
           (when callback (funcall callback))))))))

(defun neoment-room--load-thread (room-id root-id root-event on-ready)
  "Load what the thread buffer of ROOM-ID's thread ROOT-ID needs.
The root is stored when it is not loaded: ROOT-EVENT when non-nil,
else the fetched event.  The first page of replies is loaded when the
thread has no history entry yet.  ON-READY, if non-nil, is called with
no arguments once both have finished, or at once when neither was
needed.  An untracked room is tracked first, as its thread buffer
needs its messages."
  (let ((room (neoment-get-room room-id)))
    (unless (neoment-room-is-tracked room)
      (neoment-room-set-tracked room t))
    (let* ((need-root (not (neoment-room-get-message room root-id)))
           (need-page (not (neoment-room--thread-entry room root-id)))
           (pending (+ (if need-root 1 0) (if need-page 1 0)))
           (done (lambda (&rest _)
                   (when (and (zerop (cl-decf pending)) on-ready)
                     (funcall on-ready)))))
      (if (zerop pending)
          (when on-ready (funcall on-ready))
        ;; The entry exists before any answer, so that a request
        ;; answered at once does not see the thread as unloaded.
        (when need-page
          (neoment-room--update-thread-entry
           (neoment-room-thread-batches room) root-id :loading t))
        (when need-root
          (neoment-room--fetch-thread-root room root-id root-event done))
        (when need-page
          (neoment-room--fetch-thread room root-id done))))))

(defun neoment-room--load-more-thread (room root-id buffer)
  "Load the next page of ROOM's thread ROOT-ID, showing progress.
BUFFER, the thread buffer, is rendered once the page is stored."
  (let ((entry (neoment-room--thread-entry room root-id)))
    (cond
     ((plist-get entry :loading)
      (neoment-notify--message "Already loading"))
     ((eq (plist-get entry :next) 'end)
      (neoment-notify--message "No more replies to load"))
     (t
      (neoment-notify--message "Loading more replies...")
      (neoment-room--fetch-thread
       room root-id
       (lambda (result)
         (unless (plist-get result :error)
           (neoment-notify--message "Replies loaded"))
         (when (buffer-live-p buffer)
           (with-current-buffer buffer (neoment-room-render-buffer)))))))))

;;;; Opening

(defun neoment-room--fetch-members (room-id)
  "Fetch the joined members of ROOM-ID and re-render its buffers."
  (let ((started (neoment--now-ms)))
    (neoment-api-request
     'get (neoment-api-room-path room-id "joined_members")
     :callback
     (lambda (result)
       (let ((room (neoment-has-room room-id)))
         (when (and room (plist-get result :ok))
           (dolist (pair (alist-get 'joined (plist-get result :ok)))
             (let* ((user (symbol-name (car pair)))
                    (name (alist-get 'display_name (cdr pair)))
                    (names (neoment-room-member-names room))
                    (old (gethash user names)))
               ;; Whoever left meanwhile must not get room keys.
               (unless (neoment-room-membership-changed-since-p room user started)
                 (puthash user t (neoment-room-members room)))
               ;; The response is current for the room: it replaces any
               ;; name, history ones included, but not one from a live
               ;; event that arrived while the request was in flight.
               (unless (and old (> (or (cdr old) 0) started))
                 (puthash user (cons (and (stringp name) name) 0) names))))
           (neoment-crypto-track-rooms (list room-id))
           (neoment-room-refresh room-id)))))))

(defun neoment-room--fetch-power-levels (room-id)
  "Fetch the power levels and creators of ROOM-ID when they are unknown.
Each is fetched on its own: the creators when no `m.room.create' was
seen yet, and the power levels when they are unknown.  A `404' for the
power levels records empty power levels, whose `:state-default' is 0,
as the room has no power-levels event; other errors leave them
unknown, silently.  Data arriving after a sync already set them is
dropped.  The buffers of ROOM-ID re-render once they are known.  The
power levels are fetched by `neoment-moderation-fetch-power-levels'."
  (let ((room (neoment-has-room room-id)))
    (when (and room (not (neoment-room-creators-known room)))
      ;; The creators include the create event's sender, so ask for the
      ;; whole event.  A server that ignores `format' returns the
      ;; content alone, which then gives the additional creators only.
      (neoment-api-request
       'get (neoment-api-room-path room-id "state" "m.room.create" "")
       :query '((format . "event"))
       :callback
       (lambda (result)
         (let* ((room (neoment-has-room room-id))
                (data (plist-get result :ok))
                (event (if (assq 'content data) data `((content . ,data)))))
           (when (and room (consp data)
                      (not (neoment-room-creators-known room)))
             (let ((changed (neoment-events-apply-fetched-create room event)))
               (when (plist-get changed :type-changed)
                 (neoment-rooms-schedule-refresh))
               (when (or (plist-get changed :creators-changed)
                         (plist-get changed :predecessor-changed))
                 (neoment-room-refresh room-id))))))))
    (when room
      (neoment-moderation-fetch-power-levels
       room-id (lambda () (neoment-room-refresh room-id))))))

(defun neoment-room--setup-buffer (buffer room-id &optional thread-root-id initial)
  "Prepare BUFFER for ROOM-ID (or its THREAD-ROOT-ID) with INITIAL text."
  (with-current-buffer buffer
    (neoment-room-mode)
    (setq neoment--room-id room-id
          neoment--thread-root-id thread-root-id)
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (or initial "Loading...")))))

(defun neoment-room-open (room-id &optional on-ready)
  "Show the buffer of ROOM-ID in the selected window, creating it.
ON-READY, if non-nil, is called with no arguments once the buffer shows
its messages: at once for an existing buffer, or for a new one of a
room already tracked (by one of its thread buffers) with a history
token, whose kept messages are shown without a request; else after the
first history page (not at all when that load fails)."
  (let ((existing (neoment-room--find-buffer room-id)))
    (if existing
        (progn
          (switch-to-buffer existing)
          (with-current-buffer existing (neoment-room-render-buffer))
          (neoment-room--fetch-power-levels room-id)
          (when on-ready (funcall on-ready))
          existing)
      (let ((buffer (generate-new-buffer (neoment-room-buffer-name room-id))))
        (neoment-room--setup-buffer buffer room-id)
        (switch-to-buffer buffer)
        (let ((room (neoment-get-room room-id)))
          (if (and (neoment-room-is-tracked room)
                   (neoment-room-prev-batch room))
              ;; Kept current by sync while a thread buffer tracked it.
              (progn
                (with-current-buffer buffer
                  (neoment-room-render-buffer)
                  (goto-char (point-max))
                  (when-let* ((window (get-buffer-window buffer)))
                    (set-window-point window (point-max))))
                (when on-ready (funcall on-ready)))
            (neoment-room-set-tracked room t)
            (neoment-room-load-more room-id buffer on-ready)))
        (neoment-room--fetch-members room-id)
        (neoment-room--fetch-power-levels room-id)
        (neoment-rooms-schedule-refresh)
        buffer))))

(defun neoment-room--next-buffer ()
  "Return the room buffer to show after quitting the current one, or nil.
Candidates are the live room buffers, not thread buffers, other than
the current buffer, most recently used first.  Return the most
recently used one that no other window of the selected frame shows,
or, when every one is shown, the most recently used of them."
  (let* ((current (current-buffer))
         (candidates
          (seq-filter (lambda (buffer)
                        (and (not (eq buffer current))
                             (eq (buffer-local-value 'major-mode buffer)
                                 'neoment-room-mode)
                             (null (buffer-local-value 'neoment--thread-root-id
                                                       buffer))))
                      (buffer-list))))
    (or (seq-find (lambda (buffer)
                    (not (get-buffer-window buffer (selected-frame))))
                  candidates)
        (car candidates))))

(defun neoment-room-quit ()
  "Kill the current room buffer and show another open room in its window.
The room shown is the most recently used open room buffer that no
other window of the selected frame shows, or, when every one is
shown, the most recently used of them.  When no other room buffer is open, or in
a thread buffer, Emacs chooses the buffer shown, as for any killed
buffer."
  (interactive)
  (let ((buffer (current-buffer)))
    (if neoment--thread-root-id
        (kill-buffer buffer)
      (let ((next (neoment-room--next-buffer))
            (window (selected-window)))
        (kill-buffer buffer)
        (when (and next
                   (not (buffer-live-p buffer))
                   (buffer-live-p next)
                   (window-live-p window))
          (select-window window)
          (neoment-room-open (buffer-local-value 'neoment--room-id next)))))))

(defun neoment-room-load-previous ()
  "Load more history in the current room.
In a thread buffer, load the next page of the thread's replies instead,
unless the server does not support thread history.  Where the room
buffer shows older messages, load the messages before them."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let* ((room (neoment-get-room neoment--room-id))
         (entry (and neoment--thread-root-id
                     (neoment-room--thread-entry room neoment--thread-root-id))))
    (cond
     ((and neoment--thread-root-id (not (plist-get entry :unsupported)))
      (neoment-room--load-more-thread room neoment--thread-root-id (current-buffer)))
     ((neoment-room--detached-p)
      (neoment-room--paginate room (neoment-room-detached room) "b"))
     (t (neoment-room-load-more neoment--room-id)))))

;;;; Message actions

(defvar-local neoment-preview--room nil
  "The room struct shown by a preview buffer, see `neoment-preview-mode'.
A preview room is not a joined room: it is never in the client's rooms.")

(defvar-local neoment-room--render-function #'neoment-room-render-buffer
  "Function re-rendering the current timeline buffer, keeping point.")

(defun neoment-room--buffer-room ()
  "Return the room struct shown by the current buffer, or nil.
That is the previewed room in a preview buffer, else the joined room
of `neoment--room-id'.  Unlike `neoment-get-room', never creates a
room: code shared by room and preview buffers uses this."
  (or neoment-preview--room
      (and neoment--room-id (neoment-has-room neoment--room-id))))

(defun neoment-room--render-current ()
  "Re-render the current room or preview buffer, keeping point."
  (funcall neoment-room--render-function))

(defun neoment-room-message-at-point (&optional silent)
  "Return the message owning the current line.
Show `No message under the cursor' and return nil when there is none,
unless SILENT.  A local echo is not a message of the room yet: say so."
  (let* ((key (get-text-property (line-beginning-position) 'neoment-message))
         (room (neoment-room--buffer-room))
         (message (and key room (neoment-room-get-message room key))))
    (or message
        (progn (unless silent
                 (neoment-notify--message
                  (if (neoment-room--echo-at-point)
                      "This message is not in the room yet"
                    "No message under the cursor")))
               nil))))

(defun neoment-room--echo-at-point ()
  "Return the local echo owning the current line, or nil."
  (when-let* ((key (get-text-property (line-beginning-position) 'neoment-message)))
    (neoment-echo-find key)))

(defun neoment-room--move-message (direction)
  "Move to the header of the next message in DIRECTION (1 or -1)."
  (let ((current (get-text-property (line-beginning-position) 'neoment-message))
        (target nil))
    (save-excursion
      (forward-line 0)
      (while (and (not target)
                  (let ((before (point)))
                    (and (zerop (forward-line direction)) (bolp) (/= before (point)))))
        (let ((props (text-properties-at (point))))
          (when (and (plist-get props 'neoment-header)
                     (not (plist-get props 'neoment-state))
                     (not (and (> direction 0)
                               (equal (plist-get props 'neoment-message) current))))
            (setq target (point))))))
    (if target
        (progn (goto-char target) (neoment-room--skip-anchor))
      (neoment-notify--message "No more messages in this direction"))))

(defun neoment-room-next-message ()
  "Move to the header of the next message."
  (interactive)
  (neoment-room--move-message 1))

(defun neoment-room-previous-message ()
  "Move to the header of the previous message."
  (interactive)
  (neoment-room--move-message -1))

(declare-function neoment-compose-open "neoment-compose")

(defun neoment-room--ensure-room-buffer ()
  "Signal a user error unless the current buffer is a room buffer.
A room buffer is a `neoment-room-mode' buffer with a room id; preview
buffers are not, so commands writing to a room stop here."
  (unless (and (eq major-mode 'neoment-room-mode) neoment--room-id)
    (user-error "Not in a room buffer")))

(defconst neoment-room--no-sticker-permission-message
  "You do not have permission to send stickers in this room"
  "Error shown where the user cannot send stickers.")

(defconst neoment-room--no-permission-messages
  '(("m.sticker" . neoment-room--no-sticker-permission-message))
  "Event type -> variable holding the error shown without permission.
A type not listed uses `neoment-no-post-permission-message'.")

(defun neoment-room--ensure-can-post (room-id &optional event-type plain-file)
  "Return non-nil when the user may send EVENT-TYPE events in ROOM-ID.
EVENT-TYPE defaults to `m.room.message'.  Otherwise show the error of
EVENT-TYPE in `neoment-room--no-permission-messages' and return nil.  A
room known to be encrypted is refused too when `neoment-encrypt-refusal'
does, PLAIN-FILE saying that a file that is not encrypted is sent; one
of unknown encryption is checked when the event is sent."
  (let* ((type (or event-type "m.room.message"))
         (room (neoment-has-room room-id))
         (refusal (neoment-encrypt-refusal room plain-file)))
    (cond
     ((not (neoment-room-can-send-p room type))
      (neoment-notify--error
       (symbol-value
        (alist-get type neoment-room--no-permission-messages
                   'neoment-no-post-permission-message nil #'equal)))
      nil)
     (refusal
      (neoment-notify--error refusal)
      nil)
     (t t))))

(defun neoment-room-compose ()
  "Write a new message (to the thread, in a thread buffer)."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (when (neoment-room--ensure-can-post neoment--room-id)
    (require 'neoment-compose)
    (neoment-compose-open neoment--room-id
                          :thread-root-id neoment--thread-root-id)))

(declare-function neoment-compose-send-sticker "neoment-compose")
(declare-function neoment-media-image-file "neoment-media" (mxc callback))

(defun neoment-room-send-sticker (&optional reply)
  "Send a sticker from your image packs (to the thread, in a thread buffer).
The sticker is read by its shortcode, with the pack name shown beside
it.  With a prefix argument REPLY, the sticker replies to the message
under the cursor.  When `neoment-sticker-preview' is non-nil, the
sticker is shown and confirmed before it is sent."
  (interactive "P")
  (neoment-room--ensure-room-buffer)
  (let ((room-id neoment--room-id)
        (thread-root-id neoment--thread-root-id)
        (buffer (current-buffer))
        (client neoment--client))
    (when (neoment-room--ensure-can-post room-id "m.sticker")
      (let ((message (and reply (neoment-room-message-at-point))))
        (when (or (not reply) message)
          (neoment-image-packs-ensure-rooms
           (neoment-image-packs-rooms-to-fetch room-id)
           (lambda ()
             ;; This may be an HTTP callback, which must not prompt.
             (neoment-room--prompt-in
              buffer client
              (lambda ()
                (neoment-room--choose-sticker
                 room-id thread-root-id
                 (and message (neoment-message-effective-id message))
                 (and message (neoment-message-sender message))))))))))))

(defun neoment-room--prompt-in (buffer client function)
  "Call FUNCTION, which prompts, in BUFFER from the command loop.
Nothing happens when, by then, BUFFER is dead or the client is not
CLIENT.  See `neoment-moderation--prompt-later' for quitting and
errors."
  (neoment-moderation--prompt-later
   (lambda ()
     (when (and (buffer-live-p buffer) (eq client neoment--client))
       (with-current-buffer buffer
         (funcall function))))))

(defun neoment-room--choose-sticker (room-id thread-root-id reply-to reply-sender)
  "Read a sticker of ROOM-ID and send it.
THREAD-ROOT-ID and REPLY-TO give its relation, and REPLY-SENDER is the
sender of REPLY-TO."
  (let ((candidates (neoment-image-packs-stickers room-id)))
    (if (null candidates)
        (neoment-notify--message "No stickers in your image packs")
      (let* ((label (completing-read
                     "Sticker: " (neoment-image-packs-completion-table candidates)
                     nil t))
             (sticker (cdr (assoc label candidates))))
        (when sticker
          (let ((send (lambda ()
                        (require 'neoment-compose)
                        (neoment-compose-send-sticker
                         room-id sticker
                         :thread-root-id thread-root-id :reply-to reply-to
                         :reply-sender reply-sender))))
            (if neoment-sticker-preview
                (neoment-room--preview-sticker label sticker send)
              (funcall send))))))))

(defun neoment-room--preview-sticker (label sticker send)
  "Show the sticker STICKER named LABEL and call SEND if confirmed.
The image is shown in the prompt when it can be downloaded and
displayed, else only LABEL."
  (require 'neoment-media)
  (let ((buffer (current-buffer))
        (client neoment--client))
    (neoment-media-image-file
     (plist-get sticker :url)
     (lambda (result)
       ;; An HTTP callback, which must not prompt.
       (neoment-room--prompt-in
        buffer client
        (lambda ()
          (let* ((path (plist-get result :ok))
                 (image (and path (display-images-p)
                             (ignore-errors
                               (create-image path nil nil :max-height 128
                                             :max-width 256))))
                 (prompt (if image
                             (concat (propertize " " 'display image) "\n"
                                     "Send sticker " label "? ")
                           (concat "Send sticker " label "? "))))
            (when (y-or-n-p prompt)
              (funcall send)))))))))

(defun neoment-room-reply ()
  "Reply to the message under the cursor."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point)))
    (when (and message (neoment-room--ensure-can-post neoment--room-id))
      (require 'neoment-compose)
      (neoment-compose-open neoment--room-id
                            :thread-root-id neoment--thread-root-id
                            :relation (list :type 'reply :message message)))))

(defun neoment-room-edit ()
  "Edit the message under the cursor, which must be the user's own."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let* ((message (neoment-room-message-at-point))
         (attachment (and message (neoment-room--compose-attachment
                                   (neoment-message-attachment message)
                                   (neoment-message-content message)))))
    (when message
      (cond
       ((not (equal (neoment-message-sender message) (neoment-user-id)))
        (neoment-notify--error "You can only edit your own messages"))
       ((when-let* ((refusal (neoment-encrypt-edit-refusal
                              (neoment-has-room neoment--room-id) message)))
          (neoment-notify--error refusal)
          t))
       ;; Compose cannot send a `geo_uri', so an edit would turn the
       ;; location into text.
       ((eq (plist-get (neoment-message-attachment message) :type) 'location)
        (neoment-notify--error "Location messages cannot be edited"))
       ;; A replacement must have the type of the event it replaces, and
       ;; compose only sends `m.room.message'.
       ((neoment-message-is-sticker message)
        (neoment-notify--error "Stickers cannot be edited"))
       ;; Compose would send the question as a plain message.
       ((neoment-message-poll message)
        (neoment-notify--error "Polls cannot be edited"))
       ((neoment-room--ensure-can-post neoment--room-id nil
                                       (neoment-encrypt-plain-attachment-p attachment))
        (require 'neoment-compose)
        (neoment-compose-open neoment--room-id
                              :thread-root-id neoment--thread-root-id
                              :relation (list :type 'replace :message message)
                              :attachment attachment))))))

(declare-function neoment-compose-send-echo "neoment-compose")

(defun neoment-room--unsent-at-point ()
  "Return the local echo under the cursor when its message was not sent.
Otherwise show why there is none and return nil."
  (let ((echo (neoment-room--echo-at-point)))
    (cond
     ((null echo)
      (neoment-notify--message "No unsent message under the cursor")
      nil)
     ((not (eq (neoment-echo-state echo) 'failed))
      (neoment-notify--message "This message is already being sent")
      nil)
     (t echo))))

(defun neoment-room-send-again ()
  "Send the message under the cursor again, after it failed to send."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((echo (neoment-room--unsent-at-point)))
    (when (and echo (neoment-room--ensure-can-post
                     neoment--room-id nil
                     (neoment-encrypt-plain-file-p "m.room.message"
                                                   (neoment-echo-content echo))))
      (require 'neoment-compose)
      (neoment-compose-send-echo echo))))

(defun neoment-room-discard-unsent ()
  "Discard the message under the cursor, after it failed to send.
Its text, as written, goes to the kill ring."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (when-let* ((echo (neoment-room--unsent-at-point)))
    (neoment-echo-remove echo)
    (kill-new (alist-get 'body (neoment-echo-content echo)))
    (neoment-client-mark-room-changed neoment--room-id)
    (neoment-notify--message "Message discarded; its text is in the kill ring")))

(defun neoment-room-open-thread-buffer (room-id root-id &optional root-event on-ready)
  "Show the thread ROOT-ID of ROOM-ID in a window to the right.
Return the thread buffer.  The thread's history is loaded as by
`neoment-room--load-thread': the root when it is not loaded (ROOT-EVENT,
the root event of a thread list entry, when non-nil, else fetched), and
the first page of replies when no page of the thread was loaded.
ON-READY, if non-nil, is called with no arguments once both have
finished, or at once when neither was needed."
  (let ((existing (neoment-room--find-buffer room-id root-id))
        (buffer nil))
    (if (and existing (get-buffer-window existing))
        (progn (select-window (get-buffer-window existing))
               (setq buffer existing))
      (let* ((root (neoment-room-get-message (neoment-get-room room-id) root-id))
             (sender (if root
                         (neoment-message-sender root)
                       (and (consp root-event) (alist-get 'sender root-event)))))
        (setq buffer (or existing
                         (generate-new-buffer
                          (neoment-room-thread-buffer-name
                           room-id (neoment-display-name
                                    (and (stringp sender) sender) room-id)))))
        (unless existing
          (neoment-room--setup-buffer
           buffer room-id root-id
           "Loading thread..."))
        (let ((window (display-buffer buffer '((display-buffer-in-direction)
                                               (direction . right)
                                               (window-width . 50)))))
          (when window (select-window window)))
        ;; The room buffer too: it no longer shows the thread's echoes.
        (neoment-room-refresh room-id)))
    (neoment-room--load-thread room-id root-id root-event on-ready)
    buffer))

(defun neoment-room-open-thread ()
  "Open the thread of the message under the cursor, or start one on it."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point)))
    (when message
      (let ((root-id (if (and (neoment-message-thread-replies-count message)
                              (> (neoment-message-thread-replies-count message) 0))
                         (neoment-message-effective-id message)
                       (neoment-message-thread-root-id message))))
        (cond
         (root-id (neoment-room-open-thread-buffer neoment--room-id root-id))
         ((neoment-room--ensure-can-post neoment--room-id)
          (require 'neoment-compose)
          (neoment-compose-open neoment--room-id
                                :thread-root-id (neoment-message-effective-id message))))))))

(declare-function neoment-emoji-list "neoment-emoji")

(defun neoment-room-react (message key)
  "Toggle the reaction KEY of the user on MESSAGE in the current room."
  (let* ((room-id neoment--room-id)
         (user (neoment-user-id))
         (own (seq-find (lambda (entry) (equal (cdr entry) user))
                        (cdr (assoc key (neoment-message-reactions message)))))
         (refusal (neoment-encrypt-refusal (neoment-has-room room-id))))
    (cond
     ((and own (not (neoment-room-can-send-p (neoment-has-room room-id)
                                             "m.room.redaction")))
      (neoment-notify--error
       "You do not have permission to remove reactions in this room"))
     (own
      (neoment-api-redact room-id (car own) nil
                          (lambda (result)
                            (if (plist-get result :error)
                                (neoment-notify--error
                                 (concat "Error removing reaction: "
                                         (neoment-http-error-message (plist-get result :error))))
                              (neoment-room-refresh room-id)))))
     ((not (neoment-room-can-send-p (neoment-has-room room-id) "m.reaction"))
      (neoment-notify--error "You do not have permission to react in this room"))
     (refusal (neoment-notify--error refusal))
     (t
      (neoment-encrypt-send-event
       room-id "m.reaction"
       (let ((shortcode (and (neoment-events-mxc-p key)
                             (cdr (assoc key (neoment-message-reaction-shortcodes message))))))
         `((m.relates_to . ((rel_type . "m.annotation")
                            (event_id . ,(neoment-message-effective-id message))
                            (key . ,key)))
           ,@(and shortcode
                  `((shortcode . ,shortcode)
                    (com.beeper.reaction.shortcode . ,shortcode)))))
       (lambda (result)
         (if (plist-get result :error)
             (neoment-notify--error
              (concat "Error sending reaction: "
                      (neoment-http-error-message (plist-get result :error))))
           (neoment-room-refresh room-id))))))))

(defun neoment-room--ensure-can-react (message)
  "Return non-nil when the user may toggle a reaction on MESSAGE.
Otherwise show an error and return nil.  The user may when the room
allows `m.reaction' and `neoment-encrypt-refusal' does not refuse it, or
when MESSAGE has a reaction of the user, which the user may want to
remove."
  (let* ((user (neoment-user-id))
         (room (neoment-has-room neoment--room-id))
         (refusal (if (neoment-room-can-send-p room "m.reaction")
                      (neoment-encrypt-refusal room)
                    "You do not have permission to react in this room")))
    (or (null refusal)
        (seq-some (lambda (entry)
                    (seq-some (lambda (pair) (equal (cdr pair) user)) (cdr entry)))
                  (neoment-message-reactions message))
        (progn
          (neoment-notify--error refusal)
          nil))))

(defun neoment-room-toggle-reaction-at-point (&optional event)
  "Toggle the user's reaction with the key of the bubble under the cursor.
With a mouse EVENT, act on the bubble that was clicked."
  (interactive (list last-nonmenu-event))
  (neoment-room--ensure-room-buffer)
  (when (mouse-event-p event)
    (mouse-set-point event))
  (let ((reaction (get-text-property (point) 'neoment-reaction))
        (message (neoment-room-message-at-point)))
    (when (and reaction message)
      (neoment-room-react message (plist-get reaction :key)))))

(defun neoment-room-react-emoji ()
  "React to the message under the cursor with an emoji."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point)))
    (when (and message (neoment-room--ensure-can-react message))
      (require 'neoment-emoji)
      (let* ((table (neoment-emoji-list))
             (choice (completing-read "Select reaction: " table nil t))
             (emoji (cdr (assoc choice table))))
        (when emoji
          (neoment-room-react message emoji))))))

(defun neoment-room-react-text ()
  "React to the message under the cursor with free text."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point)))
    (when (and message (neoment-room--ensure-can-react message))
      (let ((text (read-string "Enter reaction: ")))
        (unless (string-empty-p text)
          (neoment-room-react message text))))))

(defun neoment-room-redact ()
  "Redact the message under the cursor."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point))
        (room-id neoment--room-id))
    (when (and message
               (let ((room (neoment-has-room room-id)))
                 (or (null room)
                     (neoment-moderation--allowed-p
                      (neoment-room-can-redact-p
                       room (neoment-message-sender message))))))
      (let ((reason (read-string "Redact message reason: ")))
        (neoment-api-redact room-id (neoment-message-effective-id message) reason
                            (lambda (result)
                              (if (plist-get result :error)
                                  (neoment-notify--error
                                   (concat "Error redacting message: "
                                           (neoment-http-error-message
                                            (plist-get result :error))))
                                (neoment-room-refresh room-id))))))))

;;;; Polls

(defun neoment-room--poll-at-point ()
  "Return the poll message under the cursor, or nil after saying why."
  (let ((message (neoment-room-message-at-point)))
    (cond
     ((null message) nil)
     ((null (neoment-message-poll message))
      (neoment-notify--message "No poll under the cursor")
      nil)
     (t message))))

(defun neoment-room--poll-label (index answer)
  "Return the completion label of the poll ANSWER at INDEX, from 0."
  (format "%d. %s" (1+ index) (cdr answer)))

(defun neoment-room--poll-chosen-ids (chosen labels answers)
  "Return the answer ids of the CHOSEN completion entries, without repeats.
LABELS is the alist (LABEL . ID) offered and ANSWERS the poll's
answers.  An entry is matched by its whole label, else by its number
`N.'.  An answer text holding the separator is split by
`completing-read-multiple', so an entry that is part of the label
matched just before it is skipped.  Any other entry signals a
`user-error' naming it, rather than being dropped from the vote."
  (let ((ids nil)
        (previous nil))
    (dolist (entry chosen)
      (let ((id (or (cdr (assoc entry labels))
                    (and (string-match "\\`[ \t]*\\([0-9]+\\)\\." entry)
                         (let ((n (string-to-number (match-string 1 entry))))
                           (and (> n 0) (car (nth (1- n) answers))))))))
        (cond
         (id (setq previous (car (rassoc id labels)))
             (unless (member id ids) (push id ids)))
         ((and previous (string-search (string-trim entry) previous)))
         (t (user-error "No answer matches \"%s\"" entry)))))
    (nreverse ids)))

(defun neoment-room--poll-read-selections (poll own)
  "Read the new selection of POLL with completion, OWN being the current one.
Return a list of answer ids, the symbol `cancel' when nothing is to be
sent, or a refusal message string.  An entered answer that matches no
label signals a `user-error' naming it."
  (let* ((answers (plist-get poll :answers))
         (max (or (plist-get poll :max-selections) 1))
         (labels (seq-map-indexed (lambda (answer index)
                                    (cons (neoment-room--poll-label index answer)
                                          (car answer)))
                                  answers))
         (chosen
          (if (> max 1)
              (completing-read-multiple
               (format "Vote (up to %d, comma-separated): " max)
               labels nil nil
               (and own
                    (mapconcat (lambda (id) (car (rassoc id labels))) own ",")))
            (let ((choice (completing-read "Vote: " labels nil t)))
              (and (not (string-empty-p choice)) (list choice)))))
         (ids (neoment-room--poll-chosen-ids chosen labels answers)))
    (cond
     ((> (length ids) max) (format "You can choose at most %d answers" max))
     (ids ids)
     ((and own (y-or-n-p "Remove your vote? ")) nil)
     (t 'cancel))))

(defun neoment-room--poll-toggle (poll own id)
  "Return the selection of POLL after toggling the answer ID in OWN.
A single-choice poll selects ID alone, or clears it when it is OWN.
Return a refusal message string when that would select too many."
  (let ((max (or (plist-get poll :max-selections) 1)))
    (cond
     ((member id own) (remove id own))
     ((= max 1) (list id))
     ((>= (length own) max) (format "You can choose at most %d answers" max))
     (t (append own (list id))))))

(defun neoment-room-poll-vote (&optional event)
  "Vote in the poll under the cursor.
On an answer line, toggle that answer: in a single-choice poll it
becomes the only choice, or the vote is removed when it was chosen.
Elsewhere on the poll, read the choice with completion.  The whole new
selection is sent as an `m.poll.response'.  With a mouse EVENT, act
on the answer that was clicked."
  (interactive (list last-nonmenu-event))
  (neoment-room--ensure-room-buffer)
  (when (mouse-event-p event)
    (mouse-set-point event))
  (when-let* ((message (neoment-room--poll-at-point)))
    (let* ((room-id neoment--room-id)
           (room (neoment-has-room room-id))
           (poll (neoment-message-poll message))
           (tally (neoment-room--poll-tally room message))
           (own (plist-get tally :own))
           (refusal (neoment-encrypt-refusal room))
           (answer (get-text-property (point) 'neoment-poll-answer)))
      (cond
       ((plist-get tally :closed)
        (neoment-notify--error "This poll has ended"))
       ((not (neoment-room-can-send-p room "m.poll.response"))
        (neoment-notify--error "You do not have permission to vote in this room"))
       (refusal (neoment-notify--error refusal))
       (t
        (let ((selections (if answer
                              (neoment-room--poll-toggle poll own answer)
                            (neoment-room--poll-read-selections poll own))))
          (cond
           ((stringp selections) (neoment-notify--error selections))
           ((eq selections 'cancel) nil)
           (t (neoment-room--send-poll-response room-id message selections)))))))))

(defun neoment-room--poll-local-ts (message)
  "Return the time of a vote recorded now on the poll MESSAGE.
That is the local clock, but later than every response of the user
already recorded, so the new vote is their latest even when the server
clock runs ahead of the local one."
  (let ((me (neoment-user-id))
        (ts (neoment--now-ms)))
    (dolist (response (plist-get (neoment-message-poll message) :responses))
      (when (equal (plist-get response :sender) me)
        (setq ts (max ts (1+ (or (plist-get response :ts) 0))))))
    ts))

(defun neoment-room--send-poll-response (room-id message selections)
  "Send the vote SELECTIONS for the poll MESSAGE of ROOM-ID.
The vote is recorded on the poll at once, as a local record under its
transaction id, so the next toggle builds on it.  On success the
record takes the event id, unless the server copy came first, see
`neoment-events-confirm-poll-record'; on failure it is removed."
  (let ((txn-id (neoment-api-txn-id)))
    (neoment-events-record-poll-response message txn-id (neoment-user-id)
                                         (neoment-room--poll-local-ts message)
                                         selections t)
    (neoment-room-refresh room-id)
    (neoment-encrypt-send-event
     room-id "m.poll.response"
     `((m.relates_to . ((rel_type . "m.reference")
                        (event_id . ,(neoment-message-effective-id message))))
       (m.selections . ,(vconcat selections)))
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (progn
             (neoment-events--remove-poll-record message txn-id)
             (neoment-notify--error
              (concat "Error sending vote: " (neoment-http-error-message err))))
         (neoment-events-confirm-poll-record message txn-id (plist-get result :ok)))
       (neoment-room-refresh room-id))
     txn-id)))

(defun neoment-room--poll-end-refusal (room message)
  "Return why the user may not end the poll MESSAGE of ROOM, or nil."
  (let ((sender (neoment-message-sender message)))
    (cond
     ((plist-get (neoment-room--poll-tally room message) :closed)
      "This poll has already ended")
     ((not (or (equal sender (neoment-user-id))
               (neoment-room-member-may-redact-p room (neoment-user-id) sender)))
      "Only the poll's creator or a moderator can end this poll")
     ((not (neoment-room-can-send-p room "m.poll.end"))
      "You do not have permission to end polls in this room")
     (t (neoment-encrypt-refusal room)))))

(defun neoment-room--poll-end-text (room message)
  "Return the text fallback of an end of the poll MESSAGE of ROOM.
It names the answers that would win if the poll ended now."
  (let* ((poll (neoment-message-poll message))
         (closing (list :event-id "" :sender (neoment-message-sender message)
                        :ts (neoment--now-ms)))
         (tally (neoment-events-poll-tally
                 (plist-put (copy-sequence poll) :ends
                            (append (plist-get poll :ends) (list closing)))
                 (neoment-room--poll-end-valid-p room message)))
         (winners (mapcar (lambda (id) (cdr (assoc id (plist-get poll :answers))))
                          (plist-get tally :winners))))
    (concat "The poll has ended. "
            (pcase (length winners)
              (0 "No votes were cast.")
              (1 (concat "Top answer: " (car winners)))
              (_ (concat "Top answers: " (string-join winners ", ")))))))

(defun neoment-room-poll-end ()
  "End the poll under the cursor, after confirmation.
Only the poll's sender or a member who may redact it can end it."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (when-let* ((message (neoment-room--poll-at-point)))
    (let* ((room-id neoment--room-id)
           (room (neoment-has-room room-id))
           (refusal (neoment-room--poll-end-refusal room message)))
      (cond
       (refusal (neoment-notify--error refusal))
       ((y-or-n-p "End this poll? ")
        (neoment-encrypt-send-event
         room-id "m.poll.end"
         `((m.relates_to . ((rel_type . "m.reference")
                            (event_id . ,(neoment-message-effective-id message))))
           (m.text . [((body . ,(neoment-room--poll-end-text room message)))]))
         (lambda (result)
           (if-let* ((err (plist-get result :error)))
               (neoment-notify--error
                (concat "Error ending poll: " (neoment-http-error-message err)))
             (neoment-events-record-poll-end message (plist-get result :ok)
                                             (neoment-user-id) (neoment--now-ms) t)
             (neoment-room-refresh room-id)))))))))

(defun neoment-room--may-end-poll-p ()
  "Return non-nil when the menu was opened on an open poll the user may end."
  (when-let* ((room (neoment-room--menu-room)))
    (with-current-buffer (if (buffer-live-p transient--original-buffer)
                             transient--original-buffer
                           (current-buffer))
      (let ((message (neoment-room-message-at-point t)))
        (and message
             (neoment-message-poll message)
             (null (neoment-room--poll-end-refusal room message)))))))

;;;; Reports

(defun neoment-room--first-line (message width)
  "Return the first non-blank line of MESSAGE's body, cut to WIDTH columns.
The line is trimmed and ends with \"…\" when cut.  An empty or blank
body gives the empty string."
  (truncate-string-to-width
   (string-trim (car (split-string (string-trim (neoment-room--body-text message))
                                   "\n")))
   width nil nil "…"))

(defun neoment-room--report-preview (message)
  "Return the preview of MESSAGE shown when reporting it, or nil.
It is the first non-blank line of the body, trimmed and cut to 40 columns; for
an empty body, the attachment label.  A redacted message has none, nor
has an encrypted one, whose body is not its own."
  (unless (or (neoment-message-was-redacted message)
              (neoment-message-undecryptable message))
    (let ((line (neoment-room--first-line message 40)))
      (if (string-empty-p line)
          (neoment-message-attachment-label message)
        line))))

(defun neoment-room-report ()
  "Report the message under the cursor to the homeserver admins.
Ask for a confirmation and an optional reason.  The report names the
original event of the message, not one of its edits.  The user's own
messages are refused."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((room-id neoment--room-id))
    (when-let* ((message (neoment-room-message-at-point)))
      (let ((sender (neoment-message-sender message)))
        (if (equal sender (neoment-user-id))
            (neoment-notify--error "You cannot report your own message")
          (let ((preview (neoment-room--report-preview message))
                (label (neoment-moderation--member-label room-id sender)))
            (when (y-or-n-p
                   (if preview
                       (format "Report the message \"%s\" from %s to your homeserver admins? "
                               preview label)
                     (format "Report the message from %s to your homeserver admins? "
                             label)))
              (let ((reason (neoment-moderation--read-report-reason
                             "this message (optional)")))
                (neoment-api-report-event
                 ;; After an edit, the effective id is the original
                 ;; event's; `neoment-message-id' is the edit's.
                 room-id (neoment-message-effective-id message) reason
                 (lambda (result)
                   (neoment-moderation--report-result
                    result 'event "the message")))))))))))

(defun neoment-room-report-room ()
  "Report the room to the homeserver admins."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-report-room neoment--room-id))

(defun neoment-room-report-user ()
  "Report the sender of the message under the cursor to the homeserver admins.
With a prefix argument, or without a message under the cursor, read
the member with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-report-user neoment--room-id
                                  (neoment-room--moderation-target)))

;;;; Moderation

(defun neoment-room-ignore-user ()
  "Ignore the sender of the message under the cursor, in every room.
With a prefix argument, or without a message under the cursor, read
the user with `completing-read'.  Ask for a confirmation first.  No
power level is needed."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-ignore-user neoment--room-id
                                  (neoment-room--moderation-target)))

(defun neoment-room--moderation-target ()
  "Return the user a moderation command acts on, or nil to read one.
It is the sender of the message under the cursor; with a prefix
argument, or without a message there, it is nil, and the command
reads a member with `completing-read' once its permission check
passed."
  (and (not current-prefix-arg)
       (when-let* ((message (neoment-room-message-at-point t)))
         (neoment-message-sender message))))

(defun neoment-room-invite ()
  "Invite a user to the room, read with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-invite neoment--room-id))

(defun neoment-room-kick ()
  "Kick the sender of the message under the cursor from the room.
With a prefix argument, or without a message under the cursor, read
the member with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-kick neoment--room-id (neoment-room--moderation-target)))

(defun neoment-room-ban ()
  "Ban the sender of the message under the cursor from the room.
With a prefix argument, or without a message under the cursor, read
the member with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-ban neoment--room-id (neoment-room--moderation-target)))

(defun neoment-room-set-power-level ()
  "Set the power level of the sender of the message under the cursor.
With a prefix argument, or without a message under the cursor, read
the member, the user included, with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-power-level neoment--room-id
                                      (neoment-room--moderation-target)))

(defun neoment-room-unban ()
  "Unban a user of the room, read with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-unban neoment--room-id))

(defun neoment-room-set-name ()
  "Change the name of the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-name neoment--room-id))

(defun neoment-room-set-topic ()
  "Change the topic of the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-topic neoment--room-id))

(defun neoment-room-set-avatar ()
  "Set the room avatar from an image file."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-avatar neoment--room-id))

(defun neoment-room-set-avatar-from-clipboard ()
  "Set the room avatar from the clipboard image."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-avatar-from-clipboard neoment--room-id))

(defun neoment-room-remove-avatar ()
  "Remove the room avatar, after confirming."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-remove-avatar neoment--room-id))

(defun neoment-room-set-join-rule ()
  "Change who can join the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-join-rule neoment--room-id))

(defun neoment-room-set-history-visibility ()
  "Change who can read the room's messages sent from now on."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-history-visibility neoment--room-id))

(defun neoment-room-add-address ()
  "Add a local address to the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-add-address neoment--room-id))

(defun neoment-room-remove-address ()
  "Remove one of the room's local addresses, read with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-remove-address neoment--room-id))

(defun neoment-room-set-main-address ()
  "Change the main address of the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-main-address neoment--room-id))

(defun neoment-room-set-alt-addresses ()
  "Change the alternative addresses of the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-alt-addresses neoment--room-id))

(defun neoment-room-toggle-directory ()
  "Publish the room in the room directory, or remove it from there."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-toggle-directory neoment--room-id))

(defun neoment-room-toggle-guest-access ()
  "Change whether guest accounts may join the room.
Guests only get in without an invite while the room is public."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-guest-access neoment--room-id))

(defun neoment-room-set-required-level ()
  "Change the level the room requires for an action.
The permission and its new level are read with `completing-read'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-set-required-level neoment--room-id))

(defun neoment-room-toggle-read-only ()
  "Toggle whether only moderators can send messages in the room."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-toggle-read-only neoment--room-id))

(defun neoment-room-upgrade ()
  "Upgrade the room to another room version.
The version is read with `completing-read' and the upgrade confirmed;
the replacement room opens once the server created it."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (neoment-moderation-upgrade-room neoment--room-id))

(defun neoment-room--menu-room ()
  "Return the joined room the room command menu was opened from, or nil."
  (let ((buffer (if (buffer-live-p transient--original-buffer)
                    transient--original-buffer
                  (current-buffer))))
    (when-let* ((room-id (buffer-local-value 'neoment--room-id buffer)))
      (neoment-has-room room-id))))

(defun neoment-room--menu-unsent-p ()
  "Return non-nil when the menu was opened on a message that was not sent."
  (when (neoment-room--menu-room)
    (with-current-buffer (if (buffer-live-p transient--original-buffer)
                             transient--original-buffer
                           (current-buffer))
      (let ((echo (neoment-room--echo-at-point)))
        (and echo (eq (neoment-echo-state echo) 'failed))))))

(defun neoment-room--menu-allows-p (check)
  "Return non-nil when CHECK allows an action in the menu's room.
CHECK is called with the room and returns t or a refusal message."
  (let ((room (neoment-room--menu-room)))
    (and room (eq (funcall check room) t))))

(defun neoment-room--may-invite-p ()
  "Return non-nil when the user may invite to the menu's room."
  (neoment-room--menu-allows-p #'neoment-room-can-invite-p))

(defun neoment-room--may-kick-p ()
  "Return non-nil when the user's level allows kicking in the menu's room."
  (neoment-room--menu-allows-p (lambda (room) (neoment-room-can-kick-p room nil))))

(defun neoment-room--may-ban-p ()
  "Return non-nil when the user's level allows banning in the menu's room."
  (neoment-room--menu-allows-p (lambda (room) (neoment-room-can-ban-p room nil))))

(defun neoment-room--may-unban-p ()
  "Return non-nil when the user's level allows unbanning in the menu's room."
  (neoment-room--menu-allows-p (lambda (room) (neoment-room-can-unban-p room nil))))

(defun neoment-room--may-set-level-p ()
  "Return non-nil when the user may change power levels in the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-set-level-p room nil nil))))

(defun neoment-room--may-set-name-p ()
  "Return non-nil when the user may rename the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.name"))))

(defun neoment-room--may-set-topic-p ()
  "Return non-nil when the user may change the topic of the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.topic"))))

(defun neoment-room--may-set-avatar-p ()
  "Return non-nil when the user may change the avatar of the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.avatar"))))

(defun neoment-room--may-set-join-rule-p ()
  "Return non-nil when the user may change who can join the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.join_rules"))))

(defun neoment-room--may-set-history-visibility-p ()
  "Return non-nil when the user may change the menu's room history visibility."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.history_visibility"))))

(defun neoment-room--may-set-addresses-p ()
  "Return non-nil when the user may change the menu's room published addresses."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.canonical_alias"))))

(defun neoment-room--may-set-guest-access-p ()
  "Return non-nil when the user may change the menu's room guest access."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.guest_access"))))

(defun neoment-room--may-set-required-level-p ()
  "Return non-nil when the user may change the menu's room permissions."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-set-required-level-p room nil nil))))

(defun neoment-room--may-upgrade-p ()
  "Return non-nil when the upgrade of the menu's room is offered.
See `neoment-moderation--may-upgrade-p'."
  (neoment-room--menu-allows-p
   (lambda (room) (and (neoment-moderation--may-upgrade-p room) t))))

(defun neoment-room-set-read-marker ()
  "Move the read marker to the message under the cursor.
In a thread buffer, send a threaded read receipt for the reply under
the cursor instead, leaving the room's read state alone.
A hold is recorded at the timestamp and event id of the room's unread
activity, or of the thread's newest reply, so automatic read marking
leaves the marker alone until a newer message arrives, see
`neoment-room--read-held-p'.  The hold is removed when the request
fails."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point))
        (room-id neoment--room-id)
        (root-id neoment--thread-root-id))
    (when message
      (let ((id (neoment-message-effective-id message)))
        (cond
         ((and root-id (or (equal id root-id)
                           (equal (neoment-message-id message) root-id)))
          (neoment-notify--message "The thread root belongs to the room timeline"))
         (root-id
          ;; The hold is recorded first, so a failure removes it even
          ;; when the callback runs at once.
          (when-let* ((room (neoment-has-room room-id)))
            (let ((newest (neoment-room--newest-thread-reply room root-id)))
              (neoment-room--set-read-hold
               room root-id (and newest (neoment-message-timestamp newest))
               (and newest (neoment-message-effective-id newest)))))
          (neoment-api-send-receipt
           room-id (neoment-room--read-receipt-type) id root-id
           (lambda (result)
             (when (plist-get result :error)
               (neoment-room--remove-read-hold room-id root-id)
               (neoment-notify--error
                (format "Failed to set the read marker: %s"
                        (neoment-http-error-message (plist-get result :error)))))))
          (let ((neoment-room--skip-mark-read t))
            (neoment-room-render-buffer)))
         (t
          (when-let* ((room (neoment-has-room room-id)))
            (let ((activity (neoment-room-unread-activity room)))
              (neoment-room--set-read-hold
               room "main" (plist-get activity :timestamp)
               (plist-get activity :event-id))))
          (neoment-api-set-read-markers
           room-id (list (neoment-room--read-receipt-key) id :fully-read id)
           (lambda (result)
             (when (plist-get result :error)
               (neoment-room--remove-read-hold room-id "main")
               (neoment-notify--error
                (format "Failed to set the read marker: %s"
                        (neoment-http-error-message (plist-get result :error)))))))
          (let ((neoment-room--skip-mark-read t))
            (neoment-room-render-buffer))))))))

(defconst neoment-room--read-receipts-buffer "*neoment-read-receipts*"
  "Name of the buffer listing who read a message.")

(defun neoment-room--readers-from (room message thread-root-id)
  "Return the readers of MESSAGE in ROOM shown with THREAD-ROOT-ID.
They are the other members whose receipt in the buffer's thread is
placed on MESSAGE or on a later shown message, as (USER . RECEIPT),
newest receipt first."
  (let* ((messages (neoment-room--visible-messages room thread-root-id))
         (placement (neoment-room--receipt-placement
                     room messages (neoment-room--receipt-thread thread-root-id)))
         (readers nil))
    (dolist (m (memq message messages))
      (setq readers (append (gethash m placement) readers)))
    (sort readers (lambda (a b)
                    (> (or (plist-get (cdr a) :ts) 0)
                       (or (plist-get (cdr b) :ts) 0))))))

(defun neoment-room-show-read-receipts ()
  "Show who has read the message under the cursor, and when.
List the other members whose latest receipt is on that message or a
later one, newest first, with the time of that receipt."
  (interactive)
  ;; A preview has no read receipts: the user is not in the room.
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point)))
    (when message
      (let* ((room (neoment-room--buffer-room))
             (readers (neoment-room--readers-from room message neoment--thread-root-id)))
        (if (not readers)
            (neoment-notify--message "Nobody else has read this message yet")
          (let ((buffer (get-buffer-create neoment-room--read-receipts-buffer))
                (room-id (neoment-room-id room)))
            (with-current-buffer buffer
              (special-mode)
              (let ((inhibit-read-only t))
                (erase-buffer)
                (dolist (reader readers)
                  (let ((ts (plist-get (cdr reader) :ts)))
                    (insert (neoment-display-name (car reader) room-id)
                            " (" (car reader) ")"
                            (if (numberp ts)
                                (concat "  " (format-time-string
                                              "%Y-%m-%d %H:%M" (/ ts 1000)
                                              neoment-room-time-zone))
                              "")
                            "\n")))
                (goto-char (point-min))))
            (pop-to-buffer buffer '((display-buffer-at-bottom)))))))))

(declare-function neoment-compose-send "neoment-compose")

(defun neoment-room--compose-attachment (attachment &optional body)
  "Return the compose attachment plist for the timeline ATTACHMENT, or nil.
ATTACHMENT is a message attachment as built by `neoment-events'.  It
gives nil unless its :mxc-url is an mxc URL, so a location has none.
The result has :type, :url set to that mxc URL, the :encryption of an
encrypted attachment, and :filename, :mimetype, :size, :width, :height,
:duration and :thumbnail, each kept only when valid: a string filename
or mimetype, a non-negative integer size or duration, a positive integer
width or height, and a thumbnail only with an mxc :mxc-url, keeping its
valid :width, :height and :mimetype.  The thumbnail must also be
encrypted like its file: its key may not be next to a plain file, nor an
unencrypted preview be sent as a part of an encrypted one.  Saved
messages may hold values from before attachment info was validated, so
other values are dropped.  When the filename is not a non-empty string
and BODY looks like a file name for the mimetype
\(see `neoment-room-filename-p'), BODY is the filename."
  (let ((mxc (plist-get attachment :mxc-url)))
    (when (neoment-events-mxc-p mxc)
      (let* ((valid (lambda (pred key)
                      (let ((value (plist-get attachment key)))
                        (and (funcall pred value) value))))
             (positive (lambda (n) (and (integerp n) (> n 0))))
             (filename (funcall valid #'stringp :filename))
             (mimetype (funcall valid #'stringp :mimetype))
             (encryption (plist-get attachment :encryption))
             (thumbnail (plist-get attachment :thumbnail))
             (thumbnail-mxc (and (listp thumbnail)
                                 (plist-get thumbnail :mxc-url))))
        (when (and (or (null filename) (string-empty-p filename))
                   (neoment-room-filename-p mimetype body))
          (setq filename body))
        `( :type ,(plist-get attachment :type)
           :url ,mxc
           :filename ,filename
           :mimetype ,mimetype
           :size ,(funcall valid #'natnump :size)
           :width ,(funcall valid positive :width)
           :height ,(funcall valid positive :height)
           :duration ,(funcall valid #'natnump :duration)
           :thumbnail
           ,(and (neoment-events-mxc-p thumbnail-mxc)
                 (eq (null encryption) (null (plist-get thumbnail :encryption)))
                 (let ((w (plist-get thumbnail :width))
                       (h (plist-get thumbnail :height))
                       (m (plist-get thumbnail :mimetype)))
                   `( :mxc-url ,thumbnail-mxc
                      :width ,(and (funcall positive w) w)
                      :height ,(and (funcall positive h) h)
                      :mimetype ,(and (stringp m) m)
                      ,@(and encryption
                             (list :encryption (plist-get thumbnail :encryption))))))
           ,@(and encryption (list :encryption encryption)))))))

(defun neoment-room-forward ()
  "Forward the message under the cursor to another room."
  (interactive)
  (let ((message (neoment-room-message-at-point)))
    (cond
     ((null message) nil)
     ;; Compose would send the question as a plain message.
     ((neoment-message-poll message)
      (neoment-notify--error "Polls cannot be forwarded"))
     ((neoment-message-undecryptable message)
      (neoment-notify--error "Encrypted messages cannot be forwarded"))
     ;; Compose cannot send a `geo_uri', so only the text would arrive.
     ((eq (plist-get (neoment-message-attachment message) :type) 'location)
      (neoment-notify--error "Location messages cannot be forwarded"))
     (t
      (require 'neoment-compose)
      (neoment-rooms-pick
       (mapcar #'neoment-room-id
               (seq-filter (lambda (room)
                             (neoment-room-can-send-p room "m.room.message"))
                           (neoment-rooms--member-rooms)))
       "Forward to room: "
       (lambda (target)
         ;; Resolve the filename like edit does, and forward a body
         ;; that is just the filename as no caption.
         (let* ((room (neoment-has-room target))
                (content (neoment-message-content message))
                (attachment (neoment-room--compose-attachment
                             (neoment-message-attachment message) content))
                (filename (plist-get attachment :filename)))
           (if-let* ((refusal
                      (if (and (plist-get attachment :encryption)
                               (not (neoment-room-encrypted-p room)))
                          "This file is encrypted and can only be forwarded to an encrypted room"
                        (neoment-encrypt-refusal
                         room (neoment-encrypt-plain-attachment-p attachment)))))
               (neoment-notify--error refusal)
             (neoment-compose-send
              target (if (and (stringp filename) (equal filename content))
                         ""
                       (neoment-room--body-text message))
              :attachment attachment)
             (neoment-notify--message
              (format "Message forwarded to %s" (neoment-room-display-name target)))
             (neoment-room-open target)))))))))

(defun neoment-room--show-event-json (id event)
  "Show the JSON of the raw EVENT, whose id is ID, in a pop-up buffer.
A decrypted event is shown as the server sent it, followed by what was
decrypted."
  (let* ((buffer (get-buffer-create (format "*Event: %s*" id)))
         (original (neoment-events-encrypted-original event))
         ;; The relation is not from the ciphertext.
         (content (assq-delete-all 'm.relates_to
                                   (copy-sequence (alist-get 'content event))))
         (insert-json (lambda (value)
                        (let ((start (point)))
                          (insert (neoment-json-encode value))
                          (json-pretty-print start (point))
                          (goto-char (point-max))))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (funcall insert-json (or original event))
        ;; A redacted event has no content.
        (when (and original content)
          (insert "\n\n// Decrypted by Neoment, not part of the event on the server\n")
          (funcall insert-json `((type . ,(alist-get 'type event)) (content . ,content))))
        (goto-char (point-min)))
      (if (fboundp 'js-json-mode) (js-json-mode) (js-mode))
      (setq neoment-room--event-buffer-p t)
      (setq header-line-format (format "Event: %s" id))
      (view-mode 1)
      (local-set-key (kbd "q") #'quit-window))
    (pop-to-buffer buffer '((display-buffer-at-bottom)))))

(defun neoment-room-show-event ()
  "Show the raw event of the message under the cursor."
  (interactive)
  (let ((message (neoment-room-message-at-point)))
    (when message
      (let* ((room (neoment-room--buffer-room))
             (id (neoment-message-effective-id message))
             (event (or (gethash id (neoment-room-events room))
                        (gethash (neoment-message-id message) (neoment-room-events room)))))
        (if (not event)
            (neoment-notify--message "Event not found for this message")
          (neoment-room--show-event-json id event))))))

;;;; Go to replied message

(defun neoment-room--goto-message (id &optional what)
  "Move point to the message ID (or original id ID).  Return non-nil if found.
When the selected window does not show the buffer, the point of every
window showing it moves too.
WHAT names the message in the message shown when it is found, and
defaults to \"replied message\"."
  (let ((pos (neoment-room--shown-message-position id)))
    (when pos
      (neoment-room--move-to pos)
      (neoment-notify--message (format "Found %s" (or what "replied message")))
      t)))

(defun neoment-room--move-to (pos &optional mark)
  "Set the mark at point and move point to POS, a message position.
When MARK, a position, is non-nil, the mark is set there
instead of at point.  Point skips the margin anchor.  When the selected
window does not show the buffer, the point of every window showing it
moves too."
  (push-mark mark)
  (goto-char pos)
  (neoment-room--skip-anchor)
  (unless (eq (window-buffer) (current-buffer))
    (dolist (window (get-buffer-window-list nil nil t))
      (set-window-point window (point)))))

(defun neoment-room--shown-message-position (id)
  "Return where the shown message ID (or original id ID) starts, or nil."
  (let ((pos (text-property-any (point-min) (point-max) 'neoment-message id)))
    (unless pos
      ;; The property holds the message's effective id, which
      ;; `text-property-any' compares with `eq': find that string.
      (when-let* ((room (neoment-room--buffer-room)))
        (maphash (lambda (_key m)
                   (let ((key (neoment-message-effective-id m)))
                     (when (and (not pos)
                                (or (equal key id) (equal (neoment-message-id m) id)))
                       (setq pos (text-property-any (point-min) (point-max)
                                                    'neoment-message key)))))
                 (neoment-room-messages room))))
    pos))

(defun neoment-room-goto-replied ()
  "Jump to the message replied to by the message under the cursor.
When the buffer does not show it, it is shown in the room buffer,
loading the messages around it when the room does not hold it."
  (interactive)
  (let ((message (neoment-room-message-at-point)))
    (when message
      (let ((replied (neoment-message-replying-to message)))
        (cond
         ((null replied)
          (neoment-notify--error "This message is not replying to another message"))
         ;; An ignored user's message is hidden, so it is never found:
         ;; do not load anything looking for it.
         ((neoment-user-ignored-p (neoment-message-sender replied))
          (neoment-notify--error "The replied message is from an ignored user"))
         ((neoment-room--goto-message (neoment-message-id replied)))
         ;; A preview buffer has no room buffer to load it in.
         ((not (and neoment--room-id (neoment-has-room neoment--room-id)))
          (neoment-notify--message "The replied message is not loaded" 'warn))
         (t (neoment-room--goto-event neoment--room-id (neoment-message-id replied)
                                      :what "replied message")))))))

;;;; Jump to date

(declare-function org-read-date "org")
(defvar org-read-date-prefer-future)

(defun neoment-room--jump-date (string)
  "Return (DATE . MS) for the date in STRING, any time in it ignored.
DATE is the day as YYYY-MM-DD and MS the milliseconds of midnight
starting it in `neoment-room-time-zone'."
  (let* ((parsed (parse-time-string string))
         (day (nth 3 parsed))
         (month (nth 4 parsed))
         (year (nth 5 parsed)))
    (unless (and day month year)
      (user-error "Not a date: %s" string))
    (cons (format "%04d-%02d-%02d" year month day)
          (* 1000 (truncate (float-time
                             (encode-time (list 0 0 0 day month year nil -1
                                                neoment-room-time-zone))))))))

(defun neoment-room--future-date-p (ms)
  "Return non-nil when MS, a midnight, is after today's midnight.
Days are those of `neoment-room-time-zone'."
  (let* ((now (decode-time (current-time) neoment-room-time-zone))
         (today (encode-time (list 0 0 0 (nth 3 now) (nth 4 now) (nth 5 now)
                                   nil -1 neoment-room-time-zone))))
    (> ms (* 1000 (truncate (float-time today))))))

(defun neoment-room--goto-nearest-message (event-id ts &optional mark)
  "Move point to the shown message EVENT-ID, or the one nearest to TS.
When EVENT-ID is not shown, or is a state notice, that is the first
shown message whose time is at or after TS, else the last shown
message; state notices are never chosen, as with
`neoment-room-next-message'.  The mark is set where point was, or at
MARK when non-nil.  Return the message point moved to, or nil when it
did not move."
  (let* ((room (neoment-room--buffer-room))
         (message-at (lambda (pos)
                       (when-let* ((key (get-text-property pos 'neoment-message)))
                         (and room (neoment-room-get-message room key)))))
         (pos (neoment-room--shown-message-position event-id))
         (found (and pos (funcall message-at pos))))
    (when (or (null found) (neoment-message-is-state found))
      (let ((run (point-min))
            (last nil))
        (setq pos nil found nil)
        (while (and (not pos) run (< run (point-max)))
          (let* ((message (funcall message-at run))
                 (time (and message (neoment-message-timestamp message))))
            (when (and (numberp time)
                       (not (neoment-message-is-state message))
                       ;; The first run of each message only.
                       (not (and (> run (point-min))
                                 (equal (get-text-property (1- run) 'neoment-message)
                                        (get-text-property run 'neoment-message)))))
              (if (and ts (>= time ts))
                  (setq pos run found message)
                (setq last (cons run message)))))
          (setq run (next-single-property-change run 'neoment-message)))
        (unless pos
          (setq pos (car last) found (cdr last)))))
    (when pos
      (neoment-room--move-to pos mark)
      found)))

(defun neoment-room--jump-to-date-place (date event-id event-ts fallback mark)
  "Move point to EVENT-ID at EVENT-TS, found for DATE, and say so.
FALLBACK is non-nil when the event is the latest one before DATE.
MARK is where the mark is set, or nil for where point is.  The time
named is that of the message point lands on, which is not EVENT-ID
when that is not shown."
  (let* ((landed (neoment-room--goto-nearest-message event-id event-ts mark))
         (landed-ts (and landed (neoment-message-timestamp landed)))
         (ts (if (numberp landed-ts) landed-ts event-ts)))
    (neoment-notify--message
     (cond
      ((not landed) (format "No messages found near %s" date))
      (fallback
       (format "No messages after %s; showing the latest before it" date))
      ((equal (format-time-string "%Y-%m-%d" (/ ts 1000) neoment-room-time-zone) date)
       (format "Jumped to %s" date))
      (t (format "Jumped to %s (first message on %s)" date
                 (format-time-string "%Y-%m-%d %H:%M" (/ ts 1000)
                                     neoment-room-time-zone)))))))

(defun neoment-room--jump-to-date-lookup (buffer date ts dir origin &optional fallback)
  "Ask for the event of the room BUFFER nearest to TS, midnight of DATE.
DIR is \"f\" or \"b\", as for `neoment-api-timestamp-to-event'.  When
no event is found after TS, ask once more before it, FALLBACK then
being non-nil.  Point moves to the found event, whose window is loaded
when the buffer does not show it (see `neoment-room--goto-event-in').
The mark is set at ORIGIN, the `neoment-room--position-anchor' of point
when the jump started, which stays on the same text when the buffer is
re-rendered; when the buffer shows a window instead, the mark is set
there when the latest messages are shown again."
  (let ((room-id (buffer-local-value 'neoment--room-id buffer)))
    (neoment-api-timestamp-to-event
     room-id ts dir
     (lambda (result)
       (when (buffer-live-p buffer)
         (with-current-buffer buffer
           (let* ((err (plist-get result :error))
                  (errcode (plist-get err :errcode)))
             (cond
              ((and err (equal errcode "M_NOT_FOUND") (equal dir "f"))
               (neoment-room--jump-to-date-lookup buffer date ts "b" origin t))
              ((and err (equal errcode "M_NOT_FOUND"))
               (neoment-notify--message (format "No messages found near %s" date)))
              ((and err (or (equal errcode "M_UNRECOGNIZED")
                            (memql (plist-get err :status) '(404 405))))
               (neoment-notify--error "This server does not support jumping to a date"))
              (err
               (neoment-notify--error
                (concat "Error jumping to date: " (neoment-http-error-message err))))
              (t
               (let ((event-id (car (plist-get result :ok)))
                     (event-ts (or (cdr (plist-get result :ok)) ts)))
                 (neoment-room--goto-event-in
                  buffer event-id
                  (list :what "message of that date"
                        :origin (car origin)
                        :error-prefix "Error jumping to date: "
                        :place (lambda (changed mark)
                                 (neoment-room--jump-to-date-place
                                  date event-id event-ts fallback
                                  (if changed
                                      mark
                                    (neoment-room--anchor-position origin))))))))))))))))

(defun neoment-room-jump-to-date ()
  "Move point to the first message of a date read in the minibuffer.
The date can be typed, relative (such as -2w or -mon) or picked in
the calendar; a date without a year is in this year.  The mark is set
where point was when the jump started, even when point moved while
loading, so \\[universal-argument] \\[set-mark-command] goes back.  In a
thread buffer, the jump happens in the room buffer.  When the date is
not loaded, the messages around it are loaded and shown instead of the
latest ones, and the mark is set once the latest messages are shown
again with \\<neoment-room-mode-map>\\[neoment-room-goto-live]."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (require 'org)
  (let* ((jump (neoment-room--jump-date
                ;; Without a year, a date is this year's, not next year's.
                (let ((org-read-date-prefer-future nil))
                  (org-read-date nil nil nil "Jump to date: "))))
         (date (car jump))
         (ts (cdr jump)))
    (if (neoment-room--future-date-p ts)
        (neoment-notify--error "That date is in the future")
      (neoment-notify--message (format "Looking up %s..." date))
      (neoment-room--show-room-buffer
       neoment--room-id
       (lambda (buffer)
         (neoment-room--jump-to-date-lookup
          buffer date ts "f" (neoment-room--position-anchor (point))))
       "message of that date"))))

;;;; Pinned messages

(defun neoment-room--fetch-pinned (room-id callback)
  "Fetch the pinned event ids of ROOM-ID and call CALLBACK with them.
CALLBACK is called with (PINNED ERR).  On success or a 404, which means
no pins, PINNED is the list, oldest pin first, recorded on the joined
room ROOM-ID (marked changed when it differs), and ERR is nil.  On any
other error PINNED is nil, ERR is the error and nothing is recorded."
  (neoment-api-request
   'get (neoment-api-room-path room-id "state" "m.room.pinned_events" "")
   :callback
   (lambda (result)
     (let ((err (plist-get result :error)))
       (if (and err (not (eql (plist-get err :status) 404)))
           (funcall callback nil err)
         (let ((pinned (and (null err)
                            (neoment-events-pinned-from-content
                             (plist-get result :ok))))
               (room (neoment-has-room room-id)))
           (when (and room (not (equal pinned (neoment-room-pinned-events room))))
             (setf (neoment-room-pinned-events room) pinned)
             (neoment-client-mark-room-changed room-id))
           (funcall callback pinned nil)))))))

(defun neoment-room--pinned-load-error (err)
  "Show that loading the pinned messages failed with ERR."
  (neoment-notify--error
   (format "Failed to load the pinned messages: %s" (neoment-http-error-message err))))

(defun neoment-room--pinned-time (ts)
  "Return the millisecond timestamp TS as pinned messages show it."
  (format-time-string "%Y-%m-%d %H:%M" (/ (or ts 0) 1000) neoment-room-time-zone))

(defun neoment-room--loaded-message (room-id id)
  "Return the message ROOM-ID stores whose id or original id is ID, or nil."
  (when-let* ((room (neoment-has-room room-id)))
    (neoment-room-find-message room id)))

(defun neoment-room--fetch-pinned-event (room-id id callback)
  "Call CALLBACK with the message of the pinned event ID of ROOM-ID.
A message the room stores is passed at once; otherwise the event is
fetched, without adding it to the room.  When it cannot be fetched,
CALLBACK gets `:unavailable'."
  (let ((loaded (neoment-room--loaded-message room-id id)))
    (if loaded
        (funcall callback loaded)
      (neoment-api-request
       'get (neoment-api-room-path room-id "event" id)
       :callback
       (lambda (result)
         (let ((data (plist-get result :ok)))
           (if (and (consp data)
                    (or (alist-get 'content data)
                        (neoment-events--redacted-p data)))
               (neoment-decrypt-events
                room-id (list data)
                (lambda (events)
                  (funcall callback
                           (neoment-events--event-message-fields room-id (car events)))))
             (funcall callback :unavailable))))))))

(defun neoment-room--show-room-buffer (room-id callback &optional what)
  "Select the room buffer of ROOM-ID, opening it when needed, then call CALLBACK.
CALLBACK is called with the buffer, made current, once the buffer shows
its messages, as `neoment-room-open' calls its ON-READY: at once when it
exists or shows kept messages, else after its first history page, so
that no search or second history load starts before that page arrives.
An existing buffer whose first page failed loads it again first.
When the buffer opened here is killed before that page arrives,
CALLBACK is not called, even when the room was opened again meanwhile.
When that page is already loading, say so and do nothing else.  The
current buffer is kept when it is the room buffer.
WHAT names the message to reach in the message shown when the buffer was
killed meanwhile, and defaults to \"pinned message\"."
  (let* ((existing (neoment-room--find-buffer room-id))
         (window (and existing (get-buffer-window existing)))
         (room (neoment-get-room room-id))
         ;; Its first page failed: it shows nothing yet.
         (empty (and existing
                     (neoment-room-is-tracked room)
                     (null (neoment-room-prev-batch room))
                     (zerop (hash-table-count (neoment-room-messages room)))))
         (ready (lambda ()
                  (if (not empty)
                      (funcall callback existing)
                    (let ((generation (neoment-room-history-generation room)))
                      (neoment-room-load-more
                       room-id existing
                       (lambda ()
                         (if (and (eql generation (neoment-room-history-generation room))
                                  (buffer-live-p existing))
                             (progn (set-buffer existing)
                                    (funcall callback existing))
                           (neoment-notify--message
                            (format "The room buffer was closed before the %s was reached"
                                    (or what "pinned message"))
                            'warn)))))))))
    (cond
     ((and existing (buffer-local-value 'neoment-room--first-load existing))
      (neoment-notify--message "Already loading"))
     ((and (eq major-mode 'neoment-room-mode)
           (equal neoment--room-id room-id)
           (null neoment--thread-root-id))
      (funcall ready))
     (window
      (select-window window)
      (set-buffer existing)
      (funcall ready))
     ((and existing empty)
      (neoment-room-open room-id)
      (set-buffer existing)
      (funcall ready))
     (t
      ;; Opening does not advance the generation; killing the buffer
      ;; opened here does, even when the room is opened again (with
      ;; its own jump) before this page arrives.
      (let ((generation (neoment-room-history-generation
                         (neoment-get-room room-id))))
        (neoment-room-open
         room-id
         (lambda ()
           (if-let* (((eql generation (neoment-room-history-generation
                                       (neoment-get-room room-id))))
                     (buffer (neoment-room--find-buffer room-id)))
               (progn (set-buffer buffer)
                      (funcall callback buffer))
             (neoment-notify--message
              (format "The room buffer was closed before the %s was reached"
                      (or what "pinned message"))
              'warn)))))))))

(defun neoment-room--show-thread-reply (buffer id what)
  "Move to the reply ID in the thread BUFFER, made current.
Return non-nil when it is shown.  WHAT names the message in messages."
  (set-buffer buffer)
  (or (neoment-room--goto-message id what)
      ;; A new thread buffer is only rendered later.
      (progn (neoment-room-render-buffer)
             (neoment-room--goto-message id what))))

(defun neoment-room--thread-reply-not-found (what)
  "Show that the message WHAT names was not found in its thread."
  (neoment-notify--message (format "The %s was not found in its thread" what) 'warn))

(defun neoment-room--page-to-thread-reply (room-id root-id id what)
  "Load pages of ROOM-ID's thread ROOT-ID until its reply ID is shown.
Pages are loaded without asking until the reply is shown in the thread
buffer, the thread ends, or a request fails; then, or at once when the
server does not support thread history, show that it was not found.
WHAT names the message in messages."
  (let* ((buffer (neoment-room--find-buffer room-id root-id))
         (room (and buffer (neoment-has-room room-id)))
         (entry (and room (neoment-room--thread-entry room root-id))))
    (cond
     ((null buffer) (neoment-room--thread-reply-not-found what))
     ((neoment-room--show-thread-reply buffer id what))
     ((or (null entry)
          (plist-get entry :unsupported)
          (plist-get entry :failed)
          (plist-get entry :loading)
          (eq (plist-get entry :next) 'end))
      (neoment-room--thread-reply-not-found what))
     (t
      (neoment-notify--message "Loading more replies...")
      (neoment-room--fetch-thread
       room root-id
       (lambda (_result)
         (neoment-room--page-to-thread-reply room-id root-id id what)))))))

(defun neoment-room--goto-thread-reply (room-id root-id id &optional what)
  "Open the thread ROOT-ID of ROOM-ID and move to its reply ID there.
When the thread buffer does not show it at once, wait for the thread
page that is loading, then load older pages of the thread, see
`neoment-room--page-to-thread-reply'.  WHAT names the message in
messages, and defaults to \"pinned message\"."
  (let ((what (or what "pinned message"))
        (minibuffer (and (window-minibuffer-p) (selected-window)))
        ;; nil while opening, then `ready' when the thread's history
        ;; arrived first, `waiting' while it is awaited, or `done'.
        (state nil))
    (neoment-room-open-thread-buffer
     room-id root-id nil
     (lambda ()
       (pcase state
         ('waiting (setq state 'done)
                   (neoment-room--page-to-thread-reply room-id root-id id what))
         ('nil (setq state 'ready)))))
    ;; The history may arrive while the user is typing there.
    (when minibuffer (select-window minibuffer))
    (let ((buffer (neoment-room--find-buffer room-id root-id)))
      (cond
       ((null buffer)
        (setq state 'done)
        (neoment-room--thread-reply-not-found what))
       ((neoment-room--show-thread-reply buffer id what)
        (setq state 'done))
       ((eq state 'ready)
        (setq state 'done)
        (neoment-room--page-to-thread-reply room-id root-id id what))
       (t (setq state 'waiting))))))

(defun neoment-room--goto-pinned-reply (room-id id message &optional what)
  "Go to the pinned thread reply MESSAGE, whose event id is ID, of ROOM-ID.
The thread buffer opens on the reply.  When the root is not loaded, it
is fetched first, so that a thread that cannot be shown is reported;
no room history is loaded.  WHAT names the message in messages, and
defaults to \"pinned message\"."
  (let ((what (or what "pinned message"))
        (root-id (neoment-message-thread-root-id message)))
    (if (neoment-room--loaded-message room-id root-id)
        (neoment-room--goto-thread-reply room-id root-id id what)
      (neoment-room--fetch-pinned-event
       room-id root-id
       (lambda (root)
         (if (not (neoment-message-p root))
             (neoment-notify--error
              (format "The thread of the %s is not available" what))
           (neoment-room--goto-thread-reply room-id root-id id what)))))))

(defun neoment-room--goto-pinned (room-id id message &optional what)
  "Go to the pinned MESSAGE, whose event id is ID, of ROOM-ID.
MESSAGE is a message or `:unavailable'.  A thread reply is shown in its
thread buffer.  Any other message is shown in the room buffer, loading
the messages around it when needed, see `neoment-room--goto-event'.  A
message from an ignored user is hidden, so it is refused without
loading anything.  WHAT names the message in every message shown, and
defaults to \"pinned message\"."
  (let ((what (or what "pinned message")))
    (cond
     ((not (neoment-message-p message))
      (neoment-notify--error (format "The %s is not available" what)))
     ((neoment-user-ignored-p (neoment-message-sender message))
      (neoment-notify--error (format "The %s is from an ignored user" what)))
     ((neoment-message-thread-root-id message)
      (neoment-room--goto-pinned-reply room-id id message what))
     (t (neoment-room--goto-event room-id id :what what :message message)))))

(defun neoment-room-goto-pinned-at-point ()
  "Go to the message named by the pin notice at point.
Anywhere else, compose a message."
  (interactive)
  ;; The line's own property: the keymap is rear-sticky, so it is also
  ;; active at the start of the line after the notice.
  (let ((id (get-text-property (line-beginning-position) 'neoment-pinned-id))
        (room-id neoment--room-id))
    (if (not (and id room-id))
        (neoment-room-compose)
      (unless (neoment-room--loaded-message room-id id)
        (neoment-notify--message "Loading pinned messages..."))
      (neoment-room--fetch-pinned-event
       room-id id
       (lambda (message) (neoment-room--goto-pinned room-id id message))))))

(defun neoment-room--pinned-label (room-id id message)
  "Return the completion label of the pinned MESSAGE with id ID in ROOM-ID.
It is \"TIME  SENDER: FIRST-LINE\", the first line cut to 80 columns,
or \"[Unavailable message] ID\" when MESSAGE is `:unavailable'.  The
message of an ignored user shows neither its sender nor its text:
\"TIME  Message from an ignored user\"."
  (cond
   ((not (neoment-message-p message))
    (format "[Unavailable message] %s" id))
   ((neoment-user-ignored-p (neoment-message-sender message))
    (format "%s  Message from an ignored user"
            (neoment-room--pinned-time (neoment-message-timestamp message))))
   (t
    (format "%s  %s: %s"
            (neoment-room--pinned-time (neoment-message-timestamp message))
            (neoment-display-name (neoment-message-sender message) room-id)
            (neoment-room--first-line message 80)))))

(defun neoment-room--pinned-choices (room-id entries)
  "Return the completion choices of the pinned ENTRIES of ROOM-ID.
ENTRIES is a list of (ID . MESSAGE).  Each choice is (ENTRY . LABEL),
with \" (N)\" added to a label already taken."
  (let ((seen (make-hash-table :test 'equal)))
    (mapcar (lambda (entry)
              (let* ((label (neoment-room--pinned-label room-id (car entry) (cdr entry)))
                     (count (1+ (gethash label seen 0))))
                (puthash label count seen)
                (cons entry (if (= count 1) label (format "%s (%d)" label count)))))
            entries)))

(defun neoment-room--choose-pinned (room-id entries)
  "Ask for one of the pinned ENTRIES of ROOM-ID and go to it.
ENTRIES is a list of (ID . MESSAGE), newest pin first."
  (let* ((choices (neoment-room--pinned-choices room-id entries))
         (label (completing-read "Pinned message: "
                                 (neoment-moderation--choice-table choices)
                                 nil t))
         (entry (car (rassoc label choices))))
    (when entry
      (neoment-room--goto-pinned room-id (car entry) (cdr entry)))))

(defun neoment-room-list-pinned ()
  "Choose a pinned message of the room and go to it.
The pin list is read from the server, newest pin first; pinned events
that are not loaded are fetched first."
  (interactive)
  (let ((room-id neoment--room-id))
    (when (neoment-moderation--ensure-joined room-id)
      (neoment-room--fetch-pinned
       room-id
       (lambda (pinned err)
         (cond
          (err (neoment-room--pinned-load-error err))
          ((null pinned)
           (neoment-notify--message "No pinned messages in this room"))
          (t
           (let* ((ids (reverse pinned))
                  (found (make-hash-table :test 'equal))
                  (remaining (length ids)))
             ;; The question replaces this message.
             (unless (seq-every-p (lambda (id) (neoment-room--loaded-message room-id id))
                                  ids)
               (neoment-notify--message "Loading pinned messages..."))
             (dolist (id ids)
               (neoment-room--fetch-pinned-event
                room-id id
                (lambda (message)
                  (puthash id message found)
                  (when (zerop (cl-decf remaining))
                    (neoment-room--choose-pinned
                     room-id (mapcar (lambda (id) (cons id (gethash id found)))
                                     ids))))))))))))))

(defconst neoment-room--more-threads-label "Load more threads..."
  "Label of the thread list entry loading the next page of threads.")

(defun neoment-room--thread-label (room-id root)
  "Return the thread list label of ROOT, a thread root event of ROOM-ID.
It is \"TIME  SENDER: FIRST-LINE  (N replies)\": TIME is that of the
latest reply, else the root's, FIRST-LINE is cut to 80 columns, and N
is the server's reply count.  A root from an ignored user shows
neither its sender nor its text: \"TIME  Thread from an ignored user\"."
  (let* ((message (neoment-events--event-message-fields room-id root))
         (thread (neoment-events--get root 'unsigned 'm.relations 'm.thread))
         (latest (and (consp thread) (alist-get 'latest_event thread)))
         (latest-ts (and (consp latest) (alist-get 'origin_server_ts latest)))
         (count (and (consp thread) (alist-get 'count thread)))
         (time (neoment-room--pinned-time
                (if (numberp latest-ts) latest-ts (neoment-message-timestamp message)))))
    (if (neoment-user-ignored-p (neoment-message-sender message))
        (format "%s  Thread from an ignored user" time)
      (format "%s  %s: %s  (%s)"
              time
              (neoment-display-name (neoment-message-sender message) room-id)
              (neoment-room--first-line message 80)
              (if (eql count 1)
                  "1 reply"
                (format "%d replies" (if (natnump count) count 0)))))))

(defun neoment-room--thread-choices (room-id roots decrypted)
  "Return the completion choices of the thread ROOTS of ROOM-ID.
ROOTS is a list of root events, and DECRYPTED the same ones as they are
shown.  Each choice is (ROOT . LABEL), with \" (N)\" added to a label
already taken."
  (let ((seen (make-hash-table :test 'equal)))
    (cl-mapcar (lambda (root shown)
                 (let* ((label (neoment-room--thread-label room-id shown))
                        (count (1+ (gethash label seen 0))))
                   (puthash label count seen)
                   (cons root (if (= count 1) label (format "%s (%d)" label count)))))
               roots decrypted)))

(defun neoment-room--choose-thread (room-id include roots decrypted next)
  "Ask for one of the thread ROOTS of ROOM-ID and open it.
ROOTS is a list of root events, in the server's order, and DECRYPTED is
as in `neoment-room--thread-choices'.  NEXT, when
non-nil, is the token of the next page of threads: a last entry then
loads it, with INCLUDE as in `neoment-room--list-threads-page', and
asks again."
  (let* ((choices (append (neoment-room--thread-choices room-id roots decrypted)
                          (and next (list (cons :more neoment-room--more-threads-label)))))
         (label (completing-read "Thread: " (neoment-moderation--choice-table choices)
                                 nil t))
         (choice (car (rassoc label choices))))
    (cond
     ((eq choice :more)
      (neoment-room--list-threads-page room-id include next roots))
     ((consp choice)
      (neoment-room-open-thread-buffer room-id (alist-get 'event_id choice) choice)))))

(defun neoment-room--list-threads-page (room-id include from roots)
  "Load a page of the threads of ROOM-ID and ask for one.
INCLUDE is \"all\" or \"participated\", and FROM the token of the page,
or nil for the first one.  ROOTS are the root events of the pages
loaded before, offered first.  A page that arrives after the client
changed, or after the room was untracked or its messages cleared, is
ignored."
  (let* ((client neoment--client)
         (room (neoment-get-room room-id))
         (batches (neoment-room-thread-batches room)))
    (neoment-api-room-threads
     room-id include from
     (lambda (result)
       (when (neoment-room--thread-request-room client room-id batches)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (if (neoment-room--unsupported-endpoint-p err)
                  "This server does not support thread lists"
                (concat "Failed to load the threads: " (neoment-http-error-message err))))
           (let* ((data (plist-get result :ok))
                  (chunk (alist-get 'chunk data))
                  (token (alist-get 'next_batch data))
                  (all (append roots
                               (seq-filter (lambda (root)
                                             (and (consp root)
                                                  (stringp (alist-get 'event_id root))))
                                           (and (listp chunk) chunk)))))
             (if (null all)
                 (neoment-notify--message "No threads in this room")
               (neoment-decrypt-events
                room-id all
                (lambda (decrypted)
                  (when (neoment-room--thread-request-room client room-id batches)
                    (neoment-room--choose-thread
                     room-id include all decrypted
                     (and (stringp token) (not (string-empty-p token)) token)))))))))))))

(defun neoment-room-list-threads (&optional participated)
  "Choose one of the room's threads and open it.
The threads are read from the server, newest activity first; with a
prefix argument PARTICIPATED, only the threads the user took part in.
A thread whose root is older than the loaded messages opens too."
  (interactive "P")
  (let ((room-id neoment--room-id))
    (when (neoment-moderation--ensure-joined room-id)
      (neoment-room--list-threads-page
       room-id (if participated "participated" "all") nil nil))))

(defun neoment-room-toggle-pin ()
  "Pin the message under the cursor, or unpin it when it is pinned.
The pin list is read from the server first, so pins added meanwhile
by others are kept.  A message counts as pinned by its original id or
the id of its edit; a pin uses the original id.  State messages and
messages not loaded yet cannot be pinned, redacted messages can only
be unpinned."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let ((message (neoment-room-message-at-point))
        (room-id neoment--room-id))
    (when message
      (cond
       ((neoment-message-is-state message)
        (neoment-notify--error "Only messages can be pinned"))
       ((neoment-message-placeholder message)
        (neoment-notify--error "This message is not loaded yet"))
       (t
        (when-let* ((room (neoment-moderation--ensure-joined room-id)))
          (when (neoment-moderation--allowed-p
                 (neoment-moderation--state-check
                  room "m.room.pinned_events" "pin messages"))
            ;; The indicator shows for the original id and the edit's,
            ;; so both are unpinned; a pin is always the original id.
            (let ((id (neoment-message-effective-id message))
                  (alias (neoment-message-id message)))
              (neoment-room--fetch-pinned
               room-id
               (lambda (pinned err)
                 (let* ((new (and (null err)
                                  (neoment-events-toggle-pinned pinned id alias)))
                        (pinning (and (null err)
                                      (not (or (member id pinned)
                                               (member alias pinned))))))
                   (cond
                    (err (neoment-room--pinned-load-error err))
                    ;; A redacted message that is pinned can still be
                    ;; unpinned.
                    ((and pinning (neoment-message-was-redacted message))
                     (neoment-notify--error "Redacted messages cannot be pinned"))
                    (t
                     (neoment-api-send-state
                      room-id "m.room.pinned_events" ""
                      (neoment-events-pinned-content new)
                      (lambda (result)
                        (if-let* ((err (plist-get result :error)))
                            (neoment-moderation--report-error
                             err "pin messages" nil room-id)
                          (neoment-notify--message
                           (if pinning "Message pinned" "Message unpinned"))))))))))))))))))

(defun neoment-room--may-pin-p ()
  "Return non-nil when the user may pin messages in the menu's room."
  (neoment-room--menu-allows-p
   (lambda (room) (neoment-room-can-send-state-p room "m.room.pinned_events"))))

;;;; Reply quote

(defun neoment-room--quote-line-p ()
  "Return non-nil when point is on a line of a reply quote."
  ;; Look at the end: a header line starts with the margin anchor.
  (get-text-property (max (point-min) (1- (line-end-position)))
                     'neoment-reply-quote))

(defun neoment-room--quote-bounds (id)
  "Return (QUOTE-END . MESSAGE-END) of the message ID, or nil when not shown.
ID is compared with `eq'."
  (let ((start (text-property-any (point-min) (point-max) 'neoment-message id)))
    (when start
      (let* ((next (next-single-property-change start 'neoment-message))
             (end (if next (1- next) (point-max))))
        (cons (previous-single-property-change end 'neoment-reply-quote nil start)
              end)))))

(defun neoment-room--toggle-quote (id)
  "Expand or cut the reply quote of the message ID at point.
Point stays on the same text, or goes to the end of the quote when its
text gets hidden."
  (let ((quoted (neoment-room--quote-line-p))
        (image (get-text-property (line-beginning-position) 'neoment-image))
        ;; Count from the end of the quote: the render also draws pending
        ;; changes, which can be before the message or at its end.
        ;; A pending edit can have replaced the id string.
        (offset (- (point) (car (neoment-room--quote-bounds
                                 (get-text-property (line-beginning-position)
                                                    'neoment-message))))))
    (setq neoment-room--expanded-quotes
          (if (member id neoment-room--expanded-quotes)
              (remove id neoment-room--expanded-quotes)
            (cons id neoment-room--expanded-quotes)))
    (neoment-room--render-current)
    (let ((bounds (neoment-room--quote-bounds id)))
      (when (and bounds (not image))
        (goto-char (if quoted
                       (min (point) (car bounds))
                     (min (+ (car bounds) offset) (cdr bounds))))))))

(defun neoment-room-toggle-reply-quote ()
  "Expand or cut the reply quote of the message under the cursor.
See `neoment-reply-quote-max-lines'.  The choice lasts until the buffer
is killed."
  (interactive)
  (let ((message (neoment-room-message-at-point)))
    (when message
      (let ((replied (neoment-room-replied-message
                      (neoment-room--buffer-room) message)))
        (cond
         ((null replied)
          (neoment-notify--error "This message is not replying to another message"))
         ((or (neoment-message-placeholder replied)
              (neoment-user-ignored-p (neoment-message-sender replied))
              (not (neoment-room--truncate-quote
                    (neoment-room--quote-text-lines replied))))
          (neoment-notify--message "The reply quote is already shown in full"))
         (t (neoment-room--toggle-quote (neoment-message-effective-id message))))))))

;;;; Membership

(defun neoment-room-leave (&optional forget)
  "Leave the current room, after a confirmation.
With FORGET (the prefix argument), forget the room too.  Otherwise
`neoment-forget-on-leave' decides whether it is forgotten."
  (interactive "P")
  (neoment-room--ensure-room-buffer)
  (let* ((room-id neoment--room-id)
         (name (neoment-room-display-name room-id))
         (action
          (if (and (not forget) (eq neoment-forget-on-leave 'ask))
              (pcase (car (read-multiple-choice
                           (format "Leave the room %s?" name)
                           '((?l "Leave") (?f "Leave and forget") (?c "Cancel"))))
                (?l 'leave)
                (?f 'forget))
            (and (y-or-n-p (format "Are you sure you want to leave the room %s? " name))
                 (if (or forget (eq neoment-forget-on-leave t)) 'forget 'leave)))))
    (when action
      (neoment-api-leave
       room-id
       (lambda (result)
         (let ((err (plist-get result :error)))
           (cond
            ((null err)
             (if (eq action 'forget)
                 (neoment-rooms-forget-left room-id name)
               (neoment-notify--message (concat "Left room " name)))
             (neoment-rooms-refresh))
            ((string-search "Not a known room" (neoment-http-error-message err))
             (neoment-remove-room room-id)
             (neoment-notify--message (format "Removed room %s from list" name))
             (neoment-rooms-refresh))
            (t (neoment-notify--error
                (concat "Error leaving room: " (neoment-http-error-message err)))))))))))

(defun neoment--existing-dm (user-id)
  "Return the id of a room with exactly the user and USER-ID, or nil."
  (let ((me (neoment-user-id)))
    (seq-some (lambda (room)
                (let ((members (neoment-room-members-list room)))
                  (and (= (length members) 2)
                       (member me members) (member user-id members)
                       (neoment-room-id room))))
              (neoment-rooms))))

;;;###autoload
(defun neoment-join (target)
  "Join TARGET: a room id, an alias, or a user id (direct message)."
  (interactive (list (read-string "Room id, alias or user: ")))
  (cond
   ((not (neoment-logged-in-p))
    (neoment-notify--error "Not logged in"))
   ((string-prefix-p "@" target)
    (neoment--open-or-create-dm target))
   (t (neoment-room--join-or-open target nil))))

(defun neoment--open-or-create-dm (user-id)
  "Open the direct message with USER-ID, or create one.
An existing room with exactly the user and USER-ID is opened; otherwise
a direct chat inviting USER-ID is created and opened, encrypted when the
encryption helper is installed."
  (let ((existing (neoment--existing-dm user-id)))
    (if existing
        (progn (neoment-notify--message (concat "Opening existing DM with " user-id))
               (neoment-rooms-open-room existing))
      (neoment-notify--message (format "Creating DM with %s..." user-id))
      (neoment-api-create-dm
       user-id (neoment-encryption-installed-p)
       (lambda (result)
         (if (plist-get result :error)
             (neoment-notify--error
              (concat "Failed to create DM: "
                      (neoment-http-error-message (plist-get result :error))))
           (neoment-notify--message (concat "Created DM with " user-id))
           (neoment-rooms-open-room-when-free (plist-get result :ok) nil user-id)))))))

(defun neoment--direct-message-to (user)
  "Open or create the direct message with USER, a user id.
Show `Not a user id: USER' when USER is not one."
  (if (neoment-moderation--user-id-p user)
      (neoment--open-or-create-dm user)
    (neoment-notify--error (concat "Not a user id: " user))))

;;;###autoload
(defun neoment-direct-message (&optional target)
  "Open the direct message with TARGET, or create one.
TARGET is a user id, or a name or partial id searched in the user
directory, the user picked from the results being used.  Interactively,
read it with completion over the members of the direct chats and small
joined rooms; any text is accepted.  A blank TARGET does nothing.
A new direct message is encrypted when the encryption helper is
installed; an existing one is opened as it is."
  (interactive
   (list (and (neoment-logged-in-p)
              (neoment-moderation--read-from
               "Direct message (user id or name): "
               (neoment-moderation--invite-candidates nil)))))
  (let* ((target (and (stringp target) (string-trim target)))
         (target (and target (not (string-empty-p target)) target)))
    (cond
     ((not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in"))
     ((null target) nil)
     ((neoment-moderation--user-id-p target)
      (neoment--open-or-create-dm target))
     ((neoment-moderation--search-term target)
      (neoment-moderation-search-user
       (neoment-moderation--search-term target) "Direct message" nil
       #'neoment--direct-message-to))
     (t (neoment-notify--error (concat "Not a user id: " target))))))

(defun neoment-room--join-or-open (target via &optional name)
  "Open the joined room TARGET, an id or an alias, or join it.
The join goes through the servers VIA and opens the room on success,
unless the minibuffer is busy.  NAME (default: TARGET) names the room
when it cannot be opened.  A M_FORBIDDEN join offers a knock through
VIA (see `neoment-room--offer-knock'); any other error is shown."
  (let ((existing (neoment-room--joined-id target)))
    (if existing
        (progn (neoment-notify--message (format "Room %s already joined. Opening..." target))
               (neoment-rooms-open-room existing))
      (neoment-api-join
       target via
       (lambda (result)
         (let ((err (plist-get result :error)))
           (cond
            ((null err)
             (neoment-notify--message (concat "Successfully joined room " target))
             (neoment-rooms-open-room-when-free (plist-get result :ok) nil
                                                (or name target)))
            ((equal (plist-get err :errcode) "M_FORBIDDEN")
             (neoment-room--offer-knock target err via))
            (t (neoment-room--join-failed target err)))))))))

(defun neoment-room--joined-id (target)
  "Return the id of the joined room TARGET, an id or an alias, or nil."
  (if (string-prefix-p "!" target)
      (and (neoment-room-is-member-p target) target)
    (seq-some (lambda (room)
                (and (member target (neoment-room-aliases room))
                     (neoment-room-is-member-p (neoment-room-id room))
                     (neoment-room-id room)))
              (neoment-rooms))))

(defun neoment-room--join-failed (target err &optional hint)
  "Show that joining TARGET failed with the error ERR.
With HINT non-nil, add that the user can knock with `neoment-knock'."
  (neoment-notify--error
   (format "Failed to join room %s: %s%s" target (neoment-http-error-message err)
           (if hint " (run M-x neoment-knock to knock)" ""))))

(defun neoment-room--offer-knock (target err &optional via)
  "Offer to knock on TARGET after its join failed with M_FORBIDDEN ERR.
The room summary tells whether the room accepts knocks and the
user's membership in it.  A banned user gets the join error ERR; a
user who already knocked is told so.  When the room does not accept
knocks, or the summary is unavailable, show the join error ERR.
The summary request and the knock go through the servers VIA."
  (neoment-api-room-summary
   target via
   (lambda (result)
     (let* ((summary (plist-get result :ok))
            (membership (alist-get 'membership summary))
            (room-id (alist-get 'room_id summary)))
       (cond
        ((equal membership "ban")
         (neoment-room--join-failed target err))
        ((or (equal membership "knock")
             (and (stringp room-id) (neoment-room-knocked-p room-id)))
         (neoment-notify--message
          (format "You already knocked on %s; waiting for a member to accept"
                  target)))
        ((member (alist-get 'join_rule summary) '("knock" "knock_restricted"))
         ;; Ask from the command loop, not from the HTTP callback.
         (neoment--defer (neoment-room--knock-prompt target err via)))
        (t (neoment-room--join-failed target err)))))))

(defun neoment-room--knock-prompt (target err &optional via)
  "Return a function asking whether to knock on TARGET.
ERR is the join error, shown when the user answers no.  When the
question cannot be asked (for example, another minibuffer is
active) or the user quits, the join error is shown with a hint to
run `neoment-knock'.  The knock goes through the servers VIA."
  (lambda ()
    (condition-case nil
        (if (y-or-n-p (concat "This room requires knocking." " Knock? "))
            (neoment-room--knock target (read-string "Reason (optional): ") via)
          (neoment-room--join-failed target err))
      ((error quit) (neoment-room--join-failed target err t)))))

(defun neoment-room--knock (target reason &optional via)
  "Knock on TARGET with REASON through the servers VIA and report the result."
  (neoment-api-knock
   target reason via
   (lambda (result)
     (if (plist-get result :error)
         (neoment-notify--error
          (format "Failed to knock on room %s: %s" target
                  (neoment-http-error-message (plist-get result :error))))
       (neoment-notify--message
        (format "Knocked on %s; you'll be invited once a member accepts" target))))))

;;;###autoload
(defun neoment-knock (target reason)
  "Knock on TARGET, a room id or alias, with the optional REASON.
A member of the room accepts the knock by inviting the user."
  (interactive (list (read-string "Room id or alias: ")
                     (read-string "Reason (optional): ")))
  (let ((target (string-trim target)))
    (cond
     ((not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in"))
     ((string-empty-p target)
      (neoment-notify--error "Enter a room id or alias to knock on"))
     ((string-prefix-p "@" target)
      (neoment-notify--error
       (format "Cannot knock on the user %s; enter a room id or alias" target)))
     (t
      (let ((joined (neoment-room--joined-id target)))
        (cond
         (joined
          (neoment-notify--message (format "Room %s already joined. Opening..." target))
          (neoment-rooms-open-room joined))
         ((neoment-has-invited-room target)
          (neoment-notify--message
           (format "You are already invited to %s; accept the invite instead of knocking"
                   target)))
         (t (neoment-room--knock target reason))))))))

;;;; Room upgrades

(defun neoment-room--server-part (id)
  "Return the server part of the Matrix ID, after its first `:', or nil."
  (and (stringp id)
       (string-match ":\\(.+\\)\\'" id)
       (substring id (1+ (string-search ":" id)))))

(defun neoment-room--upgrade-via (room target-id sender)
  "Return the servers to join TARGET-ID through, from ROOM.
They are, in order and without repeats: the server part of TARGET-ID
when it has one, the server of SENDER (the user who sent the tombstone
or the create event), and the three most common servers among the
members of ROOM, leaving out the user's own server, which
`neoment-api--via' already adds."
  (let ((counts nil)
        (own (neoment-api-server-name)))
    (dolist (member (neoment-room-members-list room))
      (when-let* ((server (neoment-room--server-part member))
                  ((not (equal server own))))
        (let ((entry (assoc server counts)))
          (if entry
              (setcdr entry (1+ (cdr entry)))
            (push (cons server 1) counts)))))
    (delete-dups
     (delq nil
           (append (list (neoment-room--server-part target-id)
                         (neoment-room--server-part sender))
                   (mapcar #'car
                           (seq-take (sort (nreverse counts)
                                           (lambda (a b) (> (cdr a) (cdr b))))
                                     3)))))))

(defun neoment-room--goto-upgrade-room (room target-id sender)
  "Go to the upgrade room TARGET-ID from ROOM.
Open it when the user is a member; otherwise join it through the
servers of `neoment-room--upgrade-via' for SENDER, and open it."
  (if (neoment-room-is-member-p target-id)
      (neoment-rooms-open-room target-id)
    (neoment-notify--message (format "Joining %s..." target-id))
    (neoment-room--join-or-open
     target-id (neoment-room--upgrade-via room target-id sender))))

(defun neoment-room--current-room ()
  "Return the joined room of the current room buffer, or nil."
  (and neoment--room-id (neoment-has-room neoment--room-id)))

(defun neoment-room--replacement (room)
  "Return the replacement room id of the tombstoned ROOM, or nil."
  (and room (plist-get (neoment-room-tombstone room) :replacement-room)))

(defun neoment-room-goto-replacement ()
  "Go to the room that replaced the current room after an upgrade.
A room the user is a member of opens; otherwise it is joined, then
opened."
  (interactive)
  (let* ((room (neoment-room--current-room))
         (tombstone (and room (neoment-room-tombstone room)))
         (replacement (neoment-room--replacement room)))
    (cond
     ((not tombstone)
      (neoment-notify--message "This room has not been upgraded"))
     ((not replacement)
      (neoment-notify--message "This room's upgrade names no new room"))
     (t (neoment-room--goto-upgrade-room
         room replacement (plist-get tombstone :sender))))))

(declare-function neoment-preview-room "neoment-preview")

(defun neoment-room-goto-predecessor ()
  "Go to the room the current room continues after an upgrade.
A room the user is a member of opens; otherwise the user chooses to
join it, preview it, or cancel."
  (interactive)
  (let* ((room (neoment-room--current-room))
         (predecessor (and room (neoment-room-predecessor room)))
         (target (plist-get predecessor :room-id)))
    (cond
     ((not target)
      (neoment-notify--message "This room does not continue an older room"))
     ((neoment-room-is-member-p target)
      (neoment-rooms-open-room target))
     (t
      (let ((via (neoment-room--upgrade-via room target
                                            (plist-get predecessor :sender))))
        (pcase (car (read-multiple-choice
                     "You are not in the old room"
                     '((?j "Join") (?p "Preview") (?c "Cancel"))))
          (?j (neoment-notify--message (format "Joining %s..." target))
              (neoment-room--join-or-open target via))
          (?p (require 'neoment-preview)
              (neoment-preview-room target via))))))))

(defun neoment-room-follow-upgrade-at-point ()
  "Go to the upgrade room named by the line at point.
On the tombstone notice, go to the new room; on the predecessor line,
go to the old room."
  (interactive)
  ;; `get-pos-property' follows stickiness as the `keymap' property
  ;; does, so at the end of the notice (also `point-max') the line
  ;; before point counts.
  (pcase (get-pos-property (point) 'neoment-upgrade)
    ('replacement (neoment-room-goto-replacement))
    ('predecessor (neoment-room-goto-predecessor))
    (_ (neoment-room-compose))))

(defun neoment-room--may-goto-replacement-p ()
  "Return non-nil when the menu's room names a replacement room."
  (and (neoment-room--replacement (neoment-room--menu-room)) t))

(defun neoment-room--may-goto-predecessor-p ()
  "Return non-nil when the menu's room has a known predecessor."
  (let ((room (neoment-room--menu-room)))
    (and room (neoment-room-predecessor room) t)))

;;;; Other windows

(declare-function neoment-room-info-open "neoment-room-info")
(declare-function neoment-notification-settings-room "neoment-notification-settings")

(defun neoment-room-show-info ()
  "Show information about the current room in a window to the right."
  (interactive)
  (let ((room-id neoment--room-id))
    (require 'neoment-room-info)
    (neoment-room-info-open room-id t)))

(defun neoment-room-notification-settings ()
  "Open the notification settings of the current room."
  (interactive)
  (require 'neoment-notification-settings)
  (neoment-notification-settings-room neoment--room-id))

(defun neoment-room-unload-function ()
  "Remove the cache invalidation hooks before `neoment-room' is unloaded."
  (remove-hook 'after-load-functions #'neoment-room--clear-style-cache-after-load)
  (remove-variable-watcher 'neoment-room-code-language-modes
                           #'neoment-room--clear-style-caches)
  nil)

(provide 'neoment-room)
;;; neoment-room.el ends here
