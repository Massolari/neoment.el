;;; neoment-room-directory-test.el --- Tests for the room directory  -*- lexical-binding: t; -*-

;;; Commentary:

;; The public room directory: the /publicRooms request, rendering,
;; loads and paging, stale responses and the actions on the room at
;; point.

;;; Code:

(require 'test-helper)
(require 'neoment-room-directory)

(defmacro neoment-room-directory-test (&rest body)
  "Run BODY with a client @me:s, captured messages and no network.
Deferred functions are dropped, so no question is left for later
tests (see `neoment-room-directory-test-deferred').  Directory and
details buffers left by BODY are killed."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-directory-servers '("matrix.org"))
             (neoment-room-directory--session-servers nil)
             (neoment-room-directory--save-offered nil)
             (neoment-room-directory--server-history nil))
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'neoment--defer) #'ignore))
           (neoment-test-with-http (lambda (_) 'pending)
             (save-window-excursion
               (unwind-protect (progn ,@body)
                 (dolist (buffer (buffer-list))
                   (when (memq (buffer-local-value 'major-mode buffer)
                               '(neoment-room-directory-mode
                                 neoment-room-directory-details-mode))
                     (kill-buffer buffer)))))))))))

(defun neoment-room-directory-test-room (id &rest props)
  "Return a directory entry for ID with the plist PROPS.
PROPS keys are :name, :alias, :members, :topic, :type, :rule,
:world-readable and :guest."
  (let ((entry `((room_id . ,id)
                 (num_joined_members . ,(or (plist-get props :members) 1)))))
    (dolist (pair '((:name . name) (:alias . canonical_alias) (:topic . topic)
                    (:type . room_type) (:rule . join_rule)
                    (:world-readable . world_readable) (:guest . guest_can_join)))
      (when (plist-member props (car pair))
        (setq entry (append entry (list (cons (cdr pair) (plist-get props (car pair))))))))
    entry))

