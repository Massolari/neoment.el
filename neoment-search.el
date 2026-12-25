;;; neoment-search.el --- Message search  -*- lexical-binding: t; -*-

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

;; Searching messages with the homeserver (from /search), in one room or
;; in all joined rooms.  The results are listed in a buffer, one per
;; scope, from which they can be paged through and jumped to.  Encrypted
;; messages can't be searched by the server.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'hl-line)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-notify)
(require 'neoment-rooms)
(require 'neoment-room)

(defcustom neoment-search-order 'recent
  "Order in which a new message search lists its results.
`recent' is newest first, and `rank' most relevant first."
  :type '(choice (const :tag "Newest first" recent)
                 (const :tag "Most relevant first" rank))
  :group 'neoment)

(defcustom neoment-search-page-size 20
  "Number of messages requested per page of a message search."
  :type 'natnum
  :group 'neoment)

(defvar neoment-search--history nil
  "Minibuffer history of the message search terms.")

(defvar-local neoment-search--term nil
  "Search term of the buffer.")

(defvar-local neoment-search--room-id nil
  "Room the buffer searches; nil is all joined rooms.")

(defvar-local neoment-search--origin nil
  "Room a search in all rooms was started from, or nil.")

(defvar-local neoment-search--order "recent"
  "Order of the results of the buffer, \"recent\" or \"rank\".")

(defvar-local neoment-search--limit nil
  "Page size of the search of the buffer.")

(defvar-local neoment-search--results nil
  "Results shown in the buffer, in order, see `neoment-search--result'.")

(defvar-local neoment-search--next-batch nil
  "Page token of the next page, or nil when there is none.")

(defvar-local neoment-search--count nil
  "Number of matches the server gave, or nil.")

(defvar-local neoment-search--highlights nil
  "Strings highlighted in the results: their search term and the server's.")

(defvar-local neoment-search--loading nil
  "Non-nil while a search request of the buffer is in flight.")

(defvar-local neoment-search--failed nil
  "Line shown in place of the results after a failed first page, or nil.")

(defvar-local neoment-search--load 0
  "Number of the latest load of the buffer.
A response whose load number differs from it was superseded and is
dropped.")

(defconst neoment-search--no-result "No result under the cursor"
  "Message shown when no result is on the current line.")

(defconst neoment-search--unsupported "This server does not support message search"
  "Message shown when the server has no message search.")

;;;; Results

(defun neoment-search--one-line (string)
  "Return STRING trimmed, with each run of blanks and line breaks as a space.
A space keeps the text properties of the run, so hidden text stays
hidden."
  (replace-regexp-in-string
   "[ \t\n\r\f\v\u0085\u2028\u2029]+"
   (lambda (blanks) (apply #'propertize " " (text-properties-at 0 blanks)))
   (string-trim string) t t))

(defun neoment-search--message (room-id event)
  "Return the message of the raw EVENT of ROOM-ID, or nil to leave it out.
Edits are left out, and events that are neither redacted nor have a
string `body'."
  (when (and (not (equal (neoment-events--get event 'content 'm.relates_to 'rel_type)
                         "m.replace"))
             (or (neoment-events--redacted-p event)
                 (stringp (neoment-events--get event 'content 'body))))
    (neoment-events--event-message-fields room-id event)))

(defun neoment-search--body (message)
  "Return the styled text of MESSAGE on one line."
  ;; Styling comes first: code blocks and headings need the line breaks.
  (neoment-search--one-line
   (neoment-room--style-body (string-trim (neoment-room--body-text message)))))

(defun neoment-search--sender-name (sender profiles room-id)
  "Return the name of SENDER, a member of ROOM-ID, on one line.
PROFILES is the `profile_info' of the result.  An unknown name is not
fetched: the user id is used."
  (neoment-search--one-line
   (or (neoment-events--non-empty-string
        (neoment-json-get profiles (intern sender) 'displayname))
       (neoment-known-display-name sender room-id))))

(defun neoment-search--context (arrow events profiles room-id)
  "Return the context line (ARROW . TEXT) of the first of EVENTS, or nil.
EVENTS are the events of ROOM-ID on one side of a result, and PROFILES
the `profile_info' of the result."
  (ignore-errors
    (let* ((event (car-safe events))
           (sender (neoment-events--get event 'sender))
           (message (and (stringp sender) (neoment-search--message room-id event))))
      (when message
        (cons arrow (concat (neoment-search--sender-name sender profiles room-id)
                            ": " (neoment-search--body message)))))))

(defun neoment-search--result (item)
  "Return the result to list for ITEM of the response, or nil to leave it out.
It is a plist with the raw `:event', its `:message', the `:room-id' and
`:room-name' it is from, its `:sender-name', `:time' and styled `:body',
and `:context', the (ARROW . TEXT) lines under it.  A malformed ITEM
gives nil."
  (condition-case nil
      (let* (;; Nothing is requested to name a user.
             (neoment-client-fetch-display-name-function nil)
             (event (neoment-json-get item 'result))
             (room-id (neoment-events--get event 'room_id))
             (sender (neoment-events--get event 'sender))
             (timestamp (neoment-events--get event 'origin_server_ts))
             (profiles (neoment-json-get item 'context 'profile_info))
             (message (and (stringp (neoment-events--get event 'event_id))
                           (stringp room-id) (stringp sender) (numberp timestamp)
                           (neoment-search--message room-id event))))
        (when message
          (unless (stringp (neoment-message-thread-root-id message))
            (setf (neoment-message-thread-root-id message) nil))
          (list :event event
                :message message
                :room-id room-id
                :room-name (neoment-search--one-line (neoment-room-display-name room-id))
                :sender-name (neoment-search--sender-name sender profiles room-id)
                :time (neoment-room--pinned-time timestamp)
                :body (neoment-search--body message)
                :context (delq nil
                               (list (neoment-search--context
                                      "↑" (neoment-json-get item 'context 'events_before)
                                      profiles room-id)
                                     (neoment-search--context
                                      "↓" (neoment-json-get item 'context 'events_after)
                                      profiles room-id))))))
    (error nil)))

(defun neoment-search--result-id (result)
  "Return the event id of RESULT, or nil when it is not a result."
  (and (consp result) (alist-get 'event_id (plist-get result :event))))

(defun neoment-search--list (value)
  "Return VALUE when it is a list, else nil."
  (and (proper-list-p value) value))

(defun neoment-search--new-results (items listed)
  "Return the results of the response ITEMS that are not in LISTED."
  (let ((ids (mapcar #'neoment-search--result-id listed))
        (new nil))
    (dolist (item (neoment-search--list items))
      (let* ((result (neoment-search--result item))
             (id (neoment-search--result-id result)))
        (when (and result (not (member id ids)))
          (push id ids)
          (push result new))))
    (nreverse new)))

;;;; Rendering

(defun neoment-search--highlight-regexp (strings)
  "Return the regexp matching any of STRINGS, or nil."
  (when-let* ((strings (delete-dups
                        (seq-remove #'string-blank-p
                                    (mapcar #'neoment-search--one-line strings)))))
    ;; `regexp-opt' only puts "lunches" before "lunch" in the same case.
    (mapconcat #'regexp-quote (seq-sort-by #'length #'> strings) "\\|")))

(defun neoment-search--highlight (text regexp)
  "Return a copy of TEXT with the matches of REGEXP highlighted.
Case is ignored.  A nil REGEXP matches nothing."
  (let ((text (copy-sequence text))
        (case-fold-search t)
        (start 0))
    (while (and regexp (string-match regexp text start))
      (setq start (match-end 0))
      (add-face-text-property (match-beginning 0) start 'neoment-search-match nil text))
    text))

(defun neoment-search--truncate (line)
  "Return the styled LINE cut to 80 columns with `…'.
Hidden markup takes no columns."
  (let ((columns 0)
        (pos 0)
        (end 0))                        ; where the cut leaves room for `…'
    (while (and (< pos (length line)) (<= columns 80))
      (setq columns (+ columns (neoment-room--char-columns line pos))
            pos (1+ pos))
      (when (< columns 80) (setq end pos)))
    (if (> columns 80)
        (concat (substring line 0 end) "…")
      line)))

(defun neoment-search--result-text (result regexp room-id)
  "Return the lines of RESULT, with the matches of REGEXP highlighted.
The name of its room is shown unless it is ROOM-ID, the room searched."
  (propertize
   (string-join
    (cons (concat (propertize (plist-get result :time) 'face 'neoment-comment) "  "
                  (unless (equal (plist-get result :room-id) room-id)
                    (concat (propertize (plist-get result :room-name)
                                        'face 'neoment-room-space)
                            "  "))
                  (plist-get result :sender-name) ": "
                  (neoment-search--highlight (plist-get result :body) regexp))
          (mapcar (lambda (line)
                    (propertize (neoment-search--truncate
                                 (format "  %s %s" (car line) (cdr line)))
                                'face 'neoment-comment))
                  (plist-get result :context)))
    "\n")
   'neoment-search-item result))

(defun neoment-search-render (results next-batch loading failed term highlights room-id)
  "Return the text of a buffer listing the message search RESULTS.
NEXT-BATCH is the token of the next page, LOADING non-nil while a
request is in flight and FAILED the line shown in place of the results
after a failed first page.  TERM is the search term, HIGHLIGHTS the
strings to highlight in the results, and ROOM-ID the room searched, nil
for all rooms.  Every line of a result has it as its
`neoment-search-item' property, and the \"Load more…\" line has `more'."
  (let* ((regexp (neoment-search--highlight-regexp highlights))
         (lines (cond
                 (results (mapcar (lambda (result)
                                    (neoment-search--result-text result regexp room-id))
                                  results))
                 (next-batch (list "No messages to show so far"))
                 (loading nil)
                 (failed (list failed))
                 (t (list (format "No messages match \"%s\"" term)
                          "Encrypted messages can't be searched")))))
    (string-join
     (append lines
             (cond
              (loading (list "Loading…"))
              (next-batch (list (propertize "Load more…" 'neoment-search-item 'more)))))
     "\n")))

(defun neoment-search--scope-name (room-id)
  "Return the name of the search scope ROOM-ID, nil being all rooms."
  (if room-id (neoment-room-display-name room-id) "all rooms"))

(defun neoment-search--header ()
  "Return the header line of the current search buffer."
  ;; A `%' in the header line starts a construct, as in the mode line.
  (string-replace
   "%" "%%"
   (string-join
    (delq nil
          (list (format "\"%s\"" neoment-search--term)
                (neoment-search--scope-name neoment-search--room-id)
                (if (equal neoment-search--order "rank")
                    "most relevant first"
                  "newest first")
                (and neoment-search--count
                     (format "about %d result%s" neoment-search--count
                             (if (= neoment-search--count 1) "" "s")))))
    " — ")))

(defun neoment-search--item-at-point ()
  "Return the item of the current line: a result, `more' or nil."
  (get-text-property (line-beginning-position) 'neoment-search-item))

(defun neoment-search--render-buffer (&optional replaced)
  "Render the current search buffer, keeping point on its line.
With REPLACED, the results listed were replaced: point goes to the
result it was on, or to the first line when that one is not listed.
The point of the window showing the buffer is the one kept."
  (let ((window (get-buffer-window (current-buffer) t)))
    (when window (goto-char (window-point window)))
    (neoment-room--sync-invisibility)
    (neoment-ui-replace-text
     (neoment-search-render neoment-search--results neoment-search--next-batch
                            neoment-search--loading neoment-search--failed
                            neoment-search--term neoment-search--highlights
                            neoment-search--room-id)
     'neoment-search-item
     #'neoment-search--result-id
     (and replaced (neoment-search--result-id (neoment-search--item-at-point)))
     (if replaced 1 (line-number-at-pos)))
    (when window (set-window-point window (point)))
    (force-mode-line-update)))

;;;; Loads

(defun neoment-search--unsupported-p (err)
  "Return non-nil when ERR, of a first page, means there is no search."
  (let ((status (plist-get err :status))
        (errcode (plist-get err :errcode)))
    (or (eql status 404)
        (equal errcode "M_UNRECOGNIZED")
        ;; The answer of Synapse when search is disabled.
        (and (eql status 400) (equal errcode "M_UNKNOWN")))))

(defun neoment-search--error-message (err)
  "Return the message shown when a search request failed with ERR."
  (if (or (eql (plist-get err :status) 429)
          (equal (plist-get err :errcode) "M_LIMIT_EXCEEDED"))
      "The server is rate limiting requests; try again later"
    (concat "Failed to search messages: " (neoment-http-error-message err))))

(defun neoment-search--handle-error (err page)
  "Show the failure ERR of a search request of the current buffer.
PAGE is non-nil for a following page, which keeps the results."
  (let ((text (if (and (not page) (neoment-search--unsupported-p err))
                  neoment-search--unsupported
                (neoment-search--error-message err))))
    (unless page
      (setq neoment-search--results nil
            neoment-search--failed (if (equal text neoment-search--unsupported)
                                       text
                                     "Could not search; press g to try again")))
    (neoment-search--render-buffer (not page))
    (neoment-notify--error text)))

(defun neoment-search--handle-response (response page)
  "List the results of RESPONSE in the current buffer.
PAGE is non-nil for a following page, whose results are added at the
end; otherwise they replace the results listed."
  (let* ((events (neoment-json-get response 'search_categories 'room_events))
         (count (neoment-json-get events 'count))
         (listed (and page neoment-search--results))
         (new (neoment-search--new-results (neoment-json-get events 'results) listed)))
    (setq neoment-search--results (append listed new)
          neoment-search--next-batch (neoment-events--non-empty-string
                                      (neoment-json-get events 'next_batch))
          neoment-search--count (and (natnump count) count)
          neoment-search--highlights
          (append (if page neoment-search--highlights (list neoment-search--term))
                  (seq-filter #'stringp (neoment-search--list
                                         (neoment-json-get events 'highlights)))))
    ;; The first results listed push the lines at point down.
    (neoment-search--render-buffer (or (not page) (and new (null listed))))
    (when (and page (null new))
      (neoment-notify--message "No more results on this page"))))

(defun neoment-search--request (page)
  "Request a page of the search of the current buffer.
PAGE is non-nil for the page after the ones listed, else the first page
is requested.  The response is dropped when a new load started or the
buffer was killed meanwhile."
  (let ((buffer (current-buffer))
        (load neoment-search--load))
    (setq neoment-search--loading t)
    (neoment-search--render-buffer)
    (neoment-api-search
     :term neoment-search--term
     :room-id neoment-search--room-id
     :order neoment-search--order
     :limit neoment-search--limit
     :next-batch (and page neoment-search--next-batch)
     :callback
     (lambda (result)
       (when (neoment-ui-load-current-p buffer 'neoment-search--load load)
         (with-current-buffer buffer
           (setq neoment-search--loading nil)
           (if (plist-get result :error)
               (neoment-search--handle-error (plist-get result :error) page)
             (neoment-search--handle-response (plist-get result :ok) page))))))))

(defun neoment-search--load-first ()
  "Start a new load of the current buffer and request its first page.
The results listed stay, with a Loading… line, until the response."
  (cl-incf neoment-search--load)
  (setq neoment-search--next-batch nil
        neoment-search--failed nil
        neoment-search--count nil
        neoment-search--limit neoment-search-page-size)
  (neoment-search--request nil))

(defun neoment-search--ensure-buffer ()
  "Signal a user error unless the current buffer is a search buffer."
  (unless (derived-mode-p 'neoment-search-mode)
    (user-error "Not in a message search buffer")))

(defun neoment-search-load-more ()
  "Request the next page of the search and add its results at the end."
  (interactive)
  (neoment-search--ensure-buffer)
  (cond
   (neoment-search--loading
    (neoment-notify--message "Already loading"))
   ((null neoment-search--next-batch)
    (neoment-notify--message "No more results to load"))
   (t (neoment-search--request t))))

;;;; Changing the search

(defun neoment-search--read-term (room-id)
  "Read the term of a search in ROOM-ID, nil being all rooms."
  (read-string (format "Search messages in %s: " (neoment-search--scope-name room-id))
               nil 'neoment-search--history))

(defun neoment-search--valid-term (term)
  "Return TERM trimmed, or show an error and return nil when it is blank."
  (let ((term (string-trim term)))
    (if (string-empty-p term)
        (progn (neoment-notify--error "Enter a search term") nil)
      term)))

(defun neoment-search-reload ()
  "Run the search of the current buffer again."
  (interactive)
  (neoment-search--ensure-buffer)
  (neoment-search--load-first))

(defun neoment-search-change-term (term)
  "Search for TERM in the scope and order of the current buffer."
  (interactive (progn (neoment-search--ensure-buffer)
                      (list (neoment-search--read-term neoment-search--room-id))))
  (neoment-search--ensure-buffer)
  (when-let* ((term (neoment-search--valid-term term)))
    (setq neoment-search--term term)
    (neoment-search--load-first)))

(defun neoment-search-toggle-order ()
  "Switch the results between newest first and most relevant first."
  (interactive)
  (neoment-search--ensure-buffer)
  (setq neoment-search--order (if (equal neoment-search--order "rank") "recent" "rank"))
  (neoment-search--load-first))

(defun neoment-search-toggle-scope ()
  "Run the search in all rooms, or back in the room it was started from.
The results of the other scope are shown in their own buffer."
  (interactive)
  (neoment-search--ensure-buffer)
  (if (or neoment-search--room-id neoment-search--origin)
      (neoment-search--start neoment-search--term
                             (unless neoment-search--room-id neoment-search--origin)
                             (or neoment-search--room-id neoment-search--origin)
                             neoment-search--order)
    (neoment-notify--message "This search was not started from a room")))

;;;; Results at point

(defun neoment-search--move (change limit)
  "Move point to the start of an item in the direction of CHANGE.
CHANGE is a function finding property changes, as
`next-single-property-change', and LIMIT the end of the buffer it goes
towards."
  (let ((pos (line-beginning-position))
        (found nil))
    (while (and (not found) (/= pos limit))
      (setq pos (funcall change pos 'neoment-search-item nil limit)
            found (get-text-property pos 'neoment-search-item)))
    (if found
        (goto-char pos)
      (neoment-notify--message "No more results in this direction"))))

(defun neoment-search-next ()
  "Move to the next result, or from the last one to the Load more… line."
  (interactive)
  (neoment-search--move #'next-single-property-change (point-max)))

(defun neoment-search-previous ()
  "Move to the previous result, or from a context line to its own result."
  (interactive)
  (neoment-search--move #'previous-single-property-change (point-min)))

(defun neoment-search--result-at-point ()
  "Return the result on the current line, or show that there is none."
  (let ((item (neoment-search--item-at-point)))
    (if (consp item)
        item
      (neoment-notify--error neoment-search--no-result)
      nil)))

(defun neoment-search-goto ()
  "Go to the message of the result on the current line, in its room.
A thread reply is shown in its thread.  When the room does not hold the
message, the messages around it are loaded and the room buffer shows
them instead of the latest ones.  On the Load more… line, load the
next page."
  (interactive)
  (if (eq (neoment-search--item-at-point) 'more)
      (neoment-search-load-more)
    (when-let* ((result (neoment-search--result-at-point)))
      (let ((room-id (plist-get result :room-id))
            (id (neoment-search--result-id result))
            (message (plist-get result :message)))
        (if (not (neoment-has-room room-id))
            (neoment-notify--error "You are not in the room of this message")
          ;; The room buffer comes first even for a thread reply: a room
          ;; without one stores only its newest message, and a thread
          ;; opened over that would not show the reply.
          (neoment-room--show-room-buffer
           room-id
           (lambda (_buffer) (neoment-room--goto-pinned room-id id message "message"))
           "message"))))))

(defun neoment-search-show-event ()
  "Show the raw event of the result on the current line."
  (interactive)
  (when-let* ((result (neoment-search--result-at-point)))
    (neoment-room--show-event-json (neoment-search--result-id result)
                                   (plist-get result :event))))

;;;; Buffer

(defvar-keymap neoment-search-mode-map
  :doc "Keymap of `neoment-search-mode'."
  :parent special-mode-map
  "RET" #'neoment-search-goto
  "n" #'neoment-search-next
  "p" #'neoment-search-previous
  "s" #'neoment-search-change-term
  "a" #'neoment-search-toggle-scope
  "o" #'neoment-search-toggle-order
  "+" #'neoment-search-load-more
  "g" #'neoment-search-reload
  "V" #'neoment-search-show-event
  "q" #'quit-window
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "?" #'describe-mode)

(define-derived-mode neoment-search-mode special-mode "Neoment Search"
  "Major mode for the results of a message search.

\\{neoment-search-mode-map}"
  (setq-local buffer-undo-list t
              revert-buffer-function (lambda (&rest _) (neoment-search-reload))
              header-line-format '(:eval (neoment-search--header)))
  (visual-line-mode 1)
  (hl-line-mode 1))

(defun neoment-search--buffers ()
  "Return the live message search buffers."
  (seq-filter (lambda (buffer)
                (eq (buffer-local-value 'major-mode buffer) 'neoment-search-mode))
              (buffer-list)))

(defun neoment-search--kill-buffers ()
  "Kill the message search buffers, which belong to the ended session."
  (mapc #'kill-buffer (neoment-search--buffers)))

(add-hook 'neoment-client-reset-hook #'neoment-search--kill-buffers)

(defun neoment-search--start (term room-id origin order)
  "Search for TERM in ROOM-ID, nil being all rooms, and show the results.
ORIGIN is the room the search was started from, or nil, and ORDER is
\"recent\" or \"rank\".  The buffer of the scope is reused, and opens
next to the room list."
  (let ((buffer (or (seq-find (lambda (buffer)
                                (equal (buffer-local-value 'neoment-search--room-id buffer)
                                       room-id))
                              (neoment-search--buffers))
                    (with-current-buffer
                        (generate-new-buffer
                         (format "*neoment: search %s*"
                                 (neoment-search--scope-name room-id)))
                      (neoment-search-mode)
                      (current-buffer)))))
    (select-window (neoment-rooms-target-window))
    (switch-to-buffer buffer)
    (setq neoment-search--term term
          neoment-search--room-id room-id
          neoment-search--origin origin
          neoment-search--order order)
    (neoment-search--load-first)
    buffer))

(defun neoment-search--current-room ()
  "Return the joined room of the current room or thread buffer, or nil."
  (and (derived-mode-p 'neoment-room-mode)
       neoment--room-id
       (neoment-has-room neoment--room-id)
       neoment--room-id))

;;;###autoload
(defun neoment-search (term &optional all)
  "Search the homeserver for messages matching TERM.
In a room or thread buffer, search that room; elsewhere, or when ALL (a
prefix argument) is non-nil, search all joined rooms.  Encrypted
messages can't be found."
  (interactive
   (list (and (neoment-logged-in-p)
              (neoment-search--read-term
               (unless current-prefix-arg (neoment-search--current-room))))
         current-prefix-arg))
  (if (not (neoment-logged-in-p))
      (progn (neoment-notify--error "Not logged in") nil)
    (when-let* ((term (neoment-search--valid-term term)))
      (let ((origin (neoment-search--current-room)))
        (neoment-search--start term (unless all origin) origin
                               (if (eq neoment-search-order 'rank) "rank" "recent"))))))

(provide 'neoment-search)
;;; neoment-search.el ends here
