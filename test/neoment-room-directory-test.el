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
Directory and details buffers left by BODY are killed."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil))
         (neoment-test-new-client)
         (neoment-test-with-http (lambda (_) 'pending)
           (save-window-excursion
             (unwind-protect (progn ,@body)
               (dolist (buffer (buffer-list))
                 (when (memq (buffer-local-value 'major-mode buffer)
                             '(neoment-room-directory-mode
                               neoment-room-directory-details-mode))
                   (kill-buffer buffer))))))))))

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
      (should-not (string-search "[" (line "!p:s" :name "P" :rule "public"))))))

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
                   (lambda (target err) (push (list target (plist-get err :errcode)) offered))))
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

(provide 'neoment-room-directory-test)
;;; neoment-room-directory-test.el ends here