(defun neoment-room-directory-test-page (ids &optional next)
  "Return a successful /publicRooms result listing the rooms IDS.
Each element of IDS is a room id (named after itself) or an entry.
NEXT is the `next_batch'."
  (list :ok `((chunk . ,(mapcar (lambda (id)
                                  (if (stringp id)
                                      (neoment-room-directory-test-room id :name id)
                                    id))
                                ids))
              ,@(and next `((next_batch . ,next))))))

(defun neoment-room-directory-test-handler (pages &optional other)
  "Return a handler answering /publicRooms with PAGES, in order.
An element `pending', or the end of PAGES, keeps the request
unanswered.  Other requests are answered by OTHER, or kept pending."
  (lambda (args)
    (if (string-search "/publicRooms" (plist-get args :url))
        (if pages (pop pages) 'pending)
      (if other (funcall other args) 'pending))))

(defun neoment-room-directory-test-requests ()
  "Return the captured /publicRooms requests."
  (seq-filter (lambda (r) (string-search "/publicRooms" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-room-directory-test-body (request)
  "Return the JSON body of REQUEST, as a string."
  (neoment-json-encode (plist-get request :json)))

(defun neoment-room-directory-test-answer (n result)
  "Answer the Nth /publicRooms request with RESULT."
  (funcall (plist-get (nth n (neoment-room-directory-test-requests)) :callback)
           result))

(defun neoment-room-directory-test-lines ()
  "Return the lines of the current buffer, without properties."
  (split-string (buffer-substring-no-properties (point-min) (point-max)) "\n"))

(defun neoment-room-directory-test-ids ()
  "Return the room ids listed in the current buffer, in order."
  (let (ids)
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (let ((entry (get-text-property (point) 'neoment-room-directory-room)))
          (when entry (push (alist-get 'room_id entry) ids)))
        (forward-line 1)))
    (nreverse ids)))

(defun neoment-room-directory-test-goto (id)
  "Move point to the line of the room ID."
  (goto-char (point-min))
  (while (not (equal (alist-get 'room_id (get-text-property
                                          (point) 'neoment-room-directory-room))
                     id))
    (forward-line 1)
    (when (eobp) (error "Room %s not listed" id))))

(defun neoment-room-directory-test-room-at-point ()
  "Return the room id of the line at point, or nil."
  (alist-get 'room_id (get-text-property (line-beginning-position)
                                         'neoment-room-directory-room)))

(defun neoment-room-directory-test-current-line ()
  "Return the current line without properties."
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

;;;; API

(ert-deftest neoment-room-directory-api-popular ()
  (neoment-room-directory-test
    (neoment-api-public-rooms :callback #'ignore)
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'post))
      (should (string-suffix-p "/_matrix/client/v3/publicRooms" (plist-get request :url)))
      (should-not (plist-get request :query))
      (should (equal (neoment-room-directory-test-body request)
                     "{\"limit\":30,\"filter\":{\"room_types\":[null,\"m.space\"]}}")))))

(ert-deftest neoment-room-directory-api-server-query ()
  (neoment-room-directory-test
    (neoment-api-public-rooms :server "other.org" :callback #'ignore)
    (should (equal (plist-get (car neoment-test--requests) :query)
                   '((server . "other.org"))))))

(ert-deftest neoment-room-directory-api-search-page ()
  (neoment-room-directory-test
    (neoment-api-public-rooms :search "emacs" :since "t1" :callback #'ignore)
    (should (equal (neoment-json-decode
                    (neoment-room-directory-test-body (car neoment-test--requests)))
                   '((limit . 30) (since . "t1")
                     (filter . ((generic_search_term . "emacs")
                                (room_types . (nil "m.space")))))))))

(ert-deftest neoment-room-directory-api-blank-search ()
  (neoment-room-directory-test
    (neoment-api-public-rooms :search "   " :since "" :callback #'ignore)
    (should (equal (neoment-room-directory-test-body (car neoment-test--requests))
                   "{\"limit\":30,\"filter\":{\"room_types\":[null,\"m.space\"]}}"))))

(ert-deftest neoment-room-directory-api-callback ()
  (neoment-room-directory-test
    (neoment-test-with-http (lambda (_) '(:ok ((chunk))))
      (let (got)
        (neoment-api-public-rooms :callback (lambda (r) (setq got r)))
        (should (equal got '(:ok ((chunk)))))))))

;;;; Rendering

(defun neoment-room-directory-test-render-line (entry &optional width)
  "Return the rendered line of ENTRY alone, at WIDTH (default 80)."
  (car (split-string (neoment-room-directory-render (list entry) nil nil nil (or width 80))
                     "\n")))

(ert-deftest neoment-room-directory-render-names ()
  (neoment-room-directory-test
    (let ((r (neoment-room-directory-test-room
              "!a:s" :name "Emacs" :alias "#emacs:matrix.org")))
      (should (string-prefix-p "#emacs:matrix.org  Emacs"
                               (neoment-room-directory-test-render-line r))))
    (let ((line (neoment-room-directory-test-render-line
                 (neoment-room-directory-test-room "!a:s" :alias "#club:s"))))
      (should (string-prefix-p "#club:s " line))
      (should-not (string-search "#club:s" (substring line 7))))
    (should (string-prefix-p
             "!a:s "
             (neoment-room-directory-test-render-line
              (neoment-room-directory-test-room "!a:s" :name ""))))
    ;; The alias face.
    (let ((line (neoment-room-directory-test-render-line
                 (neoment-room-directory-test-room "!a:s" :name "E" :alias "#e:s"))))
      (should (eq (get-text-property 0 'face line) 'neoment-comment)))))

(ert-deftest neoment-room-directory-render-markers ()
  (neoment-room-directory-test
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!j:s")))
    (neoment-get-invited-room "!i:s")
    (cl-flet ((line (&rest props)
                (neoment-room-directory-test-render-line
                 (apply #'neoment-room-directory-test-room props))))
      (let ((joined (line "!j:s" :name "J" :type "m.space")))
        (should (string-search "[joined] [space]" joined)))
      (should (string-search "[invited]" (line "!i:s" :name "I")))
      (should (string-search "[knock]" (line "!k:s" :name "K" :rule "knock")))
      (should (string-search "[knock]" (line "!k:s" :name "K" :rule "knock_restricted")))
      (should-not (string-search "[" (line "!p:s" :name "P" :rule "public")))
      (should-not (string-search "[" (line "!p:s" :name "P" :rule "public"
                                           :world-readable :false)))
      ;; World readable: [preview], unless joined or a space.
      (should (string-search "[preview]" (line "!w:s" :name "W" :world-readable t)))
      (should (string-search "[knock] [preview]"
                             (line "!w:s" :name "W" :rule "knock" :world-readable t)))
      (puthash "@me:s" t (neoment-room-members (neoment-get-room "!jw:s")))
      (let ((joined (line "!jw:s" :name "JW" :world-readable t)))
        (should (string-search "[joined]" joined))
        (should-not (string-search "[preview]" joined)))
      (should-not (string-search "[preview]" (line "!ws:s" :name "WS" :type "m.space"
                                                   :world-readable t))))))

(ert-deftest neoment-room-directory-format-count ()
  (should (equal (mapcar #'neoment-room-directory--format-count
                         '(0 999 1234 12345 1000 999999 1150000))
                 '("0" "999" "1.2k" "12.3k" "1k" "999.9k" "1.1M")))
  (neoment-room-directory-test
    (should (string-search
             "  1.2k"
             (neoment-room-directory-test-render-line
              (neoment-room-directory-test-room "!a:s" :name "A" :members 1234))))))

(ert-deftest neoment-room-directory-render-topic ()
  (neoment-room-directory-test
    (let ((line (neoment-room-directory-test-render-line
                 (neoment-room-directory-test-room "!a:s" :name "A" :topic "first\nsecond"))))
      (should (string-suffix-p "  first" line))
      (should-not (string-search "second" line))
      (should (eq (get-text-property (- (length line) 1) 'face line) 'neoment-comment)))
    (let ((line (neoment-room-directory-test-render-line
                 (neoment-room-directory-test-room "!a:s" :name "A"
                                                   :topic (make-string 200 ?x))
                 50)))
      (should (string-suffix-p "…" line))
      (should (<= (string-width line) 50)))
    ;; No room for the topic.
    (should-not (string-search
                 "x" (neoment-room-directory-test-render-line
                      (neoment-room-directory-test-room "!a:s" :name "A" :topic "xxxxxxxxxxxx")
                      15)))))

(ert-deftest neoment-room-directory-render-states ()
  (neoment-room-directory-test
    (let ((rooms (list (neoment-room-directory-test-room "!a:s" :name "A"))))
      (should (equal (neoment-room-directory-render nil nil nil nil 80) "No rooms found"))
      (should (equal (neoment-room-directory-render nil nil nil t 80)
                     "Could not load rooms; press g to try again"))
      (should (equal (neoment-room-directory-render nil nil nil "x.org hides it" 80)
                     "x.org hides it"))
      (should (equal (neoment-room-directory-render nil nil t nil 80) "Loading…"))
      (let ((text (neoment-room-directory-render rooms "t1" nil nil 80)))
        (should (string-suffix-p "\nLoad more…" text))
        (should (get-text-property (- (length text) 1) 'neoment-room-directory-more text))
        (should (equal (alist-get 'room_id (get-text-property 0 'neoment-room-directory-room text))
                       "!a:s")))
      (should (string-suffix-p "\nLoading…" (neoment-room-directory-render rooms "t1" t nil 80)))
      (should-not (string-search "Load more" (neoment-room-directory-render rooms nil nil nil 80))))))

;;;; Buffer

(ert-deftest neoment-room-directory-keys ()
  (dolist (pair '(("RET" . neoment-room-directory-enter)
                  ("i" . neoment-room-directory-details)
                  ("s" . neoment-room-directory-search)
                  ("+" . neoment-room-directory-load-more)
                  ("g" . neoment-room-directory-reload)
                  ("q" . quit-window)
                  ("/" . neoment-room-directory)
                  ("f" . neoment-pick-room)
                  ("F" . neoment-pick-open-room)
                  ("l" . neoment-toggle-rooms-list)
                  ("S" . neoment-room-directory-select-server)
                  ("p" . neoment-room-directory-preview)
                  ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-room-directory-mode-map (car pair)) (cdr pair))))
  (should (eq (keymap-lookup neoment-room-directory-details-mode-map "q") 'quit-window)))

(ert-deftest neoment-room-directory-help ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (let ((help-window-select nil))
        (describe-mode)
        (with-current-buffer (help-buffer)
          (should (string-search "neoment-room-directory-load-more" (buffer-string))))
        (kill-buffer (help-buffer))))))

(ert-deftest neoment-room-directory-header ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (should hl-line-mode)
      (should truncate-lines)
      (should (equal header-line-format '(:eval (neoment-room-directory--header))))
      (should (equal (neoment-room-directory--header) "s — popular rooms"))
      (neoment-room-directory-search "emacs")
      (should (equal (neoment-room-directory--header) "s — \"emacs\"")))))

;;;; Loads

(ert-deftest neoment-room-directory-logged-out ()
  (neoment-room-directory-test
    (setq neoment--client nil)
    (should-not (neoment-room-directory))
    (should (neoment-test-message-p "Not logged in"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-room-directory-first-open ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!c:s" "!b:s"))))
      (let ((buffer (neoment-room-directory)))
        (should (eq (window-buffer (selected-window)) buffer))
        (should (equal (buffer-name buffer) "*neoment: room directory s*"))
        (should (= (length (neoment-room-directory-test-requests)) 1))
        (should (equal (neoment-room-directory-test-body (car neoment-test--requests))
                       "{\"limit\":30,\"filter\":{\"room_types\":[null,\"m.space\"]}}"))
        (with-current-buffer buffer
          (should (equal (neoment-room-directory-test-ids) '("!a:s" "!c:s" "!b:s")))
          (should (= (line-number-at-pos) 1)))
        ;; Opening again reuses the buffer, unchanged, with no request.
        (let ((text (with-current-buffer buffer (buffer-string))))
          (switch-to-buffer (get-buffer-create " *other*"))
          (should (eq (neoment-room-directory) buffer))
          (should (eq (window-buffer (selected-window)) buffer))
          (should (equal (with-current-buffer buffer (buffer-string)) text))
          (should (= (length (neoment-room-directory-test-requests)) 1))
          (kill-buffer " *other*"))))))

(ert-deftest neoment-room-directory-from-room-list ()
  (neoment-room-directory-test
    (delete-other-windows)
    (let ((list-window (neoment-rooms--show)))
      (unwind-protect
          (progn
            (should (eq (selected-window) list-window))
            (should (eq (keymap-lookup neoment-rooms-mode-map "/") 'neoment-room-directory))
            (let ((buffer (neoment-room-directory)))
              (should (window-live-p list-window))
              (should (eq (window-buffer list-window) (neoment-rooms--buffer)))
              (should-not (eq (selected-window) list-window))
              (should (eq (window-buffer (selected-window)) buffer))))
        (when (window-live-p list-window) (delete-window list-window))
        (kill-buffer (neoment-rooms--buffer))))))

(ert-deftest neoment-room-directory-server-error ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list '(:error (:status 500 :error "Internal error"))))
      (with-current-buffer (neoment-room-directory)
        (should (neoment-test-message-p "Failed to load the room directory: Internal error"))
        (should (equal (neoment-room-directory-test-lines)
                       '("Could not load rooms; press g to try again")))))))

(ert-deftest neoment-room-directory-rate-limited ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many"))))
      (neoment-room-directory)
      (should (neoment-test-message-p
               "The server is rate limiting requests; try again later")))))

(ert-deftest neoment-room-directory-killed-before-response ()
  (neoment-room-directory-test
    (kill-buffer (neoment-room-directory))
    (neoment-room-directory-test-answer 0 (neoment-room-directory-test-page '("!a:s")))
    (neoment-room-directory-test-answer 0 '(:error (:status 500 :error "x")))
    (should-not neoment-test--messages)))

;;;; Search and reload

(ert-deftest neoment-room-directory-search-outside-buffer ()
  (with-temp-buffer
    (cl-letf (((symbol-function 'read-string)
               (lambda (&rest _) (error "Prompted"))))
      (should (equal (cadr (should-error (call-interactively #'neoment-room-directory-search)
                                         :type 'user-error))
                     "Not in a room directory buffer")))))

(ert-deftest neoment-room-directory-search-replaces ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!b:s"))
               (neoment-room-directory-test-page '("!e:s"))
               (neoment-room-directory-test-page '("!a:s"))))
      (with-current-buffer (neoment-room-directory)
        (cl-letf (((symbol-function 'read-string)
                   (lambda (prompt _initial history)
                     (should (equal prompt "Search rooms: "))
                     (should (eq history 'neoment-room-directory--search-history))
                     "emacs")))
          (call-interactively #'neoment-room-directory-search))
        (should (equal (neoment-json-decode
                        (neoment-room-directory-test-body
                         (nth 1 (neoment-room-directory-test-requests))))
                       '((limit . 30)
                         (filter . ((generic_search_term . "emacs")
                                    (room_types . (nil "m.space")))))))
        (should (equal (neoment-room-directory-test-ids) '("!e:s")))
        (should (equal (neoment-room-directory--header) "s — \"emacs\""))
        ;; An empty term returns to the popular rooms.
        (neoment-room-directory-search "  ")
        (should (equal (neoment-room-directory-test-body
                        (nth 2 (neoment-room-directory-test-requests)))
                       "{\"limit\":30,\"filter\":{\"room_types\":[null,\"m.space\"]}}"))
        (should (equal (neoment-room-directory-test-ids) '("!a:s")))
        (should (equal (neoment-room-directory--header) "s — popular rooms"))))))

(ert-deftest neoment-room-directory-reload-after-pages ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s") "t1")
               (neoment-room-directory-test-page '("!b:s") "t2")
               (neoment-room-directory-test-page '("!c:s") "t3")))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-load-more)
        (should (equal (neoment-room-directory-test-ids) '("!a:s" "!b:s")))
        (should (eq (keymap-lookup neoment-room-directory-mode-map "g")
                    'neoment-room-directory-reload))
        (revert-buffer)
        (should (= (length (neoment-room-directory-test-requests)) 3))
        (should-not (string-search "since" (neoment-room-directory-test-body
                                            (nth 2 (neoment-room-directory-test-requests)))))
        (should (equal (neoment-room-directory-test-ids) '("!c:s")))))))

(ert-deftest neoment-room-directory-reload-keeps-point ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!b:s"))
               (neoment-room-directory-test-page '("!x:s" "!y:s" "!b:s"))
               (neoment-room-directory-test-page '("!z:s" "!w:s"))))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-test-goto "!b:s")
        (neoment-room-directory-reload)
        (should (equal (neoment-room-directory-test-room-at-point) "!b:s"))
        (should (= (line-number-at-pos) 3))
        ;; The room is gone: point goes to the first line.
        (neoment-room-directory-search "other")
        (should (= (line-number-at-pos) 1))))))

(ert-deftest neoment-room-directory-search-loading ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!b:s") "t1")))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-search "emacs")
        (should (equal (neoment-room-directory-test-lines)
                       (list (car (neoment-room-directory-test-lines))
                             (cadr (neoment-room-directory-test-lines))
                             "Loading…")))
        (should (equal (neoment-room-directory-test-ids) '("!a:s" "!b:s")))
        (should (equal (neoment-room-directory--header) "s — \"emacs\""))
        ;; The Loading… line has no room.
        (goto-char (point-max))
        (neoment-room-directory-enter)
        (should (neoment-test-message-p "No room under the cursor"))
        (neoment-room-directory-details)
        (should (= (length (neoment-room-directory-test-requests)) 2))))))

;;;; Paging

(ert-deftest neoment-room-directory-paging ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!b:s") "t1")
               (neoment-room-directory-test-page '("!b:s" "!c:s"))))
      (with-current-buffer (neoment-room-directory)
        (should (equal (car (last (neoment-room-directory-test-lines))) "Load more…"))
        ;; Nothing loads by itself.
        (neoment-room-directory-test-goto "!b:s")
        (should (= (length (neoment-room-directory-test-requests)) 1))
        (goto-char (point-min))
        (neoment-room-directory-load-more)
        (let ((request (nth 1 (neoment-room-directory-test-requests))))
          (should (equal (alist-get 'since (plist-get request :json)) "t1")))
        ;; Added at the end, without duplicates, point kept.
        (should (equal (neoment-room-directory-test-ids) '("!a:s" "!b:s" "!c:s")))
        (should (equal (neoment-room-directory-test-room-at-point) "!a:s"))
        ;; Last page.
        (should-not (string-search "Load more" (buffer-string)))
        (neoment-room-directory-load-more)
        (should (neoment-test-message-p "No more rooms to load"))
        (should (= (length (neoment-room-directory-test-requests)) 2))))))

(ert-deftest neoment-room-directory-ret-load-more ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s" "!b:s") "t1")
               (neoment-room-directory-test-page '("!c:s" "!d:s") "t2")))
      (with-current-buffer (neoment-room-directory)
        (goto-char (point-max))
        (should (equal (neoment-room-directory-test-current-line) "Load more…"))
        (neoment-room-directory-enter)
        (should (= (length (neoment-room-directory-test-requests)) 2))
        (should (equal (neoment-room-directory-test-ids) '("!a:s" "!b:s" "!c:s" "!d:s")))
        (should (equal (neoment-room-directory-test-room-at-point) "!c:s"))))))

(ert-deftest neoment-room-directory-page-loading ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s") "t1") 'pending))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-load-more)
        (should (equal (car (last (neoment-room-directory-test-lines))) "Loading…"))
        (neoment-room-directory-load-more)
        (should (neoment-test-message-p "Already loading"))
        (should (= (length (neoment-room-directory-test-requests)) 2))
        ;; The listed rooms still work.
        (goto-char (point-min))
        (neoment-room-directory-details)
        (should (get-buffer neoment-room-directory-details-buffer-name))))))

(ert-deftest neoment-room-directory-page-fails ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s") "t1")
               '(:error (:status 500 :error "boom"))))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-load-more)
        (should (neoment-test-message-p "Failed to load the room directory: boom"))
        (should (equal (neoment-room-directory-test-ids) '("!a:s")))
        (should (equal (car (last (neoment-room-directory-test-lines))) "Load more…"))))))

(ert-deftest neoment-room-directory-empty-results ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler (list (neoment-room-directory-test-page nil)))
      (with-current-buffer (neoment-room-directory)
        (should (equal (neoment-room-directory-test-lines) '("No rooms found")))))))

;;;; Stale responses

(ert-deftest neoment-room-directory-older-search-late ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (neoment-room-directory-search "a")
      (neoment-room-directory-search "b")
      (neoment-room-directory-test-answer 2 (neoment-room-directory-test-page '("!b:s")))
      (neoment-room-directory-test-answer 1 (neoment-room-directory-test-page '("!a:s") "ta"))
      (neoment-room-directory-test-answer 0 (neoment-room-directory-test-page '("!p:s")))
      (should (equal (neoment-room-directory-test-ids) '("!b:s")))
      (should-not (string-search "Load more" (buffer-string)))
      (should (equal (neoment-room-directory--header) "s — \"b\"")))))

(ert-deftest neoment-room-directory-old-page-dropped ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (neoment-room-directory-search "a")
      (neoment-room-directory-test-answer 1 (neoment-room-directory-test-page '("!a:s") "ta"))
      (neoment-room-directory-load-more)
      (neoment-room-directory-search "b")
      (neoment-room-directory-test-answer 3 (neoment-room-directory-test-page '("!b:s") "tb"))
      (neoment-room-directory-test-answer 2 (neoment-room-directory-test-page '("!a2:s") "ta2"))
      (should (equal (neoment-room-directory-test-ids) '("!b:s")))
      (should (equal neoment-room-directory--next-batch "tb"))
      (neoment-room-directory-load-more)
      (should (equal (alist-get 'since (plist-get (nth 4 (neoment-room-directory-test-requests))
                                                  :json))
                     "tb")))))

(ert-deftest neoment-room-directory-older-search-fails-late ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (neoment-room-directory-search "a")
      (neoment-room-directory-search "b")
      (neoment-room-directory-test-answer 2 (neoment-room-directory-test-page '("!b:s")))
      (neoment-room-directory-test-answer 1 '(:error (:status 500 :error "late")))
      (should-not neoment-test--messages)
      (should (equal (neoment-room-directory-test-ids) '("!b:s"))))))

;;;; RET

(defmacro neoment-room-directory-test-enter (rooms other &rest body)
  "Open the directory listing ROOMS and run BODY with opens recorded.
OTHER answers the requests other than /publicRooms.  In BODY,
`opened' lists (KIND ID) for each room or space buffer opened, newest
first."
  (declare (indent 2))
  `(neoment-test-with-http
       (neoment-room-directory-test-handler
        (list (neoment-room-directory-test-page ,rooms)) ,other)
     (let ((opened nil))
       (cl-letf (((symbol-function 'neoment-room-open)
                  (lambda (id) (push (list 'room id) opened)))
                 ((symbol-function 'neoment-space-open)
                  (lambda (id) (push (list 'space id) opened))))
         (with-current-buffer (neoment-room-directory)
           ,@body)))))

(defun neoment-room-directory-test-join-requests ()
  "Return the URLs of the captured join requests."
  (seq-filter (lambda (url) (string-search "/join/" url)) (neoment-test-request-urls)))

(ert-deftest neoment-room-directory-enter-joined ()
  (neoment-room-directory-test
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!r:s")))
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!sp:s")))
    (neoment-room-directory-test-enter
        (list "!r:s" (neoment-room-directory-test-room "!sp:s" :name "S" :type "m.space"))
        nil
      (neoment-room-directory-test-goto "!r:s")
      (neoment-room-directory-enter)
      (neoment-room-directory-test-goto "!sp:s")
      (neoment-room-directory-enter)
      (should (equal opened '((space "!sp:s") (room "!r:s"))))
      (should-not (neoment-room-directory-test-join-requests)))))

(ert-deftest neoment-room-directory-enter-invited ()
  (neoment-room-directory-test
    (neoment-get-invited-room "!i:s")
    (neoment-room-directory-test-enter (list "!i:s")
        (lambda (args) (if (string-search "/join/" (plist-get args :url))
                           '(:ok ((room_id . "!i:s")))
                         'pending))
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (prompt choices &rest _)
                   (should (string-prefix-p "You have been invited to join the room: " prompt))
                   (should (assq ?r choices))
                   '(?j "Join"))))
        (neoment-room-directory-test-goto "!i:s")
        (neoment-room-directory-enter))
      (should (equal (neoment-room-directory-test-join-requests)
                     '("https://hs.example/_matrix/client/v3/join/%21i%3As")))
      (should (equal opened '((room "!i:s")))))))

(ert-deftest neoment-room-directory-enter-invited-space ()
  (neoment-room-directory-test
    (neoment-get-invited-room "!isp:s")
    (neoment-room-directory-test-enter
        (list (neoment-room-directory-test-room "!isp:s" :name "S" :type "m.space"))
        (lambda (args) (if (string-search "/join/" (plist-get args :url))
                           '(:ok ((room_id . "!isp:s")))
                         'pending))
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (&rest _) '(?j "Join"))))
        (neoment-room-directory-test-goto "!isp:s")
        (neoment-room-directory-enter))
      (should (equal opened '((space "!isp:s")))))))

(ert-deftest neoment-room-directory-enter-knock ()
  (neoment-room-directory-test
    (neoment-room-directory-test-enter
        (list (neoment-room-directory-test-room "!k:s" :name "Club" :alias "#club:s"
                                                :rule "knock"))
        (lambda (args) (if (string-search "/knock/" (plist-get args :url))
                           '(:ok ((room_id . "!k:s")))
                         'pending))
      (neoment-room-directory-test-goto "!k:s")
      ;; Declined.
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (prompt)
                   (should (equal prompt "This room requires knocking. Knock? "))
                   nil)))
        (neoment-room-directory-enter))
      (should-not (seq-some (lambda (u) (string-search "/knock/" u))
                            (neoment-test-request-urls)))
      ;; Accepted.
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t))
                ((symbol-function 'read-string)
                 (lambda (prompt &rest _)
                   (should (equal prompt "Reason (optional): "))
                   "")))
        (neoment-room-directory-enter))
      (should (seq-some (lambda (u) (string-suffix-p "/knock/%23club%3As" u))
                        (neoment-test-request-urls)))
      (should (neoment-test-message-p
               "Knocked on #club:s; you'll be invited once a member accepts"))
      ;; Already knocked: nothing is asked.
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) (error "Asked"))))
        (neoment-room-directory-enter))
      (should (neoment-test-message-p
               "You already knocked on #club:s; waiting for a member to accept"))
      (should-not (neoment-room-directory-test-join-requests)))))

(ert-deftest neoment-room-directory-enter-knock-restricted ()
  (neoment-room-directory-test
    (let ((join-result '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
          (offered nil))
      (neoment-room-directory-test-enter
          (list (neoment-room-directory-test-room "!kr:s" :name "R" :alias "#r:s"
                                                  :rule "knock_restricted"))
          (lambda (args) (if (string-search "/join/" (plist-get args :url))
                             join-result
                           'pending))
        (cl-letf (((symbol-function 'read-multiple-choice)
                   (lambda (prompt &rest _)
                     (should (equal prompt "Do you want to join this room?"))
                     '(?j "Join")))
                  ((symbol-function 'neoment-room--offer-knock)
                   (lambda (target err &optional _via)
                     (push (list target (plist-get err :errcode)) offered))))
          (neoment-room-directory-test-goto "!kr:s")
          (neoment-room-directory-enter)
          (should (equal offered '(("#r:s" "M_FORBIDDEN"))))
          (should-not opened)
          ;; An allowed member joins.
          (setq join-result '(:ok ((room_id . "!kr:s"))))
          (neoment-room-directory-enter)
          (should (equal opened '((room "!kr:s"))))
          (should (= (length offered) 1)))))))

(ert-deftest neoment-room-directory-enter-knock-restricted-already-knocked ()
  (neoment-room-directory-test
    (neoment-client-set-knocked "!kr:s" "R")
    (neoment-room-directory-test-enter
        (list (neoment-room-directory-test-room "!kr:s" :name "R" :alias "#r:s"
                                                :rule "knock_restricted"))
        nil
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (&rest _) (error "Asked to join")))
                ((symbol-function 'neoment-room--offer-knock)
                 (lambda (&rest _) (error "Offered knock"))))
        (neoment-room-directory-test-goto "!kr:s")
        (neoment-room-directory-enter))
      (should (neoment-test-message-p
               "You already knocked on #r:s; waiting for a member to accept"))
      (should-not (neoment-room-directory-test-join-requests))
      (should-not opened))))

(ert-deftest neoment-room-directory-enter-join ()
  (neoment-room-directory-test
    (let ((join-result '(:ok ((room_id . "!p:s")))))
      (neoment-room-directory-test-enter
          (list "!p:s" (neoment-room-directory-test-room "!sp:s" :name "S" :type "m.space"))
          (lambda (args)
            (if (string-search "/join/" (plist-get args :url)) join-result 'pending))
        (let ((answer ?c))
          (cl-letf (((symbol-function 'read-multiple-choice)
                     (lambda (prompt &rest _)
                       (should (equal prompt "Do you want to join this room?"))
                       (list answer))))
            ;; Cancel.
            (neoment-room-directory-test-goto "!p:s")
            (neoment-room-directory-enter)
            (should-not (neoment-room-directory-test-join-requests))
            ;; Join a room.
            (setq answer ?j)
            (neoment-room-directory-enter)
            (should (equal (neoment-room-directory-test-join-requests)
                           '("https://hs.example/_matrix/client/v3/join/%21p%3As")))
            (should (equal opened '((room "!p:s"))))
            ;; Join a space not known locally.
            (setq join-result '(:ok ((room_id . "!sp:s"))))
            (neoment-room-directory-test-goto "!sp:s")
            (neoment-room-directory-enter)
            (should (equal (car opened) '(space "!sp:s")))
            ;; Failure.
            (setq join-result '(:error (:status 403 :error "Forbidden")))
            (neoment-room-directory-enter)
            (should (neoment-test-message-p "Error joining room: Forbidden"))))))))

(ert-deftest neoment-room-directory-enter-no-room ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler (list (neoment-room-directory-test-page nil)))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-enter)
        (should (neoment-test-message-p "No room under the cursor"))
        (should (= (length neoment-test--requests) 1))))))

;;;; Other servers

(defun neoment-room-directory-test-pick (name)
  "Press `S' in the current buffer and answer NAME."
  (cl-letf (((symbol-function 'completing-read)
             (lambda (&rest _) name)))
    (call-interactively #'neoment-room-directory-select-server)))

(defun neoment-room-directory-test-queries ()
  "Return the queries of the captured /publicRooms requests."
  (mapcar (lambda (r) (plist-get r :query)) (neoment-room-directory-test-requests)))

(defun neoment-room-directory-test-via (url-part)
  "Return the `via' of the captured request whose URL contains URL-PART."
  (alist-get 'via (plist-get (seq-find (lambda (r) (string-search url-part
                                                                    (plist-get r :url)))
                                       neoment-test--requests)
                             :query)))

(defmacro neoment-room-directory-test-deferred (&rest body)
  "Run BODY collecting deferred functions in `deferred', oldest first."
  (declare (indent 0))
  `(let ((deferred nil))
     (cl-letf (((symbol-function 'neoment--defer)
                (lambda (fn &rest args)
                  (setq deferred (append deferred (list (lambda () (apply fn args))))))))
       ,@body)))

(ert-deftest neoment-room-directory-servers-default ()
  (should (equal (eval (car (get 'neoment-room-directory-servers 'standard-value)) t)
                 '("matrix.org")))
  (should (equal (get 'neoment-room-directory-servers 'custom-type) '(repeat string)))
  (should (memq 'neoment-room-directory-servers
                (mapcar #'car (get 'neoment 'custom-group)))))

(ert-deftest neoment-room-directory-validate-server ()
  (should (equal (neoment-room-directory--validate-server "  other.org  ") "other.org"))
  (should (equal (neoment-room-directory--validate-server "other.org:8448") "other.org:8448"))
  (dolist (pair '(("   " . "Enter a server name, such as matrix.org")
                  ("" . "Enter a server name, such as matrix.org")
                  ("https://other.org"
                   . "Enter the server name without a scheme, such as matrix.org")
                  ("other.org/rooms"
                   . "Enter the server name without a path, such as matrix.org")
                  ("other .org"
                   . "Enter the server name without spaces, such as matrix.org")
                  ("other.org\t8448"
                   . "Enter the server name without spaces, such as matrix.org")
                  ("#emacs:matrix.org"
                   . "Enter a server name, not a room alias, such as matrix.org")
                  ("  @me:matrix.org"
                   . "Enter a server name, not a user id, such as matrix.org")))
    (should (equal (cadr (should-error (neoment-room-directory--validate-server (car pair))
                                       :type 'user-error))
                   (cdr pair)))))

(ert-deftest neoment-room-directory-select-server-valid-names ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (neoment-room-directory-test-pick "  other.org  ")
      (should (equal (buffer-name (window-buffer (selected-window)))
                     "*neoment: room directory other.org*"))
      (neoment-room-directory-test-pick "other.org:8448")
      (should (equal (buffer-name (window-buffer (selected-window)))
                     "*neoment: room directory other.org:8448*"))
      (should (equal (neoment-room-directory-test-queries)
                     '(nil ((server . "other.org")) ((server . "other.org:8448"))))))))

(ert-deftest neoment-room-directory-select-server-rejected ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (let ((buffers (length (buffer-list))))
        (dolist (name '("  " "https://other.org" "other.org/rooms" "other org"
                        "#emacs:matrix.org" "@me:matrix.org"))
          (should-error (neoment-room-directory-test-pick name) :type 'user-error))
        (should (= (length (neoment-room-directory-test-requests)) 1))
        (should (= (length (buffer-list)) buffers))
        (should-not neoment-room-directory--session-servers)))))

(ert-deftest neoment-room-directory-select-server-outside-buffer ()
  (with-temp-buffer
    (cl-letf (((symbol-function 'completing-read)
               (lambda (&rest _) (error "Prompted"))))
      (should (equal (cadr (should-error
                            (call-interactively #'neoment-room-directory-select-server)
                            :type 'user-error))
                     "Not in a room directory buffer")))))

(ert-deftest neoment-room-directory-server-candidates ()
  (neoment-room-directory-test
    (let ((neoment-room-directory-servers '("matrix.org" "gitter.im"))
          (neoment-room-directory--session-servers '("x.org")))
      (should (equal (neoment-room-directory--server-candidates)
                     '("s" "matrix.org" "gitter.im" "x.org")))
      ;; The option is not changed by removing duplicates.
      (let ((neoment-room-directory--session-servers '("gitter.im" "s")))
        (should (equal (neoment-room-directory--server-candidates)
                       '("s" "matrix.org" "gitter.im")))
        (should (equal neoment-room-directory--session-servers '("gitter.im" "s")))))
    ;; The user's server is matrix.org: offered once.
    (neoment-test-new-client "@me:matrix.org")
    (should (equal (neoment-room-directory--server-candidates) '("matrix.org")))))

(ert-deftest neoment-room-directory-server-prompt ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (let ((neoment-room-directory--session-servers '("x.org"))
            got)
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (prompt table pred require initial history default)
                     (setq got (list prompt pred require initial history
                                     (funcall table "" nil 'metadata)
                                     (all-completions "" table)
                                     default))
                     "x.org")))
          (call-interactively #'neoment-room-directory-select-server))
        (pcase-let ((`(,prompt ,pred ,require ,initial ,history ,metadata ,all ,default)
                     got))
          (should (equal prompt "Room directory server (default matrix.org): "))
          (should (equal default "matrix.org"))
          (should-not pred)
          (should-not require)
          (should-not initial)
          (should (eq history 'neoment-room-directory--server-history))
          (should (eq (alist-get 'display-sort-function (cdr metadata)) 'identity))
          (should (equal all '("s" "matrix.org" "x.org"))))))))

(ert-deftest neoment-room-directory-server-default ()
  (neoment-room-directory-test
    (let ((neoment-room-directory--session-servers '("x.org"))
          got)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt _table _pred _require _initial _history default)
                   (push (list prompt default) got)
                   ;; An empty RET returns the default, else "".
                   (or default ""))))
        ;; From the own directory: the first other server.
        (with-current-buffer (neoment-room-directory)
          (call-interactively #'neoment-room-directory-select-server))
        (should (equal (car got) '("Room directory server (default matrix.org): "
                                   "matrix.org")))
        (should (equal (buffer-name (window-buffer (selected-window)))
                       "*neoment: room directory matrix.org*"))
        ;; From matrix.org: the user's own server.
        (with-current-buffer (window-buffer (selected-window))
          (call-interactively #'neoment-room-directory-select-server))
        (should (equal (car got) '("Room directory server (default s): " "s")))
        (should (equal (buffer-name (window-buffer (selected-window)))
                       "*neoment: room directory s*"))
        ;; Only the own server offered: no default.
        (let ((neoment-room-directory-servers nil)
              (neoment-room-directory--session-servers nil))
          (with-current-buffer (window-buffer (selected-window))
            (should-error (call-interactively #'neoment-room-directory-select-server)
                          :type 'user-error))
          (should (equal (car got) '("Room directory server: " nil))))))))

(ert-deftest neoment-room-directory-session-servers ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (neoment-room-directory-test-pick "x.org")
      (should (equal neoment-room-directory--session-servers '("x.org")))
      (with-current-buffer (window-buffer (selected-window))
        (neoment-room-directory-test-pick "x.org")
        (should (equal neoment-room-directory--session-servers '("x.org")))
        (should (member "x.org" (neoment-room-directory--server-candidates)))
        ;; A configured server is not added.
        (neoment-room-directory-test-pick "matrix.org")
        (should (equal neoment-room-directory--session-servers '("x.org")))
        ;; Nor the user's own server.
        (neoment-room-directory-test-pick "s")
        (should (equal neoment-room-directory--session-servers '("x.org")))))))

(ert-deftest neoment-room-directory-own-server-same-buffer ()
  (neoment-room-directory-test
    (let ((own (neoment-room-directory)))
      (with-current-buffer own
        (neoment-room-directory-test-pick "s"))
      (should (eq (window-buffer (selected-window)) own))
      (should (eq (neoment-room-directory "s") own))
      (should (= (length (neoment-room-directory-test-requests)) 1))
      (should-not (buffer-local-value 'neoment-room-directory--server own)))))

(ert-deftest neoment-room-directory-server-buffers ()
  (neoment-room-directory-test
    (let* ((own (neoment-room-directory))
           (own-text (with-current-buffer own (buffer-string))))
      (with-current-buffer own (neoment-room-directory-test-pick "a.org"))
      (let ((a (window-buffer (selected-window))))
        (should-not (eq a own))
        (should (equal (buffer-name a) "*neoment: room directory a.org*"))
        (should (buffer-live-p own))
        (should (equal (with-current-buffer own (buffer-string)) own-text))
        (neoment-room-directory-test-answer 1 (neoment-room-directory-test-page '("!a1:a")))
        (with-current-buffer a
          (should (equal (neoment-room-directory-test-ids) '("!a1:a")))
          (neoment-room-directory-search "emacs"))
        ;; The search of a.org is in flight; b.org opens and searches.
        (let ((b (neoment-room-directory "b.org")))
          (should (equal (buffer-name b) "*neoment: room directory b.org*"))
          (with-current-buffer b
            (should (equal (neoment-room-directory--header) "b.org — popular rooms"))
            (neoment-room-directory-test-answer 3 (neoment-room-directory-test-page
                                                   '("!b1:b")))
            (neoment-room-directory-search "lisp"))
          (with-current-buffer a
            (should (equal (neoment-room-directory--header) "a.org — \"emacs\""))
            (should (equal (neoment-room-directory-test-ids) '("!a1:a"))))
          ;; The response of a.org only changes a.org.
          (neoment-room-directory-test-answer 2 (neoment-room-directory-test-page '("!e:a")))
          (with-current-buffer a
            (should (equal (neoment-room-directory-test-ids) '("!e:a")))
            (should (= neoment-room-directory--load 2)))
          (with-current-buffer b
            (should (equal (neoment-room-directory--header) "b.org — \"lisp\""))
            (should (equal (neoment-room-directory-test-ids) '("!b1:b")))
            (should neoment-room-directory--loading)
            (should (= neoment-room-directory--load 2)))
          ;; Opening an existing server buffer sends no request.
          (let ((count (length (neoment-room-directory-test-requests)))
                (text (with-current-buffer a (buffer-string))))
            (with-current-buffer b (neoment-room-directory-test-pick "a.org"))
            (should (eq (window-buffer (selected-window)) a))
            (should (equal (with-current-buffer a (buffer-string)) text))
            (should (= (length (neoment-room-directory-test-requests)) count))))))))

(ert-deftest neoment-room-directory-server-query-all-requests ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:s") "t1")
               (neoment-room-directory-test-page '("!b:s") "t2")
               (neoment-room-directory-test-page '("!c:s") "t3")
               (neoment-room-directory-test-page '("!x:o") "u1")
               (neoment-room-directory-test-page '("!y:o") "u2")
               (neoment-room-directory-test-page '("!z:o") "u3")))
      (with-current-buffer (neoment-room-directory)
        (neoment-room-directory-search "emacs")
        (neoment-room-directory-load-more)
        (neoment-room-directory-test-pick "other.org"))
      (with-current-buffer (window-buffer (selected-window))
        (neoment-room-directory-search "emacs")
        (neoment-room-directory-load-more))
      (should (equal (neoment-room-directory-test-queries)
                     '(nil nil nil
                           ((server . "other.org")) ((server . "other.org"))
                           ((server . "other.org")))))
      (should (equal (alist-get 'since (plist-get (nth 5 (neoment-room-directory-test-requests))
                                                  :json))
                     "u2")))))

(ert-deftest neoment-room-directory-quit-kills-server-buffers ()
  (neoment-room-directory-test
    (let ((own (neoment-room-directory))
          (other (neoment-room-directory "other.org")))
      (neoment-quit)
      (should-not (buffer-live-p own))
      (should-not (buffer-live-p other)))))

;;;; Hidden directories

(defun neoment-room-directory-test-hidden (result)
  "Open the directory of other.org answered by RESULT; return its lines."
  (neoment-test-with-http
      (neoment-room-directory-test-handler (list result))
    (with-current-buffer (neoment-room-directory "other.org")
      (neoment-room-directory-test-lines))))

(ert-deftest neoment-room-directory-hidden ()
  (let ((text "other.org does not share its room directory with other servers"))
    (dolist (result `((:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden"))
                      (:error (:status 401 :error "Unauthorized"))
                      (:error (:status 403 :error "Forbidden"))
                      (:error (:status 404 :error "Not found"))
                      ,(neoment-room-directory-test-page nil)
                      (:ok nil)))
      (neoment-room-directory-test
        (should (equal (neoment-room-directory-test-hidden result) (list text)))
        (should (neoment-test-message-p text))
        (should (eq (neoment-test-message-level (concat "[Neoment] " text)) 'error))
        (should-not (seq-some (lambda (m) (string-search "Failed to load" m))
                              neoment-test--messages))))))

(ert-deftest neoment-room-directory-other-server-expired-token ()
  ;; A 401 for the user's own access token is not a hidden directory.
  (dolist (errcode '("M_UNKNOWN_TOKEN" "M_MISSING_TOKEN"))
    (neoment-room-directory-test
      (should (equal (neoment-room-directory-test-hidden
                      `(:error (:status 401 :errcode ,errcode :error "Token expired")))
                     '("Could not load rooms; press g to try again")))
      (should (neoment-test-message-p
               "Failed to load the room directory: Token expired"))
      (should-not (seq-some (lambda (m) (string-search "does not share" m))
                            neoment-test--messages)))))

(ert-deftest neoment-room-directory-other-server-search-error ()
  ;; A search error on another server is not a hidden directory.
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:o"))
               '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden"))))
      (with-current-buffer (neoment-room-directory "other.org")
        (neoment-room-directory-search "emacs")
        (should (equal (neoment-room-directory-test-lines)
                       '("Could not load rooms; press g to try again")))
        (should (neoment-test-message-p "Failed to load the room directory: Forbidden"))
        (should-not (seq-some (lambda (m) (string-search "does not share" m))
                              neoment-test--messages))))))

(ert-deftest neoment-room-directory-hidden-retry ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list '(:error (:status 404 :error "Not found"))
               (neoment-room-directory-test-page '("!a:o"))))
      (with-current-buffer (neoment-room-directory "other.org")
        (neoment-room-directory-reload)
        (should (equal (neoment-room-directory-test-ids) '("!a:o")))
        (should-not neoment-room-directory--failed)))))

(ert-deftest neoment-room-directory-other-server-search-empty ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:o"))
               (neoment-room-directory-test-page nil)))
      (with-current-buffer (neoment-room-directory "other.org")
        (neoment-room-directory-search "nothing")
        (should (equal (neoment-room-directory-test-lines) '("No rooms found")))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-room-directory-other-server-page-errors ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page '("!a:o") "t1")
               '(:error (:status 404 :error "Not found"))))
      (with-current-buffer (neoment-room-directory "other.org")
        (neoment-room-directory-load-more)
        (should (neoment-test-message-p "Failed to load the room directory: Not found"))
        (should (equal (neoment-room-directory-test-ids) '("!a:o")))
        (should (equal (car (last (neoment-room-directory-test-lines))) "Load more…"))))))

(ert-deftest neoment-room-directory-own-server-forbidden ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden"))))
      (with-current-buffer (neoment-room-directory)
        (should (neoment-test-message-p "Failed to load the room directory: Forbidden"))
        (should (equal (neoment-room-directory-test-lines)
                       '("Could not load rooms; press g to try again")))))))

(ert-deftest neoment-room-directory-other-server-unreachable ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list '(:error (:error "Connection refused"))))
      (with-current-buffer (neoment-room-directory "other.org")
        (should (equal (neoment-room-directory-test-lines)
                       '("Could not load rooms; press g to try again")))
        (should (neoment-test-message-p
                 "Failed to load the room directory: Connection refused"))
        (call-interactively (keymap-lookup neoment-room-directory-mode-map "g"))
        (should (equal (neoment-room-directory-test-queries)
                       '(((server . "other.org")) ((server . "other.org")))))))))

;;;; Save offer

(ert-deftest neoment-room-directory-save-offer ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (let ((asked nil) (saved nil) (answer t))
        (cl-letf (((symbol-function 'y-or-n-p)
                   (lambda (prompt) (push prompt asked) answer))
                  ((symbol-function 'customize-save-variable)
                   (lambda (symbol value) (push (list symbol value) saved))))
          (neoment-test-with-http
              (neoment-room-directory-test-handler
               (list (neoment-room-directory-test-page '("!a:x"))
                     (neoment-room-directory-test-page '("!b:x"))
                     (neoment-room-directory-test-page '("!c:x"))))
            (with-current-buffer (neoment-room-directory)
              (neoment-room-directory-test-pick "x.org"))
            ;; Asked from the command loop, not from the response.
            (should-not asked)
            (should (= (length deferred) 1))
            (mapc #'funcall deferred)
            (should (equal asked '("Save x.org to `neoment-room-directory-servers'? ")))
            (should (equal saved '((neoment-room-directory-servers
                                    ("matrix.org" "x.org")))))
            ;; Reload, search and reopen: not asked again.
            (setq deferred nil)
            (with-current-buffer (window-buffer (selected-window))
              (neoment-room-directory-reload)
              (neoment-room-directory-search "emacs"))
            (with-current-buffer (neoment-room-directory)
              (neoment-room-directory-test-pick "x.org"))
            (should-not deferred)
            (should (= (length asked) 1))))))))

(ert-deftest neoment-room-directory-save-offer-save-fails ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t))
                ((symbol-function 'customize-save-variable)
                 (lambda (&rest _) (error "Cannot write custom file"))))
        (neoment-test-with-http
            (neoment-room-directory-test-handler
             (list (neoment-room-directory-test-page '("!a:x"))
                   (neoment-room-directory-test-page '("!b:x"))))
          (with-current-buffer (neoment-room-directory)
            (neoment-room-directory-test-pick "x.org"))
          (mapc #'funcall deferred)
          (let ((text "Could not save x.org: Cannot write custom file"))
            (should (neoment-test-message-p text))
            (should (eq (neoment-test-message-level (concat "[Neoment] " text))
                        'error))))))))

(ert-deftest neoment-room-directory-save-offer-declined ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (let ((saved nil) (asked 0))
        (cl-letf (((symbol-function 'customize-save-variable)
                   (lambda (&rest args) (push args saved))))
          (neoment-test-with-http
              (neoment-room-directory-test-handler
               (list (neoment-room-directory-test-page '("!a:x"))
                     (neoment-room-directory-test-page '("!b:x"))))
            (with-current-buffer (neoment-room-directory)
              (neoment-room-directory-test-pick "x.org"))
            ;; Quitting counts as no.
            (cl-letf (((symbol-function 'y-or-n-p)
                       (lambda (_) (cl-incf asked) (signal 'quit nil))))
              (mapc #'funcall deferred))
            (should (= asked 1))
            (should-not saved)
            (setq deferred nil)
            (with-current-buffer (window-buffer (selected-window))
              (neoment-room-directory-reload))
            (should-not deferred)))))))

(ert-deftest neoment-room-directory-save-offer-after-failure ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (neoment-test-with-http
          (neoment-room-directory-test-handler
           (list (neoment-room-directory-test-page '("!a:s"))
                 '(:error (:status 500 :error "boom"))
                 (neoment-room-directory-test-page nil)
                 '(:error (:status 404 :error "Not found"))
                 (neoment-room-directory-test-page '("!a:x"))))
        (with-current-buffer (neoment-room-directory)
          (neoment-room-directory-test-pick "x.org"))
        (with-current-buffer (window-buffer (selected-window))
          ;; Failed, then hidden twice: nothing offered.
          (should-not deferred)
          (neoment-room-directory-reload)
          (should-not deferred)
          (neoment-room-directory-reload)
          (should-not deferred)
          (should-not neoment-room-directory--save-offered)
          ;; A later success offers it.
          (neoment-room-directory-reload)
          (should (= (length deferred) 1))
          (should (equal neoment-room-directory--save-offered '("x.org"))))))))

(ert-deftest neoment-room-directory-save-offer-not-configured ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (neoment-test-with-http
          (neoment-room-directory-test-handler
           (list (neoment-room-directory-test-page '("!a:s"))
                 (neoment-room-directory-test-page '("!a:m"))))
        (with-current-buffer (neoment-room-directory)
          (neoment-room-directory-test-pick "matrix.org"))
        (should-not deferred)
        ;; Nor a server reached without S.
        (neoment-room-directory "y.org")
        (neoment-room-directory-test-answer 2 (neoment-room-directory-test-page '("!y:y")))
        (should-not deferred)))))

;;;; Joining through another server

(ert-deftest neoment-room-directory-join-via ()
  (neoment-room-directory-test
    (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?j "Join")))
              ((symbol-function 'neoment-room-open) #'ignore))
      (neoment-test-with-http
          (neoment-room-directory-test-handler
           (list (neoment-room-directory-test-page '("!p:s"))
                 (neoment-room-directory-test-page '("!o:o")))
           (lambda (_) '(:ok ((room_id . "!x:x")))))
        (with-current-buffer (neoment-room-directory)
          (neoment-room-directory-test-goto "!p:s")
          (neoment-room-directory-enter))
        (should (equal (neoment-room-directory-test-via "/join/%21p") '("s" "matrix.org")))
        (with-current-buffer (neoment-room-directory "other.org")
          (neoment-room-directory-test-goto "!o:o")
          (neoment-room-directory-enter))
        (should (equal (neoment-room-directory-test-via "/join/%21o")
                       '("s" "matrix.org" "other.org")))))))

(ert-deftest neoment-room-directory-knock-via ()
  (neoment-room-directory-test
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t))
              ((symbol-function 'read-string) (lambda (&rest _) "")))
      (neoment-test-with-http
          (neoment-room-directory-test-handler
           (list (neoment-room-directory-test-page
                  (list (neoment-room-directory-test-room "!k:o" :alias "#k:o"
                                                          :rule "knock"))))
           (lambda (_) '(:ok ((room_id . "!k:o")))))
        (with-current-buffer (neoment-room-directory "other.org")
          (neoment-room-directory-test-goto "!k:o")
          (neoment-room-directory-enter))
        (should (equal (neoment-room-directory-test-via "/knock/")
                       '("s" "matrix.org" "other.org")))))))

(ert-deftest neoment-room-directory-knock-restricted-via ()
  (neoment-room-directory-test
    (neoment-room-directory-test-deferred
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?j "Join")))
                ((symbol-function 'y-or-n-p) (lambda (_) t))
                ((symbol-function 'read-string) (lambda (&rest _) "")))
        (neoment-test-with-http
            (neoment-room-directory-test-handler
             (list (neoment-room-directory-test-page
                    (list (neoment-room-directory-test-room "!kr:o" :alias "#kr:o"
                                                            :rule "knock_restricted"))))
             (lambda (args)
               (let ((url (plist-get args :url)))
                 (cond
                  ((string-search "/join/" url)
                   '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
                  ((string-search "/room_summary/" url)
                   '(:ok ((room_id . "!kr:o") (join_rule . "knock_restricted"))))
                  (t '(:ok ((room_id . "!kr:o"))))))))
          (with-current-buffer (neoment-room-directory "other.org")
            (neoment-room-directory-test-goto "!kr:o")
            (neoment-room-directory-enter))
          (should (equal (neoment-room-directory-test-via "/join/")
                         '("s" "matrix.org" "other.org")))
          (should (equal (neoment-room-directory-test-via "/room_summary/")
                         '("s" "matrix.org" "other.org")))
          (mapc #'funcall deferred)
          (should (equal (neoment-room-directory-test-via "/knock/")
                         '("s" "matrix.org" "other.org"))))))))

;;;; Details

(ert-deftest neoment-room-directory-details-lines ()
  (neoment-room-directory-test
    (neoment-test-with-http
        (neoment-room-directory-test-handler
         (list (neoment-room-directory-test-page
                (list (neoment-room-directory-test-room
                       "!s:s" :name "Space" :alias "#s:s" :members 1234 :rule "knock"
                       :world-readable t :guest :false :topic "a\nb" :type "m.space")
                      (neoment-room-directory-test-room "!n:s")))))
      (let ((directory (neoment-room-directory)))
        (with-current-buffer directory
          (neoment-room-directory-test-goto "!s:s")
          (neoment-room-directory-details))
        (should (eq (window-buffer (selected-window))
                    (get-buffer neoment-room-directory-details-buffer-name)))
        (set-buffer (window-buffer (selected-window)))
        (should (eq major-mode 'neoment-room-directory-details-mode))
        (let ((lines (neoment-room-directory-test-lines)))
          (dolist (line '("Name: Space" "Alias: #s:s" "Room id: !s:s" "Members: 1234"
                          "Join rule: knock" "World readable: yes" "Guest access: no"
                          "Type: space" "a" "b"))
            (should (member line lines))))
        ;; q closes the details window.
        (should (eq (keymap-lookup (current-local-map) "q") 'quit-window))
        (quit-window)
        (should (eq (window-buffer (selected-window)) directory))
        ;; Missing values.
        (with-current-buffer directory
          (neoment-room-directory-test-goto "!n:s")
          (neoment-room-directory-details))
        (set-buffer (window-buffer (selected-window)))
        (let ((lines (neoment-room-directory-test-lines)))
          (dolist (line '("Name: None" "Alias: None" "Join rule: public"
                          "World readable: no" "Type: room" "Topic: None"))
            (should (member line lines))))))))

(ert-deftest neoment-room-directory-details-no-room ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (goto-char (point-min))
      (neoment-room-directory-details)
      (should (neoment-test-message-p "No room under the cursor"))
      (should-not (get-buffer neoment-room-directory-details-buffer-name)))))

;;;; Preview (p)

(defun neoment-room-directory-test-preview-buffers ()
  "Return the live preview buffers."
  (seq-filter (lambda (b) (eq (buffer-local-value 'major-mode b) 'neoment-preview-mode))
              (buffer-list)))

(ert-deftest neoment-room-directory-preview-other-server ()
  (neoment-room-directory-test
    (let (opened)
      (unwind-protect
          (neoment-test-with-http
              (neoment-room-directory-test-handler
               (list (neoment-room-directory-test-page
                      (list (neoment-room-directory-test-room
                             "!w:other.org" :name "W" :alias "#w:other.org"
                             :rule "public" :world-readable t))))
               (lambda (args)
                 (let ((url (plist-get args :url)))
                   (cond
                    ((string-search "/room_summary/" url)
                     '(:ok ((room_id . "!w:other.org") (world_readable . t))))
                    ((string-search "/messages" url)
                     (list :ok `((chunk . (((type . "m.room.message") (event_id . "$1")
                                            (sender . "@a:other.org")
                                            (origin_server_ts . 1000)
                                            (content . ((msgtype . "m.text")
                                                        (body . "hello"))))))
                                 (end . "t1"))))
                    ((string-search "/join/" url) '(:ok ((room_id . "!w:other.org"))))
                    (t 'pending)))))
            (cl-letf (((symbol-function 'neoment-room-open)
                       (lambda (id) (push id opened))))
              (with-current-buffer (neoment-room-directory "other.org")
                (neoment-room-directory-test-goto "!w:other.org")
                (call-interactively (keymap-lookup neoment-room-directory-mode-map "p"))
                (let ((summary (seq-find (lambda (r) (string-search "/room_summary/"
                                                                     (plist-get r :url)))
                                         neoment-test--requests)))
                  (should (member "other.org" (alist-get 'via (plist-get summary :query)))))
                (let ((preview (car (neoment-room-directory-test-preview-buffers))))
                  (should preview)
                  (with-current-buffer preview
                    (should (equal neoment-preview--alias "#w:other.org"))
                    (should (equal neoment-preview--join-rule "public"))
                    (cl-letf (((symbol-function 'read-multiple-choice)
                               (lambda (&rest _) '(?j "Join"))))
                      (neoment-preview-join)))
                  (let ((join (seq-find (lambda (r) (string-search "/join/"
                                                                   (plist-get r :url)))
                                        neoment-test--requests)))
                    (should (member "other.org" (alist-get 'via (plist-get join :query)))))
                  (should-not (buffer-live-p preview))
                  (should (equal opened '("!w:other.org")))))))
        (mapc #'kill-buffer (neoment-room-directory-test-preview-buffers))))))

(ert-deftest neoment-room-directory-preview-no-room ()
  (neoment-room-directory-test
    (with-current-buffer (neoment-room-directory)
      (goto-char (point-min))
      (should (equal (neoment-room-directory-test-current-line) "Loading…"))
      (setq neoment-test--requests nil)
      (neoment-room-directory-preview)
      (should (neoment-test-message-p "No room under the cursor"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-room-directory-preview-joined-space-unreadable ()
  (neoment-room-directory-test
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!r:s")))
    (neoment-room-directory-test-enter
        (list "!r:s"
              (neoment-room-directory-test-room "!sp:s" :name "S" :type "m.space"
                                                :world-readable t)
              (neoment-room-directory-test-room "!u:s" :name "U" :rule "public"
                                                :world-readable :false))
        nil
      (setq neoment-test--requests nil)
      ;; Joined room: opens, no preview request.
      (neoment-room-directory-test-goto "!r:s")
      (neoment-room-directory-preview)
      (should (equal opened '((room "!r:s"))))
      ;; Space: its space buffer, no join.
      (neoment-room-directory-test-goto "!sp:s")
      (neoment-room-directory-preview)
      (should (equal (car opened) '(space "!sp:s")))
      ;; Not world readable: the question, no /messages.
      (neoment-room-directory-test-goto "!u:s")
      (let (offered)
        (cl-letf (((symbol-function 'read-multiple-choice)
                   (lambda (prompt choices &rest _)
                     (should (equal prompt
                                    "This room can't be previewed; join it to read messages"))
                     (setq offered (mapcar #'cadr choices))
                     '(?c "Cancel"))))
          (neoment-room-directory-preview))
        (should (equal offered '("Join" "Cancel"))))
      (should-not (seq-some (lambda (u) (or (string-search "/messages" u)
                                            (string-search "/room_summary/" u)
                                            (string-search "/join/" u)))
                            (neoment-test-request-urls))))))

(provide 'neoment-room-directory-test)
;;; neoment-room-directory-test.el ends here
