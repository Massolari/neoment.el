;;; neoment-markdown.el --- Markdown and HTML conversion  -*- lexical-binding: t; -*-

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

;; A lightweight markdown -> HTML converter used when sending, and an
;; HTML -> markdown converter used to display formatted messages.  They
;; are regexp based, not CommonMark: code spans and blocks are replaced
;; by placeholders first, the rest is processed, and the placeholders
;; are put back.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'url-util)

(defconst neoment-markdown--any "\\(?:.\\|\n\\)*?"
  "Regexp matching any text, including newlines, as little as possible.")

(defconst neoment-markdown--fence-open-regexp
  (concat "\\(?:^\\([ \t]*\\)```[ \t]*\\|```\\)"
          "\\([^` \t\n\r\f\v]+\\)[^`\n]*\n")
  "Regexp matching the opening line of a fence with a language.
The language, the first word after the backticks, is group 2.  The
rest of the line, which holds no backtick, is ignored.  Blanks between
the backticks and the language are allowed only when the fence starts
a line, after optional blanks that are group 1; mid-line, the language
must follow the backticks directly, so the closing backticks of a
single-line fence followed by words are not an opening fence.  The
regexp uses no syntax classes, so it matches the same text in every
buffer.")

(defconst neoment-markdown-mention-regexp
  (concat "@[a-zA-Z0-9._=/+-]+:"
          "\\(?:[a-zA-Z0-9-]+\\(?:\\.[a-zA-Z0-9-]+\\)*\\|\\[[0-9a-fA-F:.]+\\]\\)"
          "\\(?::[0-9]+\\)?")
  "Regexp matching a Matrix user id mention.
The whole match is the user id: `@', a localpart of letters, digits and
`._=/+-', `:' and a server name, dot-separated labels of letters, digits
and `-' or a bracketed IPv6 literal, with an optional `:' and digits port.
Punctuation after the id, such as a final `.' or a `:' without digits, is
not part of the match.  The regexp uses no syntax classes, so it matches
the same text in every buffer.")

(defun neoment-markdown--gsub (regexp string function)
  "Replace each match of REGEXP in STRING with the result of FUNCTION.
FUNCTION is called with the list of the match and its groups.
Matches do not overlap and are searched left to right."
  (let ((case-fold-search nil)
        (start 0)
        (parts nil))
    (while (and (<= start (length string)) (string-match regexp string start))
      (let* ((mb (match-beginning 0))
             (me (match-end 0))
             (groups (cl-loop for i from 0 below (/ (length (match-data)) 2)
                              collect (match-string i string))))
        (push (substring string start mb) parts)
        (push (funcall function groups) parts)
        (if (= me mb)
            (progn
              (when (< me (length string))
                (push (substring string me (1+ me)) parts))
              (setq start (1+ me)))
          (setq start me))))
    (when (< start (length string))
      (push (substring string start) parts))
    (apply #'concat (nreverse parts))))

(defun neoment-markdown--replace (regexp string template)
  "Replace each match of REGEXP in STRING with TEMPLATE.
In TEMPLATE, %N stands for group N."
  (neoment-markdown--gsub
   regexp string
   (lambda (groups)
     (replace-regexp-in-string
      "%\\([0-9]\\)"
      (lambda (m) (or (nth (string-to-number (substring m 1)) groups) ""))
      template t t))))

(defun neoment-markdown--literal (from to string)
  "Replace every occurrence of the literal FROM by TO in STRING."
  (string-replace from to string))

(defun neoment-markdown--escape (text)
  "Escape &, < and > in TEXT."
  (thread-last text
               (string-replace "&" "&amp;")
               (string-replace "<" "&lt;")
               (string-replace ">" "&gt;")))

(defun neoment-markdown--escape-attribute (text)
  "Escape TEXT for use in a quoted HTML attribute value.
Like `neoment-markdown--escape', and also escape double and single
quotes."
  (thread-last (neoment-markdown--escape text)
               (string-replace "\"" "&quot;")
               (string-replace "'" "&#39;")))

(defun neoment-markdown--numeric-entity (code)
  "Return the character of the numeric entity CODE, or an empty string."
  (let ((n (string-to-number code)))
    (if (and (> n 0) (characterp n)) (char-to-string n) "")))

(defun neoment-markdown--decode-entities (text)
  "Decode the HTML entities in TEXT."
  (let ((text (thread-last text
                           (string-replace "&lt;" "<")
                           (string-replace "&gt;" ">")
                           (string-replace "&amp;" "&")
                           (string-replace "&quot;" "\"")
                           (string-replace "&#39;" "'")
                           (string-replace "&#x27;" "'"))))
    (neoment-markdown--gsub "&#\\([0-9]+\\);" text
                            (lambda (g) (neoment-markdown--numeric-entity (nth 1 g))))))

;;;; Markdown -> HTML

(defun neoment-markdown--underscore-emphasis (text)
  "Convert the `_text_' emphasis of TEXT to `<em>'.
An `_' opens emphasis only when it is followed by a character other
than `_' and is at the start of TEXT or after a character that is
neither a letter, a digit nor `_'.  It closes at the first later `_'
that is at the end of TEXT or before a character that is neither a
letter, a digit nor `_'; the content may span lines.  The character
after the closing `_' is not consumed, so it can precede the next
opening `_'.  When an opening `_' has no closing one, no later `_' can
have one either, so the scan stops: it is linear in the length of TEXT."
  (let ((case-fold-search nil)
        (start 0)
        (parts nil))
    (while (and (string-match "\\(?:\\`\\|[^[:alnum:]_]\\)\\(_\\)[^_]" text start)
                (let ((open (match-beginning 1)))
                  (when (string-match "_\\(?:[^[:alnum:]_]\\|\\'\\)" text (+ open 2))
                    (let ((close (match-beginning 0)))
                      (push (substring text start open) parts)
                      (push (concat "<em>" (substring text (1+ open) close) "</em>")
                            parts)
                      (setq start (1+ close)))))))
    (push (substring text start) parts)
    (apply #'concat (nreverse parts))))

(defconst neoment-markdown--patterns
  (let ((any neoment-markdown--any))
    `((,(concat "\\*\\*\\(" any "\\)\\*\\*") . "<strong>%1</strong>")
      (,(concat "__\\(" any "\\)__") . "<strong>%1</strong>")
      neoment-markdown--underscore-emphasis
      ("\\*\\([^*\n]*?\\)\\*" . "<em>%1</em>")
      (,(concat "`\\(" any "\\)`") . "<code>%1</code>")
      (,(concat "```\\(" any "\\)```") . "<code>%1</code>")
      (,(concat "```\\([[:alnum:]]+\\)\n\\(" any "\\)\n```")
       . "<pre><code class=\"language-%1\">%2</code></pre>")
      ("\\`[ \t]*[-*][ \t]+\\([^\n]+\\)" . "<li>%1</li>")
      ("\n[ \t]*[-*][ \t]+\\([^\n]+\\)" . "\n<li>%1</li>")
      ("\\`[ \t]*#[ \t]+\\([^\n]+\\)" . "<h1>%1</h1>")
      ("\n[ \t]*#[ \t]+\\([^\n]+\\)" . "\n<h1>%1</h1>")
      ("\\`[ \t]*##[ \t]+\\([^\n]+\\)" . "<h2>%1</h2>")
      ("\n[ \t]*##[ \t]+\\([^\n]+\\)" . "\n<h2>%1</h2>")
      ("\\`[ \t]*###[ \t]+\\([^\n]+\\)" . "<h3>%1</h3>")
      ("\n[ \t]*###[ \t]+\\([^\n]+\\)" . "\n<h3>%1</h3>")))
  "Inline and line patterns of the markdown -> HTML converter.
Each entry is a (REGEXP . TEMPLATE) pair or a function on the text.")

(defun neoment-markdown--apply-patterns (text)
  "Apply `neoment-markdown--patterns' to TEXT.
A pattern is either a (REGEXP . TEMPLATE) pair or a function called
with the text and returning the converted text."
  (dolist (pattern neoment-markdown--patterns text)
    (setq text (if (functionp pattern)
                   (funcall pattern text)
                 (neoment-markdown--replace (car pattern) text (cdr pattern))))))

(defun neoment-markdown--group-items (text)
  "Wrap each run of item lines of TEXT in one list.
An item line is a whole line of the form <li>...</li>.  Items of a run
are separated only by newlines, blank or whitespace-only lines
included, and are joined with nothing between them.  The newlines
around a run are kept."
  (neoment-markdown--gsub
   "^\\(?:<li>.*</li>\\(?:\n[ \t]*\\)*\n\\)*<li>.*</li>$" text
   (lambda (g)
     (concat "<ul>" (replace-regexp-in-string "\n[ \t]*" "" (nth 0 g) t t) "</ul>"))))

(defun neoment-markdown--quotes-and-spoilers (text)
  "Convert the blockquote and spoiler lines of TEXT, escaping the rest."
  (let ((lines nil) (quote nil))
    (cl-flet ((flush ()
                (when quote
                  (push (concat "<blockquote>" (string-join (nreverse quote) "\n")
                                "</blockquote>")
                        lines)
                  (setq quote nil))))
      (dolist (line (split-string text "\n"))
        (cond
         ((string-match "\\`[[:space:]]*>[[:space:]]" line)
          (push (neoment-markdown--escape
                 (replace-regexp-in-string "\\`[[:space:]]*>[[:space:]]*" "" line))
                quote))
         ((string-match-p (concat ">!" neoment-markdown--any "<!") line)
          (flush)
          (push (neoment-markdown--gsub
                 (concat ">![[:space:]]*\\(" neoment-markdown--any "\\)<!") line
                 (lambda (g)
                   (concat "<span data-mx-spoiler>"
                           (neoment-markdown--escape (nth 1 g)) "</span>")))
                lines))
         ((string-match "\\`[[:space:]]*>![[:space:]]*\\(.*\\)" line)
          (flush)
          (push (concat "<span data-mx-spoiler>"
                        (neoment-markdown--escape (match-string 1 line)) "</span>")
                lines))
         (t
          (flush)
          (push (neoment-markdown--escape line) lines))))
      (flush))
    (string-join (nreverse lines) "\n")))

(defun neoment-markdown-to-html (markdown &optional mention-function)
  "Convert the MARKDOWN text to Matrix HTML.
Each user id matching `neoment-markdown-mention-regexp' outside code and
markdown links is kept from formatting.  When MENTION-FUNCTION is
non-nil, it is called with the user id and its result, HTML, goes in
the output instead of the id; it is called once per mention, in the
order they appear.  Without it the id goes in as is."
  (if (or (null markdown) (string-empty-p markdown))
      ""
    (let* ((html markdown)
           (preserved nil)
           (mentions nil)
           (count 0)
           (any neoment-markdown--any))
      (cl-labels ((preserve (kind value)
                    (setq count (1+ count))
                    (let ((placeholder (format "{{%s%d}}" kind count)))
                      (push (cons placeholder value) preserved)
                      placeholder))
                  (fences (text)
                    (setq text (neoment-markdown--gsub
                                (concat neoment-markdown--fence-open-regexp
                                        "\\(" any "\\)\n```")
                                text
                                (lambda (g)
                                  (concat
                                   (or (nth 1 g) "")
                                   (preserve "CODEBLOCK"
                                             (format "<pre><code class=\"language-%s\">%s</code></pre>"
                                                     (neoment-markdown--escape-attribute (nth 2 g))
                                                     (neoment-markdown--escape (nth 3 g))))))))
                    (neoment-markdown--gsub
                     (concat "```\\(" any "\\)```") text
                     (lambda (g)
                       ;; As with a language, the newlines right after
                       ;; the opening fence and before the closing one
                       ;; are not part of the content.
                       (let ((content (nth 1 g)))
                         (when (string-match-p
                                (concat "\\`\n" any "\n\\'") content)
                           (setq content (substring content 1 -1)))
                         (preserve "CODEBLOCK"
                                   (format "<pre><code>%s</code></pre>"
                                           (neoment-markdown--escape content))))))))
        ;; A fence whose lines are all quoted is code inside the quote:
        ;; it is converted without its `> ' prefixes and put back as one
        ;; quote line holding its placeholder.
        (setq html (neoment-markdown--gsub
                    (concat "^[ \t]*>[ \t]+```[^`\n]*\n"
                            "\\(?:[ \t]*>\\(?:[ \t].*\\)?\n\\)*?"
                            "[ \t]*>[ \t]+```")
                    html
                    (lambda (g)
                      (concat "> "
                              (string-replace
                               "\n" "\n> "
                               (fences (replace-regexp-in-string
                                        "^[ \t]*>[ \t]?" "" (nth 0 g))))))))
        (setq html (fences html))
        (setq html (neoment-markdown--gsub
                    (concat "`\\(" any "\\)`") html
                    (lambda (g)
                      (preserve "INLINECODE"
                                (format "<code>%s</code>"
                                        (neoment-markdown--escape (nth 1 g)))))))
        ;; Code is set aside first, so quote and spoiler syntax inside
        ;; it is sent as typed.
        (setq html (neoment-markdown--quotes-and-spoilers html))
        (let ((links nil) (link-count 0))
          ;; Links go first, so a user id in a link's text or URL is not
          ;; set aside as a mention.  The placeholder has characters a
          ;; user id cannot hold, so a mention right before it stops there.
          (setq html (neoment-markdown--gsub
                      (concat "\\[\\(" any "\\)\\](\\(" any "\\))") html
                      (lambda (g)
                        (setq link-count (1+ link-count))
                        (let ((placeholder (format "{{LINK%d}}" link-count)))
                          (push (cons placeholder
                                      (format "<a href=\"%s\">%s</a>" (nth 2 g)
                                              (neoment-markdown--group-items
                                               (neoment-markdown--apply-patterns
                                                (nth 1 g)))))
                                links)
                          placeholder))))
          ;; MENTION-FUNCTION is called here, in the order of the text.
          ;; Its result is put back last, so no later step rewrites it.
          (setq html (neoment-markdown--gsub
                      neoment-markdown-mention-regexp html
                      (lambda (g)
                        (setq count (1+ count))
                        (let ((placeholder (format "{{MENTION%d}}" count)))
                          (push (cons placeholder
                                      (if mention-function
                                          (funcall mention-function (nth 0 g))
                                        (nth 0 g)))
                                mentions)
                          placeholder))))
          (setq html (neoment-markdown--apply-patterns html))
          ;; Group each run of item lines into one list before newlines
          ;; become <br />, so there is no break between items.  Code,
          ;; links and mentions are still placeholders, so they cannot
          ;; look like items or split a run; each link's text was
          ;; grouped on its own above, so no <li> ends up outside a <ul>.
          (setq html (neoment-markdown--group-items html))
          (dolist (link links)
            (setq html (string-replace (car link) (cdr link) html))))
        (setq html (string-replace "\n" "<br />" html))
        (dolist (block preserved)
          (setq html (string-replace (car block) (cdr block) html)))
        (dolist (mention mentions html)
          (setq html (string-replace (car mention) (cdr mention) html)))))))

