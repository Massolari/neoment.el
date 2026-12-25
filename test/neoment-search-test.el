;;; neoment-search-test.el --- Tests for the message search  -*- lexical-binding: t; -*-

;;; Commentary:

;; The message search: the /search request, the conversion of its
;; response, the results buffer and its keys, and jumping to a result.
;; Only the HTTP layer and the minibuffer questions are stubbed.

;;; Code:

(require 'test-helper)
(require 'neoment)

(defun neoment-search-test-ts (day h m)
  "Return the ms timestamp of 2026-12-DAY H:M UTC."
  (* 1000 (truncate (float-time (encode-time (list 0 m h day 12 2026 nil nil 0))))))

(defmacro neoment-search-test (pages &rest body)
  "Run BODY with the joined rooms !r:s (General) and !o:s (Other).
PAGES answers the /search requests, in order; the element `pending', or
the end of PAGES, keeps a request unanswered.  `other' is a function
answering the other requests, all kept pending by default.  The
questions asked are answered with `answer' and collected in
`questions'.  Buffers created by BODY are killed."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment--client nil)
              (neoment-room-time-zone "UTC0")
              (neoment-client-room-changed-functions nil)
              (neoment-search--history nil)
              (neoment-search-order 'recent)
              (neoment-search-page-size 20)
              (pages ,pages)
              (other (lambda (_) 'pending))
              (answer t)
              (questions nil)
              (buffers (buffer-list)))
         (ignore other answer questions)
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (setf (neoment-room-name (neoment-get-room "!r:s")) "General"
               (neoment-room-name (neoment-get-room "!o:s")) "Other")
         (neoment-test-with-http
             (lambda (args)
               (if (string-suffix-p "/v3/search" (plist-get args :url))
                   (if pages (pop pages) 'pending)
                 (funcall other args)))
           (cl-letf (((symbol-function 'y-or-n-p)
                      (lambda (question)
                        (setq questions (append questions (list question)))
                        answer))
                     ((symbol-function 'neoment-rooms-schedule-refresh) #'ignore))
             (save-window-excursion
               (delete-other-windows)
               (unwind-protect (progn ,@body)
                 (dolist (buffer (buffer-list))
                   (unless (memq buffer buffers) (kill-buffer buffer)))))))))))

(defun neoment-search-test-event (id body &rest props)
  "Return an `m.room.message' event ID with the text BODY.
PROPS are the :room, :sender, :ts, :content (replacing the content) and
:unsigned of the event."
  `((type . "m.room.message") (event_id . ,id)
    (room_id . ,(or (plist-get props :room) "!r:s"))
    (sender . ,(or (plist-get props :sender) "@alice:s"))
    (origin_server_ts . ,(or (plist-get props :ts) (neoment-search-test-ts 23 10 15)))
    (content . ,(if (plist-member props :content)
                    (plist-get props :content)
                  `((msgtype . "m.text") (body . ,body))))
    ,@(and (plist-get props :unsigned) `((unsigned . ,(plist-get props :unsigned))))))

(defun neoment-search-test-edit (target)
  "Return an event editing TARGET."
  (neoment-search-test-event
   "$edit" nil :content `((msgtype . "m.text") (body . "* new")
                          (m.new_content . ((msgtype . "m.text") (body . "new")))
                          (m.relates_to . ((rel_type . "m.replace") (event_id . ,target))))))

(defconst neoment-search-test-profiles
  '((@alice:s . ((displayname . "Alice"))) (@bob:s . ((displayname . "Bob")))
    (@carol:s . ((displayname . "Carol"))))
  "The `profile_info' of the results.")

(defun neoment-search-test-item (event &optional before after)
  "Return a search result item of EVENT with the events BEFORE and AFTER it."
  `((rank . 0.5) (result . ,event)
    (context . ((events_before . ,(and before (list before)))
                (events_after . ,(and after (list after)))
                (profile_info . ,neoment-search-test-profiles)))))

(defun neoment-search-test-page (items &optional next &rest props)
  "Return a successful result with ITEMS and the `next_batch' NEXT.
An item can be a string, the id and text of a message.  PROPS are
:count and :highlights."
  (list :ok
        `((search_categories
           . ((room_events
               . ((results . ,(mapcar (lambda (item)
                                        (if (stringp item)
                                            (neoment-search-test-item
                                             (neoment-search-test-event item item))
                                          item))
                                      items))
                  (highlights . ,(plist-get props :highlights))
                  ,@(and (plist-member props :count) `((count . ,(plist-get props :count))))
                  ,@(and next `((next_batch . ,next))))))))))

(defun neoment-search-test-results (&rest items)
  "Return the results of a response with ITEMS."
  (neoment-search--new-results items nil))

(defun neoment-search-test-requests (&optional path)
  "Return the captured requests whose URL holds PATH (default: searches)."
  (seq-filter (lambda (r) (string-search (or path "/v3/search") (plist-get r :url)))
              neoment-test--requests))

(defun neoment-search-test-body (request)
  "Return the `room_events' of the body REQUEST sends, encoded and decoded."
  (neoment-json-get (neoment-json-decode (neoment-json-encode (plist-get request :json)))
                    'search_categories 'room_events))

(defun neoment-search-test-last ()
  "Return the (TERM ROOMS ORDER QUERY) of the latest search request."
  (let* ((request (car (last (neoment-search-test-requests))))
         (body (neoment-search-test-body request)))
    (list (alist-get 'search_term body) (neoment-json-get body 'filter 'rooms)
          (alist-get 'order_by body) (plist-get request :query))))

(defun neoment-search-test-answer (n result)
  "Answer the Nth search request with RESULT."
  (funcall (plist-get (nth n (neoment-search-test-requests)) :callback) result))

(defun neoment-search-test-lines ()
  "Return the lines of the current buffer, without properties."
  (split-string (buffer-substring-no-properties (point-min) (point-max)) "\n"))

(defun neoment-search-test-line ()
  "Return the current line, without properties."
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

(defun neoment-search-test-ids ()
  "Return the event ids of the results listed in the current buffer."
  (let ((ids nil))
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (when-let* ((id (neoment-search--result-id (neoment-search--item-at-point))))
          (unless (equal id (car ids)) (push id ids)))
        (forward-line 1)))
    (nreverse ids)))

(defun neoment-search-test-press (key &optional input)
  "Run the command KEY has in the selected buffer, typing INPUT when asked."
  (cl-letf (((symbol-function 'read-string)
             (lambda (&rest _) (or input (error "A text was asked")))))
    (call-interactively (key-binding (kbd key)))))

(defun neoment-search-test-room-buffer (&optional thread)
  "Select a room buffer of !r:s, or of its thread THREAD, without a load."
  (let ((buffer (generate-new-buffer "neoment-search-test-room")))
    (switch-to-buffer buffer)
    (neoment-room--setup-buffer buffer "!r:s" thread)
    (setf (neoment-room-is-tracked (neoment-get-room "!r:s")) t)
    buffer))

(defun neoment-search-test-loaded (id ts &rest props)
  "Add the message ID at TS, with PROPS, to those the room !r:s has loaded."
  (puthash id (apply #'neoment-message--create :id id :sender "@alice:s" :content id
                     :timestamp ts props)
           (neoment-room-messages (neoment-get-room "!r:s"))))

(defun neoment-search-test-history (&rest pages)
  "Return a function answering history requests with PAGES, others never.
Each page is (END . EVENTS), or a result."
  (lambda (args)
    (cond ((not (string-search "/messages" (plist-get args :url))) 'pending)
          ((null pages) 'pending)
          ((keywordp (caar pages)) (pop pages))
          (t (let ((page (pop pages)))
               `(:ok ((end . ,(car page)) (chunk . ,(cdr page)))))))))

;;;; Request

(ert-deftest neoment-search-api-one-room ()
  (neoment-search-test nil
    (neoment-api-search :term "lunch" :room-id "!r:s" :order "recent" :callback #'ignore)
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'post))
      (should (equal (plist-get request :url)
                     "https://hs.example/_matrix/client/v3/search"))
      (should-not (plist-get request :query))
      (should (equal (neoment-search-test-body request)
                     '((search_term . "lunch") (order_by . "recent")
                       (event_context . ((before_limit . 1) (after_limit . 1)
                                         (include_profile . t)))
                       (filter . ((limit . 20) (rooms . ("!r:s"))))))))))

(ert-deftest neoment-search-api-all-rooms-page ()
  (neoment-search-test nil
    (neoment-api-search :term "lunch" :order "rank" :limit 5 :next-batch "t1"
                        :callback #'ignore)
    (let* ((request (car neoment-test--requests))
           (body (neoment-search-test-body request)))
      (should (equal (plist-get request :query) '((next_batch . "t1"))))
      (should (equal (alist-get 'order_by body) "rank"))
      (should (equal (alist-get 'filter body) '((limit . 5))))
      (should-not (assq 'keys body))
      (should-not (string-search "next_batch"
                                 (neoment-json-encode (plist-get request :json)))))))

;;;; Results

(ert-deftest neoment-search-results-left-out ()
  (neoment-search-test nil
    (let ((ids (lambda (&rest items)
                 (mapcar #'neoment-search--result-id
                         (apply #'neoment-search-test-results items))))
          (ok (neoment-search-test-item (neoment-search-test-event "$m" "hi"))))
      ;; Edits, events without text and repeated results.
      (should (equal (funcall ids ok (neoment-search-test-item (neoment-search-test-edit "$m")))
                     '("$m")))
      (should (equal (funcall ids ok ok) '("$m")))
      (should-not (funcall ids (neoment-search-test-item
                                `((type . "m.room.name")
                                  ,@(cdr (neoment-search-test-event
                                          "$n" nil :content '((name . "lunch"))))))))
      ;; Malformed ones do not keep the others out.
      (should (equal (funcall ids 5
                              (neoment-search-test-item
                               (neoment-search-test-event "$s" nil :content "text"))
                              ok)
                     '("$m")))
      (should (equal (funcall ids "x" '(1 2) '((result . 1)) '((result . (1 2)))
                              (neoment-search-test-item
                               (neoment-search-test-event
                                "$rel" nil :content '((body . "x") (m.relates_to . "bad"))))
                              (neoment-search-test-item
                               (neoment-search-test-event "$big" "x" :ts 1e30))
                              ok)
                     '("$m")))
      (dolist (bad '((event_id . 1) (room_id . nil) (sender . (a)) (origin_server_ts . "1")))
        (let ((event (neoment-search-test-event "$b" "bad")))
          (setf (alist-get (car bad) event) (cdr bad))
          (ert-info ((format "%S" bad))
            (should-not (funcall ids (neoment-search-test-item event)))))))
    (should-not neoment-test--requests)))

(ert-deftest neoment-search-redacted-result ()
  (neoment-search-test nil
    (let ((redacted (lambda (by)
                      (car (neoment-search-test-results
                            (neoment-search-test-item
                             (neoment-search-test-event
                              "$r" nil :content nil
                              :unsigned `((redacted_because . ((sender . ,by)))))))))))
      (should (equal (plist-get (funcall redacted "@alice:s") :body) "[Redacted]"))
      ;; An unknown redactor's name is not fetched.
      (should (equal (plist-get (funcall redacted "@mod:s") :body) "[Redacted by @mod:s]"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-search-sender-names ()
  (neoment-search-test nil
    (let ((name (lambda (sender)
                  (plist-get (car (neoment-search-test-results
                                   (neoment-search-test-item
                                    (neoment-search-test-event "$m" "hi" :sender sender))))
                             :sender-name))))
      (should (equal (funcall name "@alice:s") "Alice"))
      (should (equal (funcall name "@dan:s") "@dan:s"))
      (neoment-test-set-member-name "!r:s" "@dan:s" "Dan\nny")
      (should (equal (funcall name "@dan:s") "Dan ny"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-search-bundled-edit ()
  (neoment-search-test nil
    (let ((result (car (neoment-search-test-results
                        (neoment-search-test-item
                         (neoment-search-test-event
                          "$m" "old"
                          :unsigned `((m.relations
                                       . ((m.replace . ,(neoment-search-test-edit "$m")))))))))))
      (should (equal (plist-get result :body) "new"))
      (should (equal (neoment-search--result-id result) "$m")))))

(ert-deftest neoment-search-context-events ()
  (neoment-search-test nil
    (let ((context (lambda (before after)
                     (plist-get (car (neoment-search-test-results
                                      (neoment-search-test-item
                                       (neoment-search-test-event "$m" "x") before after)))
                                :context)))
          (hi (neoment-search-test-event "$b" "hi" :sender "@bob:s")))
      (should (equal (funcall context hi
                              (neoment-search-test-event "$a" "ok" :sender "@carol:s"))
                     '(("↑" . "Bob: hi") ("↓" . "Carol: ok"))))
      ;; Without text, an edit, or malformed: left out alone.
      (dolist (event (list (neoment-search-test-event "$j" nil :content '((membership . "join")))
                           (neoment-search-test-edit "$m") 7
                           (neoment-search-test-event "$s" "x" :sender '(1))
                           (neoment-search-test-event
                            "$x" nil :content '((body . "x") (m.relates_to . "bad")))))
        (should (equal (funcall context event hi) '(("↓" . "Bob: hi")))))
      (should (equal (funcall context nil (neoment-search-test-event
                                           "$r" nil :content nil
                                           :unsigned '((redacted_because . ((type . "x"))))))
                     '(("↓" . "Alice: [Redacted]")))))))

;;;; Rendering

(defun neoment-search-test-render (items &rest props)
  "Return the text of the results ITEMS rendered with PROPS.
PROPS are :next, :loading, :failed, :highlights and :room (default:
!r:s)."
  (neoment-search-render (apply #'neoment-search-test-results items)
                         (plist-get props :next) (plist-get props :loading)
                         (plist-get props :failed) "lunch" (plist-get props :highlights)
                         (if (plist-member props :room) (plist-get props :room) "!r:s")))

(defun neoment-search-test-visible (string)
  "Return the part of STRING that is not hidden, without properties."
  (mapconcat (lambda (i) (if (get-text-property i 'invisible string)
                             ""
                           (substring-no-properties string i (1+ i))))
             (number-sequence 0 (1- (length string)))))

(ert-deftest neoment-search-render-result-line ()
  (neoment-search-test nil
    (let ((item (neoment-search-test-item (neoment-search-test-event "$m" "Lunch at noon?"))))
      (should (equal (substring-no-properties (neoment-search-test-render (list item)))
                     "2026-12-23 10:15  Alice: Lunch at noon?"))
      (should (equal (substring-no-properties (neoment-search-test-render (list item) :room nil))
                     "2026-12-23 10:15  General  Alice: Lunch at noon?"))
      ;; A result of the old room of an upgrade.
      (should (equal (substring-no-properties
                      (neoment-search-test-render (list item) :room "!o:s"))
                     "2026-12-23 10:15  General  Alice: Lunch at noon?")))
    ;; The server's order is kept.
    (should (string-match-p "\\$b\\(.\\|\n\\)*\\$a"
                            (neoment-search-test-render
                             (mapcar (lambda (id)
                                       (neoment-search-test-item (neoment-search-test-event id id)))
                                     '("$b" "$a")))))))

(ert-deftest neoment-search-render-one-line-and-spoiler ()
  (neoment-search-test nil
    (let ((text (neoment-search-test-render
                 (list (neoment-search-test-item
                        (neoment-search-test-event
                         "$m" nil
                         :content '((msgtype . "m.text") (body . "a\nb secret plan")
                                    (format . "org.matrix.custom.html")
                                    (formatted_body
                                     . "one<br>two <span data-mx-spoiler>secret plan here</span> end"))))))))
      (should-not (string-search "\n" text))
      (should (string-search "secret plan here" text))
      ;; Not even the spaces of the spoiler show.
      (should (equal (neoment-search-test-visible text)
                     "2026-12-23 10:15  Alice: one two Spoiler end")))
    (should (equal (neoment-search-test-visible
                    (neoment-search-test-render
                     (list (neoment-search-test-item
                            (neoment-search-test-event "$m" "x\n```\nif  a:\n  b\n```")))))
                   "2026-12-23 10:15  Alice: x  if a: b "))))

(defun neoment-search-test-highlighted (text)
  "Return the highlighted parts of TEXT, in order."
  (let ((parts nil) (pos 0))
    (while (< pos (length text))
      (let ((next (or (next-single-property-change pos 'face text) (length text))))
        (when (memq 'neoment-search-match (ensure-list (get-text-property pos 'face text)))
          (push (substring-no-properties text pos next) parts))
        (setq pos next)))
    (nreverse parts)))

(ert-deftest neoment-search-render-highlights ()
  (neoment-search-test nil
    (let ((items (list (neoment-search-test-item
                        (neoment-search-test-event "$m" "Lunch, lunches or LUNCHES?"
                                                   :sender "@lunch:s")
                        (neoment-search-test-event "$b" "lunch" :sender "@bob:s")))))
      (should (equal (neoment-search-test-highlighted
                      (neoment-search-test-render items :highlights '("Lunch" "lunches")))
                     '("Lunch" "lunches" "LUNCHES")))
      (should-not (neoment-search-test-highlighted
                   (neoment-search-test-render items :highlights '("" " ")))))
    (should (equal (neoment-search-test-highlighted
                    (neoment-search-test-render
                     (list (neoment-search-test-item
                            (neoment-search-test-event "$m" "axbb a.b* a.bb")))
                     :highlights '("a.b*")))
                   '("a.b*")))
    ;; The lower case of this capital is two characters.
    (should (equal (neoment-search-test-highlighted
                    (neoment-search-test-render
                     (list (neoment-search-test-item
                            (neoment-search-test-event "$m" "in İstanbul")))
                     :highlights '("İstanbul")))
                   '("İstanbul")))))

(ert-deftest neoment-search-render-context-lines ()
  (neoment-search-test nil
    (let* ((text (neoment-search-test-render
                  (list (neoment-search-test-item
                         (neoment-search-test-event "$m" "x")
                         (neoment-search-test-event "$b" "hi" :sender "@bob:s")
                         (neoment-search-test-event "$a" (make-string 200 ?o)
                                                    :sender "@carol:s")))
                  :next "t1"))
           (lines (split-string text "\n")))
      (should (equal (substring-no-properties (nth 1 lines)) "  ↑ Bob: hi"))
      (should (string-prefix-p "  ↓ Carol: ooo" (nth 2 lines)))
      (should (string-suffix-p "…" (nth 2 lines)))
      (should (= (string-width (nth 2 lines)) 80))
      (should (eq (get-text-property 0 'face (nth 1 lines)) 'neoment-comment))
      ;; Every line of the result has it.
      (dolist (line (seq-take lines 3))
        (should-not (text-property-not-all
                     0 (length line) 'neoment-search-item
                     (get-text-property 0 'neoment-search-item (car lines)) line)))
      (should (equal (neoment-search--result-id
                      (get-text-property 0 'neoment-search-item (car lines)))
                     "$m"))
      (should (equal (substring-no-properties (nth 3 lines)) "Load more…"))
      (should (eq (get-text-property 0 'neoment-search-item (nth 3 lines)) 'more)))))

(ert-deftest neoment-search-render-context-hidden-markup ()
  (neoment-search-test nil
    (let ((context
           (lambda (html)
             (nth 1 (split-string
                     (neoment-search-test-render
                      (list (neoment-search-test-item
                             (neoment-search-test-event "$m" "x")
                             (neoment-search-test-event
                              "$b" nil :sender "@bob:s"
                              :content `((msgtype . "m.text") (body . "f")
                                         (format . "org.matrix.custom.html")
                                         (formatted_body . ,html))))))
                     "\n"))))
          (link (format "<a href=\"https://e.x/%s\">docs</a>" (make-string 100 ?u))))
      ;; Only what shows is counted.
      (let ((neoment-room-hide-markup t))
        (should (equal (neoment-search-test-visible
                        (funcall context (concat "see " link " are we meeting?")))
                       "  ↑ Bob: see docs are we meeting?"))
        (let ((line (neoment-search-test-visible
                     (funcall context (concat link " " (make-string 200 ?o))))))
          (should (string-prefix-p "  ↑ Bob: docs ooo" line))
          (should (string-suffix-p "o…" line))
          (should (= (string-width line) 80)))
        ;; A spoiler takes no columns, and stays hidden.
        (should (equal (neoment-search-test-visible
                        (funcall context (format "a <span data-mx-spoiler>%s</span> end"
                                                 (make-string 100 ?s))))
                       "  ↑ Bob: a Spoiler end")))
      ;; Markup that shows counts.
      (let ((neoment-room-hide-markup nil))
        (should (= (string-width (funcall context link)) 80))))))

(ert-deftest neoment-search-render-states ()
  (neoment-search-test nil
    (should (equal (neoment-search-test-render nil)
                   "No messages match \"lunch\"\nEncrypted messages can't be searched"))
    (should (equal (neoment-search-test-render nil :next "t1")
                   "No messages to show so far\nLoad more…"))
    (should (equal (neoment-search-test-render nil :loading t) "Loading…"))
    (should (equal (neoment-search-test-render nil :failed "No luck") "No luck"))
    (let ((items (list (neoment-search-test-item (neoment-search-test-event "$m" "x")))))
      (should (string-suffix-p "x\nLoading…"
                               (neoment-search-test-render items :next "t1" :loading t))))))

;;;; Command

(ert-deftest neoment-search-command-scopes ()
  (neoment-search-test nil
    ;; A room buffer, by its key and with the prefix argument.
    (neoment-search-test-room-buffer)
    (neoment-search-test-press "/" "  lunch ")
    (should (equal (buffer-name) "*neoment: search General*"))
    (should (equal (neoment-search-test-last) '("lunch" ("!r:s") "recent" nil)))
    (neoment-search-test-room-buffer)
    (let ((current-prefix-arg '(4))) (neoment-search-test-press "/" "lunch"))
    (should (equal (buffer-name) "*neoment: search all rooms*"))
    (should (equal (neoment-search-test-last) '("lunch" nil "recent" nil)))
    ;; A thread buffer.
    (neoment-search-test-room-buffer "$root")
    (neoment-search-test-press "/" "soup")
    (should (equal (neoment-search-test-last) '("soup" ("!r:s") "recent" nil)))
    ;; Elsewhere, a room that was left included.
    (switch-to-buffer (generate-new-buffer "other"))
    (neoment-search "tea")
    (should (equal (neoment-search-test-last) '("tea" nil "recent" nil)))
    (neoment-search-test-room-buffer)
    (setq neoment--room-id "!gone:s")
    (neoment-search "tea")
    (should (equal (neoment-search-test-last) '("tea" nil "recent" nil)))
    (switch-to-buffer (generate-new-buffer "preview"))
    (neoment-preview-mode)
    (setq neoment-preview--id "!r:s")
    (neoment-search "tea")
    (should (equal (neoment-search-test-last) '("tea" nil "recent" nil)))))

(ert-deftest neoment-search-command-blank-and-logged-out ()
  (neoment-search-test nil
    (dolist (term '("" "  "))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) term)))
        (call-interactively #'neoment-search))
      (should (neoment-test-message-p "Enter a search term"))
      (setq neoment-test--messages nil))
    (should-not neoment-test--requests)
    (should-not (neoment-search--buffers))
    (setq neoment--client nil)
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (error "Asked"))))
      (call-interactively #'neoment-search))
    (should (neoment-test-message-p "Not logged in"))
    (should-not (neoment-search--buffers))))

(ert-deftest neoment-search-entry-points ()
  (should (eq (keymap-lookup neoment-room-mode-map "/") 'neoment-search))
  (dolist (entry '((neoment-room-menu . "/") (neoment-menu . "g")))
    (let ((suffix (flatten-tree (transient-get-suffix (car entry) (cdr entry)))))
      (should (memq 'neoment-search suffix))
      (should (member "Search messages" suffix))))
  (neoment-search-test nil
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "lunch"))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "search"))
    (should (equal (neoment-search-test-last) '("lunch" nil "recent" nil)))))

;;;; Buffer

(ert-deftest neoment-search-keys ()
  (dolist (pair '(("RET" . neoment-search-goto) ("n" . neoment-search-next)
                  ("p" . neoment-search-previous) ("s" . neoment-search-change-term)
                  ("a" . neoment-search-toggle-scope) ("o" . neoment-search-toggle-order)
                  ("+" . neoment-search-load-more) ("g" . neoment-search-reload)
                  ("V" . neoment-search-show-event) ("q" . quit-window)
                  ("f" . neoment-pick-room) ("F" . neoment-pick-open-room)
                  ("l" . neoment-toggle-rooms-list) ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-search-mode-map (car pair)) (cdr pair)))))

(ert-deftest neoment-search-buffers-per-scope ()
  (neoment-search-test (list (neoment-search-test-page '("$a")) (neoment-search-test-page '("$b")))
    (neoment-search-test-room-buffer)
    (let ((buffer (neoment-search "one")))
      (should (equal (neoment-search-test-ids) '("$a")))
      (neoment-search-test-room-buffer)
      (should (eq (neoment-search "two") buffer))
      (should (eq (window-buffer) buffer))
      (should (equal (neoment-search-test-ids) '("$b")))
      ;; Another room of the same name.
      (setf (neoment-room-name (neoment-get-room "!o:s")) "General")
      (neoment-search-test-room-buffer)
      (setq neoment--room-id "!o:s")
      (should-not (eq (neoment-search "two") buffer))
      (should (equal (neoment-search-test-last) '("two" ("!o:s") "recent" nil)))
      (should (= (length (neoment-search--buffers)) 2)))))

(ert-deftest neoment-search-from-room-list ()
  (neoment-search-test nil
    (let ((list-window (neoment-rooms--show)))
      (select-window list-window)
      (neoment-search "lunch")
      (should (window-live-p list-window))
      (should (eq (buffer-local-value 'major-mode (window-buffer list-window))
                  'neoment-rooms-mode))
      (should-not (eq (selected-window) list-window))
      (should (derived-mode-p 'neoment-search-mode))
      (should (equal (neoment-search-test-last) '("lunch" nil "recent" nil))))))

(ert-deftest neoment-search-options ()
  (neoment-search-test (list (neoment-search-test-page '("$a") "t1"))
    (setq neoment-search-order 'rank neoment-search-page-size 7)
    (neoment-search "lunch")
    (should (string-search "most relevant first" (neoment-search--header)))
    ;; The next page keeps the settings of the search.
    (setq neoment-search-order 'recent neoment-search-page-size 9)
    (neoment-search-test-press "+")
    (let ((requests (neoment-search-test-requests)))
      (should (equal (alist-get 'filter (neoment-search-test-body (car requests)))
                     '((limit . 7))))
      (should (equal (plist-get (nth 0 requests) :json) (plist-get (nth 1 requests) :json)))
      (should (equal (plist-get (nth 1 requests) :query) '((next_batch . "t1")))))))

(ert-deftest neoment-search-header-line ()
  (neoment-search-test nil
    (neoment-search-test-room-buffer)
    (neoment-search "lunch")
    (should (equal header-line-format '(:eval (neoment-search--header))))
    (should (equal (neoment-search--header) "\"lunch\" — General — newest first"))
    (let ((n -1))
      (dolist (case '((42 . " — about 42 results") (1 . " — about 1 result")
                      (0 . " — about 0 results") (nil . "") (-3 . "") ("9" . "") (1.5 . "")))
        (neoment-search-test-answer (cl-incf n)
                                    (neoment-search-test-page '("$a") nil :count (car case)))
        (should (equal (neoment-search--header)
                       (concat "\"lunch\" — General — newest first" (cdr case))))
        (neoment-search-test-press "g")))
    ;; It changes at once, without the old count.
    (neoment-search-test-answer 7 (neoment-search-test-page '("$a") nil :count 42))
    (neoment-search-test-press "s" "50%b")
    (should (equal (neoment-search--header) "\"50%%b\" — General — newest first"))))

;;;; Loads

(ert-deftest neoment-search-paging ()
  (neoment-search-test (list (neoment-search-test-page '("$a" "$b") "t1") 'pending)
    (neoment-search "x")
    (should (equal (car (last (neoment-search-test-lines))) "Load more…"))
    (should (= (length (neoment-search-test-requests)) 1))
    (neoment-search-test-press "+")
    (should (equal (car (last (neoment-search-test-lines))) "Loading…"))
    (should (equal (neoment-search-test-last) '("x" nil "recent" ((next_batch . "t1")))))
    (neoment-search-test-press "+")
    (should (neoment-test-message-p "Already loading"))
    (should (= (length (neoment-search-test-requests)) 2))
    ;; Results already listed are not repeated.
    (neoment-search-test-answer 1 (neoment-search-test-page '("$b" "$c")))
    (should (equal (neoment-search-test-ids) '("$a" "$b" "$c")))
    (should (= (length (neoment-search-test-lines)) 3))
    (neoment-search-test-press "+")
    (should (neoment-test-message-p "No more results to load"))
    (should (= (length (neoment-search-test-requests)) 2))))

(ert-deftest neoment-search-pages-with-nothing ()
  (neoment-search-test (list (neoment-search-test-page
                              (list (neoment-search-test-item (neoment-search-test-edit "$m")))
                              "t1")
                             (neoment-search-test-page nil "t2")
                             'pending
                             (neoment-search-test-page nil "u1")
                             (neoment-search-test-page nil))
    (neoment-search "x")
    (should (equal (neoment-search-test-lines) '("No messages to show so far" "Load more…")))
    (goto-char (point-max))
    (neoment-search-test-press "RET")
    (should (neoment-test-message-p "No more results on this page"))
    (should (equal (neoment-search-test-line) "Load more…"))
    (should (= (length (neoment-search-test-requests)) 2))
    ;; Point ends on the first result, though it was on the second line.
    (neoment-search-test-press "RET")
    (should (equal (neoment-search-test-lines) '("No messages to show so far" "Loading…")))
    (should (equal (neoment-search-test-line) "Loading…"))
    (neoment-search-test-answer 2 (neoment-search-test-page '("$a" "$b") "t3"))
    (should (string-suffix-p "$a" (neoment-search-test-line)))
    ;; Nothing in any page.
    (neoment-search-test-press "s" "y")
    (should (equal (neoment-search-test-lines) '("No messages to show so far" "Load more…")))
    (neoment-search-test-press "+")
    (should (equal (neoment-search-test-lines)
                   '("No messages match \"y\"" "Encrypted messages can't be searched")))))

(ert-deftest neoment-search-loading-keeps-results ()
  (neoment-search-test (list (neoment-search-test-page '("$a") nil :highlights '("$a")))
    (neoment-search "x")
    (neoment-search-test-press "s" "y")
    (should (equal (neoment-search-test-lines)
                   '("2026-12-23 10:15  General  Alice: $a" "Loading…")))
    (should (string-prefix-p "\"y\"" (neoment-search--header)))
    (should (equal (neoment-search-test-highlighted (buffer-string)) '("$a")))
    ;; The listed results keep working.
    (goto-char (point-min))
    (neoment-search-test-press "V")
    (should (get-buffer "*Event: $a*"))))

(defun neoment-search-test-three-lines (id)
  "Return an item of the message ID with both context lines."
  (neoment-search-test-item (neoment-search-test-event id id)
                            (neoment-search-test-event "$before" "before")
                            (neoment-search-test-event "$after" "after")))

(ert-deftest neoment-search-keeps-point ()
  (neoment-search-test (list (neoment-search-test-page
                              (mapcar #'neoment-search-test-three-lines '("$a" "$b")) "t1"))
    (let ((buffer (neoment-search "x"))
          (window (selected-window)))
      ;; The window's point counts, while another window is selected.
      (goto-char (point-min))
      (forward-line 4)
      (should (equal (neoment-search-test-line) "  ↑ Alice: before"))
      (select-window (split-window))
      (switch-to-buffer (generate-new-buffer "other"))
      (let ((line (lambda ()
                    (with-current-buffer buffer
                      (save-excursion (goto-char (window-point window))
                                      (cons (line-number-at-pos)
                                            (neoment-search--result-id
                                             (neoment-search--item-at-point))))))))
        (with-current-buffer buffer
          (goto-char (point-min))
          (neoment-search-load-more))
        (should (equal (funcall line) '(5 . "$b")))
        (neoment-search-test-answer 1 (neoment-search-test-page
                                       (list (neoment-search-test-three-lines "$c")) "t2"))
        (should (equal (funcall line) '(5 . "$b")))
        ;; From the last line, point ends on the first result added.
        (select-window window)
        (goto-char (point-max))
        (neoment-search-test-press "RET")
        (neoment-search-test-answer 2 (neoment-search-test-page
                                       (mapcar #'neoment-search-test-three-lines '("$d" "$e"))))
        (should (equal (funcall line) '(10 . "$d")))
        ;; Searching again: the same result, else the first line.
        (neoment-search-test-press "g")
        (should (equal (funcall line) '(10 . "$d")))
        (neoment-search-test-answer 3 (neoment-search-test-page '("$x" "$d" "$y")))
        (should (equal (funcall line) '(2 . "$d")))
        (neoment-search-test-press "g")
        (neoment-search-test-answer 4 (neoment-search-test-page '("$x" "$y")))
        (should (equal (funcall line) '(1 . "$x")))))))

(ert-deftest neoment-search-stale-responses ()
  (neoment-search-test nil
    (let ((buffer (neoment-search "a")))
      (neoment-search-test-press "s" "b")
      (neoment-search-test-answer 1 (neoment-search-test-page '("$b") "t1"))
      (neoment-search-test-answer 0 (neoment-search-test-page '("$a")))
      (should (equal (neoment-search-test-ids) '("$b")))
      ;; A page of the previous order.
      (neoment-search-test-press "+")
      (neoment-search-test-press "o")
      (neoment-search-test-answer 2 (neoment-search-test-page '("$p")))
      (should (equal (neoment-search-test-lines)
                     '("2026-12-23 10:15  General  Alice: $b" "Loading…")))
      (neoment-search-test-answer 3 (neoment-search-test-page '("$r")))
      (should (equal (neoment-search-test-ids) '("$r")))
      ;; A stale failure is silent, and so is one after the buffer's end.
      (neoment-search-test-press "g")
      (neoment-search-test-press "g")
      (neoment-search-test-answer 4 '(:error (:status 500)))
      (kill-buffer buffer)
      (setq neoment-test--messages nil)
      (neoment-search-test-answer 5 (neoment-search-test-page '("$z")))
      (neoment-search-test-answer 5 '(:error (:status 500)))
      (should-not neoment-test--messages)
      (should-not (neoment-search--buffers)))))

(ert-deftest neoment-search-errors ()
  (neoment-search-test (list '(:error (:status 429 :error "Slow down"))
                             (neoment-search-test-page '("$a") "t1")
                             '(:error (:status 500 :error "Boom"))
                             '(:error (:status 404 :error "Gone"))
                             (neoment-search-test-page '("$b")))
    (neoment-search "x")
    (should (neoment-test-message-p
             "The server is rate limiting requests; try again later"))
    (should (equal (neoment-search-test-lines) '("Could not search; press g to try again")))
    (neoment-search-test-press "g")
    (should (equal (neoment-search-test-ids) '("$a")))
    ;; A further page keeps the results, whatever the error.
    (dolist (text '("Failed to search messages: Boom" "Failed to search messages: Gone"))
      (neoment-search-test-press "+")
      (should (neoment-test-message-p text))
      (should (equal (neoment-search-test-lines)
                     '("2026-12-23 10:15  General  Alice: $a" "Load more…"))))
    (neoment-search-test-press "+")
    (should (equal (neoment-search-test-last) '("x" nil "recent" ((next_batch . "t1")))))
    (should (equal (neoment-search-test-ids) '("$a" "$b")))))

(ert-deftest neoment-search-first-page-errors ()
  (let ((unsupported "This server does not support message search")
        (generic "Could not search; press g to try again"))
    (pcase-dolist
        (`(,error ,message ,line)
         `(((:status 404 :errcode "M_UNRECOGNIZED") ,unsupported ,unsupported)
           ((:status 404) ,unsupported ,unsupported)
           ((:status 405 :errcode "M_UNRECOGNIZED") ,unsupported ,unsupported)
           ((:status 400 :errcode "M_UNKNOWN" :error "Search is disabled")
            ,unsupported ,unsupported)
           ((:status 500 :errcode "M_UNKNOWN" :error "Internal server error")
            "Failed to search messages: Internal server error" ,generic)
           ((:status 400 :errcode "M_LIMIT_EXCEEDED")
            "The server is rate limiting requests; try again later" ,generic)))
      (neoment-search-test (list (neoment-search-test-page '("$a")) (list :error error))
        (neoment-search "x")
        (neoment-search-test-press "g")
        (ert-info ((format "%S" error))
          (should (neoment-test-message-p message))
          (should (equal (neoment-search-test-lines) (list line))))))))

(ert-deftest neoment-search-unexpected-responses ()
  (dolist (response `(nil 5 "x" (1 2)
                          ((search_categories . "x"))
                          ((search_categories . ((room_events . (1)))))
                          ((search_categories
                            . ((room_events . ((results . "x") (highlights . "y")
                                               (next_batch . 3) (count . "z"))))))
                          ((search_categories
                            . ((room_events . ((results . ((a . 1))) (highlights . (1 nil))
                                               (next_batch . ""))))))))
    (neoment-search-test (list (list :ok response))
      (neoment-search "x")
      (ert-info ((format "%S" response))
        (should (equal (neoment-search-test-lines)
                       '("No messages match \"x\"" "Encrypted messages can't be searched")))
        (should-not neoment-test--messages)))))

;;;; Keys

(ert-deftest neoment-search-move ()
  (neoment-search-test (list (neoment-search-test-page
                              (mapcar #'neoment-search-test-three-lines '("$a" "$b")) "t1"))
    (neoment-search "x")
    (let ((press (lambda (key)
                   (neoment-search-test-press key)
                   (should (bolp))
                   (line-number-at-pos))))
      (should (= (funcall press "n") 4))
      (should (= (funcall press "n") 7))
      (should (equal (neoment-search-test-line) "Load more…"))
      (should-not neoment-test--messages)
      (should (= (funcall press "n") 7))
      (should (equal neoment-test--messages '("[Neoment] No more results in this direction")))
      (should (= (funcall press "p") 4))
      ;; From a context line, to its own result.
      (forward-line 2)
      (forward-char 3)
      (should (= (funcall press "p") 4))
      (forward-line 1)
      (should (= (funcall press "n") 7))
      (goto-char (point-min))
      (setq neoment-test--messages nil)
      (forward-char 5)
      (neoment-search-test-press "p")
      (should (= (point) 6))
      (should (neoment-test-message-p "No more results in this direction")))))

(ert-deftest neoment-search-change-search ()
  (neoment-search-test (list (neoment-search-test-page '("$a") "t1")
                             (neoment-search-test-page '("$b") "t2")
                             (neoment-search-test-page '("$c") "t3")
                             (neoment-search-test-page '("$d")))
    (neoment-search-test-room-buffer)
    (let ((buffer (neoment-search "lunch")))
      (neoment-search-test-press "+")
      (should (equal (neoment-search-test-ids) '("$a" "$b")))
      (neoment-search-test-press "o")
      (should (= (length (neoment-search-test-requests)) 3))
      (should (equal (neoment-search-test-last) '("lunch" ("!r:s") "rank" nil)))
      (should (equal (neoment-search-test-ids) '("$c")))
      (neoment-search-test-press "s" " dinner ")
      (should (equal (neoment-search-test-last) '("dinner" ("!r:s") "rank" nil)))
      (should (eq (current-buffer) buffer))
      (should (equal (neoment-search-test-ids) '("$d")))
      (neoment-search-test-press "s" " ")
      (should (neoment-test-message-p "Enter a search term"))
      (should (= (length (neoment-search-test-requests)) 4))
      (should (string-prefix-p "\"dinner\"" (neoment-search--header)))
      (neoment-search-test-press "o")
      (should (equal (neoment-search-test-last) '("dinner" ("!r:s") "recent" nil)))
      (neoment-search-test-press "g")
      (should (equal (neoment-search-test-last) '("dinner" ("!r:s") "recent" nil))))))

(ert-deftest neoment-search-switch-scope ()
  (neoment-search-test nil
    (neoment-search-test-room-buffer)
    (let ((buffer (neoment-search "lunch")))
      (neoment-search-test-press "o")
      (neoment-search-test-press "a")
      (should (equal (buffer-name) "*neoment: search all rooms*"))
      (should (equal (neoment-search-test-last) '("lunch" nil "rank" nil)))
      (neoment-search-test-press "a")
      (should (eq (window-buffer) buffer))
      (should (equal (neoment-search-test-last) '("lunch" ("!r:s") "rank" nil))))
    ;; Started with the prefix argument.
    (neoment-search-test-room-buffer)
    (neoment-search "soup" t)
    (should (equal (neoment-search-test-last) '("soup" nil "recent" nil)))
    (neoment-search-test-press "a")
    (should (equal (neoment-search-test-last) '("soup" ("!r:s") "recent" nil)))
    ;; Not started from a room.
    (switch-to-buffer (generate-new-buffer "other"))
    (neoment-search "tea")
    (let ((count (length (neoment-search-test-requests))))
      (neoment-search-test-press "a")
      (should (neoment-test-message-p "This search was not started from a room"))
      (should (= (length (neoment-search-test-requests)) count)))))

(ert-deftest neoment-search-show-event ()
  (neoment-search-test (list (neoment-search-test-page
                              (list (neoment-search-test-three-lines "$m"))))
    (let ((results (neoment-search "x")))
      (forward-line 1)
      (neoment-search-test-press "V")
      (with-current-buffer "*Event: $m*"
        (should (equal header-line-format "Event: $m"))
        (should neoment-room--event-buffer-p)
        (should (equal (neoment-json-decode (buffer-string))
                       (neoment-search-test-event "$m" "$m"))))
      (should (get-buffer-window results))
      (should-not (neoment-room-buffers "!r:s"))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-search-no-result-at-point ()
  (neoment-search-test (list (neoment-search-test-page nil) (neoment-search-test-page nil "t1"))
    (neoment-search "x")
    (dolist (key '("RET" "V"))
      (setq neoment-test--messages nil)
      (neoment-search-test-press key)
      (should (neoment-test-message-p "No result under the cursor")))
    (neoment-search-test-press "g")
    (goto-char (point-max))
    (setq neoment-test--messages nil)
    (neoment-search-test-press "V")
    (should (neoment-test-message-p "No result under the cursor"))))

(ert-deftest neoment-search-hides-markup ()
  (neoment-search-test (list (neoment-search-test-page '("**bold**"))
                             (neoment-search-test-page '("**bold**")))
    (let ((hidden (lambda ()
                    (goto-char (point-min))
                    (search-forward "**")
                    (and (invisible-p (1- (point))) t)))
          (neoment-room-hide-markup nil))
      (neoment-search "x")
      (should-not (funcall hidden))
      ;; A change of the option shows from the next render.
      (setq neoment-room-hide-markup t)
      (neoment-search-reload)
      (should (funcall hidden)))))

;;;; Jump

(defun neoment-search-test-at-point ()
  "Return the id of the timeline message at the selected window's point."
  (get-text-property (window-point) 'neoment-message (window-buffer)))

(defun neoment-search-test-thread-reply (id)
  "Return an event ID of 9:30 replying in the thread $root."
  (neoment-search-test-event
   id id :ts (neoment-search-test-ts 23 9 30)
   :content `((msgtype . "m.text") (body . ,id)
              (m.relates_to . ((rel_type . "m.thread") (event_id . "$root"))))))

(ert-deftest neoment-search-goto-loaded ()
  (neoment-search-test (list (neoment-search-test-page
                              (list (neoment-search-test-three-lines "$m"))))
    (let ((room-buffer (neoment-search-test-room-buffer)))
      (neoment-search-test-loaded "$m" (neoment-search-test-ts 23 10 15))
      (neoment-search-test-loaded "$new" (neoment-search-test-ts 23 11 0))
      (neoment-room-render-buffer)
      (goto-char (point-max))
      (let ((room-window (selected-window))
            (from (point)))
        (select-window (split-window))
        (switch-to-buffer (generate-new-buffer "other"))
        (neoment-search "x" t)
        ;; From a context line, too.
        (forward-line 1)
        (neoment-search-test-press "RET")
        (should (eq (selected-window) room-window))
        (should (eq (window-buffer) room-buffer))
        (should (equal (neoment-search-test-at-point) "$m"))
        (should (= (mark t) from))
        (should (neoment-test-message-p "Found message"))
        (should-not questions)
        (should-not (neoment-search-test-requests "/messages"))))))

(ert-deftest neoment-search-goto-edited ()
  (neoment-search-test
      (list (neoment-search-test-page
             (list (neoment-search-test-item
                    (neoment-search-test-event
                     "$m" "old"
                     :unsigned `((m.relations
                                  . ((m.replace . ,(neoment-search-test-edit "$m"))))))))))
    (neoment-search-test-room-buffer)
    (neoment-search-test-loaded "$new" (neoment-search-test-ts 23 11 0))
    (puthash "$m" (neoment-message--create
                   :id "$edit" :sender "@alice:s" :content "new"
                   :timestamp (neoment-search-test-ts 23 10 15) :edit-data '(:id "$m"))
             (neoment-room-messages (neoment-get-room "!r:s")))
    (neoment-room-render-buffer)
    (neoment-search "x")
    (neoment-search-test-press "RET")
    (should (equal (neoment-search-test-at-point) "$m"))
    (should (neoment-test-message-p "Found message"))))

(ert-deftest neoment-search-goto-room-not-open ()
  (neoment-search-test (list (neoment-search-test-page '("$m")))
    ;; The stored newest message must not end the search early.
    (neoment-search-test-loaded "$m" (neoment-search-test-ts 23 10 15))
    (neoment-search "x")
    (neoment-search-test-press "RET")
    (should (eq (window-buffer) (neoment-room--find-buffer "!r:s")))
    (should-not (neoment-test-message-p "Found message"))
    (let ((requests (neoment-search-test-requests "/messages")))
      (should (= (length requests) 1))
      (funcall (plist-get (car requests) :callback)
               `(:ok ((end . "e1")
                      (chunk . (,(neoment-search-test-event
                                  "$new" "new" :ts (neoment-search-test-ts 23 11 0))
                                ,(neoment-search-test-event "$m" "$m")))))))
    (should (equal (neoment-search-test-at-point) "$m"))
    (should (neoment-test-message-p "Found message"))
    (should-not questions)
    (should (= (length (neoment-search-test-requests "/messages")) 1))))

(ert-deftest neoment-search-goto-main-timeline-reply ()
  (let ((reply (neoment-search-test-event
                "$m" nil :content '((msgtype . "m.text") (body . "reply")
                                    (m.relates_to
                                     . ((m.in_reply_to . ((event_id . "$quoted")))))))))
    (neoment-search-test (list (neoment-search-test-page (list (neoment-search-test-item reply))))
      (setq other (neoment-search-test-history
                   (list "e1" reply (neoment-search-test-event
                                     "$quoted" "q" :ts (neoment-search-test-ts 23 9 0)))))
      (neoment-search "x")
      (neoment-search-test-press "RET")
      (should (eq (current-buffer) (neoment-room--find-buffer "!r:s")))
      (should (equal (neoment-search-test-at-point) "$m")))))

(ert-deftest neoment-search-goto-thread-reply-in-closed-room ()
  ;; The room has no buffer and stores only the thread's root.
  (let ((reply (neoment-search-test-thread-reply "$reply"))
        (root (neoment-search-test-event "$root" "root" :ts (neoment-search-test-ts 23 9 0))))
    (neoment-search-test (list (neoment-search-test-page (list (neoment-search-test-item reply))))
      (setq other (neoment-search-test-history (list "e1" reply root)))
      (neoment-search-test-loaded "$root" (neoment-search-test-ts 23 9 0))
      (neoment-search "x")
      (neoment-search-test-press "RET")
      (should (neoment-room--find-buffer "!r:s"))
      (should (eq (window-buffer) (neoment-room--find-buffer "!r:s" "$root")))
      (should (equal (neoment-search-test-at-point) "$reply"))
      (should (neoment-test-message-p "Found message"))
      (should (= (length (neoment-search-test-requests "/messages")) 1))
      (should-not questions))))

(ert-deftest neoment-search-goto-thread-reply-with-older-root ()
  (let* ((reply (neoment-search-test-thread-reply "$reply"))
         (root (neoment-search-test-event "$root" "root" :ts (neoment-search-test-ts 2 10 15)))
         (history (neoment-search-test-history (list "e1" reply) (list "e2" root)))
         (event `(:ok ,root)))
    (dolist (available '(t nil))
      (neoment-search-test (list (neoment-search-test-page
                                  (list (neoment-search-test-item reply))))
        (setq other (lambda (args)
                      (cond ((not (string-search "/event/" (plist-get args :url)))
                             (funcall history args))
                            (available event)
                            (t '(:error (:status 404))))))
        (neoment-search "x")
        (if available
            (progn
              (neoment-search-test-press "RET")
              ;; The thread opens at once: no question, and only the
              ;; first page of the room is loaded.
              (should-not questions)
              (should (= (length (neoment-search-test-requests "/messages")) 1))
              (should (eq (window-buffer) (neoment-room--find-buffer "!r:s" "$root")))
              (should (equal (neoment-search-test-at-point) "$reply")))
          (setq history (neoment-search-test-history (list "e1" reply)))
          (neoment-search-test-press "RET")
          (should-not questions)
          (should (neoment-test-message-p "The thread of the message is not available")))
        (should-not (string-search "pinned" (format "%S" neoment-test--messages)))))))

(ert-deftest neoment-search-goto-first-page-fails ()
  (neoment-search-test (list (neoment-search-test-page '("$m")))
    (setq other (neoment-search-test-history '(:error (:status 500 :error "Boom"))))
    (neoment-search "x")
    (neoment-search-test-press "RET")
    (should (neoment-test-message-p "Error loading more messages: Boom"))
    (should-not questions)
    (should-not (neoment-test-message-p "Found message"))))

(ert-deftest neoment-search-goto-room-buffer-killed ()
  (neoment-search-test (list (neoment-search-test-page '("$m")))
    (neoment-search "x")
    (neoment-search-test-press "RET")
    (kill-buffer (neoment-room--find-buffer "!r:s"))
    (funcall (plist-get (car (neoment-search-test-requests "/messages")) :callback)
             `(:ok ((end . "e1") (chunk . (,(neoment-search-test-event "$m" "$m"))))))
    (should (neoment-test-message-p
             "The room buffer was closed before the message was reached"))
    (should-not (neoment-room-buffers "!r:s"))
    (should-not questions)))

(ert-deftest neoment-search-goto-room-buffer-killed-and-reopened ()
  ;; The page of the killed buffer arrives while the reopened buffer is
  ;; still loading its own page (#336).
  (neoment-search-test (list (neoment-search-test-page '("$m")))
    (neoment-search "x")
    (neoment-search-test-press "RET")
    (kill-buffer (neoment-room--find-buffer "!r:s"))
    (let ((buffer (neoment-room-open "!r:s")))
      (should (= (length (neoment-search-test-requests "/messages")) 2))
      (funcall (plist-get (car (neoment-search-test-requests "/messages")) :callback)
               `(:ok ((end . "e1") (chunk . (,(neoment-search-test-event "$m" "$m"))))))
      (should (neoment-test-message-p
               "The room buffer was closed before the message was reached"))
      (should-not questions)
      (should (buffer-local-value 'neoment-room--first-load buffer))
      (should-not (neoment-room-prev-batch (neoment-get-room "!r:s")))
      (neoment-search-test-answer-history
       (list "e2" (neoment-search-test-event "$m" "$m")))
      (should-not (buffer-local-value 'neoment-room--first-load buffer))
      (with-current-buffer buffer
        (goto-char (point-min))
        (should (text-property-search-forward 'neoment-message "$m" #'equal))))))

;; Two jumps: the buffer of the first was killed, and the page of the
;; second buffer arrives before the late page of the first (#336).
(ert-deftest neoment-search-goto-room-buffer-killed-then-newer-jump ()
  (neoment-search-test (list (neoment-search-test-page '("$x" "$y")))
    (neoment-search "x")
    (let ((search (current-buffer))
          (page (lambda (end)
                  `(:ok ((end . ,end)
                         (chunk . (,(neoment-search-test-event "$y" "$y")
                                   ,(neoment-search-test-event "$x" "$x")))))))
          (answer (lambda (request result)
                    (with-temp-buffer
                      (funcall (plist-get request :callback) result)))))
      (goto-char (point-min))
      (search-forward "$x")
      (neoment-search-test-press "RET")
      (kill-buffer (neoment-room--find-buffer "!r:s"))
      (switch-to-buffer search)
      (goto-char (point-min))
      (search-forward "$y")
      (neoment-search-test-press "RET")
      (let ((buffer (neoment-room--find-buffer "!r:s"))
            (requests (neoment-search-test-requests "/messages")))
        (should (= (length requests) 2))
        (funcall answer (nth 1 requests) (funcall page "e2"))
        (should (eq (window-buffer) buffer))
        (should (equal (neoment-search-test-at-point) "$y"))
        (should (neoment-test-message-p "Found message"))
        (setq neoment-test--messages nil)
        (let ((sent (length neoment-test--requests)))
          (funcall answer (nth 0 requests) (funcall page "e1"))
          (should (neoment-test-message-p
                   "The room buffer was closed before the message was reached"))
          (should-not (neoment-test-message-p "Found message"))
          (should-not questions)
          (should (= (length neoment-test--requests) sent))
          (should (eq (window-buffer) buffer))
          (should (equal (neoment-search-test-at-point) "$y"))
          (should (equal (neoment-room-prev-batch (neoment-get-room "!r:s")) "e2")))))))

(ert-deftest neoment-search-goto-malformed-thread-root ()
  ;; A thread id that is not a string is no thread.
  (let ((event (neoment-search-test-event
                "$m" nil :content '((msgtype . "m.text") (body . "hi")
                                    (m.relates_to . ((rel_type . "m.thread")
                                                     (event_id . 5)))))))
    (neoment-search-test (list (neoment-search-test-page
                                (list (neoment-search-test-item event))))
      (neoment-search-test-room-buffer)
      (neoment-search-test-loaded "$m" (neoment-search-test-ts 23 10 15))
      (neoment-room-render-buffer)
      (neoment-search "x")
      (neoment-search-test-press "RET")
      (should (equal (neoment-search-test-at-point) "$m"))
      (should-not (neoment-search-test-requests "/event/")))))

(defun neoment-search-test-answer-history (result)
  "Answer the latest history request with RESULT, or with a page when it is a list.
The page is (END . EVENTS).  The buffer is not current, as in a real
response."
  (let ((request (car (last (neoment-search-test-requests "/messages")))))
    (with-temp-buffer
      (funcall (plist-get request :callback)
               (if (keywordp (car result))
                   result
                 `(:ok ((end . ,(car result)) (chunk . ,(cdr result)))))))))

(defun neoment-search-test-window-message (window)
  "Return the id of the timeline message at the point of WINDOW."
  (get-text-property (window-point window) 'neoment-message (window-buffer window)))

(ert-deftest neoment-search-goto-window-not-selected ()
  (dolist (minibuffer '(nil t))
    (let ((leave (lambda ()
                   (if minibuffer
                       (select-window (minibuffer-window))
                     (select-window (split-window))
                     (switch-to-buffer (generate-new-buffer "other")))
                   (selected-window)))
          (new (neoment-search-test-event "$new" "new" :ts (neoment-search-test-ts 23 11 0)))
          (message (neoment-search-test-event "$m" "$m")))
      ;; The first page of a new room buffer.
      (neoment-search-test (list (neoment-search-test-page '("$m")))
        (neoment-search "x")
        (neoment-search-test-press "RET")
        (let ((window (selected-window))
              (selected (funcall leave)))
          (neoment-search-test-answer-history (list "e1" new message))
          (should (neoment-test-message-p "Found message"))
          (should (equal (neoment-search-test-window-message window) "$m"))
          (should (eq (selected-window) selected))))
      ;; The window of an older message.
      (neoment-search-test (list (neoment-search-test-page '("$m")))
        (neoment-search-test-room-buffer)
        (neoment-search-test-loaded "$new" (neoment-search-test-ts 23 11 0))
        (setf (neoment-room-prev-batch (neoment-get-room "!r:s")) "e0")
        (neoment-room-render-buffer)
        (goto-char (point-max))
        (neoment-search "x")
        (neoment-search-test-press "RET")
        (let ((window (selected-window))
              (selected (funcall leave)))
          (with-temp-buffer
            (funcall (plist-get (car (neoment-search-test-requests "/context/")) :callback)
                     `(:ok ((event . ,message) (start . "s1") (end . "e1")))))
          (should (neoment-test-message-p "Found message"))
          (should (equal (neoment-search-test-window-message window) "$m"))
          (should (eq (selected-window) selected)))))))

(ert-deftest neoment-search-goto-thread-keeps-minibuffer ()
  (let ((reply (neoment-search-test-thread-reply "$reply")))
    (neoment-search-test (list (neoment-search-test-page
                                (list (neoment-search-test-item reply))))
      (neoment-search "x")
      (neoment-search-test-press "RET")
      (select-window (minibuffer-window))
      (neoment-search-test-answer-history
       (list "e1" reply (neoment-search-test-event
                         "$root" "root" :ts (neoment-search-test-ts 23 9 0))))
      (should (eq (selected-window) (minibuffer-window)))
      (let ((window (get-buffer-window (neoment-room--find-buffer "!r:s" "$root"))))
        (should window)
        (should (equal (neoment-search-test-window-message window) "$reply"))))))

(ert-deftest neoment-search-goto-while-room-opens ()
  (let ((page (list "e1"
                    (neoment-search-test-event "$new" "new" :ts (neoment-search-test-ts 23 11 0))
                    (neoment-search-test-event "$m" "$m")))
        (requests (lambda () (length (neoment-search-test-requests "/messages")))))
    ;; The room is opened by a jump, or by another command.
    (dolist (open (list (lambda () (neoment-search-test-press "RET"))
                        (lambda () (neoment-room-open "!r:s"))))
      (neoment-search-test (list (neoment-search-test-page '("$m")))
        (let ((results (neoment-search "x")))
          (funcall open)
          (switch-to-buffer results)
          (neoment-search-test-press "RET")
          (should (neoment-test-message-p "Already loading"))
          (should-not questions)
          (should (= (funcall requests) 1))
          ;; Also from the room itself, as for a pinned message.
          (setq neoment-test--messages nil)
          (switch-to-buffer (neoment-room--find-buffer "!r:s"))
          (neoment-room--goto-pinned
           "!r:s" "$m" (neoment-message--create :id "$m" :timestamp 1))
          (should (neoment-test-message-p "Already loading"))
          (should-not questions)
          ;; Once the page is there, the jump works.
          (neoment-search-test-answer-history page)
          (switch-to-buffer results)
          (neoment-search-test-press "RET")
          (should (equal (neoment-search-test-at-point) "$m"))
          (should-not questions)
          (should (= (funcall requests) 1)))))
    ;; After a failed page, the jump loads again, and once.
    (neoment-search-test (list (neoment-search-test-page '("$m")))
      (let ((results (neoment-search "x")))
        (neoment-search-test-press "RET")
        (neoment-search-test-answer-history '(:error (:status 500 :error "Boom")))
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should-not (neoment-test-message-p "Already loading"))
        (should (= (funcall requests) 2))
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should (neoment-test-message-p "Already loading"))
        (should (= (funcall requests) 2))
        (neoment-search-test-answer-history page)
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should (equal (neoment-search-test-at-point) "$m"))))
    ;; A buffer killed meanwhile leaves nothing behind for a new one,
    ;; and its late response does not end the wait of the new one.
    (neoment-search-test (list (neoment-search-test-page '("$m")))
      (let ((results (neoment-search "x")))
        (neoment-search-test-press "RET")
        (kill-buffer (neoment-room--find-buffer "!r:s"))
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should-not (neoment-test-message-p "Already loading"))
        (should (= (funcall requests) 2))
        (funcall (plist-get (car (neoment-search-test-requests "/messages")) :callback)
                 '(:error (:status 500 :error "Boom")))
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should (neoment-test-message-p "Already loading"))
        (should (= (funcall requests) 2))
        (neoment-search-test-answer-history page)
        (switch-to-buffer results)
        (neoment-search-test-press "RET")
        (should (equal (neoment-search-test-at-point) "$m"))
        (should-not questions)))))

(defmacro neoment-search-test-older (context &rest body)
  "Run BODY after `RET' on a result older than the loaded messages.
CONTEXT answers the /context request; it is evaluated with `event', a
function returning a message event of an id and a day."
  (declare (indent 1))
  `(let ((event (lambda (id day) (neoment-search-test-event
                                  id id :ts (neoment-search-test-ts day 10 15)))))
     (neoment-search-test (list (neoment-search-test-page
                                 (list (neoment-search-test-item (funcall event "$old" 2)))))
       (setq other (let ((context ,context))
                     (lambda (args)
                       (if (string-search "/context/" (plist-get args :url))
                           context
                         'pending))))
       (neoment-search-test-room-buffer)
       (neoment-search-test-loaded "$new" (neoment-search-test-ts 23 11 0))
       (setf (neoment-room-prev-batch (neoment-get-room "!r:s")) "e0")
       (neoment-room-render-buffer)
       (goto-char (point-max))
       (neoment-search "x")
       (neoment-search-test-press "RET")
       (should-not questions)
       (should (= (length (neoment-search-test-requests "/context/")) 1))
       (should-not (neoment-search-test-requests "/messages"))
       (should-not (string-search "pinned" (format "%S" neoment-test--messages)))
       ,@body)))

(ert-deftest neoment-search-goto-older-message ()
  ;; One context request, then point is on the message in a window.
  (neoment-search-test-older
      `(:ok ((event . ,(funcall event "$old" 2))
             (events_before . (,(funcall event "$p1" 1)))
             (start . "s1") (end . "e1")))
    (should (eq (window-buffer) (neoment-room--find-buffer "!r:s")))
    (should (equal (neoment-search-test-at-point) "$old"))
    (should (neoment-room-detached (neoment-get-room "!r:s")))
    (should (neoment-test-message-p "Found message")))
  ;; Not visible any more: the room buffer does not change.
  (neoment-search-test-older '(:error (:status 404 :errcode "M_NOT_FOUND"))
    (should (neoment-test-message-p
             "The message could not be found or you cannot see it"))
    (should-not (neoment-room-detached (neoment-get-room "!r:s")))
    (should (= (point) (point-max)))))

(ert-deftest neoment-search-goto-room-not-joined ()
  (neoment-search-test (list (neoment-search-test-page '("$m")))
    (let ((buffer (neoment-search "x"))
          (count (length neoment-test--requests)))
      (neoment-remove-room "!r:s")
      (neoment-search-test-press "RET")
      (should (neoment-test-message-p "You are not in the room of this message"))
      (should (eq (window-buffer) buffer))
      (should-not (neoment-room-buffers "!r:s"))
      (should-not (neoment-has-room "!r:s"))
      (should (= (length neoment-test--requests) count)))))

(ert-deftest neoment-search-goto-texts-of-a-named-message ()
  ;; The jump texts not reached above; without a name they say "pinned
  ;; message", as the pinned message tests check.
  (neoment-search-test nil
    (neoment-search-test-room-buffer)
    (neoment-search-test-loaded "$root" (neoment-search-test-ts 23 9 0))
    (neoment-room-render-buffer)
    (neoment-room--goto-pinned "!r:s" "$x" :unavailable "message")
    (should (neoment-test-message-p "The message is not available"))
    ;; The server does not show it.
    (setq other (lambda (args)
                  (if (string-search "/context/" (plist-get args :url))
                      '(:error (:status 404 :errcode "M_NOT_FOUND"))
                    'pending)))
    (neoment-room--goto-pinned
     "!r:s" "$x" (neoment-message--create :id "$x" :sender "@alice:s"
                                          :timestamp (neoment-search-test-ts 23 9 30))
     "message")
    (should (neoment-test-message-p "The message could not be found or you cannot see it"))
    ;; The thread has no more replies than those loaded.
    (setq other (lambda (args)
                  (if (string-search "/relations/" (plist-get args :url))
                      '(:ok ((chunk)))
                    'pending)))
    (neoment-room--goto-pinned
     "!r:s" "$x" (neoment-message--create :id "$x" :sender "@alice:s" :thread-root-id "$root"
                                          :timestamp (neoment-search-test-ts 23 9 30))
     "message")
    (should (neoment-test-message-p "The message was not found in its thread"))
    (should-not (string-search "pinned" (format "%S" neoment-test--messages)))))

;;;; End of the session

(ert-deftest neoment-search-logout-kills-buffers ()
  (neoment-search-test nil
    (neoment-search-test-room-buffer)
    (neoment-search "x")
    (neoment-search "y" t)
    (should (= (length (neoment-search--buffers)) 2))
    (setq other (lambda (args)
                  (if (string-suffix-p "/logout" (plist-get args :url)) '(:ok nil) 'pending)))
    (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore))
      (neoment-logout))
    (should (neoment-test-message-p "Logout successful"))
    (should-not (neoment-search--buffers))
    (neoment-search-test-answer 0 (neoment-search-test-page '("$a")))
    (should-not (neoment-search--buffers))))

(provide 'neoment-search-test)
;;; neoment-search-test.el ends here