;;;; HTML -> markdown

(defun neoment-markdown--plain-code (code)
  "Return the converted CODE, inline or fenced, without its markup."
  (cond
   ((string-match "\\`\n```[^\n]*\n\\(\\(?:.\\|\n\\)*?\\)\n```\n\\'" code)
    (match-string 1 code))
   ((string-match "\\``\\(\\(?:.\\|\n\\)*\\)`\\'" code) (match-string 1 code))
   (t code)))

(defun neoment-markdown--spoiler-text (content &optional codes)
  "Return the plain text of the spoiler CONTENT, HTML.
Its tags are dropped, its entities decoded and its code placeholders,
keys of the alist CODES, replaced by the plain code."
  (replace-regexp-in-string
   "{{CODEBLOCK[0-9]+}}"
   (lambda (p)
     (save-match-data
       (neoment-markdown--plain-code (or (cdr (assoc p codes)) p))))
   (neoment-markdown--decode-entities
    (replace-regexp-in-string "<[^>]*>" "" content))
   t t))

(defun neoment-markdown--spoiler (description content &optional codes)
  "Return the markdown of a spoiler with DESCRIPTION and CONTENT.
CONTENT is HTML: its tags are dropped, its entities decoded and its
code placeholders, keys of the alist CODES, replaced by the plain code.
It always goes within `<…>', so the room styler can tell it apart, with `\\',
`<' and `>' escaped by a backslash and newlines written as `\\n'.
DESCRIPTION, also HTML, has its brackets, backticks and newlines replaced so it
stays a valid link text."
  (let* ((text (neoment-markdown--spoiler-text content codes))
         (content (format "<%s>"
                          (string-replace
                           "\n" "\\n"
                           (replace-regexp-in-string "[\\<>]" "\\\\\\&" text))))
         (description
          (and description
               (replace-regexp-in-string
                "[ \t\n]+" " "
                (string-replace
                 "`" "'"
                 (string-replace "[" "(" (string-replace "]" ")" (neoment-markdown--decode-entities
                                                                 description))))))))
    (if description
        (format "[Spoiler for %s](%s)" description content)
      (format "[Spoiler](%s)" content))))

(defun neoment-markdown--replace-spoilers (html function)
  "Replace the spoiler spans of HTML with the result of FUNCTION.
FUNCTION is called with the spoiler description, or nil, and content.
Nested spans are kept in the content.  An unclosed spoiler is left as is."
  (let ((case-fold-search nil)
        (start 0)
        (parts nil))
    (while (string-match "<span data-mx-spoiler\\(?:=\"\\([^\"]*\\)\"\\)?>" html start)
      (let ((mb (match-beginning 0))
            (cb (match-end 0))
            (description (match-string 1 html))
            (depth 1)
            (pos (match-end 0))
            (ce nil))
        (while (and (null ce) (string-match "<span\\b[^>]*>\\|</span>" html pos))
          (setq pos (match-end 0))
          (if (string-prefix-p "</" (match-string 0 html))
              (when (zerop (setq depth (1- depth)))
                (setq ce (match-beginning 0)))
            (setq depth (1+ depth))))
        (push (substring html start mb) parts)
        (if ce
            (progn
              (push (funcall function description (substring html cb ce)) parts)
              (setq start pos))
          (push (substring html mb cb) parts)
          (setq start cb))))
    (push (substring html start) parts)
    (apply #'concat (nreverse parts))))

(defun neoment-markdown--editable-spoiler (content &optional codes)
  "Return the compose syntax `>!TEXT<!' of a spoiler with CONTENT.
TEXT is the plain text of CONTENT, see `neoment-markdown--spoiler-text'
for CODES, on one line: the syntax holds no newline."
  (let ((text (neoment-markdown--spoiler-text content codes)))
    (concat ">!" (string-trim (replace-regexp-in-string "[ \t\n]+" " " text)) "<!")))

(defun neoment-markdown-from-html (html &optional editable)
  "Convert the Matrix HTML to markdown for display.
When EDITABLE is non-nil, the markdown is for the compose buffer, to be
sent again: blockquotes become `> ' lines, spoilers `>!TEXT<!' (without
their reason) and custom emoticons their title or alt text, which
`neoment-markdown-to-html' reads back, instead of their display form."
  (if (or (null html) (string-empty-p html))
      ""
    (let* ((any neoment-markdown--any)
           (md html)
           (preserved nil)
           (count 0))
      (cl-flet ((preserve (text)
                  (setq count (1+ count))
                  (let ((placeholder (format "{{CODEBLOCK%d}}" count)))
                    (push (cons placeholder text) preserved)
                    placeholder)))
        ;; Forwarded notice, before the paragraphs, so its `</p>' is
        ;; not taken for the end of a paragraph followed by another.
        (setq md (neoment-markdown--replace
                  (concat "<p data-mx-forwarded-notice>" any "</p>[ \t\n]*")
                  md "_↪️ Forwarded:_\n\n"))
        ;; Paragraphs and line breaks.  A `</p>' followed by a plain
        ;; `<p>' is separated from it by an empty line; any other
        ;; paragraph ends with a single newline.
        (setq md (replace-regexp-in-string "</p>[ \t\n]*<p>" "</p>\n\n<p>" md t t))
        (setq md (neoment-markdown--replace (concat "<p>\\(" any "\\)</p>\n?") md "%1\n"))
        (setq md (replace-regexp-in-string "\n\\'" "" md))
        (setq md (replace-regexp-in-string "\\`\n" "" md))
        (setq md (thread-last md
                              (string-replace "<br>" "\n")
                              (string-replace "<br/>" "\n")
                              (string-replace "<br />" "\n")))
        ;; Code
        (setq md (neoment-markdown--gsub
                  (concat "<pre><code class=[\"']language-\\([^\"' \t\n\r\f\v]+\\)[^\"']*[\"']>\\("
                          any "\\)</code></pre>")
                  md (lambda (g)
                       (preserve (concat "\n```"
                                         (neoment-markdown--decode-entities (nth 1 g))
                                         "\n"
                                         (neoment-markdown--decode-entities (nth 2 g))
                                         "\n```\n")))))
        (setq md (neoment-markdown--gsub
                  (concat "<pre><code>\\(" any "\\)</code></pre>") md
                  (lambda (g)
                    (preserve (concat "\n```\n"
                                      (neoment-markdown--decode-entities (nth 1 g))
                                      "\n```\n")))))
        (setq md (neoment-markdown--gsub
                  (concat "<code class=[\"']language-\\([^\"]+\\)[\"']>\\(" any "\\)</code>")
                  md (lambda (g)
                       (preserve (concat "\n```" (nth 1 g) "\n" (nth 2 g) "\n```\n")))))
        (setq md (neoment-markdown--gsub
                  (concat "<code>\\(" any "\\)</code>") md
                  (lambda (g)
                    (preserve (concat "`" (neoment-markdown--decode-entities (nth 1 g)) "`")))))
        ;; Rich reply fallback
        (setq md (neoment-markdown--replace
                  (concat "<mx-reply>[[:space:]]*<blockquote>" any
                          "</blockquote>[[:space:]]*</mx-reply>")
                  md ""))
        (setq md (neoment-markdown--replace (concat "<mx-reply>" any "</mx-reply>") md ""))
        ;; Spoilers
        (setq md (neoment-markdown--replace-spoilers
                  md (lambda (description content)
                       (preserve (if editable
                                     (neoment-markdown--editable-spoiler content preserved)
                                   (neoment-markdown--spoiler description content
                                                              preserved))))))
        ;; Blockquotes
        (setq md (neoment-markdown--gsub
                  (concat "<blockquote[^>]*>\\(" any "\\)</blockquote>") md
                  (lambda (g)
                    (mapconcat (lambda (line)
                                 (concat (if editable "> " "┃ ") line "\n"))
                               (split-string (nth 1 g) "\n" t) ""))))
        ;; Emoticons
        (setq md (neoment-markdown--gsub
                  "<img\\([^>]+\\)>" md
                  (lambda (g)
                    (let ((attrs (nth 1 g)))
                      (if (not (string-match-p "data-mx-emoticon" attrs))
                          (nth 0 g)
                        (let ((name (or (and (string-match "title=\"\\([^\"]+\\)\"" attrs)
                                             (match-string 1 attrs))
                                        (and (string-match "alt=\"\\([^\"]+\\)\"" attrs)
                                             (match-string 1 attrs))
                                        "")))
                          (if editable
                              name
                            (format "[img: %s](%s)"
                                    name
                                    (or (and (string-match "src=\"\\([^\"]+\\)\"" attrs)
                                             (match-string 1 attrs))
                                        "")))))))))
        ;; data-md
        (setq md (neoment-markdown--gsub
                  (concat "<\\([[:alnum:]]+\\)[[:space:]]+data-md=[\"']\\(" any
                          "\\)[\"']>\\(" any "\\)</\\([[:alnum:]]+\\)>")
                  md (lambda (g)
                       (let ((value (string-replace "\\" "" (nth 2 g)))
                             (content (nth 3 g)))
                         (if (and (equal (nth 1 g) (nth 4 g))
                                  (not (string-empty-p value)))
                             (concat value content value)
                           content)))))
        ;; Inline formatting, headers, links and lists
        (dolist (rule `(("<strong>\\(%s\\)</strong>" . "**%%1**")
                        ("<b>\\(%s\\)</b>" . "**%%1**")
                        ("<em>\\(%s\\)</em>" . "*%%1*")
                        ("<i>\\(%s\\)</i>" . "*%%1*")
                        ("<del>\\(%s\\)</del>" . "~~%%1~~")
                        ("<s>\\(%s\\)</s>" . "~~%%1~~")
                        ("<strike>\\(%s\\)</strike>" . "~~%%1~~")
                        ("<h1>\\(%s\\)</h1>" . "# %%1")
                        ("<h2>\\(%s\\)</h2>" . "## %%1")
                        ("<h3>\\(%s\\)</h3>" . "### %%1")
                        ("<a href=[\"']\\(%s\\)[\"']>\\(%s\\)</a>" . "[%%2](%%1)")
                        ("\n?<li>\\(%s\\)</li>" . "\n- %%1")
                        ("<ul>\\(%s\\)</ul>" . "%%1")
                        ("<[^>]+>\\(%s\\)</[^>]+>" . "%%1")))
          (setq md (neoment-markdown--replace
                    (replace-regexp-in-string "%s" any (car rule) t t)
                    md (format (cdr rule)))))
        ;; Entities
        (setq md (thread-last md
                              (string-replace "&#39;" "'")
                              (string-replace "&#x27;" "'")
                              (string-replace "&#27;" "\"")
                              (string-replace "&lt;" "<")
                              (string-replace "&gt;" ">")
                              (string-replace "&amp;" "&")
                              (string-replace "&quot;" "\"")))
        (setq md (neoment-markdown--gsub
                  "&#\\([0-9]+\\);" md
                  (lambda (g) (neoment-markdown--numeric-entity (nth 1 g)))))
        ;; Restore code
        (dolist (block preserved)
          (setq md (if (string-prefix-p "\n" (cdr block))
                       (neoment-markdown--gsub (concat " *" (regexp-quote (car block)))
                                               md (lambda (_) (cdr block)))
                     (string-replace (car block) (cdr block) md))))
        md))))

;; Mention pills

(defun neoment-markdown-unlink-mentions (markdown)
  "Replace the mention pills in MARKDOWN by their user ids.
A mention pill is a markdown link `[TEXT](https://matrix.to/#/ID)' whose
ID, percent-decoded, is a whole user id as matched by
`neoment-markdown-mention-regexp'.  TEXT may hold one level of
brackets, as in `[Discord] Carol'.  Other links are kept."
  (neoment-markdown--gsub
   (concat "\\[\\(?:[^][\n]\\|\\[[^][\n]*\\]\\)*\\]"
           "(https://matrix\\.to/#/\\([^)[:space:]]*\\))")
   markdown
   (lambda (groups)
     (let ((id (decode-coding-string (url-unhex-string (nth 1 groups)) 'utf-8)))
       (if (string-match-p (concat "\\`" neoment-markdown-mention-regexp "\\'") id)
           id
         (nth 0 groups))))))

(provide 'neoment-markdown)
;;; neoment-markdown.el ends here
